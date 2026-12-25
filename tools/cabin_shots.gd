extends SceneTree
## Cabins from the seat: godot --path . --script tools/cabin_shots.gd -- <out dir> [kind ...]
var View: GDScript
var Chubz: GDScript
const CELL := Vector2i(640,400)
const LOOKS := {"pilot":[[0,-.05],[1.2,-.1],[-1.2,-.1],[0,-.8]],"passenger":[[0,-.05],[1.6,-.1],[-1.6,-.1],[0,-.8]],
	"duo":[[0,-.05],[1.25,-.05],[-1.35,-.1],[0,-.62]],"duo_friend":[[0,-.05],[1.35,-.1],[-1.25,-.05],[0,-.62]],
	"lounge":[[0,-.05],[1.3,-.1],[-1.3,-.1],[0,-.8]],"horizon":[[0,-.02],[1.45,0],[-1.45,0],[.8,.3],[0,-.7],[-1.3,.55]]}
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	View = load("res://scripts/flight/cockpit_view.gd")
	Chubz = load("res://scripts/chubz/chubz.gd")
	var args := OS.get_cmdline_user_args()
	var kinds := args.slice(1) if args.size()>1 else PackedStringArray(LOOKS.keys())
	for title in kinds:
		var friend := title=="duo_friend"
		var kind := "duo" if friend else title
		var view := SubViewport.new()
		view.size = CELL
		view.own_world_3d = true
		view.msaa_3d = Viewport.MSAA_4X
		root.add_child(view)
		var stage := Node3D.new()
		view.add_child(stage)
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.background_mode = Environment.BG_COLOR
		env.environment.background_color = Color("#0b1626")
		env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.environment.ambient_light_color = Color("#9db4d6")
		env.environment.ambient_light_energy = .25
		stage.add_child(env)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-18,55,0)
		sun.shadow_enabled = true
		sun.light_energy = 1.4
		stage.add_child(sun)
		var cabin: Node3D = load(View.MODELS[kind]).instantiate()
		stage.add_child(cabin)
		View.light_cabin(cabin,kind)
		var eye: Vector3 = View.EYES[kind]*Vector3(-1 if friend else 1,1,1)
		if kind=="duo": load("res://scripts/flight/duo_screen.gd").fit(cabin)
		for m in cabin.find_children("*","GeometryInstance3D",true,false):
			m.layers = 1|View.INTERIOR_LAYER
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		if kind in ["lounge","horizon","duo"]:
			var mate = Chubz.new()
			mate.seated = true
			cabin.add_child(mate)
			mate.scale = Vector3.ONE*(.42 if kind=="horizon" else .36)
			mate.position = Vector3(0,-.335,.533) if kind=="lounge" else Vector3(0,-1.34,1.025)
			mate.rotation.y = PI
			if kind=="duo":
				mate.position = View.DUO_SEAT*Vector3(1 if friend else -1,1,1)
				mate.rotation.y = 0.
			for i in 30: mate.animate(.016)
		var cam := Camera3D.new()
		cam.fov = View.FOV
		cam.near = .02
		stage.add_child(cam)
		var looks: Array = LOOKS[title]
		var img := Image.create_empty(CELL.x*2,CELL.y*ceili(looks.size()/2.),false,Image.FORMAT_RGBA8)
		for i in looks.size():
			var l: Array = looks[i]
			cam.transform = Transform3D(Basis(Vector3.UP,PI+l[0])*Basis(Vector3.RIGHT,l[1]),eye)
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
			await process_frame
			await RenderingServer.frame_post_draw
			var shot := view.get_texture().get_image()
			shot.convert(Image.FORMAT_RGBA8)
			img.blit_rect(shot,Rect2i(Vector2i.ZERO,CELL),Vector2i(i%2,i/2)*CELL)
		img.save_png(args[0]+"/cabin_"+title+".png")
		print("shot ",kind)
		view.queue_free()
	quit()
