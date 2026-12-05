#!/usr/bin/env bash
# Lint every QML file against the installed Omarchy shell (qs.Commons, qs.Ui).
# Uses the repo's .qmllint.ini, which mirrors the shell's own settings, and
# prints the warning count. Non-blocking unless --strict is given.
# Usage: tests/qmllint.sh [--strict]
set -uo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
shell=${OMARCHY_PATH:-/usr/share/omarchy}/shell
qmllint=${QMLLINT:-$(command -v qmllint-qt6 || command -v qmllint || echo /usr/lib/qt6/bin/qmllint)}
[[ -x $qmllint ]] || { printf 'qmllint not found (set QMLLINT).\n' >&2; exit 0; }
[[ -d $shell/Commons ]] || { printf 'Omarchy shell not found at %s; skipping lint.\n' "$shell" >&2; exit 0; }

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# qs.* imports resolve through an import path that holds a "qs" directory.
ln -s "$shell" "$work/qs"

cd "$repo" || exit 1
report=$("$qmllint" -I "$work" -I "$shell" ./*.qml 2>&1)
count=$(grep -c '^Warning:' <<<"$report")
[[ -n $report ]] && printf '%s\n' "$report"
printf 'qmllint: %d warning(s)\n' "$count"
[[ ${1:-} == --strict && $count -gt 0 ]] && exit 1
exit 0
