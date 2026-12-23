extends SceneTree
## Pictures of the supply corner: -- <out prefix> name...   (needs a real renderer).
var hall
var out := ""
var n := 0

func _initialize(): run.call_deferred()

func look(eye: Vector3, target: Vector3):
	hall.player.global_position = eye-Vector3.UP*1.5
	hall.player.velocity = Vector3.ZERO
	hall.player.set_physics_process(false)
	hall.player.camera.global_position = eye
	hall.player.camera.look_at(target)

func shot(name: String, frames := 5):
	for i in frames: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+name+".png")
	print("shot ",n," ",name)
	n += 1

func at(t: float):
	while hall.orders.tube.t<t: await physics_frame
	hall.orders.tube.set_physics_process(false)
	hall.orders.set_physics_process(false)

func go():
	hall.orders.tube.set_physics_process(true)
	hall.orders.set_physics_process(true)
	while hall.orders.tube.id!="": await physics_frame
	for part in hall.free_parts.get_children():
		if part.global_position.distance_to(hall.orders.DROP)<16: part.free()
	for i in 4: await physics_frame

func run():
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var want := args.slice(1)
	Contracts.reset()
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	hall = current_scene
	hall.tests = true
	hall.player.active = false
	hall.help_box.modulate.a = 0
	for i in 12: await physics_frame
	var orders = hall.orders
	var drop: Vector3 = orders.DROP
	if "corner" in want:
		look(Vector3(-12.5,2.4,33),Vector3(-21,6.2,19))
		await shot("corner")
	if "counter" in want:
		look(orders.DESK+Vector3(.8,1.9,3.4),orders.DESK+Vector3(-.2,1.7,0))
		await shot("counter")
	if "titan" in want:
		look(Vector3(-14.5,2.2,27),Vector3(-25.4,8.2,19))
		orders.request("titan")
		await at(1.22)
		await shot("titan_mid")
		hall.orders.tube.set_physics_process(true)
		await at(2.68)
		await shot("titan_land")
		await go()
	if "window" in want:
		look(Vector3(-17,9,30),Vector3(-26,15.5,19))
		orders.request("wide")
		await at(.72)
		await shot("window")
		await go()
	if "small" in want:
		look(Vector3(-15.5,2.0,24.5),Vector3(-25.4,7.2,19))
		orders.request("leg")
		await at(.86)
		await shot("small",2)
		await go()
	if "board" in want:
		look(hall.contracts.DESK+Vector3(1.0,1.9,3.0),hall.contracts.DESK+Vector3(0,1.55,0))
		await shot("board_none")
		Contracts.accept(&"dune_water")
		hall.contracts.slip_out = .999
		await shot("board_active")
		Contracts.reset()
	hall.tests = false
	# The windows are flat: without the hall behind them they render in seconds.
	root.disable_3d = true
	hall.player.set_physics_process(true)
	if "parts" in want:
		orders.open()
		await shot("parts_all")
		orders.ui.show_shelf("Tanks")
		orders.ui.explain("titan")
		await shot("parts_tanks")
		hall.close_console()
	if "contracts" in want:
		hall.contracts.open()
		await shot("contracts_open")
		Contracts.accept(&"kryos_flag")
		await shot("contracts_kryos")
		Contracts.reset()
	print("shot done")
	quit()
