extends SceneTree

var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1

func ticks(count: int):
	for i in count:
		await physics_frame

func key(code: Key, pressed: bool):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await ticks(2)

func capture(title: String):
	if not "--gallery" in OS.get_cmdline_user_args(): return
	for i in 12: await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.resize(1280,720)
	var out := "res://docs/renders/v009/boarding/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	image.save_png(out+title+".png")

func run():
	var workshop = root.get_node("Workshop")
	workshop.layout.append(workshop.item("leg",Vector3(-.94,1.51,0),2))
	workshop.layout.append(workshop.item("ladder",Vector3(.765,2.38,0)))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var pad = current_scene
	var access = pad.boarding
	await ticks(8)
	await key(KEY_F,true)
	await ticks(8)
	await key(KEY_F,false)
	check(not access.outside,"Short F remains focus")
	await key(KEY_F,true)
	await ticks(44)
	await key(KEY_F,false)
	check(access.outside,"Hold F exits")
	if not access.outside:
		quit(1)
		return
	var pip = access.player
	check(access.near_hatch() and pip.camera.current,"Player in reach of capsule")
	check(pip.camera.is_position_in_frustum(access.capsule),"Faces hatch")
	await capture("boarding")
	if "--gallery" in OS.get_cmdline_user_args():
		var inspect := Camera3D.new()
		pad.add_child(inspect)
		inspect.look_at_from_position(Vector3(6,3,6),Vector3(0,2,1.26))
		inspect.current = true
		await capture("crew_lift")
		pip.camera.current = true
		inspect.queue_free()
	var dock: float = access.high
	await key(KEY_N,true)
	await key(KEY_N,false)
	await ticks(100)
	check(pad.rocket.gear_down and access.high>dock+.05,"Lift follows deployed legs")
	check(access.near_hatch() and pip.is_on_floor(),"Rider remains at raised hatch")
	await key(KEY_N,true)
	await key(KEY_N,false)
	await ticks(100)
	check(absf(access.high-dock)<.02,"Lift follows retraction")
	pad._ignite()
	check(not pad.launched and pad.rocket.freeze,"Ignition blocked")
	await key(KEY_E,true)
	await ticks(4)
	await key(KEY_E,false)
	await key(KEY_Q,true)
	await ticks(90)
	await key(KEY_Q,false)
	check(pip.position.y<.2 and pip.is_on_floor(),"Lift descends to ground")
	await key(KEY_F,true)
	await key(KEY_F,false)
	check(access.outside,"Out of reach")
	pip.forced_move = Vector2(0,1)
	await ticks(16)
	pip.forced_move = Vector2.ZERO
	await ticks(24)
	check(pip.position.distance_to(access.capsule)>3.4,"Walk on platform")
	await capture("lift")
	await key(KEY_E,true)
	await ticks(90)
	await key(KEY_E,false)
	pip.forced_move = Vector2(0,-1)
	await ticks(14)
	pip.forced_move = Vector2.ZERO
	await ticks(20)
	check(access.near_hatch() and pip.is_on_floor(),"Ride lift up")
	await key(KEY_F,true)
	await key(KEY_F,false)
	check(not access.outside and pad.camera.current,"F boards")
	access.disembark()
	pip = access.player
	# v0.0.40: the whole spaceport may be walked before the launch.
	for metres in [300.,1300.]:
		var spot: Vector3 = access.capsule+Vector3(metres,0,0)
		spot -= pad.world.up(spot)*(pad.ground.agl(spot)-.5)
		pip.position = spot
		pip.velocity = Vector3.ZERO
		await ticks(12)
		var away: float = pip.position.distance_to(access.capsule)
		check(away>280 and away<320 if metres<1000 else away<10,"%d m from the rocket: %s (%.0f m)" % [metres,"left alone" if metres<1000 else "put back at the hatch",away])
	pip.position = Vector3(1.13,1.18,0)
	pip.rotation.y = PI/2
	pip.forced_move = Vector2(0,-1)
	await ticks(36)
	check(pip.position.y>1.8 and pip.climbing,"Climbing a mounted ladder")
	await ticks(12)
	await key(KEY_F,true)
	await key(KEY_F,false)
	check(not access.outside,"Board from ladder")
	pad._ignite()
	check(pad.launched,"Ignition after boarding")
	await key(KEY_F,true)
	await ticks(44)
	await key(KEY_F,false)
	check(not access.outside,"No exit in flight")
	workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var orbiter = current_scene.boarding
	orbiter.disembark()
	await ticks(10)
	check(orbiter.near_hatch() and orbiter.player.is_on_floor(),"Orbiter crew lift")
	orbiter.board()
	for i in 6:
		var arm := Vector3.RIGHT.rotated(Vector3.UP,i*PI/3)
		workshop.layout.append(workshop.item("brace",arm*1.19+Vector3.UP*2.7,i*2./3))
		workshop.layout.append(workshop.item("tank",arm*2.01+Vector3.UP*2.7))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var cluster = current_scene.boarding
	cluster.disembark()
	await ticks(10)
	check(cluster.bridge!=null and cluster.player.is_on_floor(),"Lift clears six boosters")
	cluster.player.forced_move = Vector2(0,-1)
	await ticks(34)
	cluster.player.forced_move = Vector2.ZERO
	await ticks(25)
	check(cluster.near_hatch() and cluster.player.is_on_floor(),"Walk across hatch bridge")
	cluster.board()
	print("Failures: ",failures)
	quit(1 if failures else 0)
