extends SceneTree
## Kryos Express on the way home with somebody floating in Horizon. At 70 km the
## crew is strapped in; the key still held down must not switch the autopilot off.
var failures:=0
func _initialize(): run.call_deferred()
func check(ok:bool,what:String):
	print("PASS " if ok else "FAIL ",what)
	failures+=int(not ok)
func key(code:int,down:bool):
	var e:=InputEventKey.new()
	e.physical_keycode=code
	e.keycode=code
	e.pressed=down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func run():
	var w=root.get_node("Workshop")
	w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f=current_scene
	for j in 6: await physics_frame
	var b=f.rocket
	f._ignite()
	for j in 30: await physics_frame
	f._ignite()
	for j in 30: await physics_frame
	b=f.rocket
	check(f.stage==2,"Upper stage alone")
	f.boarding.enter_seat(8,"passenger")
	b.freeze=false
	b.position=Vector3(0,71500,0)
	b.basis=Basis()
	b.linear_velocity=Vector3(0,-560,0)
	b.angular_velocity=Vector3.ZERO
	b.throttle=0
	f.throttle_command=0
	b.reset_physics_interpolation()
	for j in 3: await physics_frame
	b.linear_velocity=Vector3(0,-560,0)
	f.launched=true
	f.airborne=true
	f.finished=false
	f.pilot.returning=true
	f.pilot.mode="Home descent"
	f.cabin.change(1,true)
	check(f.cabin.walking(),"Floating in Horizon")
	key(KEY_W,true)
	var worst:=0.
	var cancelled:=false
	for j in 60*220:
		await physics_frame
		b=f.rocket
		worst=maxf(worst,b.recovery.heat_load)
		if f.pilot.mode=="" and not cancelled and not f.finished:
			cancelled=true
			print("autopilot off at %.0f m"%b.altitude())
		if j==60*30: key(KEY_W,false)
		if j==60*34: key(KEY_W,true)
		if j==60*35: key(KEY_W,false)
		if b.broken or f.finished: break
	check(not cancelled,"The autopilot stays on")
	check(not b.broken and worst<.3,"Heat load %.2f, height %.0f m, speed %.0f"%[worst,b.altitude(),b.linear_velocity.length()])
	print("Failures: ",failures)
	quit(int(failures>0))
