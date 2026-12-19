#!/bin/sh
# v0.0.19 COOP-QA checks: tools/check_net_coop.gd, one scenario per run
# (cargo: cargo in flight + guest leaving with a crate; hangar: guest leaves
# with a crate in the hangar; three: three players, jetpack, drop-out mid-flight;
# relaunch: relaunching from the pad, twice in a row, with a guest;
# station: v20 contract, refuel by the guest, delivery at Kettle Flats).
# Usage: GODOT_BIN=/path/to/godot tools/run_net_coop_checks.sh [lag_ms]
#   NET_PORT (default 7880), SCENARIOS="cargo hangar three" picks runs,
#   CHUBZ_ASYNC_LOAD=1 runs with the threaded scene loading of the real game.
set -u
godot=${GODOT_BIN:-godot}
root=$(cd "$(dirname "$0")/.." && pwd)
port=${NET_PORT:-7880}
lag=${1:-0}
scenarios=${SCENARIOS:-"cargo hangar three relaunch station"}
logs="$root/.godot/checks/net-coop-$lag${CHUBZ_ASYNC_LOAD:+-async}"
rm -rf "$logs"
mkdir -p "$logs"
export XDG_DATA_HOME="$logs/data" APPDATA="$logs/data"
n=0
for scenario in $scenarios; do
    run_port=$((port + n))
    n=$((n + 1))
    timeout 440 "$godot" --headless --path "$root" --script res://tools/check_net_coop.gd -- \
        --role host --scenario "$scenario" --port "$run_port" --net-lag "$lag" > "$logs/$scenario-host.log" 2>&1 &
    sleep 3
    timeout 440 "$godot" --headless --path "$root" --script res://tools/check_net_coop.gd -- \
        --role client --name Alfa --port "$run_port" --net-lag "$lag" > "$logs/$scenario-alfa.log" 2>&1 &
    if [ "$scenario" = three ]; then
        timeout 440 "$godot" --headless --path "$root" --script res://tools/check_net_coop.gd -- \
            --role client --name Bravo --port "$run_port" --net-lag "$lag" > "$logs/$scenario-bravo.log" 2>&1 &
    fi
    wait
done
for log in "$logs"/*.log; do
    echo "== $(basename "$log")"
    grep "\] PASS\|\] FAIL\|^  [A-Za-z]\|ERROR\|Failures" "$log"
done
all=$(cat "$logs"/*.log)
passes=$(printf '%s\n' "$all" | grep -c "\] PASS")
# Every engine ERROR counts (Node not found, RPC to a peer that left, ...),
# except the headless dummy renderer noise and leaks reported at exit.
fails=$(printf '%s\n' "$all" | grep "\] FAIL\|ERROR" | grep -c -v "dummy\|Dummy\|leaked at exit")
echo "NET COOP CHECKS: $passes passed, $fails failed (lag $lag ms, logs in $logs)"
[ "$fails" -eq 0 ]
