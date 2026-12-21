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
	p.forced_jump = true
	for i in 360:
		await physics_frame
		if p.position.y>7: p.forced_move = Vector2.UP
		if i%60==0: print("Rise ",p.global_position-start)
		if f.boarding.near_hatch():
			f.boarding.board()
			print("PASS Crew back aboard ", not f.boarding.outside)
			quit(int(f.boarding.outside))
			return
	print("FAIL Could not reach capsule")
	quit(1)
