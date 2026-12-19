#!/bin/sh
# v0.0.19 COOP-QA checks: tools/check_net_coop.gd, one scenario per run
# (cargo: cargo in flight + guest leaving with a crate; hangar: guest leaves
# with a crate in the hangar; three: three players, jetpack, drop-out mid-flight;
# relaunch: relaunching from the pad, twice in a row, with a guest;
# station: v20 contract, refuel by the guest, delivery at Kettle Flats;
# supply: v21 contract crates waiting on the pad; hop: v21 Hopper autopilot
# online, host pilot and guest pilot; far: v22 Hopper on Kettle Flats - no
# mission plate, guest exit beside the pod, guest ladder, G home past 30 km,
# FAR_LAND=1 also waits for the landing at the pad; warp: v22 x2 / x4 vote).
# Usage: GODOT_BIN=/path/to/godot tools/run_net_coop_checks.sh [lag_ms]
#   NET_PORT (default 7880), SCENARIOS="cargo hangar three" picks runs,
#   CHUBZ_ASYNC_LOAD=1 runs with the threaded scene loading of the real game.
set -u
godot=${GODOT_BIN:-godot}
root=$(cd "$(dirname "$0")/.." && pwd)
port=${NET_PORT:-7880}
lag=${1:-0}
scenarios=${SCENARIOS:-"cargo hangar three relaunch station supply hop far warp"}
logs="$root/.godot/checks/net-coop-$lag${CHUBZ_ASYNC_LOAD:+-async}"
rm -rf "$logs"
mkdir -p "$logs"
export XDG_DATA_HOME="$logs/data" APPDATA="$logs/data"
n=0
for scenario in $scenarios; do
    run_port=$((port + n))
    n=$((n + 1))
    limit=440
    if [ "$scenario" = far ]; then
        limit=620
        [ "${FAR_LAND:-0}" = 1 ] && limit=$((limit + 900))
        [ "${FAR_OUT:-0}" = 1 ] && limit=$((limit + 900))
    fi
    timeout "$limit" "$godot" --headless --path "$root" --script res://tools/check_net_coop.gd -- \
        --role host --scenario "$scenario" --port "$run_port" --net-lag "$lag" > "$logs/$scenario-host.log" 2>&1 &
    sleep 3
    timeout "$limit" "$godot" --headless --path "$root" --script res://tools/check_net_coop.gd -- \
        --role client --name Alfa --port "$run_port" --net-lag "$lag" > "$logs/$scenario-alfa.log" 2>&1 &
    if [ "$scenario" = three ]; then
        timeout "$limit" "$godot" --headless --path "$root" --script res://tools/check_net_coop.gd -- \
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
# except the headless dummy renderer noise and leaks reported at exit. v21: an
# ERROR whose "at:" line is in servers/rendering/dummy is noise too (the hop
# scenario frees a pad after re-entry heating: material_get_instance_shader_parameters).
fails=$(printf '%s\n' "$all" | awk '
    /\] FAIL/ { n++ }
    /ERROR/ && !/dummy|Dummy|leaked at exit/ { pending = 1; next }
    pending { if ($0 !~ /servers\/rendering\/dummy/) n++; pending = 0 }
    END { if (pending) n++; print n + 0 }')
echo "NET COOP CHECKS: $passes passed, $fails failed (lag $lag ms, logs in $logs)"
[ "$fails" -eq 0 ]
