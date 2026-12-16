extends SceneTree

var failures := 0

func _init():
	run.call_deferred()

func check(ok: bool, title: String):
	print("PASS " if ok else "FAIL ",title)
	failures += int(not ok)

func run():
	change_scene_to_file("res://scenes/hangar.tscn")
	await scene_changed
	var workshop = root.get_node("Workshop")
	current_scene.staging.demo(true)
	check(workshop.valid() and workshop.decode(workshop.encode()),"Orbiter editor + JSON")
	current_scene._launch()
	await scene_changed
	var f := current_scene
	var b: RocketBody = f.rocket
	check(f.guided_design and b.priority and b.fuel==8270,"Priority fuel restored")
	for axis in [Vector3.RIGHT,Vector3.UP,Vector3.BACK]:
		b.basis = Basis(axis,.75)
		b.reset_physics_interpolation()
		await process_frame
		await process_frame
		check(f.hud.frame.is_equal_approx(Basis(b.basis.x,-b.basis.z,b.basis.y)),"Ball "+str(axis))
	var initial: Basis = f.hud.frame
	var pos: Vector3 = f.camera.position
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(260,200)
	motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
	f._unhandled_input(motion)
	for tick in 15: await process_frame
	check(f.camera.position.distance_to(pos)>1 and f.hud.frame==initial,"Camera independent")
	check(f.hud.marker_direction(b.basis.y).is_equal_approx(Vector3.UP) and f.hud.marker_direction(-b.basis.y).is_equal_approx(Vector3.DOWN),"Opposite velocity markers")
	b.basis = Basis.IDENTITY
	b.position.y = 80000
	b.freeze = false
	b.linear_velocity = Vector3.RIGHT*1524
	f.chart.show()
	for tick in 12: await process_frame
	var old_angles: Vector2 = f.chart.angles
	root.push_input(motion,true)
	await process_frame
	check(old_angles!=f.chart.angles,"Map rotates via viewport")
	check(f.chart.path.size()>300 and f.hud.orbit.pe>60000,"Circular prediction")
	var previous: Vector2 = f.chart.path[0]
	b.linear_velocity = Vector3.RIGHT*800
	for tick in 12: await process_frame
	check(previous!=f.chart.path[0] and f.chart.path.size()<160 and f.hud.orbit.pe<0,"Impact prediction")
	check(f.world.origin.y>79000 and absf(b.altitude()-80000)<20,"Rebase in flight")
	quit(int(failures>0))
