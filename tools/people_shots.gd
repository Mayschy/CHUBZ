extends SceneTree
## Pictures of the station people. Needs a renderer:
## godot --path . --script tools/people_shots.gd -- <out dir> [line kettle dune ridge polar volcano window creative cabin]
const Person := preload("res://scripts/people/person.gd")
var out := ""
var f
var cam := Camera3D.new()


func _initialize() -> void:
	_run.call_deferred()


func ticks(n: int) -> void:
	for i in n: await physics_frame


func shot(name: String) -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+name+".png")
	print("shot ",name)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]+"/"
	var wanted := args.slice(1)
	var all := wanted.is_empty()
	if all or "line" in wanted: await line_up()
	var stops := Person.LOOKS.keys().filter(func(id): return all or String(id) in wanted)
	var extra := ["window","creative","cabin"].filter(func(id): return all or id in wanted)
	if stops or extra:
		root.get_node("Session").career = true
		Contracts.reset()
		root.get_node("Navigation").set_time(1)
		root.get_node("Workshop").decode(FileAccess.get_file_as_string("res://data/polar.json"))
		change_scene_to_file("res://scenes/launch.tscn")
		await scene_changed
		f = current_scene
		await ticks(10)
		f.add_child(cam)
		for id in stops: await at_home(id)
		if extra: await indoors(extra)
	quit()


func line_up() -> void:
	root.msaa_3d = Viewport.MSAA_4X
	var stage := Node3D.new()
	root.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	var e := env.environment
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#4a555e")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#c4cedb")
	e.ambient_light_energy = .42
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	stage.add_child(env)
	for row in [[-40,-34,1.25,"fff1dc",true],[-14,58,.35,"9fc4ff",false],[-26,165,.8,"cfe0ff",false]]:
		var l := DirectionalLight3D.new()
		l.rotation_degrees = Vector3(row[0],row[1],0)
		l.light_energy = row[2]
		l.light_color = Color(row[3])
		l.shadow_enabled = row[4]
		stage.add_child(l)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("#59626a")
	floor_mat.roughness = 1.
	floor_mat.metallic_specular = 0.
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.mesh.size = Vector2(120,60)
	ground.material_override = floor_mat
	stage.add_child(ground)
	stage.add_child(cam)
	var x := -5.4
	var player := Person.Chubz.new()
	stage.add_child(player)
	player.position.x = x
	for i in 90: player.animate(1./60)
	for id in Person.LOOKS:
		x += 2.16
		var p := Person.new()
		stage.add_child(p)
		p.build(id)
		p.position.x = x
		for i in 90: p.animate(1./60)
	for row in [["line_front",Vector3(0,1.5,16.),30.],["line_back",Vector3(-5,2.4,-15.5),32.]]:
		cam.fov = row[2]
		cam.position = row[1]
		cam.look_at(Vector3(0,1.0,0))
		await shot(row[0])
	stage.remove_child(cam)
	stage.free()


func land(id: StringName) -> void:
	var info := Stations.by_id(id)
	var b: RocketBody = f.rocket
	if f.boarding.outside: f.boarding.board()
	f._ignite()
	f.throttle_command = 0
	for row in b.stack.entries: row.active = false
	var d := Stations.direction(info)
	var r: float = Terrain.RADIUS+float(info.level)+.4
	var o: Vector3i = f.world.origin
	b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,d)),Vector3(d.x*r-o.x,d.y*r-Terrain.RADIUS-o.y,d.z*r-o.z))
	b.linear_velocity = -d*.5
	b.angular_velocity = Vector3.ZERO
	b.residual = Vector3.ZERO
	b.reset_physics_interpolation()
	# Morning light on whatever station this is.
	var nav = root.get_node("Navigation")
	nav.day_offset += .15-nav.local_phase(d)
	await ticks(30)
	for i in 900:
		if f.boarding.can_exit(): break
		await physics_frame
	f.boarding.disembark()
	await ticks(40)


