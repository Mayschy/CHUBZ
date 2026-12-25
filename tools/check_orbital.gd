extends SceneTree
## Halfway Station (v0.0.41): meets, pulls, docks, refuels, lets go; a line of the crew makes it
## faster; its contracts. The ship is put into orbit by hand, the last 150 m are real.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_orbital.gd [-- flight]
## flight: also the whole way, pad - port - pad, by the Courier's own autopilot (10 minutes).

var failures := 0
var f
var o
var w: Node


func _initialize(): run.call_deferred()


func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func ticks(n: int):
	for i in n: await physics_frame


func pad(job := &""):
	if current_scene: unload_current_scene()
	await process_frame
	Contracts.decline()
	if job!=&"": check(Contracts.accept(job)=="","%s accepted" % job)
	check(w.decode(FileAccess.get_file_as_string("res://data/courier.json")) and w.valid(),"The Courier is sound")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	o = f.orbital
	f.faults.wait = 1e12
	await ticks(5)


func load_bay(goods: Array):
	for row in f.rocket.stack.entries:
		if row.id=="cargo":
			for i in goods.size(): Cargo.set_slot(row,i,goods[i])
	f.rocket.stack.refresh_cargo()
	f.rocket._update_mass()


## The upper stage in orbit, its port `below` metres from the station's and turned by `lean`.
func orbit(at: Vector3, speed := Vector3.ZERO, lean := .0):
	f.launched = true
	f.airborne = true
	f.stage = 2
	f.rocket.freeze = false
	o.met = true
	o.phase = 1.-o.rate()*o.clock
	var c: PackedFloat64Array = o.coords(o.clock)
	f.world.origin = Vector3i(int(c[0]),int(c[1]-300000),int(c[2]))
	if f.stage<3: f._ignite()
	await ticks(4)
	for d in f.detached: d.queue_free()
	f.detached.clear()
	put(at,speed,lean)


func put(at: Vector3, speed := Vector3.ZERO, lean := .0):
	var b = f.rocket
	f.throttle_command = 0.
	b.throttle = 0.
	var frame: Transform3D = o.frame(o.clock)
	var turn := Basis(Vector3.RIGHT,lean)
	b.global_transform = frame*Transform3D(turn,at-turn*o.face(b))
	b.linear_velocity = o.velocity(o.clock)+frame.basis*speed
	b.angular_velocity = Vector3.ZERO
	b.reset_physics_interpolation()


func shift(down: bool):
	var e := InputEventKey.new()
	e.keycode = KEY_SHIFT
	e.physical_keycode = KEY_SHIFT
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func until(what: Callable, seconds: float) -> float:
	for i in int(seconds*60):
		if what.call(): return i/60.
		await physics_frame
	return INF


func docking():
	await pad()
	check(not o.able() or o.port_of(f.rocket)>=0,"A port on the nose")
	check(not o.busy() and absf(o.radial().length()-Terrain.RADIUS-160000.)<1.,"The station keeps its orbit at 160 km")
	await orbit(Vector3(20,-240,10))
	await ticks(60)
	check(not o.busy(),"Out of reach at 240 m")
	put(Vector3(0,-140,0),Vector3(0,40,0))
	await ticks(20)
	check(not o.busy(),"40 m/s is too fast to be caught")
	put(Vector3(30,-130,25),Vector3(0,2,0),.7)
	await ticks(10)
	check(o.state==o.PULLED,"Caught within 150 m")
	f.throttle_command = 1.
	await ticks(10)
	check(f.rocket.delivered_thrust<=0. and f.throttle_command==0.,"The engine is off on the way in")
	for row in f.rocket.stack.entries: if row.has("remaining"): row.remaining = float(row.remaining)*.4
	var fuel: float = f.rocket.liquid_fuel()
	var slow := await until(func(): return o.docked(),90.)
	check(slow>25. and slow<48.,"Alone it takes %.0f s" % slow)
	await ticks(30)
	check(o.gap()<.03 and not f.rocket.broken and o.drift().length()<.2,"Port to port: %.3f m" % o.gap())
	check(f.rocket.proper_g<1.2,"A gentle way in")
	await process_frame
	await process_frame
	var seen: float = o.get_global_transform_interpolated().origin.distance_to(f.rocket.get_global_transform_interpolated()*o.face(f.rocket))
	check(seen<.05,"The picture shows them together too: %.3f m" % seen)
	await physics_frame
	await ticks(60*8)
	check(f.rocket.liquid_fuel()>fuel+400.,"Refuelled through the port: %.0f kg" % f.rocket.liquid_fuel())
	check(f.warp.blocker(100)=="","Time may run x100 at the port (%s)" % f.warp.blocker(100))
	# The real key, not the command: v0.0.41 undocked only for the autopilot and for this check.
	shift(true)
	await ticks(15)
	shift(false)
	await ticks(5)
	check(o.docked(),"A touch of Shift changes nothing")
	shift(true)
	await ticks(60)
	shift(false)
	check(o.state==o.LEAVING,"Shift held lets the ship go")
	var away := await until(func(): return o.state==o.FREE,60.)
	check(away<30. and o.gap()>85. and f.rocket.basis.y.dot(o.global_basis.y)>.9,"Clear of the port after %.0f s, %.0f m, %.2f" % [away,o.gap(),f.rocket.basis.y.dot(o.global_basis.y)])
	await ticks(120)
	check(o.state==o.FREE,"It does not catch the ship it has just let go")
	put(Vector3(0,-400,0))
	await ticks(10)
	put(Vector3(-30,-130,-25),Vector3(0,2,0),-.7)
	await ticks(60)
	check(o.state==o.PULLED and o.hook_near(o.here()*o.Model.HOOKS[1])==1 and o.hook_near(f.rocket.global_position)<0,"A hook is taken from close by only")
	o.take_line(1)
	await ticks(2)
	check(o.line,"The line is on")
	var fast := await until(func(): return o.docked(),40.)
	check(fast<slow/2.4,"With a line it takes %.0f s" % fast)
	check(o.lined,"The station remembers who took a line across")
	# From behind it is led around the ring.
	o.undock()
	await until(func(): return o.state==o.FREE,60.)
	put(Vector3(0,-400,0))
	await ticks(10)
	put(Vector3(90,60,0),Vector3.ZERO,2.6)
	await ticks(5)
	check(o.state==o.PULLED,"Caught from behind")
	var worst := [INF]
	var around := await until(func():
		var p: Vector3 = o.here().affine_inverse()*f.rocket.global_position
		if p.y>-5.: worst[0] = minf(worst[0],Vector2(p.x,p.z).length())
		return o.docked(),150.)
	check(around<150. and worst[0]>45. and not f.rocket.broken,"Led around the ring in %.0f s, never closer than %.0f m" % [around,worst[0]])


