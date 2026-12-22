extends SceneTree
## Contact sheets of the Chubz: views, moods, gestures and the dance.
## Needs a renderer: godot --path . --script tools/chubz_shots.gd -- <out dir> [sheet ...]
const Chubz := preload("res://scripts/chubz/chubz.gd")
const Kit := preload("res://scripts/social/kit.gd")
const CELL := Vector2i(400,400)
var out := ""
var rig: Chubz
var view := SubViewport.new()
var cam := Camera3D.new()

func _initialize() -> void:
	_run.call_deferred()

func shoot() -> Image:
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await process_frame
	await RenderingServer.frame_post_draw
	return view.get_texture().get_image()

func aim(from: Vector3, at: Vector3, fov: float) -> void:
	cam.position = from
	cam.fov = fov
	cam.look_at(at)

func settle(seconds: float) -> void:
	for i in int(seconds*60): rig.animate(1.0/60)

func sheet(name: String, cells: Array, columns: int) -> void:
	var img := Image.create_empty(CELL.x*columns,CELL.y*ceili(cells.size()/float(columns)),false,Image.FORMAT_RGBA8)
	for i in cells.size():
		var shot: Image = await cells[i].call()
		shot.convert(Image.FORMAT_RGBA8)
		img.blit_rect(shot,Rect2i(Vector2i.ZERO,CELL),Vector2i(i%columns,i/columns)*CELL)
	img.save_png(out+name+".png")
	print("shot ",name)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]+"/"
	var only := args.slice(1)
	view.size = CELL
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	var stage := Node3D.new()
	view.add_child(stage)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#3c3357")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#c3cbe6")
	env.environment.ambient_light_energy = .55
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	stage.add_child(env)
	for row in [[-38,-34,1.5,"fff1dc",true],[-14,58,.45,"9fc4ff",false],[-32,165,1.1,"b79cff",false]]:
		var l := DirectionalLight3D.new()
		l.rotation_degrees = Vector3(row[0],row[1],0)
		l.light_energy = row[2]
		l.light_color = Color(row[3])
		l.shadow_enabled = row[4]
		stage.add_child(l)
	SetDressing.box(stage,Vector3(8,.1,8),Vector3(0,-.05,0),Color("#4a4168"))
	stage.add_child(cam)
	rig = Chubz.new()
	stage.add_child(rig)
	if only.is_empty() or "views" in only:
		var cells := []
		for angle in [0.,40.,90.,180.]:
			cells.append(func():
				rig._blink = 9.0
				settle(.3)
				var a := deg_to_rad(angle)
				aim(Vector3(sin(a)*4.6,1.25,cos(a)*4.6),Vector3(0,.84,0),24)
				return await shoot())
		cells.append(func():
			aim(Vector3(.35,1.35,2.6),Vector3(0,1.2,0),24)
			return await shoot())
		cells.append(func():
			aim(Vector3(-.7,.8,2.3),Vector3(-.12,.58,.4),24)
			return await shoot())
		cells.append(func():
			rig.targets = [Vector3(-.35,1.0,1.35),Vector3(.35,1.0,1.35)]
			settle(1)
			aim(Vector3(3.3,1.9,3.0),Vector3(0,.8,.5),28)
			return await shoot())
		cells.append(func():
			rig.targets = [null,null]
			rig.stride = 1.
			rig.phase = .9
			settle(.6)
			aim(Vector3(3.4,1.2,3.0),Vector3(0,.8,0),24)
			var s: Image = await shoot()
			rig.stride = 0.
			return s)
		await sheet("views",cells,4)
	if only.is_empty() or "moods" in only:
		var cells := []
		for id in Chubz.MOODS:
			cells.append(func():
				rig.mood = id
				settle(1.3)
				rig._blink = 9.
				settle(.25)
				aim(Vector3(.25,1.3,3.1),Vector3(0,1.0,0),28)
				return await shoot())
		await sheet("moods",cells,5)
		rig.mood = "IDLE"
	if only.is_empty() or "gestures" in only:
		var cells := []
		for id in 13:
			cells.append(func():
				rig.mood = ["IDLE","LAUGH","SAD","JOY","ANGRY"][Kit.FACE[id+1]] if id+1<Kit.FACE.size() else "IDLE"
				rig.perform(id+1)
				rig.played = .6
				for i in 40:
					rig.played = .6+i*.003
					rig.animate(1./60)
				aim(Vector3(1.2,1.35,5.0),Vector3(0,.95,0),26)
				return await shoot())
		await sheet("gestures",cells,5)
	if only.is_empty() or "dance" in only:
		var cells := []
		for i in 15:
			cells.append(func():
				rig.perform(Kit.DANCE)
				var beat: float = [.3,.5,1.5,2.5,3.5,8.6,9.2,9.8,10.6,12.5,13.5,14.6,15.2,15.5,15.75][i]
				for k in 30:
					rig.played = 60./126.*beat-.05+k/600.
					if rig.played<.3: rig.played+=60./126.*16
					rig.animate(1./60)
				aim(Vector3(.5,1.3,6.2),Vector3(0,1.05,0),26)
				return await shoot())
		await sheet("dance",cells,5)
	quit()
