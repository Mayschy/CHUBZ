extends SceneTree
## First-person cabin view (v0.0.15): I toggles the view from the local seat.
## Headless: godot --headless --fixed-fps 60 --script res://tools/check_cockpit.gd
## Shots:    xvfb-run ... godot --rendering-driver opengl3 --script res://tools/check_cockpit.gd -- --shots

var failures := 0
var shots := false
var altitude := false   # --shots --altitude: only the in-flight shots


func _initialize():
	var args := OS.get_cmdline_user_args()
	shots = "--shots" in args
	altitude = "--altitude" in args
	run.call_deferred()


func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1


func ticks(count: int):
	for i in count:
		await physics_frame


func key(code: Key, pressed: bool):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await ticks(2)


func tap(code: Key):
	await key(code,true)
	await key(code,false)


func capture(title: String):
	if not shots: return
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image.get_width()!=1280: image.resize(1280,720)
	var out := "res://builds/agent_c/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	image.save_png(out+title+".png")
	print("SHOT ",title)


func uid_of(workshop, id: String) -> int:
	for row in workshop.layout:
		if row.id==id: return int(row.uid)
	return -1


## Is the cockpit camera inside the seat part (cylinder of the part's radius)?
func inside(view, part: RocketPart) -> bool:
	var eye: Vector3 = view.local_eye()
	return Vector2(eye.x,eye.z).length()<part.radius-.08 and absf(eye.y)<part.height/2-.05


func hidden_from(view) -> bool:
	if view.saved.is_empty(): return false
	for mesh in view.saved:
		if mesh.layers & view.camera.cull_mask: return false
	return true


func run():
	var workshop = root.get_node("Workshop")
	var cap_h: float = workshop.CATALOG.capsule.height
	var pod_h: float = workshop.CATALOG.passenger.height
	workshop.layout = [workshop.item("engine",Vector3(0,.5,0)),workshop.item("tank",Vector3(0,1.9,0)),
		workshop.item("passenger",Vector3(0,2.8+pod_h/2,0)),workshop.item("capsule",Vector3(0,2.8+pod_h+cap_h/2,0))]
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var pad = current_scene
	var view = pad.cockpit
	var access = pad.boarding
	await ticks(8)
	check(view!=null and not view.active,"Cockpit view starts off")
	check(pad.camera.current,"Flight camera current")
	await tap(KEY_I)
	await ticks(2)
	check(view.active and view.kind=="pilot","I turns the cabin view on in the capsule")
	check(view.camera.current,"Cockpit camera current")
	check(is_instance_valid(view.interior) and view.interior.get_parent()==pad.rocket,"Interior rides on the rocket body")
	check(inside(view,workshop.CATALOG.capsule),"Eye inside the capsule (%s)" % view.local_eye())
	check(hidden_from(view),"Capsule exterior hidden from the cockpit camera only")
	check(view.camera.near<=.03,"Small near plane")
	view.look_at_angles(3.0,2.0)
	await ticks(2)
	check(absf(view.look.x)<=1.46 and view.look.y<=.86,"Look limited to a cone")
	check(inside(view,workshop.CATALOG.capsule),"Lean stays inside the capsule")
	view.look_at_angles(0,-.06)
	await ticks(4)
	if altitude:
		await fly(pad,view,access,workshop)
		return
	await capture("capsule_pad_window")
	view.look_at_angles(-.5,-.55)
	await capture("capsule_pad_panel")
	view.look_at_angles(0,-.06)
	await tap(KEY_I)
	await ticks(2)
	check(not view.active and pad.camera.current,"I again restores the flight camera")
	check(view.interior==null and view.saved.is_empty(),"Interior removed, exterior restored")
	var restored := true
	for mesh in pad.rocket.find_children("*","GeometryInstance3D",true,false):
		if mesh.layers & (1<<17): restored = false
	check(restored,"No mesh left on the hidden layer")
	# Disembark turns the view off and hands over to the Chubz camera.
	await tap(KEY_I)
	check(view.active,"On again")
	await key(KEY_F,true)
	await ticks(44)
	await key(KEY_F,false)
	check(access.outside,"Hold F exits")
	check(not view.active and view.interior==null,"Disembark turns the cabin view off")
	check(access.player and access.player.camera.current,"Chubz camera current after exit")
	await tap(KEY_I)
	check(not view.active,"I does nothing outside")
	# Passenger pod (seat assigned as the host would).
	access.enter_seat(uid_of(workshop,"passenger"),"passenger")
	await ticks(4)
	await tap(KEY_I)
	await ticks(2)
	check(view.active and view.kind=="passenger","Cabin view in the crew pod")
	check(inside(view,workshop.CATALOG.passenger),"Eye inside the pod (%s)" % view.local_eye())
	check(view.interior.get_parent()==pad.rocket,"Pod interior on the rocket body")
	view.look_at_angles(1.57,-.05)
	await ticks(2)
	check(inside(view,workshop.CATALOG.passenger),"Porthole lean stays inside the pod")
	await capture("pod_pad_porthole")
	view.look_at_angles(0,0)
	await capture("pod_pad_hatch")
	# Back to the pilot seat while the view is on: it follows the seat.
	access.enter_seat(uid_of(workshop,"capsule"),"pilot")
	await ticks(2)
	check(view.active and view.kind=="pilot" and inside(view,workshop.CATALOG.capsule),"View follows a seat change")
	# Pilot controls keep working in the cabin view (engine lit, throttle up).
	pad._ignite()
	await ticks(2)
	await key(KEY_SHIFT,true)
	await key(KEY_W,true)
	await ticks(20)
	check(pad.rocket.steering.x>0 and pad.throttle_command>.2,"Pilot steering and throttle work in the cabin view")
	await key(KEY_W,false)
	await key(KEY_SHIFT,false)
	check(view.active,"View stays on in flight")
	var local_eye: Vector3 = view.local_eye()
	var drift := 0.0
	for frame in 12:
		await process_frame
		drift = maxf(drift,local_eye.distance_to(view.local_eye()))
	check(drift<.001,"Camera stays registered to the cabin in flight (%.6f m)" % drift)
	print("Failures: ",failures)
	quit(failures)


## Shots only: climb a moment, move the rocket to altitude, look out.
func fly(pad, view, access, workshop):
	pad._ignite()
	pad.throttle_command = 1.0
	await ticks(10)
	pad.rocket.global_position += pad.rocket.up()*2600
	pad.rocket.angular_velocity = Vector3.ZERO
	pad.rocket.global_basis = Basis(Vector3.RIGHT,-.75)*pad.rocket.global_basis
	pad.rocket.reset_physics_interpolation()
	await ticks(6)
	view.look_at_angles(0,-.06)
	await capture("capsule_altitude_window")
	access.enter_seat(uid_of(workshop,"passenger"),"passenger")
	await ticks(4)
	view.look_at_angles(1.57,-.35)
	await capture("pod_altitude_porthole")
	print("Failures: ",failures)
	quit(failures)
