extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var w = root.get_node("Workshop")
	w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	f._ignite()
	f._ignite()
	f.switch_frame(true)
	f.world.origin = Vector3i.ZERO
	var b = f.rocket
	b.toggle_legs()
	b.stack.hardware.step(2.)
	b.position = Vector3.UP*(48.0-b.stack.hardware.lowest_y())
	b.linear_velocity = Vector3.ZERO
	b.incoming = Vector3.ZERO
	b.throttle = 0
	f.throttle_command = 0
	b.reset_physics_interpolation()
	for i in 300: await physics_frame
	for patch in f.ground.patches: print("Ground anchor ",patch.center," local ",patch.body.position)
	print("Kryos landing ",f.success," clearance ",f.ground.agl(b.position)," exit ",f.boarding.exit_state())
	if not f.success or not f.boarding.can_exit():
		quit(1)
		return
	f.boarding.disembark()
	for i in 90: await physics_frame
	var p = f.boarding.player
	var start: Vector3 = p.global_position
	print("Floor ",p.is_on_floor()," start ",start)
	p.forced_move = Vector2.UP
	var reached := {}
	for i in 650:
		await physics_frame
		if i%60==0: print("Rise ",p.global_position-start," climbing ",p.climbing," ",reached)
		var hatch = f.boarding.near_seat()
		if f.cargo.aim.door_bay(f.cargo.torso(p)): reached["cargo"]=true
		if hatch.is_empty(): continue
		reached[hatch.kind]=true
		if reached.size()==3:
			f.boarding.board()
			print("PASS Crew back aboard ", not f.boarding.outside, reached)
			quit(int(f.boarding.outside))
			return
	print("FAIL Could not reach capsule ",reached)
	quit(1)
