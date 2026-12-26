#!/bin/sh
# The Puffin and the Vehicle Bay online. Host and one guest.
# Usage: GODOT_BIN=/path/to/godot tools/run_net_puffin_checks.sh [lag_ms]
root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
godot=${GODOT_BIN:-godot}
port=${NET_PORT:-8240}
lag=${1:-0}
logs="$root/.godot/checks/net-puffin-$lag"
rm -rf "$logs"
mkdir -p "$logs"
export XDG_DATA_HOME="$logs/data" APPDATA="$logs/data"
start() {
    name=$1
    shift
    timeout 420 "$godot" --headless --path "$root" --script res://tools/check_net_puffin.gd -- \
        --port "$port" --net-lag "$lag" "$@" > "$logs/$name.log" 2>&1 &
}
start host --role host --players 2
sleep 3
start alfa --role client --name Alfa
wait
for log in "$logs"/*.log; do
    echo "== $(basename "$log")"
    grep "\] PASS\|\] FAIL\|ERROR\|Failures" "$log"
done
all=$(cat "$logs"/*.log)
passes=$(printf '%s\n' "$all" | grep -c "\] PASS")
fails=$(printf '%s\n' "$all" | grep -c "\] FAIL\|SCRIPT ERROR")
ended=$(printf '%s\n' "$all" | grep -c "Failures:")
echo "NET PUFFIN CHECKS: $passes passed, $fails failed (lag $lag ms, logs in $logs)"
[ "$fails" -eq 0 ] && [ "$ended" -eq 2 ]
