#!/bin/sh
# v0.0.14 online co-op flight checks: headless processes on 127.0.0.1 running
# tools/check_net_flight.gd. Run 1: host + Alfa. Run 2: host + Alfa + Bravo.
# Then the solo sanity checks (check_prototype, check_boarding) in the same copy.
# Usage: GODOT_BIN=/path/to/godot tools/run_net_flight_checks.sh [lag_ms]
#   NET_PORT (default 7850), SOLO=0 skips the solo checks, RUNS="2 3" picks runs.
set -u
godot=${GODOT_BIN:-godot}
root=$(cd "$(dirname "$0")/.." && pwd)
port=${NET_PORT:-7850}
lag=${1:-0}
runs=${RUNS:-"2 3"}
logs="$root/.godot/checks/net-flight-$lag"
rm -rf "$logs"
mkdir -p "$logs"
export XDG_DATA_HOME="$logs/data" APPDATA="$logs/data"
start() {
    name=$1
    shift
    timeout 300 "$godot" --headless --path "$root" --script res://tools/check_net_flight.gd -- \
        --port "$run_port" --net-lag "$lag" "$@" > "$logs/$name.log" 2>&1 &
}
for players in $runs; do
    run_port=$((port + players - 2))
    start "p$players-host" --role host --players "$players"
    sleep 3
    start "p$players-alfa" --role client --name Alfa
    [ "$players" -ge 3 ] && start "p$players-bravo" --role client --name Bravo
    wait
done
if [ "${SOLO:-1}" != 0 ]; then
    for check in check_prototype check_boarding; do
        timeout 240 "$godot" --headless --path "$root" --script "res://tools/$check.gd" > "$logs/solo-$check.log" 2>&1
        code=$?
        if [ "$code" -eq 0 ] && ! grep -q "SCRIPT ERROR" "$logs/solo-$check.log"; then
            echo "[solo] PASS $check" >> "$logs/solo-$check.log"
        else
            echo "[solo] FAIL $check (exit $code)" >> "$logs/solo-$check.log"
        fi
    done
fi
for log in "$logs"/*.log; do
    echo "== $(basename "$log")"
    grep "\] PASS\|\] FAIL\|\] SKIP\|^  [A-Za-z]\|SCRIPT ERROR\|Failures" "$log"
done
all=$(cat "$logs"/*.log)
passes=$(printf '%s\n' "$all" | grep -c "\] PASS")
fails=$(printf '%s\n' "$all" | grep -c "\] FAIL\|SCRIPT ERROR")
skips=$(printf '%s\n' "$all" | grep -c "\] SKIP")
echo "NET FLIGHT CHECKS: $passes passed, $fails failed, $skips skipped (lag $lag ms, logs in $logs)"
[ "$fails" -eq 0 ]
