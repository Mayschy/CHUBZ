extends SceneTree
## v0.0.20: the Hopper test rocket flies pad -> Kettle Flats Station on the hop
## autopilot (G), lands on the plateau, is refuelled (RocketBody.refuel_full),
## the chute is repacked and armed with P, and it flies back to the pad.
## Slow (~15 min of flight, several minutes headless):
##   godot --headless --path . --fixed-fps 60 --script res://tools/check_hop.gd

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


func fly(f, title: String) -> bool:
	var p = f.pilot
	key(f, KEY_G)
	check(p.mode == "Climb", "%s: G starts the hop (%s)" % [title, p.status])
	for i in 60*900:
		await physics_frame
		if f.rocket.broken:
			check(false, "%s: rocket intact (lost in %s)" % [title, p.mode])
			return false
		if p.mode == "" and i > 300:
			break
	for k in 120:
		await physics_frame
	var b = f.rocket
	var here: Vector3 = b.world.radial(b.position).normalized()
	var miss: float = here.angle_to(p.target)*Terrain.RADIUS
	check(not b.broken and b.on_ground, "%s: landed intact (%s)" % [title, p.status])
	check(miss < Stations.FLAT, "%s: on the target plateau, %.0f m from the centre" % [title, miss])
	check(b.linear_velocity.length() < .5, "%s: at rest (%.2f m/s)" % [title, b.linear_velocity.length()])
	return true


func run() -> void:
	var w = root.get_node("Workshop")
	check(w.decode(FileAccess.get_file_as_string("res://data/hopper.json")), "Hopper design loads")
	check(w.valid(), "Hopper design is valid")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 30:
		await physics_frame
	check(f.hopper, "Launch pad recognises the Hopper and gives it the hop autopilot")
	var ok: bool = await fly(f, "Pad -> Kettle Flats")
	if ok:
		var b = f.rocket
		b.refuel_full()
		check(b.liquid_fuel() >= b.liquid_capacity()-1.0, "Refuelled to %.0f kg" % b.liquid_fuel())
		b.recovery.repack()
		check(b.recovery.chute_state == "Packed", "Repacked chute waits packed")
		key(f, KEY_P)
		check(b.recovery.chute_state == "Armed", "P arms the repacked chute")
		key(f, KEY_P)
		check(b.recovery.chute_state == "Packed", "P again disarms it")
		await fly(f, "Kettle Flats -> pad")
		check(f.pilot.target_name == "Launch pad", "The way back goes to the launch pad")
	print("Failures: %d" % failures)
	quit(1 if failures else 0)
