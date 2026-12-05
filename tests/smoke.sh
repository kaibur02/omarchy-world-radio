#!/usr/bin/env bash
# Render both states on a private, software-rendered Wayland output.
# Usage: tests/smoke.sh [output-directory]
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(dirname -- "$tests")
output=${1:-$(dirname -- "$repo")/project/evidence}
omarchy plugin validate "$repo"

for command in sway grim quickshell jq; do
  if ! command -v "$command" >/dev/null; then
    printf 'World Radio smoke requires %s (Arch packages: sway grim quickshell jq).\n' "$command" >&2
    exit 1
  fi
done

mkdir -p -- "$output"
output=$(realpath -- "$output")
work=$(mktemp -d /tmp/world-radio-smoke.XXXXXXXX)
compositor_pid=
cleanup() {
  if [[ -n $compositor_pid ]]; then
    kill "$compositor_pid" 2>/dev/null || :
    wait "$compositor_pid" 2>/dev/null || :
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -m 700 "$work/runtime"
mkdir "$work/bin" "$work/plugin"
ln -s "$repo" "$work/plugin/radio"
cp -- "$tests/SmokeWidget.qml" "$work/plugin/SmokeWidget.qml"
jq '.entryPoints.barWidget = "SmokeWidget.qml"' "$repo/manifest.json" > "$work/plugin/manifest.json"

# Omarchy's preview uses hyprctl to choose between a live Hyprland window
# and Qt offscreen. Keep it on the direct-launch path, then give Quickshell
# a Wayland backend with the private compositor's socket.
cat > "$work/bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
[[ $# == 2 && $1 == monitors && $2 == -j ]] || exit 1
printf '[]\n'
EOF
cat > "$work/bin/quickshell" <<'EOF'
#!/usr/bin/env bash
set -e
# The installed preview template also has bare Color references on Qt 6.12.
# Qualify them in the generated scene so the full QML log can be checked.
if [[ ${1:-} == -p && ${2:-} == "$WORLD_RADIO_SMOKE_WORK"/* && -f $2/shell.qml ]]; then
  sed -i -E -e '/^import qs\.Commons$/a import qs.Commons as SmokeCommons' \
    -e 's/(^|[^[:alnum:]_.])Color\./\1SmokeCommons.Color./g' "$2/shell.qml"
fi
export QT_QPA_PLATFORM=wayland
exec "$WORLD_RADIO_QUICKSHELL" "$@" > >(tee "$WORLD_RADIO_QML_LOG") 2>&1
EOF
chmod +x "$work/bin/"*
export WORLD_RADIO_QUICKSHELL
WORLD_RADIO_QUICKSHELL=$(command -v quickshell)
export WORLD_RADIO_SMOKE_WORK="$work"
export WORLD_RADIO_QML_LOG="$work/quickshell.log"
export WORLD_RADIO_POPUP_IMAGE="$work/popup.png"
export XDG_RUNTIME_DIR="$work/runtime"
export WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
export QT_SCALE_FACTOR=1
unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
unset QT_SCREEN_SCALE_FACTORS

printf 'output * mode 1280x800 pos 0 0 scale 1\n' > "$work/sway.conf"
sway -c "$work/sway.conf" > "$work/sway.log" 2>&1 &
compositor_pid=$!
for ((attempt = 0; attempt < 50; attempt++)); do
  for socket in "$XDG_RUNTIME_DIR"/wayland-*; do
    if [[ -S $socket ]]; then
      export WAYLAND_DISPLAY=${socket##*/}
      break 2
    fi
  done
  kill -0 "$compositor_pid" 2>/dev/null || break
  sleep 0.1
done
if [[ -z ${WAYLAND_DISPLAY:-} ]]; then
  cat "$work/sway.log" >&2
  exit 1
fi

preview() {
  local status=0
  : > "$WORLD_RADIO_QML_LOG"
  TMPDIR="$work" PATH="$work/bin:$PATH" omarchy agent look plugin "$work/plugin" "$@" || status=$?
  if [[ ! -s $WORLD_RADIO_QML_LOG ]]; then
    printf 'World Radio smoke did not receive the Quickshell log.\n' >&2
    return 1
  fi
  # The preview command filters its log by plugin path. Check the raw
  # QML diagnostics as well so imported components and Canvas errors fail.
  if grep -E '^[[:space:]]*(WARN|ERROR)[[:space:]]+qml:|\.(qml|js)(:|\[)[0-9]+|PREVIEW_ERROR|SMOKE_ERROR' "$WORLD_RADIO_QML_LOG"; then
    return 1
  fi
  return "$status"
}

preview --out "$work/bar.png"
preview --set showPopup=true --out "$work/popup-bar.png"
if [[ ! -s $work/bar.png || ! -s $WORLD_RADIO_POPUP_IMAGE ]]; then
  printf 'World Radio smoke did not capture both render states.\n' >&2
  exit 1
fi
cp -- "$work/bar.png" "$output/T-003-bar.png"
cp -- "$WORLD_RADIO_POPUP_IMAGE" "$output/T-003-popup.png"
printf 'World Radio bar and popup passed with no QML errors. Renders saved to %s\n' "$output"
