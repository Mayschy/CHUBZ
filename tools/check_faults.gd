extends SceneTree
## Career breakdowns: nothing in creative; engine, lights and a solar wing in career, and every way to repair them.
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)

## One turn of bad luck, right now.
func turn(x, phase := "coast"):
	x.made = 0
	x.peace = 0.
	x.hop = 100.
	x.coasted = 1.
	x.list.clear()
	x.plan = [{"phase":phase,"at":0.}]
	x._roll(1.)

func ticks(n: int):
	for i in n: await physics_frame

func run():
	var s = root.get_node("Session")
	var w = root.get_node("Workshop")
	s.set_career(false)
	s.career = true
	Contracts.reset()        # both books start empty
	s.career = false
	Contracts.reset()
	check(w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json")),"Kryos Express loads")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	var x = f.faults
	var b = f.rocket
	await ticks(4)
	# Orbit above the air, wings out, nothing burning.
	f.launched = true
	f.stage = 2
	for row in b.stack.entries:
		row.active = row.id=="aurora"
	f.world.origin = Vector3i(0,110000,0)
	b.freeze = true
	b.bus.opened = true
	b.bus.extension = 1.
	b.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+110000.))
	f.airborne = true
	for i in 60: turn(x)
	check(x.list.is_empty(),"Creative: nothing breaks")
	s.set_career(true)
	check(Contracts.book()==Contracts.CAREER,"Career keeps its own book")
	f.boarding.enter_seat(8,"passenger")
	check(x._manned(8),"Horizon is manned")
	check(x.calm(),"Coasting on an orbit is a quiet moment")
	var kinds := {}
	var twice := false
	for i in 250:
		var before: String = x.last
		turn(x)
		for row in x.list:
			kinds[row.kind] = true
			twice = twice or row.kind==before
	check(["engine","lights","solar","fire","leak","wiring"].all(func(k): return kinds.has(k)),"All kinds of the long coast turn up "+str(kinds.keys()))
	check(not twice,"Never the same kind twice in a row")
	b.throttle = 1.
	var hit := false
	var stuck := false
	b.linear_velocity += Vector3.UP*200.
	f.world.origin = Vector3i(0,20000,0)
	for i in 80:
		turn(x,"climb")
		hit = hit or x.list.any(func(r): return r.kind=="engine")
		stuck = stuck or x.list.any(func(r): return r.kind=="valve")
	check(not hit and stuck,"A burning engine never fails, but its valve may stick")
	b.linear_velocity -= Vector3.UP*200.
	f.world.origin = Vector3i(0,110000,0)
	# How often: alone one or two turns on a hop, never before 45 s, never in a landing burn.
	var few := 9
	var many := 0
	var sum := 0
	for i in 400:
		x._deal()
		few = mini(few,x.plan.size())
		many = maxi(many,x.plan.size())
		sum += x.plan.size()
	check(few==1 and many<=3 and sum>520 and sum<720,"Alone %.2f turns a flight (%d..%d)"%[sum/400.,few,many])
	x.hop = 30.
	check(x.phase()=="","Peace in the first 45 s")
	x.hop = 100.
	b.throttle = 0.
	check(x.phase()=="coast","Coasting")
	b.linear_velocity += Vector3.DOWN*300.
	b.throttle = 1.
	check(x.phase()=="","Peace in a landing burn")
	b.throttle = 0.
	f.pilot.mode = "Brake"
	check(x.phase()=="","and while the autopilot brakes")
	f.pilot.mode = ""
	b.linear_velocity -= Vector3.DOWN*300.
	# A hundredfold time warp does not jump over the turn in space.
	x.list.clear()
	x.made = 0
	x.plan = [{"phase":"coast","at":.5}]
	x.coasted = 0.
	x.peace = 0.
	for i in 600:
		if x.list.is_empty(): x._roll(1.6667)
	check(x.list.size()==1 and x.coasted>150.,"One comes in time warp too, after %.0f s"%x.coasted)
	b.throttle = 0.
	x.list.clear()
	x._changed()
	# Engine.
	var uid := {}
	for row in b.stack.entries: uid[row.id] = int(row.uid)
	x.wait = 1e9
	x.strike("engine",uid.aurora)
	check(x.engine_out() and b.stack.entries[x._index(uid.aurora)].fault,"Engine out")
	b.throttle = 1.
	b._burn(1./60)
	check(b.stack.entries[x._index(uid.aurora)].power==0. and b.bus.draw==0.,"No thrust and no power drawn")
	f.pilot.mode = "Departure window"
	f.pilot.step(f)
	check(f.pilot.mode=="Departure window" and f.pilot.status=="Engine offline","The autopilot waits on its orbit")
	f.pilot.mode = ""
	await ticks(2)
	check(x.job.get("key")==KEY_K and x.job.time==x.REMOTE,"From the seat: the slow repair")
	check(is_equal_approx(x.REMOTE,x.HAND*3.),"Three times slower than by hand: %.0f and %.0f s" % [x.REMOTE,x.HAND])
	for i in int(x.REMOTE*60)+20:
		x._hold(1,uid.aurora,"engine",x.REMOTE)
		await physics_frame
	check(x.list.is_empty() and not x.engine_out() and Contracts._own().repairs==1,"K brings it back and the book counts it")
	b.throttle = 1.
	b._burn(1./60)
	check(b.stack.entries[x._index(uid.aurora)].power>0.,"Thrust again")
	b.throttle = 0.
	# Solar wing: half the power, not all of it.
	var full: float = b.bus.rating()
	f.warp._switch(4,"")
	check(f.warp.factor==4,"Warp x4")
	x.strike("solar",int(b.bus.panels[0].uid))
	check(f.warp.factor==1,"A breakdown ends the warp")
	check(is_equal_approx(b.bus.rating(),full*.5),"One dead wing halves the charge")
	# By hand: progress while held, and it slips when let go.
	x._hold(1,x.list[0].uid,"solar",x.HAND)
	await ticks(20)
	var some: float = x.list[0].fix
	await ticks(90)
	check(some>.05 and x.list[0].fix<some+.2,"Letting go loses the thread")
	for i in 330:
		if x.list.is_empty(): break
		x._hold(1,x.list[0].uid,"solar",x.HAND)
		await physics_frame
	check(x.list.is_empty() and is_equal_approx(b.bus.rating(),full),"Repaired by hand in seconds")
	# Lights: the fuse box can be reached by somebody floating in the cabin.
	f.cabin.change(1,true)
	check(f.cabin.walking() and f.cockpit.kind=="horizon","Floating in the Horizon")
	x.strike("lights",8)
	await ticks(80)
	check(x.lights_out(8) and x.lights_out(8|RocketStack.OPPOSITE),"Both seats sit in the dark")
	for i in 70: await process_frame
	var lamps: Array = f.cockpit.interior.get_children().filter(func(n): return n is OmniLight3D and n.has_meta("energy"))
	check(lamps.size()==4 and lamps.all(func(n): return n.light_energy<.02) and f.cockpit.emergency.light_energy>.05,"Lamps out, emergency light on")
	var body = f.cabin.walkers[1].body
	var free := false
	for r in [.95,.85,.75,.65,.55]:
		var dir: Vector2 = Vector2(x.FUSE.x,x.FUSE.z).normalized()*r
		body.position = Vector3(dir.x,x.FUSE.y-.45,dir.y)
		f.cabin.poses[1][0] = body.position
		if not body.test_move(body.global_transform,Vector3.ZERO):
			free = true
			break
	check(free and (body.position+Vector3.UP*.45).distance_to(x.FUSE)<x.FUSE_REACH,"There is room in front of the fuse box")
	var job: Dictionary = x._find_job()
	check(job.get("key")==0 and job.text=="2   Take the wrench","Empty hands: "+job.get("text",""))
	f.social.state.crew[1].slot = 1
	job = x._find_job()
	check(job.get("key")==x.BY_HAND and job.text=="Hold LMB   Replace the fuse","With the wrench: "+job.text)
	for i in 330:
		if x.list.is_empty(): break
		x._hold(1,8,"lights",x.HAND)
		await physics_frame
	for i in 90: await process_frame
	check(x.list.is_empty() and lamps.all(func(n): return n.light_energy>.05) and f.cockpit.emergency.light_energy<.01,"Light again")
	f.cabin.change(1,false)
	# Guests mirror the list.
	x.receive_state([["engine",uid.aurora,.4]])
	check(x.list.size()==1 and x.list[0].fix==.4 and x.engine_out(),"A guest shows the host's list")
	x.receive_state([])
	check(x.list.is_empty() and not x.engine_out(),"And clears it")
	s.set_career(false)
	Contracts.reset()
	print("Failures: ",failures)
	quit(failures)
