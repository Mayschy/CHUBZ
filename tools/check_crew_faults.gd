extends SceneTree
## Causes and effects of the v0.0.40 breakdowns, calming dynamite, the training contract, the crew bonus.
## godot --headless --fixed-fps 60 --script tools/check_crew_faults.gd
const Rail = preload("res://tools/check_crew_chairs.gd")
var bad := 0

func check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ")+text)
	if not ok: bad += 1

func _initialize() -> void:
	run.call_deferred()

func ticks(n: int) -> void:
	for i in n: await physics_frame

## Door, valve, parachute, cables, and a leak that finds the engine.
func more(f, x, b, c) -> void:
	var w = root.get_node("Workshop")
	var uid := {}
	for row in b.stack.entries: uid[String(row.id)] = int(row.uid)
	x.wait = 1e12
	x.strike("door",uid.cargo)
	await ticks(3)
	var bay = f.cargo.bays().filter(func(k): return k.uid()==uid.cargo)[0]
	for k in 60: await process_frame
	check(bay.row.door and bay.open>.2 and not bay.want_open,"The cargo door hangs open: %.2f" % bay.open)
	x.list.clear()
	x._changed()
	for k in 90: await process_frame
	check(bay.open==0.,"and shuts again")
	f.boarding.enter_seat(uid.capsule,"pilot")      # from the chair the engines are locked
	var i := -1
	for k in b.engines: i = k
	var motor: Dictionary = b.stack.entries[i]
	motor.active = true
	f.throttle_command = .8
	await ticks(2)
	x.strike("valve",int(motor.uid))
	await ticks(2)
	b.throttle = .1
	b._burn(1./60)
	check(absf(motor.power-.8*motor.limit/100.)<.01,"A stuck valve keeps %.2f" % motor.power)
	f.throttle_command = 0.
	b.throttle = 0.
	await ticks(60)
	b._burn(1./60)
	check(motor.power>.5,"The cut-off does nothing")
	await ticks(int(x.SHUT.x*60))
	b._burn(1./60)
	check(motor.power==0.,"until the safety valve closes")
	f.throttle_command = .5
	await ticks(2)
	f.pilot.mode = "Brake"
	await ticks(2)
	b.throttle = .4
	b._burn(1./60)
	check(motor.power<.45,"An autopilot that lands is not hindered: %.2f" % motor.power)
	f.pilot.mode = ""
	f.throttle_command = 0.
	b.throttle = 0.
	x.list.clear()
	x._changed()
	check(not motor.has("valve"),"Repaired")
	x.strike("chute_jam",uid.chute)
	await ticks(2)
	b.recovery.chute_state = "Packed"
	f.jobs.key(1,"chute")
	check(b.recovery.chute_state=="Packed" and f.social.hint.begins_with("Parachute jammed"),"P refuses: "+f.social.hint)
	x.list.clear()
	x._changed()
	await ticks(2)
	f.jobs.key(1,"chute")
	check(b.recovery.chute_state=="Armed","Repaired it arms")
	w.lights = true
	x.strike("wiring",uid.capsule)
	await ticks(3)
	check(not w.lights and x.lights_out(1) and not x.blind(),"A cable fire puts out the lights")
	x.list[0].age = x.SHORT+1.
	await ticks(2)
	for k in 90: await process_frame
	check(x.blind() and f.hud.modulate.a<.1,"after a minute the instruments")
	x.list.clear()
	x._changed()
	for k in 90: await process_frame
	check(f.hud.modulate.a>.99,"and back")
	var tank := -1
	for k in b.stack.entries.size():
		if x._tank(k) and x._neighbour(k)>=0: tank = k
	check(tank>=0,"There is a tank beside the engine")
	x.strike("leak",int(b.stack.entries[tank].uid))
	x.list[0].age = x.SPREAD-.1
	await ticks(20)
	check(x.list.size()==2 and x.list[1].kind=="fire","A leak nobody closes sets the engine on fire")
	x.list.clear()
	x._changed()
	x.wait = 0.
	f.boarding.enter_seat(c.uid,"chair")


