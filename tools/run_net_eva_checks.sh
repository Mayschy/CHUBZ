#!/bin/sh
# v0.0.25: online EVA scenarios (orbital 2 and 3 players, suborbital 2 players).
# v0.0.40: --eva-all: the pilot and everybody else out, reentry with nobody inside;
# --eva-guest: a guest pilot out, recalled by the host, then disconnected outside.
# Usage: GODOT_BIN=/path/to/godot tools/run_net_eva_checks.sh [lag_ms]
root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
godot=${GODOT_BIN:-godot}
port=${NET_PORT:-7870}
lag=${1:-0}
logs="$root/.godot/checks/net-eva-$lag"
rm -rf "$logs"
mkdir -p "$logs"
export XDG_DATA_HOME="$logs/data" APPDATA="$logs/data"
start() {
    name=$1
    shift
    timeout 400 "$godot" --headless --path "$root" --script res://tools/check_net_flight.gd -- \
        --port "$run_port" --net-lag "$lag" "$@" > "$logs/$name.log" 2>&1 &
}
n=0
set -- ${SCENARIOS:-"2:--eva" "3:--eva" "2:--eva-sub" "2:--eva-all" "3:--eva-all" "2:--eva-guest"}
for scenario in "$@"; do
    players=${scenario%%:*}
    flag=${scenario#*:}
    run_port=$((port + n))
    n=$((n + 1))
    tag="p$players${flag#--}"
    start "$tag-host" --role host --players "$players" "$flag"
    sleep 3
    start "$tag-alfa" --role client --name Alfa
    [ "$players" -ge 3 ] && start "$tag-bravo" --role client --name Bravo
    wait
done
for log in "$logs"/*.log; do
    echo "== $(basename "$log")"
    grep "\] PASS\|\] FAIL\|\] SKIP\|SCRIPT ERROR\|Failures" "$log"
done
all=$(cat "$logs"/*.log)
passes=$(printf '%s\n' "$all" | grep -c "\] PASS")
fails=$(printf '%s\n' "$all" | grep -c "\] FAIL\|SCRIPT ERROR")
echo "NET EVA CHECKS: $passes passed, $fails failed (lag $lag ms, logs in $logs)"
[ "$fails" -eq 0 ] && [ "$passes" -gt 0 ]
