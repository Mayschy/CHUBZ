# Shared runner for POSIX sh and Git Bash. GODOT_BIN may point to Godot 4.8.
root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
godot=${GODOT_BIN:-godot}
exe=${1:-"$root/builds/windows/v0.0.11/CHUBZ.exe"}
logs="$root/.godot/checks/sh-$suite"
mkdir -p "$logs"
export XDG_DATA_HOME="$logs" APPDATA="$logs"
if command -v cygpath >/dev/null 2>&1; then
    APPDATA=$(cygpath -w "$logs")
fi
command -v timeout >/dev/null || { echo 'GNU timeout is required' >&2; exit 1; }
start=$(date +%s)
trap 'echo "Elapsed $(($(date +%s) - start))s"' EXIT

check() {
    name=$1
    marker=$2
    shift 2
    log="$logs/$name.log"
    before=$(date +%s)
    limit=600
    if [ "$suite" = fast ]; then
        limit=$((180 - before + start))
        [ "$limit" -gt 0 ] || { echo 'Fast suite timed out' >&2; exit 1; }
    fi
    echo "Running $name ($log)"
    # Windows GUI exports may not inherit stdout. Read Godot's own log.
    program=$1
    shift
    : >"$log"
    if ! timeout -k 2 "$limit" "$program" --log-file "$log" "$@" >"$logs/$name.console" 2>&1 ||
        ! grep -Eq "$marker" "$log" ||
        grep -E '^(SCRIPT ERROR|FAIL |ERROR:)' "$log" | grep -Ev '^ERROR: Parameter "material" is null\.' ||
        { [ "$name" = verify-return ] && ! grep -q '^CHUBZ RETURN PASS' "$log"; }; then
        tail -n 12 "$log" >&2
        echo "$name failed, see $log" >&2
        exit 1
    fi
    echo "PASS $name $(($(date +%s) - before))s"
}

if [ ! -f "$root/.godot/global_script_class_cache.cfg" ]; then
    check import 'Godot Engine' "$godot" --headless --path "$root" --editor --import
fi
script() {
    check "$1" "$3" "$godot" --headless --path "$root" --fixed-fps "$2" --script "res://tools/check_$1.gd"
}
if [ "$suite" = tag ]; then
    # A .pck (tools/export_check.sh) runs on this Godot; anything else is a native export.
    case $exe in
    *.pck)
        [ -f "$exe" ] || { echo "Missing pack: $exe" >&2; exit 1; }
        set -- "$godot" --main-pack "$exe" ;;
    *)
        [ -x "$exe" ] || { echo "Missing native export: $exe" >&2; exit 1; }
        set -- "$exe" ;;
    esac
    script orbit 10 '^Jolt orbit '
    script mission 10 '^stable true .*success true'
    check verify-return '^CHUBZ ORBITER PASS' "$@" --headless --fixed-fps 10 -- --verify-return --verify-orbiter
else
    script prototype 60 'Failures: 0'
    script stages 60 'Failures 0'
    script world 60 '^PASS radial coordinates'
    script controls 60 '^PASS Rebase in flight'
    for name in boarding landing chute hall seats passenger touchdown jetpack cargo hangar station terrain_lock flora biomes hop_fuel warp orders supply titan; do
        script "$name" 60 'Failures: 0'
    done
    # Real-time interpolation check: no --fixed-fps.
    check crew 'CREW CHECKS OK' "$godot" --headless --path "$root" --script res://tools/check_crew.gd
    # v22: cockpit view against the ground, 144 frames per second (no --fixed-fps).
    check cockpit_jitter 'Failures: 0' "$godot" --headless --path "$root" --script res://tools/check_cockpit_jitter.gd
fi
echo "PASS $suite suite"
