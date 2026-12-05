#!/usr/bin/env bash
# Render the bar widget and the popup (default, playing, favorites, countries,
# error and zoomed fixtures) on a private, software-rendered Wayland output.
# Usage: tests/smoke.sh [output-directory]
# WORLD_RADIO_SMOKE_MODE=1366x768 renders on another output size (default 1280x800).
# WORLD_RADIO_SMOKE_ONLY=<scenario> renders just that popup scenario;
# WORLD_RADIO_SMOKE_ONLY=release-demo records a GIF instead (requires ffmpeg).
# WORLD_RADIO_SMOKE_ONLY=showcase captures the documentation fixtures.
# WORLD_RADIO_SMOKE_VERBOSE=1 prints the QML log of every render.
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(dirname -- "$tests")
output=${1:-$repo/tests/out}
omarchy plugin validate "$repo"

for command in sway swaymsg grim quickshell jq wtype; do
  if ! command -v "$command" >/dev/null; then
    printf 'World Radio smoke requires %s (Arch packages: sway grim quickshell jq wtype).\n' "$command" >&2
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
mkdir -p "$work/home/.local/state/omarchy/current"
if [[ ${WORLD_RADIO_SMOKE_ONLY:-} != showcase && -d $HOME/.local/state/omarchy/current/theme ]]; then
  ln -s "$HOME/.local/state/omarchy/current/theme" "$work/home/.local/state/omarchy/current/theme"
fi
ln -s "$repo" "$work/plugin/radio"
cp -- "$tests/Showcase.qml" "$work/plugin/"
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
if [[ ${WORLD_RADIO_FIXTURE:-} == release-demo ]]; then
  # Leave the real panel mapped while the private seat runs the demo.
  sed -i 's/root.step === 2/root.step === 17/' "$2/shell.qml"
elif [[ ${WORLD_RADIO_FIXTURE:-} == showcase-themes ]]; then
  sed -i 's/root.step === 2/root.step === 5/' "$2/shell.qml"
fi
export QT_QPA_PLATFORM=wayland
export HOME="$WORLD_RADIO_SMOKE_WORK/home"
exec "$WORLD_RADIO_QUICKSHELL" "$@" > >(tee "$WORLD_RADIO_QML_LOG") 2>&1
EOF
chmod +x "$work/bin/"*
export WORLD_RADIO_QUICKSHELL
WORLD_RADIO_QUICKSHELL=$(command -v quickshell)
export WORLD_RADIO_SMOKE_WORK="$work"
export WORLD_RADIO_QML_LOG="$work/quickshell.log"
export WORLD_RADIO_POPUP_IMAGE="$work/popup.png"
export WORLD_RADIO_SURF_STATE_DIR="$work/surf-state"
export XDG_RUNTIME_DIR="$work/runtime"
export WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
export QT_SCALE_FACTOR=1
unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY SWAYSOCK HYPRLAND_INSTANCE_SIGNATURE
unset QT_SCREEN_SCALE_FACTORS

printf 'output * mode %s pos 0 0 scale 1\n' "${WORLD_RADIO_SMOKE_MODE:-1280x800}" > "$work/sway.conf"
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
export WORLD_RADIO_SWAYSOCK="$XDG_RUNTIME_DIR/sway-ipc.$(id -u).$compositor_pid.sock"

