#!/usr/bin/python3 -u
"""World Radio MPRIS bridge.

Publishes one MPRIS player (org.mpris.MediaPlayer2.worldradio) on the session
bus so the Omarchy media widget, media keys and any other MPRIS client can see
and control World Radio. Pure Gio (python-gobject); no python-dbus.

Protocol (the QML component MprisBridge.qml is the only intended peer):

  stdin  JSON objects, one per line, at most MAX_LINE bytes. Every key is
         optional and only the keys present are applied:
           playing   bool      true = Playing, false = Paused
           title     string    station name        (<= 200 chars)
           artist    string    country / tags line (<= 200 chars)
           album     string                        (<= 200 chars)
           artUrl    string    https:// URLs only  (<= 512 chars)
           volume    number    0..1, read-only on the bus
           canNext, canPrevious   bool
           quit      true      exit cleanly
  stdout one command per line, from an MPRIS call:
           play | pause | playpause | stop | next | previous | raise
  stderr diagnostics only.

Exit codes: 0 clean (stdin EOF/HUP, SIGTERM/SIGINT/SIGHUP, quit),
            2 bus name already owned elsewhere or lost,
            3 no session bus or Gio unavailable.
"""
import json
import math
import os
import signal
import sys
import unicodedata

try:
    import gi
    gi.require_version("Gio", "2.0")
    gi.require_version("GLib", "2.0")
    from gi.repository import Gio, GLib
except Exception as exc:  # missing python-gobject
    sys.stderr.write("radio-mpris: Gio unavailable: %s\n" % exc)
    sys.exit(3)

BUS_NAME = "org.mpris.MediaPlayer2.worldradio"
OBJECT_PATH = "/org/mpris/MediaPlayer2"
ROOT_IFACE = "org.mpris.MediaPlayer2"
PLAYER_IFACE = "org.mpris.MediaPlayer2.Player"
PROPS_IFACE = "org.freedesktop.DBus.Properties"

MAX_LINE = 8192
MAX_TEXT = 200
MAX_URL = 512
DEFAULT_TITLE = "World Radio"
COMMANDS = {
    "Play": "play",
    "Pause": "pause",
    "PlayPause": "playpause",
    "Stop": "stop",
    "Next": "next",
    "Previous": "previous",
}

INTROSPECTION = """<node>
<interface name="org.mpris.MediaPlayer2">
  <method name="Raise"/>
  <method name="Quit"/>
  <property name="CanQuit" type="b" access="read"/>
  <property name="CanRaise" type="b" access="read"/>
  <property name="HasTrackList" type="b" access="read"/>
  <property name="Identity" type="s" access="read"/>
  <property name="DesktopEntry" type="s" access="read"/>
  <property name="SupportedUriSchemes" type="as" access="read"/>
  <property name="SupportedMimeTypes" type="as" access="read"/>
</interface>
<interface name="org.mpris.MediaPlayer2.Player">
  <method name="Play"/>
  <method name="Pause"/>
  <method name="PlayPause"/>
  <method name="Stop"/>
  <method name="Next"/>
  <method name="Previous"/>
  <property name="PlaybackStatus" type="s" access="read"/>
  <property name="Rate" type="d" access="read"/>
  <property name="MinimumRate" type="d" access="read"/>
  <property name="MaximumRate" type="d" access="read"/>
  <property name="Metadata" type="a{sv}" access="read"/>
  <property name="Volume" type="d" access="read"/>
  <property name="Position" type="x" access="read"/>
  <property name="CanGoNext" type="b" access="read"/>
  <property name="CanGoPrevious" type="b" access="read"/>
  <property name="CanPlay" type="b" access="read"/>
  <property name="CanPause" type="b" access="read"/>
  <property name="CanSeek" type="b" access="read"/>
  <property name="CanControl" type="b" access="read"/>
</interface>
</node>"""


def clean_text(value, limit=MAX_TEXT):
    """Printable single-line text, control and format characters removed."""
    out = []
    for ch in value:
        if ch in "\n\r\t":
            out.append(" ")
        elif unicodedata.category(ch)[0] in ("C", "Z") and ch != " ":
            continue
        else:
            out.append(ch)
    return " ".join("".join(out).split())[:limit]


