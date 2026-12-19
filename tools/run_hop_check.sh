#!/bin/sh
# v0.0.20: long Hopper round trip (pad -> Kettle Flats -> pad). Several minutes.
root=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
godot=${GODOT_BIN:-godot}
exec timeout 2400 "$godot" --headless --path "$root" --fixed-fps 60 --script res://tools/check_hop.gd