func run() -> void:
	var s = root.get_node("Session")
	var w = root.get_node("Workshop")
	s._own_career = true
	s.career = true
	Contracts.reset()
	w.decode(FileAccess.get_file_as_string("res://data/hopper.json"))
	Rail.rail(w,1./3.,3.2,3)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	var x = f.faults
	var b = f.rocket
	await ticks(5)
	f.launched = true
	f.airborne = true
	f.world.origin = Vector3i(0,30000,0)
	b.freeze = true
	x.sure = true
	x.wait = 0.
	x.hopping = true
	x.plan.clear()
	f.jobs.set_physics_process(false)
	f.jobs.smooth_g = 6.5
	await ticks(90)
	check(x.list.is_empty(),"6.5 g, what the autopilot does at most: nothing breaks")
	f.jobs.smooth_g = 7.6
	await ticks(60)
	check(x.has("leak",x.list[0].uid) if x.list else false,"A hard pull tears a tank")
	var i: int = x._index(x.list[0].uid)
	var full: float = b.fuel
	await ticks(120)
	check(b.fuel<full and b.fuel>full*.95,"It leaks: %.1f of %.0f kg in 2 s" % [full-b.fuel,full])
	check(x.signs.values()[0].has_node("Plume"),"and it shows")
	await ticks(90)
	check(x.list.size()==1,"One pull, one leak")
	# The jump seat: wrench at the tank, K far from it.
	var c: Dictionary = f.chairs.list[0]
	f.boarding.enter_seat(c.uid,"chair")
	f.chairs._stand(c,b.stack.positions[i].y)
	await ticks(3)
	check(x._find_job().text=="2   Take the wrench" and x._find_job().key==0,"Beside the tank he is told: "+x._find_job().text)
	f.social.request("slot",6)
	check(x._find_job().key==0,"The extinguisher is no wrench")
	f.social.request("slot",1)
	check(x._find_job().get("key")==x.BY_HAND and x._find_job().time==x.HAND,"With the wrench: "+x._find_job().text)
	f.social.test_use = true
	await ticks(60)
	check(x.holding() and x.list[0].fix>.15 and c.work==1,"The held button repairs, the arm works (%.2f)" % x.list[0].fix)
	f.social.test_use = false
	c.closed = true
	check(x._find_job().get("key")==KEY_K and x._find_job().time==x.REMOTE,"With the hood closed only K")
	c.closed = false
	for k in 400:
		if x.list.is_empty(): break
		x._hold(1,x.list[0].uid,"leak",x.HAND)
		await physics_frame
	check(x.list.is_empty() and x.mended==1 and Contracts._own().repairs==1,"Sealed")
	full = b.fuel
	await ticks(60)
	check(b.fuel==full,"No more loss")
	# Heat: an engine on fire.
	f.jobs.smooth_g = 1.
	b.recovery.heat_load = .95
	for k in 90:
		b.recovery.heat_load = .95
		await physics_frame
	check(x.list.size()==1 and x.list[0].kind=="fire","A hot hull sets an engine on fire")
	i = x._index(x.list[0].uid)
	b.stack.entries[i].active = true
	b.throttle = 1.
	b._burn(1./60)
	check(is_equal_approx(b.stack.entries[i].power,.6*b.stack.entries[i].limit/100.),"It pulls with 60%%: %.2f" % b.stack.entries[i].power)
	b.throttle = 0.
	check(x.tool_for("fire")==x.BOTTLE and x.tool_for("wiring")==x.BOTTLE and x.tool_for("door")==x.WRENCH,"Fires want the extinguisher")
	x.list[0].age = x.BURN-.1
	await ticks(20)
	check(x.list.size()==1 and x.list[0].kind=="engine","Nobody came: the engine is out")
	x.list.clear()
	x._changed()
	b.recovery.heat_load = 0.
	await more(f,x,b,c)
	# Legs.
	b.gear_down = true
	b.on_ground = true
	b.touchdown = 9.
	x.guided = 1.
	f.landings += 1
	await ticks(3)
	check(x.list.is_empty(),"The autopilot does not jam them")
	x.guided = 0.
	b.touchdown = 6.5
	f.landings += 1
	await ticks(3)
	x.strain.clear()
	f.landings += 1
	await ticks(3)
	check(x.list.size()==1 and x.list[0].kind=="leg","A hard landing jams the legs")
	b.toggle_legs()
	check(b.gear_down,"and they stay as they are")
	x.list.clear()
	x._changed()
	b.toggle_legs()
	check(not b.gear_down,"Repaired they fold")
	b.on_ground = false
	# Dynamite.
	var bay := {}
	for row in b.stack.entries:
		if row.id=="cargo": bay = row
	Cargo.set_slot(bay,0,"dynamite")
	Cargo.set_condition(bay,0,.5)
	f.jobs.smooth_g = 1.
	check(x.nervous().size()==1,"Dynamite at half its nerve wants company")
	c.closed = true
	check(x._find_job().get("kind")=="dynamite" and x._find_job().key==KEY_K,"K calms it from a seat")
	c.closed = false
	f.chairs._stand(c,b.stack.positions[x._index(int(bay.uid))].y)
	f.chairs._publish(c)
	if x._gap(x.nervous()[0],f.chairs.belt(c))<x.ARM:
		f.social.request("slot",1)
		check(x._find_job().text=="1   Hands free, please","Dynamite and a wrench: "+x._find_job().text)
		f.social.request("slot",0)
		check(x._find_job().key==x.BY_HAND,x._find_job().text)
	f.cargo.care.set_physics_process(false)
	for k in 60:
		x._hold(1,int(bay.uid),"dynamite",x.HAND)
		await physics_frame
	var quick: float = Cargo.conditions(bay)[0]-.5
	Cargo.set_condition(bay,0,.5)
	for k in 60:
		x._hold(1,int(bay.uid),"dynamite",x.REMOTE)
		await physics_frame
	var slow: float = Cargo.conditions(bay)[0]-.5
	check(quick>.17 and absf(quick/slow-3.)<.25,"By hand three times faster: %.2f and %.2f in a second" % [quick,slow])
	Cargo.set_slot(bay,0,"")
	# Wings in the wind.
	check(x._wind(b)<x.WIND,"Standing still there is no wind")
	# The training contract.
	Contracts._own().rep = {"office":20}
	Contracts._own().done = {"office_ground":1,"office_ten":1}
	check(Contracts.accept(&"office_crew")=="","Minor leak is on offer")
	x.hopping = false
	f.airborne = false
	await ticks(2)
	f.airborne = true
	x.wait = 1e12
	await ticks(3)
	check(x.list.size()==1 and x.list[0].kind=="leak","The contract brings its own leak, always %s %s %s %s" % [x.list,x.drilled,x._any_tank(),f.airborne])
	x.mended = 0
	f.jobs.run.top = 11000.
	f.jobs.run.touch = 2.
	f.jobs.rested = 2.
	f.landings = 1
	check(not f.jobs._flown(&"office_crew"),"Not done with a leaking tank")
	x.mended = 1
	check(f.jobs._flown(&"office_crew"),"Done once it was repaired")
	var money: int = Career.money()
	Contracts.complete(["A","B"],1.,1)
	check(Career.money()-money==1430 and Career.rep(&"office")==30,"A friend aboard: 10%% more pay, 25%% more reputation (%d, %d)" % [Career.money()-money,Career.rep(&"office")])
	Contracts.reset()
	s._own_career = false
	s.career = false
	print("Failures: ",bad)
	quit(bad)
