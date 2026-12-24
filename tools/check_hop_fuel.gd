extends SceneTree
## v22 (owner: "the Hopper's G home climbs, does a couple of manoeuvres, opens
## the chute and hangs there AFK"). With part of a tank the hop autopilot took
## off anyway (it only wanted 4 x RESERVE = 1680 kg): the Climb ran dry at a few
## km, Coast turned the hull about, Descend began in thick air and the armed
## chute opened near 9 km - minutes under the canopy, far short of the pad.
## G now refuses a hop the fuel cannot fly (hop_pilot.fuel_needed). Fast:
##   godot --headless --path . --fixed-fps 60 --script res://tools/check_hop_fuel.gd

var failures := 0


func check(ok: bool, text: String) -> void:
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + text)


func _init() -> void:
	run.call_deferred()


func key(f, code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	f._unhandled_key_input(e)


## Leaves `kg` of liquid propellant in the tanks (top tanks empty first).
func drain_to(b, kg: float) -> void:
	var extra: float = b.liquid_fuel() - kg
	for i in range(b.stack.parts.size() - 1, -1, -1):
		var row: Dictionary = b.stack.entries[i]
		if b.priority and row.has("remaining") and not b.stack.parts[i].solid and extra > 0.0:
			var take := minf(float(row.remaining), extra)
			row.remaining -= take
			extra -= take
	b.fuel = kg


func run() -> void:
	var w = root.get_node("Workshop")
	check(w.decode(FileAccess.get_file_as_string("res://data/hopper.json")), "Hopper design loads")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 30:
		await physics_frame
	var b = f.rocket
	var p = f.pilot
	p.pick(f)
	var need: float = p.fuel_needed(f)
	print("  pad -> %s: needs %.0f kg, tanks hold %.0f kg" % [p.target_name, need, b.liquid_capacity()])
	check(need > 4000.0 and need < b.liquid_capacity() * 1.1, "The 150 km hop needs most of the tanks (%.0f kg)" % need)
	drain_to(b, 2400.0)
	key(f, KEY_G)
	check(p.mode == "" and not f.launched and p.status.begins_with("Refuel first"), "2400 kg: G refuses the hop (%s)" % p.status)
	drain_to(b, need - 150.0)
	key(f, KEY_G)
	check(p.mode == "" and not f.launched, "%.0f kg, a little short: G refuses (%s)" % [b.fuel, p.status])
	b.refuel_full()
	key(f, KEY_G)
	for i in 210:      # the engines spool up first
		if f.launched: break
		await physics_frame
	check(p.mode == "Climb" and f.launched, "Full tanks: G starts the hop (%s)" % p.status)
	for i in 120:
		await physics_frame
	check(f.ground.agl(b.position) > 5.0 and p.mode == "Climb", "...and the Hopper climbs (%.0f m)" % f.ground.agl(b.position))
	print("Failures: %d" % failures)
	quit(1 if failures else 0)
