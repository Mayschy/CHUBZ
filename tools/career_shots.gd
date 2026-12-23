extends SceneTree
## Pictures of the career terminal and the job plate: -- <out prefix> name...  (needs a real renderer).
## names: start list wave board | hud done fail
var out := ""
var n := 0

func _initialize(): run.call_deferred()

func shot(name: String, frames := 6):
	for i in frames: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+name+".png")
	print("shot ",n," ",name)
	n += 1

func book(level: Dictionary, flights := 0):
	Contracts.reset()
	var s: Dictionary = Contracts._own()
	for client in level:
		s.rep[String(client)] = level[client]
		if client!=&"office": s.met.append(String(client))
	for i in flights: s.done[String(CareerJobs.of(&"office")[i].id)] = 1

func run():
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var want := args.slice(1)
	root.get_node("Session").career = true
	if ["start","list","wave","board"].any(func(k): return k in want): await terminal(want)
	if ["hud","done","fail","night"].any(func(k): return k in want): await flight(want)
	print("shot done")
	quit()

func terminal(want):
	book({})
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	hall.tests = true
	hall.player.active = false
	hall.help_box.modulate.a = 0
	for i in 12: await physics_frame
	var desk = hall.contracts
	if "board" in want:
		book({&"office":47,&"kettle":26},6)
		Contracts._own().money = 8240
		var eye: Vector3 = desk.DESK+Vector3(.6,1.9,2.6)
		hall.player.set_physics_process(false)
		hall.player.global_position = eye-Vector3.UP*1.5
		hall.player.velocity = Vector3.ZERO
		hall.player.camera.global_position = eye
		hall.player.camera.look_at(desk.DESK+Vector3(0,1.75,0))
		await shot("board_list")
		Contracts.accept(&"kettle_eggs")
		await shot("board_job")
	hall.tests = false
	root.disable_3d = true
	if "start" in want:
		book({})
		desk.open()
		await shot("start")
		hall.close_console()
	if "list" in want:
		book({&"office":47,&"kettle":45,&"ridge":27},6)
		Contracts._own().rep["dune"] = 0
		Contracts._own().money = 12480
		desk.open()
		desk.career.pick(&"ridge_mirror")
		await shot("list")
		desk.career.pick(&"office_wave")
		for client in [&"kettle",&"ridge"]: desk.career.fold(client)
		await shot("wave")

func flight(want):
	root.disable_3d = false
	var w = root.get_node("Workshop")
	var nav = root.get_node("Navigation")
	book({&"office":47,&"polar":60,&"kettle":45},8)
	Contracts._own().rep["polar"] = 88
	w.decode(FileAccess.get_file_as_string("res://data/hopper_xl.json"))
	print("accept ",Contracts.accept(&"polar_cores"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 10: await physics_frame
	# On the way home over the cap, crates on board.
	f.launched = true
	f.rocket.freeze = true
	f.set_physics_process(false)
	var s := Stations.by_id(&"polar")
	var d := Stations.direction(s)
	var place := func(up: float):
		var p: Vector3 = d*(Terrain.RADIUS+s.level+up)
		f.world.origin = Vector3i((p-Vector3.UP*Terrain.RADIUS).round())
		f.rocket.position = f.world.local(PackedFloat64Array([p.x,p.y,p.z]))
		f.rocket.basis = f.world.tangent(PackedFloat64Array([p.x,p.y,p.z]))
		f.rocket.reset_physics_interpolation()
	place.call(900.)
	for row in f.rocket.stack.entries:
		if row.id=="cargo": row.cargo = ["L","S"]
	var jobs = f.jobs
	jobs.set_physics_process(false)
	jobs.run.picked = true
	jobs.run.rolling = true
	jobs.run.g = 3.4
	jobs.run.clock = 455.
	jobs.smooth_g = 2.7
	f.chart.goal = jobs.goal()
	f.relief.settle(f.rocket.global_position)
	for i in 30: await process_frame
	f.mission.hide()
	if "hud" in want: await shot("hud")
	if "fail" in want:
		jobs._fail("5.3 g. The limit was 5.0.")
		await shot("fail")
	if "done" in want:
		jobs.note = ""
		f.station.zone_counts = {"L":1,"S":1}
		Contracts._own().rep["polar"] = 24
		jobs._complete()
		await shot("done")
