#!/usr/bin/env bash
# Run by SmokeWidget.qml on the private compositor from tests/smoke.sh.
set -euo pipefail

geometry=$1
x=$2
y=$3
frames=${WORLD_RADIO_DEMO_FRAMES:?}
socket=${WORLD_RADIO_SWAYSOCK:?}

cursor() {
  swaymsg -s "$socket" seat - cursor "$@" >/dev/null
}

interact() {
  sleep 0.25
  cursor set "$x" "$y"
  cursor press button1
  for ((i = 1; i <= 12; i++)); do
    cursor set "$((x + i * 14))" "$((y - i * 2))"
    sleep 0.035
  done
  cursor release button1
  # Give the drag momentum time to show, then tune the second station.
  sleep 0.75
  wtype -k Shift_L -s 60 -k Down -k Down -k Return
  # The fixture zooms and passes a station dot to the globe's hover handler.
  sleep 2.75
  cursor set "$x" "$((y - 280))"
  wtype -k Shift_L -s 60 -k slash -s 100 Jazz
  sleep 0.55
  wtype -k Shift_L -s 60 -k Down -k f
  sleep 0.35
  wtype -k Shift_L -s 60 -k Escape
}

interact &
input_pid=$!
trap 'kill "$input_pid" 2>/dev/null || :' EXIT
start=${EPOCHREALTIME/./}
for ((frame = 0; frame < 84; frame++)); do
  remaining=$((start + frame * 1000000 / 12 - ${EPOCHREALTIME/./}))
  if ((remaining > 0)); then
    printf -v delay '0.%06d' "$remaining"
    sleep "$delay"
  fi
  printf -v name '%03d.png' "$frame"
  grim -l 1 -g "$geometry" "$frames/$name"
done
wait "$input_pid"
trap - EXIT
