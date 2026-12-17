extends SceneTree
## Renders screenshots of the hall (needs a real renderer: xvfb + lavapipe is enough).
var workshop: Node
const OUT := "res://docs/renders/v009/revision/"

var output := OUT

func shot(name: String) -> void:
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.resize(960,540)
	image.save_png(output + name + ".png")
	print("shot ",name)

func view(hall, pos: Vector3, target: Vector3) -> void:
	hall.player.global_position = pos
	hall.player.velocity = Vector3.ZERO
	var flat := Vector3(target.x,pos.y,target.z)
	if flat.distance_to(pos) > .01:
		hall.player.look_at_from_position(pos,flat)
	hall.player.head.look_at(target)

func part(hall, id):
	for body in hall.free_parts.get_children():
		if body.get_meta("id") == id: return body

func put(hall, id, data):
	var b = part(hall,id)
	hall.begin_carry(b)
	b.global_position = hall.hook_slot() + data if not hall.hanging else hall.rocket.to_global((data - hall.capsule().pos) * hall.K)
	hall.end_carry()
	for i in 3: await physics_frame

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.size = Vector2i(1280,720)
	workshop = root.get_node("Workshop")
	workshop.layout = []
	workshop.stages = 1
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall := current_scene
	hall.tests = true
	for i in 20: await physics_frame
	view(hall,Vector3(0,0,22),Vector3(0,8,0))
	await shot("h_spawn")
	view(hall,Vector3(6,0,-4),Vector3(0,2,-20))
	await shot("h_parts")
	view(hall,Vector3(-30,0,30),Vector3(10,16,-10))
	await shot("h_wide")
	view(hall,Vector3(6,0,14.15),Vector3(6,1.14,13))
	for mood in range(1,5):
		hall.player.emote(mood)
		for frame in 20: await process_frame
		await shot("mood%d"%mood)
	view(hall,Vector3(0,0,17),Vector3(0,-6,16))
	await shot("boots")
	view(hall,Vector3(0,0,17),Vector3(0,1.5,0))
	var held = part(hall,"capsule")
	held.global_position = Vector3(0,1.8,11)
	for frame in 4: await physics_frame
	hall.click()
	assert(hall.carried == held)
	for frame in 70: await process_frame
	await shot("hands")
	hall.player.turn(Vector2(170,0))
	await shot("swing")
	hall.end_carry()
	view(hall,hall.CONSOLE+Vector3(-4,0,.7),hall.CONSOLE+Vector3.UP*1.52)
	await shot("terminal")
	view(hall,hall.PANEL+Vector3(.38,0,1.45),hall.PANEL+Vector3.UP*1.04)
	await shot("controls")
	view(hall,Vector3(-21,0,16),Vector3(-12,2,7))
	await shot("stair")
	view(hall,Vector3(1,0,5),Vector3(0,hall.hook_y+1,0))
	await shot("hook")
	# assemble capsule + tank + engine on the crane
	await put(hall,"capsule",Vector3.ZERO)
	hall.hook_goal = 16.0
	for i in 300: await physics_frame
	var cap = hall.capsule()
	await put(hall,"tank",cap.pos + Vector3(0,-1.6,0))
	await put(hall,"engine",cap.pos + Vector3(0,-3.0,0))
	await put(hall,"fin",cap.pos + Vector3(1.2,-1.52,0))
	for i in 200: await physics_frame
	view(hall,Vector3(0,0,15),Vector3(0,8,0))
	await shot("h_crane")
	# ghost for a carried part
	var w = part(hall,"chute")
	w.freeze = true
	w.global_position = hall.rocket.to_global(Vector3(0,2.6,0))
	hall.show_ghost("chute",hall.best_snap(w))
	view(hall,Vector3(5,0,10),Vector3(0,12,0))
	await shot("h_ghost")
	hall.ghost.visible = false
	w.freeze = false
	# stair next to the rocket, Chubz on the deck
	hall.gantry.global_position = Vector3(-10.5,0,5)
	hall.gantry.rotation.y = -0.6
	hall.gantry.set_height(7.0)
	for i in 30: await physics_frame
	view(hall,Vector3(14,0,16),Vector3(-4,5,2))
	await shot("h_stair")
	var deck = hall.gantry.to_global(Vector3(5.5,7.2,0))
	view(hall,deck,hall.rocket.global_position + Vector3(0,-2,0))
	for i in 10: await physics_frame
	await shot("h_deck")
	# orbiter
	workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json"))
	hall.rebuild()
	for i in 400: await physics_frame
	view(hall,Vector3(8,0,30),Vector3(0,20,0))
	await shot("h_orbiter")
	view(hall,hall.CONSOLE + Vector3(-4,0,0),hall.CONSOLE)
	hall.open_console()
	await shot("h_console")
	quit()
