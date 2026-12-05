import QtQuick
import Quickshell.Io

// MPRIS bridge: runs helpers/radio-mpris.py while `active`, so the Omarchy media
// widget, media keys and other MPRIS clients can see and control World Radio.
// QML cannot publish an MPRIS player itself, hence the small Gio helper.
//
// The owner feeds in state (`active`, `playing`, title, ...) and listens to the
// *Requested signals, which fire when a client calls the matching MPRIS method.
// Nothing runs until `active` turns true; set it false (Stop) to release the bus
// name. If python, Gio or the session bus is missing, or another World Radio
// already owns the bus name, `available` turns false once and the bridge stays
// off; playback in the popup is unaffected and nothing is retried.
Item {
  id: root
  visible: false

  // ---- in ----
  property bool active: false          // true while a station is loaded (playing or paused)
  property bool playing: false         // false while `active` means Paused
  property string title: ""            // station name
  property string artist: ""           // country / tag line
  property string album: ""
  property string artUrl: ""           // only https:// URLs are published
  property real volume: 1              // 0..1, shown by clients, not settable from them
  property bool canNext: true
  property bool canPrevious: true
  property string interpreter: "/usr/bin/python3"   // overridable for tests

  // ---- state ----
  readonly property bool available: !failed
  readonly property bool running: process.running

  // ---- out ----
  signal playRequested()
  signal pauseRequested()
  signal playPauseRequested()
  signal stopRequested()
  signal nextRequested()
  signal previousRequested()
  signal raiseRequested()

  // Latest failure: set once, cleared only by reset().
  property bool failed: false
  property bool stopping: false        // we asked the child to exit and it has not yet
  property bool childAlive: false      // we started it and have not seen it end
  property string lastSent: ""

  readonly property string scriptPath: {
    var url = String(Qt.resolvedUrl("helpers/radio-mpris.py"))
    return decodeURIComponent(url.replace(/^file:\/\//, ""))
  }

  // Forget a failure so the next activation tries again.
  function reset() {
    failed = false
    sync()
  }

  function cap(text, limit) {
    return String(text === undefined || text === null ? "" : text).substring(0, limit)
  }

  function stateLine() {
    var url = String(artUrl || "")
    return JSON.stringify({
      playing: !!playing,
      title: cap(title, 200),
      artist: cap(artist, 200),
      album: cap(album, 200),
      artUrl: url.indexOf("https://") === 0 ? cap(url, 512) : "",
      volume: isFinite(volume) ? Math.max(0, Math.min(1, volume)) : 1,
      canNext: !!canNext,
      canPrevious: !!canPrevious
    })
  }

  function sendState() {
    if (!childAlive || stopping || !process.running) return
    var line = stateLine()
    if (line === lastSent) return
    lastSent = line
    process.write(line + "\n")
  }

  // Start or stop the child to match `active`. A new child only starts once the
  // previous one is gone, so a quick stop then play never has two helpers
  // fighting over the bus name.
  function sync() {
    if (active && !failed) {
      if (!childAlive && !process.running) {
        lastSent = ""
        childAlive = true
        process.running = true
      }
    } else if (childAlive && !stopping) {
      stopping = true
      process.running = false
    }
  }

  function childEnded() {
    if (!childAlive) return
    var expected = stopping || !active
    childAlive = false
    stopping = false
    lastSent = ""
    if (!expected) failed = true
    sync()
  }

  function handleCommand(text) {
    var command = String(text).trim()
    if (command === "play") playRequested()
    else if (command === "pause") pauseRequested()
    else if (command === "playpause") playPauseRequested()
    else if (command === "stop") stopRequested()
    else if (command === "next") nextRequested()
    else if (command === "previous") previousRequested()
    else if (command === "raise") raiseRequested()
  }

  onActiveChanged: sync()
  onTitleChanged: Qt.callLater(sendState)
  onArtistChanged: Qt.callLater(sendState)
  onAlbumChanged: Qt.callLater(sendState)
  onArtUrlChanged: Qt.callLater(sendState)
  onPlayingChanged: Qt.callLater(sendState)
  onVolumeChanged: Qt.callLater(sendState)
  onCanNextChanged: Qt.callLater(sendState)
  onCanPreviousChanged: Qt.callLater(sendState)
  Component.onCompleted: sync()
  Component.onDestruction: {
    if (process.running) process.running = false
  }

  Process {
    id: process
    command: [root.interpreter, "-u", root.scriptPath]
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(data) { root.handleCommand(data) }
    }
    stderr: SplitParser {
      onRead: function(data) {
        if (String(data).trim() !== "radio-mpris: ready") console.warn("World Radio MPRIS: " + data)
      }
    }
    onStarted: root.sendState()
    onExited: function(exitCode, exitStatus) { root.childEnded() }
    onRunningChanged: if (!running) root.childEnded()
  }
}
