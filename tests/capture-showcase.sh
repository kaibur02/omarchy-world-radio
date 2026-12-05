#!/usr/bin/env bash
# Rebuild the README showcase with the stock Omarchy themes and offline fixtures.
# Usage: tests/capture-showcase.sh [output-directory]
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
output=${1:-$(dirname -- "$tests")/docs}
for command in magick ffmpeg fc-match; do
  if ! command -v "$command" >/dev/null; then
    printf 'Showcase capture requires %s.\n' "$command" >&2
    exit 1
  fi
done
font=$(fc-match -f '%{file}' sans-serif)
[[ -r $font ]]
mkdir -p -- "$output"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/raw" "$work/media"
WORLD_RADIO_SMOKE_ONLY=showcase "$tests/smoke.sh" "$work/raw"

themes=(tokyo-night catppuccin-latte gruvbox flexoki-light hackerman retro-82)
labels=("Tokyo Night" "Catppuccin Latte" "Gruvbox" "Flexoki Light" "Hackerman" "Retro 82")
surface="#161923"
ink="#e9edf5"

caption() {
  local width=$1 height=$2 size=$3 label=$4
  magick -size "${width}x${height}" "xc:$surface" -font "$font" \
    -pointsize "$size" -fill "$ink" -gravity center -annotate +0+0 "$label" miff:-
}

declare -A palette_samples=()
for i in "${!themes[@]}"; do
  raw="$work/raw/${themes[i]}.png"
  # Sample the flat popup gutter, away from the animated globe and text.
  sample=$(magick "$raw" -format '%[pixel:p{24,42}]' info:)
  if [[ -n ${palette_samples[$sample]:-} ]]; then
    printf 'Popup colors match for %s and %s (%s)\n' "${palette_samples[$sample]}" "${themes[i]}" "$sample" >&2
    exit 1
  fi
  palette_samples[$sample]=${themes[i]}
  printf 'Popup gutter in %s: %s\n' "${themes[i]}" "$sample"
  caption 288 27 13 "${labels[i]}" | magick "$raw" -resize 288x miff:- -append "$work/tile-$i.png"
  caption 720 30 15 "${labels[i]}" | magick "$raw" -resize 720x miff:- -append "$work/frame-$i.png"
done
magick montage "$work"/tile-*.png -tile 3x2 -geometry +2+2 -background "$surface" \
  -strip -depth 8 "$work/media/themes-grid.png"
ffmpeg -hide_banner -loglevel error -filter_complex_threads 1 -framerate 1 \
  -i "$work/frame-%d.png" \
  -filter_complex '[0:v]split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=bayer:bayer_scale=4' \
  -loop 0 -final_delay 100 "$work/media/themes-cycle.gif"

magick "$work/raw/surf.png" -resize '880x>' -strip "$work/media/surf-zoom.png"
magick "$work/raw/night.png" -resize '880x>' -strip "$work/media/night-terminator.png"
for shot in browse help; do
  # Keep the rail and shortcuts legible side by side at GitHub's content width.
  magick "$work/raw/$shot.png" -gravity northeast -crop 530x0+0+0 +repage "$work/$shot.png"
done
magick montage "$work/browse.png" "$work/help.png" -tile 2x1 \
  -geometry 436x+2+0 -background "$surface" -strip -depth 8 "$work/media/browse-help.png"

states=(idle tuning playing)
labels=("Idle" "Tuning" "Playing")
for i in "${!states[@]}"; do
  raw="$work/raw/bar-${states[i]}.png"
  caption 96 24 13 "${labels[i]}" | magick "$raw" -gravity east -crop 72x0+0+0 +repage \
    -gravity center -background "$surface" -extent 96x miff:- -append "$work/bar-$i.png"
done
magick montage "$work"/bar-[0-2].png -tile 3x1 -geometry +3+0 -background "$surface" \
  -strip -depth 8 "$work/media/bar-states.png"

bytes=$(wc -c "$work/media/"* | awk 'END { print $1 }')
if ((bytes >= 3000000)); then
  printf 'Showcase exceeds the 3 MB media budget (%s bytes)\n' "$bytes" >&2
  exit 1
fi
cp -- "$work/media/"* "$output/"
printf 'Showcase media saved to %s (%s bytes)\n' "$output" "$bytes"
