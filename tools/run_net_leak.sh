#!/bin/sh
# v0.0.15 co-op hangar leak check: host + one client (tools/check_net_leak.gd).
# Usage: GODOT_BIN=/path/to/godot NET_PORT=7995 tools/run_net_leak.sh
set -u
godot=${GODOT_BIN:-godot}
root=$(cd "$(dirname "$0")/.." && pwd)
port=${NET_PORT:-7995}
logs="$root/.godot/checks/net-leak"
mkdir -p "$logs"
timeout 170 "$godot" --headless --path "$root" --script res://tools/check_net_leak.gd -- --role host --port "$port" > "$logs/host.log" 2>&1 &
sleep 3
timeout 167 "$godot" --headless --path "$root" --script res://tools/check_net_leak.gd -- --role client --name Alfa --port "$port" > "$logs/client.log" 2>&1 &
wait
grep -h "\] \|SCRIPT ERROR" "$logs/host.log" "$logs/client.log"
fails=$(cat "$logs"/*.log | grep -c "FAIL\|SCRIPT ERROR")
echo "NET LEAK CHECK: $fails failed (logs in $logs)"
[ "$fails" -eq 0 ]