preview() {
  local status=0
  : > "$WORLD_RADIO_QML_LOG"
  TMPDIR="$work" PATH="$work/bin:$PATH" omarchy agent look plugin "$work/plugin" "$@" || status=$?
  if ((status != 0)) || [[ -n ${WORLD_RADIO_SMOKE_VERBOSE:-} ]]; then cat "$WORLD_RADIO_QML_LOG" >&2; fi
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

if [[ ${WORLD_RADIO_SMOKE_ONLY:-} == showcase ]]; then
  themes_dir=${OMARCHY_PATH:-/usr/share/omarchy}/themes
  themes=(tokyo-night catppuccin-latte gruvbox flexoki-light hackerman retro-82)
  mkdir "$work/themes"
  for theme in "${themes[@]}"; do
    mkdir "$work/themes/$theme"
    cp -- "$themes_dir/$theme/colors.toml" "$work/themes/$theme/"
    if [[ -f $themes_dir/$theme/shell.toml ]]; then
      cp -- "$themes_dir/$theme/shell.toml" "$work/themes/$theme/"
    else
      touch "$work/themes/$theme/shell.toml"
    fi
  done

  # Point only the private home at the selected theme.
  theme_link="$work/home/.local/state/omarchy/current/theme"
  showcase_theme() { ln -sfnT -- "$work/themes/$1" "$theme_link"; }
  showcase_theme tokyo-night
  export WORLD_RADIO_SHOWCASE_OUTPUT="$output"
  export WORLD_RADIO_SHOWCASE_PALETTES="$work/palettes.json"
  for theme in "${themes[@]}"; do
    jq -n --arg name "$theme" --rawfile colors "$work/themes/$theme/colors.toml" \
      --rawfile shell "$work/themes/$theme/shell.toml" '{name: $name, colors: $colors, shell: $shell}'
  done | jq -s . > "$WORLD_RADIO_SHOWCASE_PALETTES"

  preview --out "$output/bar-idle.png"
  for state in tuning playing; do
    preview --set "barFixture=$state" --out "$output/bar-$state.png"
  done
  WORLD_RADIO_FIXTURE=showcase-themes preview --out "$work/bar.png"
  for theme in "${themes[@]}"; do
    background=$(sed -En 's/^background[[:space:]]*=[[:space:]]*"(#[[:xdigit:]]{6})".*/\1/p' "$work/themes/$theme/colors.toml")
    accent=$(sed -En 's/^accent[[:space:]]*=[[:space:]]*"(#[[:xdigit:]]{6})".*/\1/p' "$work/themes/$theme/colors.toml")
    grep -iqF "SHOWCASE_PALETTE $theme $background $accent" "$WORLD_RADIO_QML_LOG"
    [[ -s $output/$theme.png ]]
  done
  showcase_theme gruvbox
  WORLD_RADIO_FIXTURE=showcase-surf preview --out "$work/bar.png"
  showcase_theme retro-82
  WORLD_RADIO_FIXTURE=showcase-night preview --out "$work/bar.png"
  showcase_theme catppuccin-latte
  WORLD_RADIO_FIXTURE=showcase-browse preview --out "$work/bar.png"
  for shot in surf night browse help; do [[ -s $output/$shot.png ]]; done
  exit 0
fi

preview --out "$work/bar.png"
# name:fixture:wtype arguments (empty = none). Key scripts click the popup for
# focus, then type through the compositor, so they exercise the real key path: help overlay, search on the Countries tab, globe rotation,
# list cursor.
scenarios=(
  "default:default:"
  "surf-off:surf-off:"
  "surf-live:surf-live:"
  "surf-key:default:s"
  "playing:playing:"
  "favorites:favorites:"
  "countries:countries:"
  "error:error:"
  "zoomed:zoomed:"
  "release-preview:release-preview:"
  "keys-help:playing:?"
  "keys-search:countries:-k slash -s 100 ger"
  "keys-rotate:default:-M shift -k Left -k Left -k Left -m shift"
  "keys-cursor:playing:-k Down -k j -k j -k j -k j"
)
for scenario in "${scenarios[@]}"; do
  IFS=: read -r name fixture keys <<<"$scenario"
  [[ -z ${WORLD_RADIO_SMOKE_ONLY:-} || $name == "$WORLD_RADIO_SMOKE_ONLY" ]] || continue
  image="$work/popup-$name.png"
  WORLD_RADIO_FIXTURE=$fixture WORLD_RADIO_KEYS=$keys WORLD_RADIO_POPUP_IMAGE=$image preview --out "$work/popup-bar.png"
  if [[ ! -s $image ]]; then
    printf 'World Radio smoke did not capture the %s popup.\n' "$name" >&2
    exit 1
  fi
  cp -- "$image" "$output/popup-$name.png"
done
if [[ ${WORLD_RADIO_SMOKE_ONLY:-} == release-demo ]]; then
  if ! command -v ffmpeg >/dev/null; then
    printf 'World Radio demo capture requires ffmpeg.\n' >&2
    exit 1
  fi
  export WORLD_RADIO_DEMO_SCRIPT="$tests/capture-demo.sh"
  export WORLD_RADIO_DEMO_FRAMES="$work/frames"
  mkdir "$WORLD_RADIO_DEMO_FRAMES"
  WORLD_RADIO_FIXTURE=release-demo preview --out "$work/popup-bar.png"
  [[ -s $WORLD_RADIO_DEMO_FRAMES/083.png ]]
  ffmpeg -hide_banner -loglevel error -y -filter_complex_threads 1 \
    -framerate 12 -i "$WORLD_RADIO_DEMO_FRAMES/%03d.png" \
    -filter_complex '[0:v]scale=min(720\,iw):-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle' \
    -loop 0 "$output/demo.gif"
fi
if [[ ! -s $work/bar.png ]]; then
  printf 'World Radio smoke did not capture the bar.\n' >&2
  exit 1
fi
cp -- "$work/bar.png" "$output/bar.png"
[[ ! -f $output/popup-default.png ]] || cp -- "$output/popup-default.png" "$output/popup.png"
printf 'World Radio bar and popup passed with no QML errors. Renders saved to %s\n' "$output"
