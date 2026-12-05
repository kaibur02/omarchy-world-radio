#!/usr/bin/env bash
# Exercise helpers/radio-mpris.py on a private dbus-run-session bus.
# Never touches the real session bus. Usage: tests/mpris-bridge.test.sh
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(dirname -- "$tests")

if [[ ${WORLD_RADIO_PRIVATE_BUS:-} != 1 ]]; then
  for command in dbus-run-session busctl python3; do
    command -v "$command" >/dev/null || { printf 'mpris-bridge test requires %s\n' "$command" >&2; exit 1; }
  done
  WORLD_RADIO_PRIVATE_BUS=1 exec dbus-run-session -- "${BASH_SOURCE[0]}" "$@"
fi

helper=$repo/helpers/radio-mpris.py
name=org.mpris.MediaPlayer2.worldradio
obj=/org/mpris/MediaPlayer2
root=org.mpris.MediaPlayer2
player=org.mpris.MediaPlayer2.Player
work=$(mktemp -d /tmp/world-radio-mpris.XXXXXXXX)
pids=()
passed=0
failed=0

cleanup() {
  exec 3>&- 4>&- 2>/dev/null || :
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || :; done
  wait 2>/dev/null || :
  rm -rf -- "$work"
}
trap cleanup EXIT

ok() { passed=$((passed + 1)); printf 'ok   %s\n' "$1"; }
bad() { failed=$((failed + 1)); printf 'FAIL %s\n' "$1" >&2; }
check() { # check <description> <command...>
  local description=$1
  shift
  if "$@"; then ok "$description"; else bad "$description"; fi
}

bus() { busctl --user --timeout=5 "$@"; }
get() { bus get-property "$name" "$obj" "$1" "$2"; }
owned() { bus list --no-pager 2>/dev/null | grep -q "^$name "; }
wait_for() { # wait_for <attempts> <command...>, 50 ms apart
  local attempts=$1
  shift
  for ((i = 0; i < attempts; i++)); do
    if "$@" 2>/dev/null; then return 0; fi
    sleep 0.05
  done
  return 1
}
not_owned() { ! owned; }
out_has() { grep -qx -- "$1" "$work/out"; }
get_has() { get "$1" "$2" | grep -qF -- "$3"; }
send() { printf '%s\n' "$1" >&3; }
settle() { # a no-op round trip so earlier stdin lines have been processed
  send '{}'
  bus call "$name" "$obj" org.freedesktop.DBus.Peer Ping >/dev/null
  sleep 0.1
}

start_helper() { # start_helper <tag> : in fifo -> fd 3
  mkfifo "$work/in.$1"
  "$helper" < "$work/in.$1" > "$work/out" 2> "$work/err.$1" &
  helper_pid=$!
  pids+=("$helper_pid")
  exec 3> "$work/in.$1"
}

: > "$work/out"

# ---- name, introspection, defaults ----------------------------------------
start_helper a
check "bus name owned" wait_for 100 owned
check "root introspection" bash -c "busctl --user introspect $name $obj $root | grep -q Identity"
check "player introspection" bash -c "busctl --user introspect $name $obj $player | grep -q PlaybackStatus"
check "Identity is World Radio" get_has $root Identity '"World Radio"'
check "DesktopEntry set" get_has $root DesktopEntry '"org.quickshell"'
check "CanQuit false" get_has $root CanQuit 'b false'
check "starts Paused" get_has $player PlaybackStatus '"Paused"'
check "CanControl/CanPlay/CanPause" bash -c "
  busctl --user get-property $name $obj $player CanControl | grep -q true &&
  busctl --user get-property $name $obj $player CanPlay | grep -q true &&
  busctl --user get-property $name $obj $player CanPause | grep -q true"
check "CanGoNext/CanGoPrevious" bash -c "
  busctl --user get-property $name $obj $player CanGoNext | grep -q true &&
  busctl --user get-property $name $obj $player CanGoPrevious | grep -q true"
check "CanSeek false" get_has $player CanSeek 'b false'
check "default title" get_has $player Metadata 'World Radio'

# ---- state updates and PropertiesChanged ----------------------------------
gdbus monitor --session --dest "$name" > "$work/monitor" 2>&1 3>&- &
pids+=("$!")
sleep 0.3
send '{"playing":true,"title":"Radio Swiss Jazz","artist":"Switzerland - jazz","album":"Live","artUrl":"https://example.com/logo.png","volume":0.5}'
settle
check "PlaybackStatus Playing" get_has $player PlaybackStatus '"Playing"'
check "Metadata title" get_has $player Metadata 'Radio Swiss Jazz'
check "Metadata artist" get_has $player Metadata 'Switzerland - jazz'
check "Metadata album" get_has $player Metadata 'Live'
check "Metadata https artUrl" get_has $player Metadata 'https://example.com/logo.png'
check "Metadata trackid is an object path" get_has $player Metadata '/org/mpris/MediaPlayer2/worldradio/track/'
check "Volume mapped" get_has $player Volume 'd 0.5'
check "PropertiesChanged emitted" wait_for 40 grep -q 'PropertiesChanged' "$work/monitor"
check "PropertiesChanged carries Metadata" grep -q 'xesam:title' "$work/monitor"