def clean_https_url(value):
    """Only plain https URLs pass; anything else yields an empty string."""
    if len(value) > MAX_URL or not value.startswith("https://") or len(value) <= 8:
        return ""
    for ch in value:
        if ord(ch) <= 0x20 or ord(ch) >= 0x7F or ch in '"<>\\^`{|}':
            return ""
    return value


class Bridge:
    def __init__(self, desktop_entry):
        self.loop = GLib.MainLoop()
        self.exit_code = 0
        self.conn = None
        self.owner_id = 0
        self.desktop_entry = desktop_entry
        self.playing = False
        self.title = ""
        self.artist = ""
        self.album = ""
        self.art_url = ""
        self.volume = 1.0
        self.can_next = True
        self.can_previous = True
        self.track_serial = 1
        self.buffer = bytearray()
        self.discarding = False
        self.stdin_watch = 0

    # ---- property values -------------------------------------------------
    def metadata(self):
        data = {
            "mpris:trackid": GLib.Variant(
                "o", "%s/worldradio/track/%d" % (OBJECT_PATH, self.track_serial)),
            "xesam:title": GLib.Variant("s", self.title or DEFAULT_TITLE),
        }
        if self.artist:
            data["xesam:artist"] = GLib.Variant("as", [self.artist])
        if self.album:
            data["xesam:album"] = GLib.Variant("s", self.album)
        if self.art_url:
            data["mpris:artUrl"] = GLib.Variant("s", self.art_url)
        return GLib.Variant("a{sv}", data)

    def player_props(self):
        return {
            "PlaybackStatus": GLib.Variant("s", "Playing" if self.playing else "Paused"),
            "Rate": GLib.Variant("d", 1.0),
            "MinimumRate": GLib.Variant("d", 1.0),
            "MaximumRate": GLib.Variant("d", 1.0),
            "Metadata": self.metadata(),
            "Volume": GLib.Variant("d", self.volume),
            "Position": GLib.Variant("x", 0),
            "CanGoNext": GLib.Variant("b", self.can_next),
            "CanGoPrevious": GLib.Variant("b", self.can_previous),
            "CanPlay": GLib.Variant("b", True),
            "CanPause": GLib.Variant("b", True),
            "CanSeek": GLib.Variant("b", False),
            "CanControl": GLib.Variant("b", True),
        }

    def root_props(self):
        return {
            "CanQuit": GLib.Variant("b", False),
            "CanRaise": GLib.Variant("b", True),
            "HasTrackList": GLib.Variant("b", False),
            "Identity": GLib.Variant("s", "World Radio"),
            "DesktopEntry": GLib.Variant("s", self.desktop_entry),
            "SupportedUriSchemes": GLib.Variant("as", []),
            "SupportedMimeTypes": GLib.Variant("as", []),
        }

    # ---- D-Bus -----------------------------------------------------------
    def on_get_property(self, conn, sender, path, iface, name):
        props = self.player_props() if iface == PLAYER_IFACE else self.root_props()
        return props.get(name)

    def on_method_call(self, conn, sender, path, iface, method, params, inv):
        if iface == ROOT_IFACE and method == "Raise":
            self.emit_command("raise")
        elif iface == ROOT_IFACE and method == "Quit":
            pass  # CanQuit is false: a no-op, never an exit
        elif iface == PLAYER_IFACE and method in COMMANDS:
            self.emit_command(COMMANDS[method])
        else:
            inv.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)
            return
        inv.return_value(None)

    def on_bus_acquired(self, conn, name):
        self.conn = conn
        for info in Gio.DBusNodeInfo.new_for_xml(INTROSPECTION).interfaces:
            conn.register_object(OBJECT_PATH, info, self.on_method_call,
                                 self.on_get_property, None)

    def on_name_acquired(self, conn, name):
        sys.stderr.write("radio-mpris: ready\n")

    def on_name_lost(self, conn, name):
        if conn is None:
            sys.stderr.write("radio-mpris: no session bus\n")
            self.finish(3)
        else:
            sys.stderr.write("radio-mpris: bus name %s lost or taken\n" % name)
            self.finish(2)

    def notify(self, changed):
        if not changed or self.conn is None:
            return
        props = self.player_props()
        payload = GLib.Variant("(sa{sv}as)", (
            PLAYER_IFACE, {k: props[k] for k in changed}, []))
        try:
            self.conn.emit_signal(None, OBJECT_PATH, PROPS_IFACE,
                                  "PropertiesChanged", payload)
        except GLib.Error as exc:
            sys.stderr.write("radio-mpris: signal failed: %s\n" % exc.message)

    # ---- stdout ----------------------------------------------------------
    def emit_command(self, command):
        try:
            sys.stdout.write(command + "\n")
            sys.stdout.flush()
        except (BrokenPipeError, OSError, ValueError):
            self.finish(0)

    # ---- stdin -----------------------------------------------------------
    def on_stdin(self, fd, cond):
        if cond & GLib.IOCondition.IN:
            try:
                data = os.read(fd, 65536)
            except BlockingIOError:
                return True
            except OSError:
                self.finish(0)
                return False
            if not data:
                self.finish(0)
                return False
            self.feed(data)
            return self.stdin_watch != 0
        # HUP / ERR / NVAL with nothing left to read
        self.finish(0)
        return False

    def feed(self, data):
        self.buffer += data
        while True:
            end = self.buffer.find(b"\n")
            if end < 0:
                if len(self.buffer) > MAX_LINE:
                    self.buffer.clear()
                    self.discarding = True
                return
            line = bytes(self.buffer[:end])
            del self.buffer[:end + 1]
            if self.discarding:
                self.discarding = False
                continue
            if len(line) <= MAX_LINE:
                self.handle_line(line)

    def handle_line(self, line):
        try:
            msg = json.loads(line.decode("utf-8", "replace"))
        except (ValueError, RecursionError):
            return
        if not isinstance(msg, dict):
            return
        if msg.get("quit") is True:
            self.finish(0)
            return
        changed = set()
        old_meta = (self.title, self.artist, self.album, self.art_url)

        playing = msg.get("playing")
        if isinstance(playing, bool) and playing != self.playing:
            self.playing = playing
            changed.add("PlaybackStatus")
        for key, attr, cleaner in (
                ("title", "title", clean_text),
                ("artist", "artist", clean_text),
                ("album", "album", clean_text),
                ("artUrl", "art_url", clean_https_url)):
            value = msg.get(key)
            if isinstance(value, str):
                setattr(self, attr, cleaner(value))
        if (self.title, self.artist, self.album, self.art_url) != old_meta:
            self.track_serial += 1
            changed.add("Metadata")
        volume = msg.get("volume")
        if (isinstance(volume, (int, float)) and not isinstance(volume, bool)
                and math.isfinite(volume)):
            volume = min(1.0, max(0.0, float(volume)))
            if volume != self.volume:
                self.volume = volume
                changed.add("Volume")
        for key, attr, prop in (("canNext", "can_next", "CanGoNext"),
                                ("canPrevious", "can_previous", "CanGoPrevious")):
            value = msg.get(key)
            if isinstance(value, bool) and value != getattr(self, attr):
                setattr(self, attr, value)
                changed.add(prop)
        self.notify(changed)

    # ---- lifecycle -------------------------------------------------------
    def finish(self, code):
        if self.loop.is_running():
            self.exit_code = code
            self.loop.quit()
        elif self.exit_code == 0:
            self.exit_code = code

    def run(self):
        try:
            os.set_blocking(0, False)
        except OSError:
            pass
        self.stdin_watch = GLib.io_add_watch(
            0, GLib.PRIORITY_DEFAULT,
            GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR
            | GLib.IOCondition.NVAL, self.on_stdin)
        for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            GLib.unix_signal_add(GLib.PRIORITY_HIGH, sig, self.on_signal)
        self.owner_id = Gio.bus_own_name(
            Gio.BusType.SESSION, BUS_NAME, Gio.BusNameOwnerFlags.DO_NOT_QUEUE,
            self.on_bus_acquired, self.on_name_acquired, self.on_name_lost)
        self.loop.run()
        # Release the name before the process goes away.
        if self.owner_id:
            Gio.bus_unown_name(self.owner_id)
        if self.conn is not None:
            try:
                self.conn.flush_sync(None)
            except GLib.Error:
                pass
        return self.exit_code

    def on_signal(self):
        self.finish(0)
        return False


def main(argv):
    desktop_entry = "org.quickshell"
    if len(argv) >= 3 and argv[1] == "--desktop-entry":
        desktop_entry = clean_text(argv[2], 100) or desktop_entry
    return Bridge(desktop_entry).run()


if __name__ == "__main__":
    sys.exit(main(sys.argv))
