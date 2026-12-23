extends SceneTree
## v0.0.20: the Hopper test rocket flies pad -> Kettle Flats Station on the hop
## autopilot (G), lands on the plateau, is refuelled (RocketBody.refuel_full),
## the chute is repacked and armed with P, and it flies back to the pad.
## CHUBZ_ROUTE=polar_heat, dune_water or ridge_radio exercises the long-range variant.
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
	# v22: CHUBZ_WARP=4 flies the hops under time warp (. as soon as allowed;
	# the warp stops itself below 2 km on the way down).
	var warp := int(OS.get_environment("CHUBZ_WARP")) if OS.get_environment("CHUBZ_WARP") else 1
	var stops := 0
	# The polar route has a longer coast and entry burn.
	for i in 60*1300:
		await physics_frame
		if warp > 1 and f.warp.factor < warp and f.ground.agl(f.rocket.position) > 2500.0 and f.rocket.linear_velocity.dot(f.rocket.up()) > 0.0:
			f.warp.ask("propose")
		if f.rocket.broken:
			check(false, "%s: rocket intact (lost in %s)" % [title, p.mode])
			return false
		if p.mode == "" and i > 300:
			break
	for k in 120:
		await physics_frame
	if warp > 1:
		check(f.warp.factor == 1 and f.warp.stops >= 1, "%s: the warp stopped itself (%s)" % [title, f.warp.reason])
	var b = f.rocket
	var here: Vector3 = b.world.radial(b.position).normalized()
	var miss: float = here.angle_to(p.target)*Terrain.RADIUS
	check(not b.broken and b.on_ground, "%s: landed intact (%s)" % [title, p.status])
	check(miss < (380.0 if f.express == &"volcano" else Stations.FLAT), "%s: on the target plateau, %.0f m from the centre" % [title, miss])
	check(b.linear_velocity.length() < .5, "%s: at rest (%.2f m/s)" % [title, b.linear_velocity.length()])
	return true


## v0.0.21: from the ground at the lowest rung up the ladder line to the capsule.
func climb(f) -> void:
	var bd = f.boarding
	# Allow the wider legs to settle after touchdown before requesting EVA.
	for i in 300:
		if bd.can_exit():
			break
		await physics_frame
	bd.disembark()
	for i in 90:
		await physics_frame
	check(bd.outside and is_instance_valid(bd.player), "Chubz steps out at the station")
	if not bd.outside:
		return
	var b = f.rocket
	var rail: Node3D = null
	var low := INF
	for r in root.get_tree().get_nodes_in_group("chubz_ladder"):
		var y: float = b.to_local(r.global_position).y
		if y < low:
			low = y
			rail = r
	check(rail != null, "The Hopper has ladders")
	if rail == null:
		return
	var p = bd.player
	# Stand on the ground in front of the lowest rung, facing it.
	var out: Vector3 = rail.global_basis.x.normalized()
	var foot: Vector3 = rail.global_position + out*.3
	foot -= b.up()*(b.up().dot(foot-b.global_position) - b.up().dot(b.to_global(Vector3(0,-.4,0))-b.global_position))
	p.global_position = foot + b.up()*.2
	p.look_at(p.global_position - out, b.up())
	p.velocity = Vector3.ZERO
	for i in 30:
		await physics_frame
	p.forced_move = Vector2(0, -1)
	p.forced_jump = true
	for i in 12:
		await physics_frame
	p.forced_jump = false
	var top := -INF
	for i in 60*14:
		await physics_frame
		top = maxf(top, b.to_local(p.global_position).y)
		if bd.near_hatch() and b.to_local(p.global_position).y > 11.5:
			break
	p.forced_move = Vector2.ZERO
	check(top > 11.5, "Chubz climbs the ladder line past the adapter (top %.1f m)" % top)
	check(bd.near_hatch(), "...and reaches a hatch from the ladder")
	bd.board()
	for i in 30:
		await physics_frame
	check(not bd.outside, "Chubz boards again from the ladder")


func run() -> void:
	var w = root.get_node("Workshop")
	var route := OS.get_environment("CHUBZ_ROUTE")
	if route:
		Contracts.reset()
		check(Contracts.accept(StringName(route)) == "", "Accept %s" % route)
	var design := "res://data/polar.json" if OS.get_environment("CHUBZ_POLAR")=="1" else Contracts.hopper_design()
	var express := OS.get_environment("CHUBZ_EXPRESS")
	if express in ["dune","volcano"]:
		design = "res://data/%s.json"%express
	check(w.decode(FileAccess.get_file_as_string(design)), "Hopper design loads")
	if OS.has_environment("CHUBZ_RCS"):
		check(load("res://tools/gear_design.gd").refit(w), "Four R-4 blocks bolted on")
	check(w.valid(), "Hopper design is valid")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 30:
		await physics_frame
	check(f.hopper, "Launch pad recognises the Hopper and gives it the hop autopilot")
	if express:
		check(f.express == StringName(express),"Express recognised")
		await fly(f,express)
		check(f.pilot.target_name == Stations.by_id(StringName(express)).title,"Correct destination")
		print("Failures: ",failures)
		quit(failures)
		return
	if route:
		var yard = f.cargo
		check(yard.crates.size()==2 and Cargo.loaded(f.rocket.stack.entries)==0,"Both crates wait outside")
		f.boarding.disembark()
		for i in 12: await physics_frame
		var bay = yard.bays()[0]
		var player = f.boarding.player
		for crate in yard.loose():
			player.global_position = crate.global_position+Vector3.BACK
			yard.request("take",[crate.net_id])
			player.global_position = bay.global_position+Vector3.BACK*2
			yard.request("doors",[bay.uid()])
			for i in 60:
				player.global_position = bay.global_position+Vector3.BACK*2
				player.velocity = Vector3.ZERO
				await physics_frame
			yard.request("load",[bay.uid(),0 if crate.kind=="L" else 1])
			for i in 60: await physics_frame
		check(Cargo.loaded(f.rocket.stack.entries)==2 and yard.crates.is_empty(),"Both crates loaded by hand without duplicates")
		f.boarding.board()
		for i in 10: await physics_frame
	var ok: bool = await fly(f, "Pad -> " + Contracts.current().get("client", "Kettle Flats"))
	if ok:
		check(f.pilot.target_name == Contracts.current().get("client", "Kettle Flats Station"), "Reached the selected destination")
		var b = f.rocket
		await climb(f)
		b.refuel_full()
		check(b.liquid_fuel() >= b.liquid_capacity()-1.0, "Refuelled to %.0f kg" % b.liquid_fuel())
		b.recovery.repack()
		check(b.recovery.chute_state == "Packed", "Repacked chute waits packed")
		key(f, KEY_P)
		check(b.recovery.chute_state == "Armed", "P arms the repacked chute")
		key(f, KEY_P)
		check(b.recovery.chute_state == "Packed", "P again disarms it")
		await fly(f, "Station -> pad")
		check(f.pilot.target_name == "Launch pad", "The way back goes to the launch pad")
	print("Failures: %d" % failures)
	quit(1 if failures else 0)