send '{"artUrl":"http://example.com/plain.png"}'
settle
check "http artUrl rejected" bash -c "! busctl --user get-property $name $obj $player Metadata | grep -q artUrl"
send '{"artUrl":"https://example.com/a b.png"}'
settle
check "artUrl with space rejected" bash -c "! busctl --user get-property $name $obj $player Metadata | grep -q artUrl"
send '{"artUrl":"javascript:alert(1)"}'
settle
check "non-http scheme rejected" bash -c "! busctl --user get-property $name $obj $player Metadata | grep -q artUrl"

long=$(printf 'x%.0s' $(seq 1 400))
send "{\"title\":\"$long\"}"
settle
check "title capped at 200 chars" bash -c "busctl --user get-property $name $obj $player Metadata | grep -q 'xesam:title\" s \"x\{200\}\"'"
send '{"title":"A\u0000B‮C\nD\tE"}'
settle
check "control and format characters stripped" get_has $player Metadata '"AB' 
check "newline and tab become spaces" get_has $player Metadata 'C D E'

send '{"volume":7}'
settle
check "volume clamped to 1" get_has $player Volume 'd 1'
send '{"volume":-3}'
settle
check "volume clamped to 0" get_has $player Volume 'd 0'
send '{"playing":false}'
settle
check "back to Paused" get_has $player PlaybackStatus '"Paused"'

# ---- hostile / malformed input --------------------------------------------
send 'not json'
send '[1,2,3]'
send '{"title":123,"playing":"yes","volume":"loud","artist":["a"]}'
head -c 20000 /dev/zero | tr '\0' 'a' >&3
printf '\n' >&3
send '{"title":"After Junk"}'
settle
check "survives junk and oversize line" get_has $player Metadata 'After Junk'
check "wrong types ignored" get_has $player PlaybackStatus '"Paused"'

# ---- method calls -> stdout commands --------------------------------------
: > "$work/out"
for pair in Play:play Pause:pause PlayPause:playpause Stop:stop Next:next Previous:previous; do
  method=${pair%%:*}
  command=${pair##*:}
  bus call "$name" "$obj" $player "$method" >/dev/null
  check "$method -> $command" wait_for 40 out_has "$command"
done
bus call "$name" "$obj" $root Raise >/dev/null
check "Raise -> raise" wait_for 40 out_has raise
bus call "$name" "$obj" $root Quit >/dev/null
sleep 0.1
check "Quit is a no-op" kill -0 "$helper_pid"
check "stdout carries only commands" bash -c "! grep -qvxE 'play|pause|playpause|stop|next|previous|raise' '$work/out'"

# ---- second instance exits on name loss -----------------------------------
set +e
"$helper" < <(sleep 3) > /dev/null 2> "$work/err.b"
second=$?
set -e
check "second instance exits 2" test "$second" = 2
check "first instance still owns the name" owned

# ---- stdin EOF -> clean exit, name released -------------------------------
exec 3>&-
exited() { [[ ! -d /proc/$1 ]] || [[ $(awk '{print $3}' "/proc/$1/stat") == Z ]]; }
check "EOF: exits" wait_for 100 exited "$helper_pid"
wait "$helper_pid" && eof_status=0 || eof_status=$?
check "EOF: exit code 0" test "$eof_status" = 0
check "EOF: name released" not_owned

# ---- SIGTERM -> clean exit -------------------------------------------------
start_helper c
check "restart owns name" wait_for 100 owned
kill -TERM "$helper_pid"
wait "$helper_pid" && term_status=0 || term_status=$?
check "SIGTERM: exit code 0" test "$term_status" = 0
check "SIGTERM: name released" not_owned
exec 3>&-

# ---- quit message -----------------------------------------------------------
start_helper d
check "quit: owns name" wait_for 100 owned
send '{"quit":true}'
wait "$helper_pid" && quit_status=0 || quit_status=$?
check "quit message: exit code 0" test "$quit_status" = 0
exec 3>&-

# ---- no bus -> exit 3 -------------------------------------------------------
set +e
DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent/bus "$helper" < /dev/null > /dev/null 2>&1
nobus=$?
set -e
check "no session bus exits 3" test "$nobus" = 3

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[[ $failed == 0 ]]
