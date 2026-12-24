extends SceneTree
## Pictures of the EVA cable around a ship. Needs a renderer:
##   godot --path . --audio-driver Dummy --resolution 960x540 --script res://tools/eva_shots.gd -- OUT_DIR [craft] [only,names] [seat: 0 the capsule, 1.. the pods]
var out := "user://"
var eva
var b
var p
var cam := Camera3D.new()
var only := ""


func _initialize():
	run.call_deferred()


func fly(goal: Vector3, seconds := 30.0) -> void:
	for i in int(seconds*60):
		var way: Vector3 = goal-p.position-eva.BELT
		if way.length()<.5: return
		p.jetpack.fuel = 1.0
		p.jetpack.locked = false
		eva.move(p,1./60.,((way.limit_length(1.0)*minf(3.0,way.length()*.8+.4))-eva.drift).limit_length(1.0))


func idle(ticks: int) -> void:
	for i in ticks: eva.move(p,1./60.,Vector3.ZERO)


func shot(name: String, from: Vector3, at: Vector3, fov := 55.0) -> void:
	if only and name not in only.split(","): return
	cam.fov = fov
	cam.position = from
	cam.look_at_from_position(eva.rail.to_global(from),eva.rail.to_global(at),eva.rail.global_basis.y)
	cam.make_current()
	RenderingServer.render_loop_enabled = true
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name+".png"))
	RenderingServer.render_loop_enabled = false
	print("shot ",name,"  cable %.1f m" % eva.cable.length)


func run():
	RenderingServer.render_loop_enabled = false
	var args := OS.get_cmdline_user_args()
	if args.size()>0: out = args[0]
	var craft: String = args[1] if args.size()>1 else "kryos_express"
	if args.size()>2: only = args[2]
	var w = root.get_node("Workshop")
	w.decode(FileAccess.get_file_as_string("res://data/%s.json" % craft))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 12: await physics_frame
	b = f.boarding
	var r = f.rocket
	eva = b.eva
	f.launched = true
	r.freeze = true
	r.on_ground = false
	r.position = Vector3.UP*160000
	r.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+160000))
	r.throttle = 0
	for i in 5: await physics_frame
	var seat: Dictionary = b.hatches()[int(args[3]) if args.size()>3 else 0]
	b.enter_seat(seat.uid,seat.kind)
	b.disembark()
	p = b.player
	eva.rail.add_child(cam)
	cam.far = 220000
	for layer in root.find_children("*","CanvasLayer",true,false): layer.hide()
	eva.key(b,KEY_E)
	var h = eva.cable.hull
	var axis := Vector3(h.heart.x,0,h.heart.y)
	# The game loop must not move Chubz between the frames.
	b.set_physics_process(false)
	b.set_process(false)
	f.set_physics_process(false)
	fly(Vector3(1.2,.6,4.0))
	idle(90)
	fly(Vector3(.6,.9,2.9))
	idle(20)
	await shot(craft+"_front",Vector3(4.2,1.4,4.6),Vector3(.4,.2,1.4))
	fly(axis+Vector3(4,0,1))
	fly(axis+Vector3(2.8,-1,-2.6))
	fly(axis+Vector3(-1.6,-2.2,-3.2))
	idle(120)
	await shot(craft+"_wrap_near",axis+Vector3(5.6,1.5,-3.4),axis+Vector3(.3,-1,-.8))
	await shot(craft+"_wrap_far",axis+Vector3(15,2,-13),axis+Vector3(0,-3,0))
	fly(axis+Vector3(-3.6,-3,0))
	fly(axis+Vector3(-2.6,-6,3))
	fly(axis+Vector3(2.8,-9,2.6))
	idle(60)
	await shot(craft+"_spiral",axis+Vector3(13,-1,11),axis+Vector3(0,-4,0))
	eva.reel()
	idle(110)
	await shot(craft+"_winch",axis+Vector3(9,1,9),axis+Vector3(0,-2,0))
	quit()