func work():
	for row in Career.CLIENTS: Contracts._own().rep[String(row)] = 200
	Contracts._own().met.append("halfway")
	for i in 8: Contracts._own().done[String(CareerJobs.OFFICE[i].id)] = 1
	await pad(&"halfway_first")
	load_bay(["L","S"])
	await orbit(Vector3(0,-60,0),Vector3(0,3,0))
	check(await until(func(): return o.docked(),60.)<60. and Contracts.active(),"There with the crates")
	check(await until(func(): return not Contracts.active(),6.)<6.,"Latch takes the crates: contract complete")
	check(f.jobs.aboard().is_empty(),"The bay is empty")
	check(Contracts.accept(&"halfway_laundry")=="","The next one is taken at the port")
	check(await until(func(): return f.jobs.aboard()=={"L":1,"S":1},6.)<6. and f.jobs.collected() and f.jobs.goal()==&"home","The laundry is loaded, home is next (%s, %s)" % [f.jobs.aboard(),f.jobs.goal()])
	Contracts.decline()
	Contracts.accept(&"halfway_soup")
	await ticks(200)
	check(Contracts.active() and not f.jobs.collected(),"Soup comes from the pad: the laundry does not count")
	await pad(&"halfway_line")
	await orbit(Vector3(0,-60,0),Vector3(0,3,0))
	await until(func(): return o.state==o.PULLED,5.)
	o.take_line(0)
	await until(func(): return o.docked(),60.)
	await ticks(60)
	check(f.jobs.run.docked and f.jobs.run.lined and Contracts.active(),"Line taken across, now land")


func eva():
	await pad()
	await orbit(Vector3(0,-120,0))
	await ticks(5)
	var e = f.boarding.eva
	e.start(f.boarding,f.boarding.seat_uid)
	await ticks(20)
	check(e.active and o.state==o.PULLED,"Outside while the station pulls")
	e.held = false
	var p = f.boarding.player
	p.holding_rail = false
	var t := 0.
	while not o.line and t<60. and e.active:
		var to: Vector3 = o.here()*o.Model.HOOKS[0]-p.global_position
		var way: Vector3 = p.get_parent_node_3d().global_basis.inverse()*to
		var wish := way.normalized()*minf(15.,sqrt(8.*way.length()))
		e.test_thrust = (wish-e.drift).limit_length() if wish.distance_to(e.drift)>.4 else Vector3.ZERO
		if o.hook_near(p.global_position)>=0: e.key(f.boarding,KEY_E)
		await physics_frame
		t += 1./60.
	check(o.line,"Across with the cable and hooked up after %.0f s, %.0f m of cable" % [t,e.cable.length])
	check(await until(func(): return o.docked(),40.)<40. and e.active,"Docked with somebody outside")
	o.undock()
	check(o.docked(),"Nobody is left behind at the port")


func whole():
	await pad()
	f.guide()
	check(await until(func(): return o.docked() or f.rocket.broken,1500.)<1500. and not f.rocket.broken,"The autopilot brought the Courier to the port in %.0f s" % f.duration)
	await ticks(600)
	f.guide()
	check(f.pilot.mode!="","Home: %s" % f.pilot.status)
	check(await until(func(): return f.landings>0 or f.rocket.broken,6000.)<6000. and not f.rocket.broken,"Down again")
	await ticks(120)
	check(f.rocket.touchdown<4.,"Touched down at %.1f m/s" % f.rocket.touchdown)


func run():
	w = root.get_node("Workshop")
	var session := root.get_node("Session")
	session.career = true
	session._own_career = true
	Contracts.reset()
	var only := OS.get_cmdline_user_args()
	for part in ["docking","work","eva"]:
		if only.is_empty() or part in only: await call(part)
	if "flight" in only: await whole()
	print("Failures: ",failures)
	quit(failures)
