extends SceneTree
## K-9 and R-4 on a Titan rocket: pad, close-ups, space.
## godot --path . --resolution 1600x1000 --script tools/gear_shots.gd -- <folder> [pad|space|all] [name,name]
const Gear := preload("res://tools/gear_design.gd")
var out := ""
var count := 0
var f
var eye := Camera3D.new()

func _initialize():
	run.call_deferred()

func snap(name: String, from: Vector3, to: Vector3, fov := 40.):
	var only := OS.get_cmdline_user_args().slice(2)
	if only and name not in only[0].split(","): return
	eye.fov = fov
	eye.global_position = from
	eye.look_at(to,f.rocket.basis.y)
	eye.current = true
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+"/"+name+".png")
	print("shot ",count," ",name)
	count += 1

func panels(on: bool):
	for node in f.find_children("*","CanvasLayer",true,false): node.visible = on

func run():
	var args := OS.get_cmdline_user_args()
	out = args[0]
	root.get_node("Navigation").set_time(1)
	Gear.lander(root.get_node("Workshop"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	for i in 10: await physics_frame
	eye.far = 200000
	eye.near = .03
	eye.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	f.add_child(eye)
	var b = f.rocket
	if args.size()<2 or args[1]!="space":
		panels(false)
		await snap("folded",Vector3(9,3.6,13),Vector3(0,4.6,0))
		b.toggle_legs()
		for i in 45: await physics_frame
		await snap("opening",b.position+Vector3(9,3.6,13),b.position+Vector3(0,3.,0))
		for i in 70: await physics_frame
		await snap("open",Vector3(10,2.8,14),Vector3(0,4.4,0))
		var frame: Transform3D = b.stack.hardware.legs[0].frame
		var foot: Vector3 = b.transform*(frame*b.stack.hardware.legs[0].kit.sole(1.))
		await snap("foot",foot+Vector3(1.6,1.1,2.1),foot+Vector3(-.15,.35,0),38)
		var hip: Vector3 = b.transform*(frame*Vector3(0,.2,0))
		await snap("hinge",hip+Vector3(2.3,.5,3.4),hip+Vector3(.1,.1,0),38)
		var block: Vector3 = b.transform*b.rcs.spots[0]
		var away: Vector3 = b.basis*b.rcs.frames[0].x
		await snap("block",block+away*1.1+Vector3(.75,.35,.2),block,34)
	if args.size()<2 or args[1]!="pad":
		f._ignite()
		f.throttle_command = 0
		b.throttle = 0
		b.position.y = 150000.
		b.linear_velocity = Vector3.RIGHT*300
		b.angular_velocity = Vector3.ZERO
		for i in 6: await physics_frame
		panels(false)
		f.set_physics_process(false)
		b.freeze = true
		for i in 3: await physics_frame
		b.rcs.step(Vector3.ZERO,Vector3(1,0,0),Vector3.ZERO,b.center_of_mass,b.mass,0,false,1./60)
		b.rcs.glow = b.rcs._level.duplicate()
		print(b.rcs.glow)
		await snap("push",b.position+b.basis*Vector3(7,5.5,11),b.position+b.basis*Vector3(0,4.4,0),42)
		b.rcs.step(Vector3(1,0,0),Vector3.ZERO,Vector3.ZERO,b.center_of_mass,b.mass,0,false,1./60)
		b.rcs.glow = b.rcs._level.duplicate()
		var at: Vector3 = b.transform*b.rcs.spots[0]
		await snap("turn",at+b.basis*Vector3(3.2,1.2,2.2),at,40)
		panels(true)
		f.station.ui.hide()
		f.camera.current = true
		var e := InputEventKey.new()
		e.physical_keycode = KEY_ALT
		e.keycode = KEY_ALT
		e.pressed = true
		Input.parse_input_event(e)
		b.rcs.rows[0].nitrogen = 20.
		b.rcs.glow.fill(0.)
		for i in 6: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out+"/hud.png")
		print("shot ",count," hud")
	quit()
