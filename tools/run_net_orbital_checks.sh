#!/bin/sh
# Halfway Station online: place, line across, docking, contract, warp. Host and one or two guests (PLAYERS=3).
# Usage: GODOT_BIN=/path/to/godot tools/run_net_orbital_checks.sh [lag_ms]
root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
godot=${GODOT_BIN:-godot}
port=${NET_PORT:-8500}
lag=${1:-0}
logs="$root/.godot/checks/net-orbital-${PLAYERS:-2}-$lag"
rm -rf "$logs"
mkdir -p "$logs"
export XDG_DATA_HOME="$logs/data" APPDATA="$logs/data"
start() {
    name=$1
    shift
    timeout 300 "$godot" --headless --path "$root" --script res://tools/check_net_orbital.gd -- \
        --port "$port" --net-lag "$lag" "$@" > "$logs/$name.log" 2>&1 &
}
start host --role host --players "${PLAYERS:-2}"
sleep 3
start alfa --role client --name Alfa
[ "${PLAYERS:-2}" -gt 2 ] && sleep 1 && start bravo --role client --name Bravo
wait
for log in "$logs"/*.log; do
    echo "== $(basename "$log")"
    grep "\] PASS\|\] FAIL\|ERROR\|Failures" "$log"
done
all=$(cat "$logs"/*.log)
passes=$(printf '%s\n' "$all" | grep -c "\] PASS")
fails=$(printf '%s\n' "$all" | grep -c "\] FAIL\|SCRIPT ERROR")
ended=$(printf '%s\n' "$all" | grep -c "Failures:")
echo "NET ORBITAL CHECKS: $passes passed, $fails failed (lag $lag ms, logs in $logs)"
[ "$fails" -eq 0 ] && [ "$ended" -eq "${PLAYERS:-2}" ]
