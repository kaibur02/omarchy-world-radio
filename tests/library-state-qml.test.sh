#!/usr/bin/env bash
# Exercise the actual bounded reader and QML save barrier on disposable fixtures.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -m 700 "$work/runtime" "$work/plugin" "$work/plugin/helpers"
cp "$repo/"{BoundedStateRead.qml,RadioLibrary.qml,SurfLibrary.qml,RadioLogic.js} "$work/plugin/"
cp "$repo/helpers/read-state.py" "$work/plugin/helpers/"
cp "$repo/tests/LibraryHarness.qml" "$work/plugin/shell.qml"
for fixture in missing fresh valid corrupt empty version invalid-utf8 huge symlink fifo; do
  state="$work/$fixture"
  mkdir "$state"
  protected=1
  favorites=0
  case "$fixture" in
    missing) protected=0 ;;
    fresh) protected=0; rmdir "$state" ;;
    valid)
      protected=0
      favorites=1
      printf '%s' '{"version":1,"favorites":[{"uuid":"434a4675-ffe5-4c4f-b17c-000000000001","name":"Original","url":"https://radio.example.test/1"}],"recents":[],"lastStation":null}' > "$state/library.json"
      printf true > "$state/library-surf.json"
      ;;
    corrupt) printf '%s' '{"version":' > "$state/library.json" ;;
    empty) : > "$state/library.json" ;;
    version) printf '%s' '{"version":2,"favorites":[],"recents":[]}' > "$state/library.json" ;;
    invalid-utf8) printf "\377" > "$state/library.json" ;;
    huge) truncate -s $((4 * 1024 * 1024 + 1)) "$state/library.json" ;;
    symlink) ln -s "$work/corrupt/library.json" "$state/library.json" ;;
    fifo) mkfifo "$state/library.json" ;;
  esac
  if ((protected)) && [[ -f "$state/library.json" ]]; then
    before=$(sha256sum "$state/library.json")
  fi
  env -u WAYLAND_DISPLAY -u DISPLAY -u WAYLAND_SOCKET -u QS_CONFIG_NAME -u DBUS_SESSION_BUS_ADDRESS \
    XDG_RUNTIME_DIR="$work/runtime" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= \
    WR_TEST_STATE="$state" WR_TEST_PROTECTED="$protected" WR_TEST_FAVORITES="$favorites" \
    timeout 10s quickshell --no-duplicate -p "$work/plugin/shell.qml" > "$work/log" 2>&1 \
    || { cat "$work/log" >&2; exit 1; }
  grep -q LIBRARY_CHECK_OK "$work/log" || { cat "$work/log" >&2; exit 1; }
  if ((protected)); then
    case "$fixture" in
      symlink) test -L "$state/library.json"; test "$(cat "$state/library.json")" = '{"version":' ;;
      fifo) test -p "$state/library.json" ;;
      *) test "$before" = "$(sha256sum "$state/library.json")" ;;
    esac
  else
    python3 - "$state/library.json" "$favorites" <<'PY'
import json, sys
with open(sys.argv[1]) as file:
    data = json.load(file)
assert len(data["favorites"]) == int(sys.argv[2]) + 1
assert data["favorites"][0]["name"] == data["recents"][0]["name"] == "Test 2"
if sys.argv[2] == "1":
    assert data["favorites"][1]["name"] == "Original"
PY
  fi
  printf 'ok %s\n' "$fixture"
done
# The same path is used for the directory caches: a rejected read has no stdout.
truncate -s 98305 "$work/oversized-cache.json"
set +e
python3 -I "$repo/helpers/read-state.py" "$work/oversized-cache.json" 98304 > "$work/out"
code=$?
set -e
test "$code" = 4
test ! -s "$work/out"
printf 'ok oversized cache read returns no data\n'
