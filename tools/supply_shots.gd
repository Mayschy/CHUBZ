extends "res://tools/hall_shots.gd"

func _run():
	output = "res://docs/renders/v009/supply/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	root.size = Vector2i(1280,720)
	workshop = root.get_node("Workshop")
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	hall.tests = true
	for frame in 26: await physics_frame
	view(hall,Vector3(-11,0,21),Vector3(-12,3,15))
	await shot("supply")
	view(hall,Vector3(-10,0,18),Vector3(-10,1.52,15))
	hall.orders.open()
	await shot("catalog")
	hall.orders.order("engine")
	for frame in 32: await physics_frame
	await shot("delivery")
	for frame in 154: await physics_frame
	view(hall,Vector3(0,0,17),Vector3(0,1.5,0))
	var held = part(hall,"capsule")
	held.global_position = Vector3(0,1.8,11)
	for frame in 4: await physics_frame
	hall.click()
	assert(hall.carried == held)
	for frame in 70: await process_frame
	hall.start_toss(true)
	for frame in 6: await physics_frame
	await shot("flip")
	for frame in 35: await physics_frame
	await shot("catch")
	hall.end_carry()
	hall.hook_goal = 10
	var core: Vector3 = workshop.layout[1].pos
	for i in 8:
		var side := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/8.)
		workshop.layout.append(workshop.item("brace",core+side*.82+Vector3.UP*(.42 if i%2 else -.42),i*.5))
	hall.rebuild(true)
	for frame in 90: await physics_frame
	view(hall,Vector3(2,0,5),hall.rocket.to_global((core-hall.capsule().pos)*hall.K))
	await shot("rails")
	var light = part(hall,"lamp")
	hall.begin_carry(light)
	light.global_position = hall.rocket.to_global((core-hall.capsule().pos+Vector3(.32,.23,.78))*hall.K)
	hall.snap_hit = hall.best_snap(light)
	assert(hall.snap_hit.has("offset"))
	hall.show_ghost("lamp",hall.snap_hit)
	hall.set_physics_process(false)
	await shot("rail_preview")
	quit()
