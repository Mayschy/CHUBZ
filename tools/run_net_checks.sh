#!/bin/sh
# v0.0.13 online checks: starts headless processes on 127.0.0.1 running
# tools/check_net.gd (host, Alfa, Bravo, then a 4th player and an old build).
# Usage: GODOT_BIN=/path/to/godot tools/run_net_checks.sh [lag_ms]
set -u
godot=${GODOT_BIN:-godot}
root=$(cd "$(dirname "$0")/.." && pwd)
port=${NET_PORT:-7790}
lag=${1:-0}
logs="$root/.godot/checks/net-$lag"
mkdir -p "$logs"
start() {
    name=$1
    shift
    timeout 300 "$godot" --headless --path "$root" --script res://tools/check_net.gd -- \
        --port "$port" --net-lag "$lag" "$@" > "$logs/$name.log" 2>&1 &
}
start host --role host
sleep 3
start alfa --role client --name Alfa
start bravo --role client --name Bravo
i=0
while ! grep -q READY_FOR_EXTRA "$logs/host.log" 2>/dev/null; do
    sleep 1
    i=$((i+1))
    [ "$i" -gt 120 ] && break
done
start charlie --role full --name Charlie
sleep 1
start delta --role oldver --name Delta --net-version 0.0.1
wait
grep -h "PASS\|FAIL\|NET_\|Failures\|SCRIPT ERROR" "$logs"/host.log "$logs"/alfa.log "$logs"/bravo.log "$logs"/charlie.log "$logs"/delta.log
fails=$(cat "$logs"/*.log | grep -c "FAIL\|SCRIPT ERROR")
passes=$(cat "$logs"/*.log | grep -c "PASS")
echo "NET CHECKS lag $lag ms: $passes passed, $fails failed (logs in $logs)"
[ "$fails" -eq 0 ]
