#!/usr/bin/env bash
# Drive MprisBridge.qml in a headless Quickshell on a private dbus-run-session bus.
# Usage: tests/mpris-bridge-qml.test.sh   (needs quickshell, busctl, dbus-run-session)
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(dirname -- "$tests")

if [[ ${WORLD_RADIO_PRIVATE_BUS:-} != 1 ]]; then
  for command in dbus-run-session busctl quickshell; do
    command -v "$command" >/dev/null || { printf 'mpris-bridge-qml test requires %s\n' "$command" >&2; exit 1; }
  done
  # Keep the private bus (and anything it activates) off the user's desktop session.
  runtime=$(mktemp -d /tmp/world-radio-mpris-rt.XXXXXXXX)
  trap 'rm -rf -- "$runtime"' EXIT
  env -u WAYLAND_DISPLAY -u WAYLAND_SOCKET -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u QS_CONFIG_NAME \
    XDG_RUNTIME_DIR="$runtime" QT_QPA_PLATFORMTHEME= GTK_USE_PORTAL=0 WORLD_RADIO_PRIVATE_BUS=1 \
    dbus-run-session -- "${BASH_SOURCE[0]}" "$@"
  exit
fi

name=org.mpris.MediaPlayer2.worldradio
obj=/org/mpris/MediaPlayer2
player=org.mpris.MediaPlayer2.Player
work=$(mktemp -d /tmp/world-radio-mpris-qml.XXXXXXXX)
passed=0
failed=0
qs_pid=
holder_pid=

cleanup() {
  exec 5>&- 2>/dev/null || :
  [[ -z $holder_pid ]] || kill "$holder_pid" 2>/dev/null || :
  [[ -z $qs_pid ]] || kill "$qs_pid" 2>/dev/null || :
  wait 2>/dev/null || :
  if ((failed > 0)); then sed 's/^/  qs| /' "$work/log" | tail -40 >&2; fi
  rm -rf -- "$work"
}
trap cleanup EXIT

ok() { passed=$((passed + 1)); printf 'ok   %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf 'FAIL %s\n' "$1" >&2; }
check() { local description=$1; shift; if "$@"; then ok "$description"; else bad "$description"; fi; }
bus() { busctl --user --timeout=5 "$@"; }
owned() { bus list --no-pager 2>/dev/null | grep -q "^$name "; }
not_owned() { ! owned; }
wait_for() { local n=$1; shift; for ((i = 0; i < n; i++)); do "$@" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
event() { grep -qxF -- "WR_EVENT $1" <(sed -E 's/^.*(WR_EVENT)/\1/' "$work/log"); }
event_count() { sed -E 's/^.*(WR_EVENT)/\1/' "$work/log" | grep -cxF -- "WR_EVENT $1" || :; }
drive() { printf '%s\n' "$1" >&5; wait_for 50 event "ack $1"; }
helper_count() { pgrep -fc -- "$work/plugin/helpers/radio-mpris.py" || :; }
has_prop() { bus get-property "$name" "$obj" "$player" "$1" | grep -qF -- "$2"; }

# Plugin copy so the script path comes from the component's own URL.
mkdir "$work/plugin"
cp -r "$repo/helpers" "$repo/MprisBridge.qml" "$work/plugin/"
cp "$tests/MprisHarness.qml" "$work/plugin/shell.qml"
mkfifo "$work/fifo"
: > "$work/log"

start_shell() { # start_shell [env...]
    env "$@" WR_TEST_FIFO="$work/fifo" QT_QPA_PLATFORM=offscreen quickshell --no-duplicate -p "$work/plugin/shell.qml" > "$work/log" 2>&1 3>&- &
  qs_pid=$!
  exec 5> "$work/fifo"
}
stop_shell() {
  drive quit || :
  exec 5>&-
  wait "$qs_pid" 2>/dev/null || :
  qs_pid=
}

# ---- normal life cycle ---------------------------------------------------
start_shell WR_TEST_PYTHON=/usr/bin/python3
sleep 1
check "idle bridge starts nothing" test "$(helper_count)" = 0
check "idle bridge owns no bus name" not_owned
drive "title QML Station"
drive "artist Germany - jazz"
drive "playing 1"
drive "active 1"
check "active starts helper and owns name" wait_for 80 owned
check "helper script resolved from component URL" test "$(helper_count)" = 1
check "state sent after start: title" wait_for 30 has_prop Metadata "QML Station"
check "state sent after start: Playing" wait_for 30 has_prop PlaybackStatus '"Playing"'
drive "art http://insecure.example/x.png"
drive "title Second Title"
check "later title update" wait_for 30 has_prop Metadata "Second Title"
check "http art not published" bash -c "! busctl --user get-property $name $obj $player Metadata | grep -q artUrl"
drive "art https://example.com/x.png"
check "https art published" wait_for 30 has_prop Metadata "https://example.com/x.png"
drive "volume 0.25"
check "volume mapped" wait_for 30 has_prop Volume "d 0.25"
drive "playing 0"
check "pause keeps the helper and shows Paused" wait_for 30 has_prop PlaybackStatus '"Paused"'

for pair in Play:play Pause:pause PlayPause:playpause Stop:stop Next:next Previous:previous; do
  bus call "$name" "$obj" $player "${pair%%:*}" > /dev/null
  check "${pair%%:*} -> ${pair##*:}Requested" wait_for 30 event "${pair##*:}"
done
bus call "$name" "$obj" org.mpris.MediaPlayer2 Raise > /dev/null
check "Raise -> raiseRequested" wait_for 30 event raise

drive "active 0"
check "inactive releases the bus name" wait_for 80 not_owned
no_helper() { test "$(helper_count)" = 0; }
check "inactive leaves no helper" wait_for 30 no_helper

# ---- quick stop/play never runs two helpers ------------------------------
drive "playing 1"
drive "active 1"
drive "active 0"
drive "active 1"
drive "active 0"
drive "active 1"
check "flapping ends with exactly one owner" wait_for 80 owned
sleep 0.5
check "flapping leaves exactly one helper" test "$(helper_count)" = 1
check "flapping did not mark unavailable" bash -c "! grep -q 'available=false' '$work/log'"
check "state resent after restart" wait_for 30 has_prop Metadata "Second Title"
stop_shell
check "shell exit releases the bus name" wait_for 80 not_owned

# ---- another owner holds the name -> unavailable once, no retries --------
mkfifo "$work/hold"
"$repo/helpers/radio-mpris.py" < "$work/hold" > /dev/null 2>&1 &
holder_pid=$!
exec 6> "$work/hold"
wait_for 50 owned
start_shell WR_TEST_PYTHON=/usr/bin/python3
drive "active 1"
check "name collision sets available=false" wait_for 50 event "available=false"
sleep 1
check "no retry loop after collision" test "$(event_count running=true)" = 1
drive "active 0"
drive "active 1"
sleep 0.5
check "stays off after failure" test "$(event_count running=true)" = 1
stop_shell
exec 6>&-
wait "$holder_pid" 2>/dev/null || :
holder_pid=

# ---- missing python -> unavailable once ----------------------------------
start_shell WR_TEST_PYTHON=/nonexistent/python3
drive "active 1"
check "missing interpreter sets available=false" wait_for 50 event "available=false"
sleep 1
check "missing interpreter does not retry" test "$(event_count available=false)" = 1
stop_shell

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[[ $failed == 0 ]]
