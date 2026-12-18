#!/bin/sh
# v0.0.18 online cargo checks: host + one guest on 127.0.0.1 (tools/check_net_cargo.gd).
# Usage: GODOT_BIN=/path/to/godot tools/run_net_cargo_checks.sh   (NET_PORT, default 7870)
set -u
godot=${GODOT_BIN:-godot}
root=$(cd "$(dirname "$0")/.." && pwd)
port=${NET_PORT:-7870}
logs="$root/.godot/checks/net-cargo"
rm -rf "$logs"
mkdir -p "$logs"
export XDG_DATA_HOME="$logs/data" APPDATA="$logs/data"
timeout 240 "$godot" --headless --path "$root" --script res://tools/check_net_cargo.gd -- --role host --port "$port" > "$logs/host.log" 2>&1 &
sleep 3
timeout 240 "$godot" --headless --path "$root" --script res://tools/check_net_cargo.gd -- --role client --port "$port" --name Alfa > "$logs/alfa.log" 2>&1 &
wait
grep -h "PASS\|FAIL\|SCRIPT ERROR" "$logs"/host.log "$logs"/alfa.log
fails=$(cat "$logs"/*.log | grep -c "FAIL\|SCRIPT ERROR")
passes=$(cat "$logs"/*.log | grep -c "PASS")
echo "NET CARGO CHECKS: $passes passed, $fails failed (logs in $logs)"
[ "$fails" -eq 0 ]
