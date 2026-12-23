extends SceneTree
## Snowballs stop on the drawn surface of a Chubz, the rocket and the ground, and
## vanish after three seconds: godot --headless --path . --fixed-fps 60 --script tools/check_snowballs.gd
## With `-- out.png` (and a display) it also saves a picture.
var failures := 0
var hits := []

func _initialize():
	run.call_deferred()

func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)

func run():
	root.get_node("Workshop").decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 30: await physics_frame
	var snow = f.social.snow
	var world = f.world
	var up: Vector3 = world.up(Vector3.ZERO)
	# A second player on open ground, posed by hand like a network avatar.
	var mate = load("res://scripts/hall_player.gd").new()
	mate.hall_mode = false
	mate.active = false
	mate.puppet = true
	mate.scale = Vector3.ONE*.5
	f.add_child(mate)
	mate.camera.current = false
	mate.suit.set_layers(1,1)
	mate.global_position = Vector3(26,0,24)-up*f.ground.agl(Vector3(26,0,24))
	for i in 5: await physics_frame
	f.social.set_physics_process(false)
	snow.struck.connect(func(peer,push): hits.append([peer,push]))
	var at: Vector3 = mate.global_position
	var fire := func(from: Vector3, to: Vector3): snow.throw(world.planet(from),(to-from).normalized()*12.,1)
	var fly := func():
		for i in 120:
			snow.step(1./60,{2:mate})
			if snow.flying.is_empty(): break
	for row in [["face",Vector3(.05,.62,0)],["belly",Vector3(-.05,.34,0)],["side",Vector3(.2,.4,.05)]]:
		var goal: Vector3 = at+row[1]
		fire.call(goal+Vector3(-.4,.12,-3.2),goal)
		fly.call()
		var s: Dictionary = snow.stuck[-1]
		var node: Node3D = s.node
		check(mate.suit.is_ancestor_of(node),"Ball sits on the suit (%s, %s)" % [row[0],node.get_parent().name])
		# On the drawn skin: a probe from just outside meets it within the ball's radius.
		var out := node.global_basis.y.normalized()
		var skin: Dictionary = snow.surface(mate.suit.body_meshes+mate.suit.limb_meshes,node.global_position+out*.2,node.global_position-out*.2)
		check(not skin.is_empty() and skin.at.distance_to(node.global_position)<.03,"On the surface, not inside (%s)" % row[0])
	check(hits.size()==3 and hits[0][0]==2,"Every hit is reported once")
	var body: Vector3 = f.rocket.global_position
	for y in [3.,8.]:
		var goal: Vector3 = body+f.rocket.global_basis.y*y
		fire.call(goal+Vector3(0,.3,-6),goal)
		fly.call()
		var node: Node3D = snow.stuck[-1].node
		check(f.rocket.is_ancestor_of(node),"Ball sticks to the rocket at %.0f m (%s)" % [y,node.get_parent().name])
		var flat: Vector3 = node.global_position-goal
		check(flat.slide(f.rocket.global_basis.y).length()<2.3,"Outside the hull at %.0f m" % y)
	fire.call(at+Vector3(3,1,0),at+Vector3(5,0,0))
	fly.call()
	check(absf(f.ground.agl(snow.stuck[-1].node.global_position))<.12,"Ball rests on the ground")
	check(snow.stuck.size()==6,"Six splats")
	var out := OS.get_cmdline_user_args()
	if out:
		var cam := Camera3D.new()
		f.add_child(cam)
		cam.fov = 40
		cam.global_position = at+Vector3(-.9,.75,-1.7)
		cam.look_at(at+Vector3(0,.42,0),up)
		cam.current = true
		for i in 12: snow.step(1./60,{})
		for i in 3: await process_frame
		cam.current = true
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out[0])
	for i in (158 if out else 170): snow.step(1./60,{})
	var seen: int = snow.stuck.size()
	for i in 14: snow.step(1./60,{})
	check(seen>0 and snow.stuck.is_empty(),"Splats vanish after three seconds")
	for i in 3: await process_frame
	check(f.rocket.find_children("*","MeshInstance3D",true,false).all(func(m): return m.mesh.get_class()!="SphereMesh"),"Nothing is left on the hull")
	print("Failures: ",failures)
	quit(failures)