func stand(id: StringName, gap: float) -> void:
	var c: Dictionary = f.people.crew[id]
	c.wait = 999.
	c.goal = c.at
	var p: CharacterBody3D = f.boarding.player
	var node: Node3D = c.figure.get_parent()
	p.global_position = node.to_global(c.at+Vector3(sin(c.rest),0,cos(c.rest)).rotated(Vector3.UP,.35)*gap+Vector3.UP*.05)
	var to: Vector3 = p.get_parent_node_3d().global_basis.inverse()*(c.figure.global_position-p.global_position)
	p.rotation = Vector3(0,atan2(-to.x,-to.z),0)
	p.reset_physics_interpolation()
	await ticks(50)


func look(id: StringName, from: Vector3, at: Vector3, fov: float) -> void:
	var c: Dictionary = f.people.crew[id]
	var node: Node3D = c.figure.get_parent()
	var turn := Basis(Vector3.UP,c.rest)
	cam.fov = fov
	cam.far = 60000
	cam.global_transform = Transform3D(Basis(),node.to_global(c.at+turn*from)).looking_at(node.to_global(c.at+turn*at),node.global_basis.y)
	cam.current = true
	f.relief.settle(cam.global_position)


func at_home(id: StringName) -> void:
	await land(id)
	await stand(id,1.7)
	for layer in f.find_children("*","CanvasLayer",true,false): layer.visible = layer==f.people.ui
	# The visitor steps aside, out of the picture.
	var c: Dictionary = f.people.crew[id]
	c.yaw = c.rest
	f.boarding.player.global_position = c.figure.get_parent().to_global(c.at+Vector3(14,.05,-3))
	f.people.caption_left = .01
	look(id,Vector3(1.4,.85,3.6),Vector3(-.1,.5,0),30)
	await ticks(6)
	await shot("near_"+id)
	look(id,Vector3(6,2.6,24),Vector3(0,2.0,0),40)
	await ticks(6)
	await shot("far_"+id)


func indoors(extra: Array) -> void:
	await land(&"kettle")
	Contracts.visit(&"kettle")
	Contracts._own().rep["kettle"] = 17
	Contracts.revision += 1
	await stand(&"kettle",1.4)
	var ppl = f.people
	f.boarding.player.camera.current = true
	f.boarding.player.look_x = -.25
	f.boarding.player.head.rotation.x = -.25
	f.relief.settle(f.boarding.player.global_position)
	await ticks(10)
	if "window" in extra:
		await shot("prompt")
		ppl.talk.open(&"kettle")
		ppl.talk.speak("Good, you. The shelf looked at me funny this morning.","JOY")
		await ticks(120)
		await shot("window")
		ppl.fresh[&"kettle"] = {"title":"Supply run","opened":["titan"],"pay":1800,"rep":8}
		ppl.talk.choose(2)
		ppl.talk.refresh()
		await ticks(20)
		await shot("window_news")
		ppl.talk.close()
	if "creative" in extra:
		root.get_node("Session").career = false
		ppl.talk.open(&"kettle")
		await ticks(120)
		await shot("window_creative")
		ppl.talk.close()
		root.get_node("Session").career = true
	if "cabin" in extra:
		var fake: Node = f.jobs
		fake.set_physics_process(false)     # the script decides who rides
		var uid := -1
		for row in f.rocket.stack.entries: if row.id=="lounge": uid = int(row.uid)
		f.boarding.board()
		f.boarding.enter_seat(uid,"passenger")
		await ticks(5)
		for who in [&"kettle",&"dune",&"ridge",&"polar",&"volcano"]:
			fake.riding = who
			fake.seat_uid = uid | RocketStack.OPPOSITE
			f.cockpit.disable()
			f.cockpit.enable()
			f.cockpit.look_at_angles(0,-.12)
			await ticks(60)
			f.cockpit.camera.current = true
			await shot("cabin_"+who)
