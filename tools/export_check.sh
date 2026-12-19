#!/bin/sh
# v0.0.19 release check on Linux: exports the "Windows Desktop" preset as a .pck
# (the same files the EXE embeds) and runs the game's checks FROM THE PACK, so
# anything that works in the editor but not in an export fails here:
# missing/unexported files, string-only res:// paths, null models, uids, .gdc.
#   GODOT_BIN=godot sh tools/export_check.sh [out_dir]
# CHUBZ_RENDER=1 adds a lavapipe render smoke of the pack (slow: ~6 min under lavapipe).
set -eu
root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
godot=${GODOT_BIN:-godot}
out=${1:-"${TMPDIR:-/tmp}/chubz_export"}
pck="$out/CHUBZ.pck"
logs="$root/.godot/checks/sh-export"
mkdir -p "$out" "$logs"
# Fresh user:// for every run: saves and caches of the player never leak in.
rm -rf "$logs/user"
mkdir -p "$logs/user"
export XDG_DATA_HOME="$logs/user" APPDATA="$logs/user"
command -v timeout >/dev/null || { echo 'GNU timeout is required' >&2; exit 1; }
start=$(date +%s)
trap 'echo "Elapsed $(($(date +%s) - start))s"' EXIT
# Run from an empty folder: Godot must not pick up the project next to it.
cd "$out"

fail() {
    tail -n 15 "$1" >&2
    echo "$2 failed, see $1" >&2
    exit 1
}

# name marker godot-args...  (Godot's own log is checked, like check_suite.sh)
check() {
    name=$1
    marker=$2
    shift 2
    log="$logs/$name.log"
    before=$(date +%s)
    echo "Running $name ($log)"
    : >"$log"
    if ! timeout -k 2 600 "$godot" --headless --main-pack "$pck" --log-file "$log" "$@" >"$logs/$name.console" 2>&1 ||
        ! grep -Eq "$marker" "$log" ||
        grep -E '^(SCRIPT ERROR|FAIL |ERROR:)' "$log" | grep -Ev '^ERROR: Parameter "material" is null\.' |
            grep -Ev "^ERROR: (Cannot open file|Failed loading resource:|CHUBZ: could not load) '?res://scenes/missing\.tscn"; then
        fail "$log" "$name"
    fi
    echo "PASS $name $(($(date +%s) - before))s"
}

echo "Importing and exporting $pck"
timeout 600 "$godot" --headless --path "$root" --editor --import >"$logs/import.log" 2>&1 || fail "$logs/import.log" import
rm -f "$pck"
timeout 600 "$godot" --headless --path "$root" --export-pack "Windows Desktop" "$pck" >"$logs/export.log" 2>&1 || fail "$logs/export.log" export
[ -s "$pck" ] || fail "$logs/export.log" export
if grep -E '^(ERROR|SCRIPT ERROR|WARNING)' "$logs/export.log" | grep -v 'Safe save failed'; then
    fail "$logs/export.log" export
fi
echo "Exported $(du -h "$pck" | cut -f1) $pck"

# Every literal res:// path in the shipped sources must exist inside the pack.
grep -rhoE '"res://[^"]+"' "$root/scripts" "$root/scenes" "$root/data" | tr -d '"' | grep -v '^res://tools/' | sort -u >"$logs/refs.txt"

tool() {
    name=$1
    marker=$2
    fps=$3
    shift 3
    check "$name" "$marker" $fps --script "$root/tools/check_$name.gd" "$@"
}
tool export_models '^CHUBZ exported models PASS' "" --quit-after 3
tool export_pack '^CHUBZ PACK PASS' "" -- --refs "$logs/refs.txt"
# Boot scene, menu and the loading screens (threaded loads with every reel).
tool loading 'Failures: 0' "--fixed-fps 60"
# Hangar walk-in, cargo (crates, G-01 bay, beam, pad, planet), jetpack, boarding.
for name in hall cargo jetpack boarding landing seats prototype; do
    tool "$name" 'Failures: 0' "--fixed-fps 60"
done
# Hangar -> staging -> flight -> recovery, then the full Orbiter mission.
check verify-return '^CHUBZ ORBITER PASS' --fixed-fps 10 -- --verify-return --verify-orbiter
grep -q '^CHUBZ RETURN PASS' "$logs/verify-return.log" || fail "$logs/verify-return.log" verify-return

if [ "${CHUBZ_RENDER:-0}" = 1 ]; then
    log="$logs/render.log"
    echo "Running render smoke ($log)"
    : >"$log"
    # lavapipe may hang while shutting down with a warm shader cache: the
    # marker, printed before quit(), decides; the timeout only ends the process.
    VK_ICD_FILENAMES=${VK_ICD_FILENAMES:-/opt/lavapipe/lvp_icd.json} timeout -k 5 600 \
        xvfb-run -a -s "-screen 0 1280x720x24" "$godot" --main-pack "$pck" --audio-driver Dummy \
        --resolution 480x270 --log-file "$log" --script "$root/tools/check_export_render.gd" \
        >"$logs/render.console" 2>&1 || true
    grep -q '^CHUBZ RENDER PASS' "$log" || fail "$log" render
    if grep -E '^(SCRIPT ERROR|SHADER ERROR|FAIL |ERROR:)' "$log"; then fail "$log" render; fi
    echo "PASS render"
fi
echo "PASS export check ($pck)"
