extends SceneTree
## Latch, the docking officer of Halfway Station: the client in every list, the figure behind the
## glass, remarks on the radio, E from a seat and from the cable, contracts at the port.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_latch.gd

const Lines := preload("res://scripts/people/lines.gd")
const Deals := preload("res://scripts/people/deals.gd")
const ID := &"halfway"
var failures := 0
var f
var o
var ppl
var w: Node
var Route                    # loaded late: they need the autoloads
var Board


func _initialize() -> void: run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func ticks(n: int) -> void:
	for i in n: await physics_frame


func until(what: Callable, seconds: float) -> bool:
	for i in int(seconds*60):
		if what.call(): return true
		await physics_frame
	return false


func key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		await ticks(2)


func run() -> void:
	w = root.get_node("Workshop")
	Route = load("res://scripts/ui/route_picture.gd")
	Board = load("res://scripts/career_board.gd")
	root.get_node("Session").career = true
	Contracts.reset()
	lists()
	await board()
	await dock()
	await seat()
	await cable()
	await gone()
	Contracts.reset()
	print("Failures: ",failures)
	quit(1 if failures else 0)


func lists() -> void:
	var who: Dictionary = Career.CLIENTS[ID]
	check(who.name=="Latch" and Career.CLIENTS.size()==7,"%s, %s, %s" % [who.name,who.role,who.place])
	for moment in ["pull","line","hard","leave","idle","landed","first","waiting","nothing"]:
		check(Lines.pick(ID,moment)!="","%s: \"%s\"" % [moment,Lines.pick(ID,moment)])
	check(not Deals.gives(ID) and Deals.gives(&"kettle") and Deals.upcoming(ID).is_empty(),"No parts to give yet")
	check(Board.next_level(ID).contains("later"),Board.next_level(ID))
	for c in CareerJobs.of(ID)+[CareerJobs.find(&"office_dock")]:
		check(Route.up_there(c) and Route.distance(c)==Route.ORBIT and Route.summary(c)!="","%s: %s" % [c.title,Route.summary(c)])
	check(not Route.up_there(CareerJobs.find(&"kettle_tea")),"Tea still goes to Kettle Flats")


func board() -> void:
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	await ticks(20)
	var list = Board.new()
	list.hint = Label.new()
	root.add_child(list)
	list.refresh()
	check(list.list.get_child_count()>=7,"Seven clients on the terminal")
	list.pick(&"halfway_first")
	check(list.title.text.contains("Latch") and list.perk.text.contains("later"),"%s / %s" % [list.title.text,list.state.text])
	list.hint.free()
	list.free()


## The Courier's upper stage in orbit with its port `at` from the station's, moving at `speed`.
func dock() -> void:
	check(w.decode(FileAccess.get_file_as_string("res://data/courier.json")) and w.valid(),"The Courier")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	o = f.orbital
	ppl = f.people
	f.faults.wait = 1e12
	await ticks(5)
	check(not ppl.crew.has(ID) and ppl.addressed()!=ID,"Nobody at the window while the ship is on the pad")
	f.launched = true
	f.airborne = true
	f.stage = 2
	f.rocket.freeze = false
	o.met = true
	o.phase = 1.-o.rate()*o.clock
	var c: PackedFloat64Array = o.coords(o.clock)
	f.world.origin = Vector3i(int(c[0]),int(c[1]-Terrain.RADIUS),int(c[2]))
	if f.stage<3: f._ignite()
	await ticks(4)
	for d in f.detached: d.queue_free()
	f.detached.clear()
	put(Vector3(0,-240,0),Vector3(0,20,0))
	await ticks(40)
	check(ppl.crew.has(ID) and ppl.latch.figure().is_visible_in_tree(),"Latch is there from %.0f m" % o.gap())
	ppl.caption_left = 0.
	check(await until(func(): return o.state==o.PULLED,10.),"Caught")
	await ticks(3)
	check(ppl.caption.visible and ppl.caption_text.text in Lines.SAY[ID].pull,"On the radio: \"%s\"" % ppl.caption_text.text)
	check(ppl.addressed()!=ID,"No talk while the ship is being pulled in")
	o.take_line(0)
	await ticks(3)
	check(ppl.caption_text.text in Lines.SAY[ID].line,"About the line: \"%s\"" % ppl.caption_text.text)
	check(await until(func(): return o.docked(),60.),"Docked")
	await ticks(3)
	check(ppl.caption_text.text in Lines.SAY[ID].hard and ppl.latch.figure().waving>0.,"Came in at 20 m/s: \"%s\"" % ppl.caption_text.text)


func put(at: Vector3, speed: Vector3) -> void:
	var b = f.rocket
	f.throttle_command = 0.
	b.throttle = 0.
	var frame: Transform3D = o.frame(o.clock)
	b.global_transform = frame*Transform3D(Basis(),at-o.face(b))
	b.linear_velocity = o.velocity(o.clock)+frame.basis*speed
	b.angular_velocity = Vector3.ZERO
	b.reset_physics_interpolation()


func seat() -> void:
	await ticks(60)
	check(ppl.addressed()==ID and ppl.hint.visible and ppl.hint_text.text.contains("LATCH"),"In the seat: %s" % ppl.hint_text.text)
	await key(KEY_E)
	check(ppl.talk.client==ID and ppl.talk.line.text in Lines.SAY[ID].hard,"E opens the window: \"%s\"" % ppl.talk.line.text)
	check(f.boarding.seat=="pilot" and f.rocket.stack.entries.any(func(r): return r.id=="crew_rail"),"The jump seat of the Courier did not take the key")
	check(ppl.talk.next_line.text=="Parts: later.",ppl.talk.next_line.text)
	check(ppl.talk.offers.size()>=2 and ppl.talk.offers.all(func(c): return c.client_id==ID),"%d offers" % ppl.talk.offers.size())
	await ticks(30)
	check(ppl.talk.client==ID and o.docked() and f.hands_off,"Stays open, the flight keys do nothing")
	Contracts.visit(ID)
	ppl.talk.choose(0)
	ppl.talk.accept()
	check(Contracts.active() and Contracts.current().client_id==ID,"%s is taken at the port" % Contracts.current().get("title"))
	await key(KEY_ESCAPE)
	check(ppl.talk.client==&"" and root.get_node("Navigation").page=="","Esc closes only the window")
	await ticks(5)
	check(not f.hands_off,"The keys fly again")
	check(ppl.greeting(ID)=="waiting" and ppl.latch.waiting(),"Asks for it from now on")
	ppl.latch.quiet = 1e3
	seed(1)
	await ticks(3)
	check(ppl.latch.quiet<1.,"A remark now and then")
	await ticks(40)
	# Done: the same way as on the ground.
	Contracts.complete([],1.,0)
	await ticks(40)
	check(ppl.fresh.has(ID) and ppl.latch.figure().cheering>0. ,"A finished contract is noticed")
	ppl.talk.open(ID)
	check(ppl.talk.news.visible and ppl.talk.news_text.text.contains("DONE"),ppl.talk.news_text.text)
	ppl.talk.close()
	Contracts.decline()
	root.get_node("Session").career = false
	check(ppl.addressed()==ID,"Creative: somebody to talk to as well")
	ppl.talk.open(ID)
	check(ppl.talk.line.text!="" and ppl.talk.offers.is_empty(),"\"%s\"" % ppl.talk.line.text)
	ppl.talk.close()
	root.get_node("Session").career = true
	f.chart.visible = true
	check(ppl.addressed()!=ID,"Not through the map")
	f.chart.visible = false


func cable() -> void:
	var b = f.boarding
	b.eva.start(b,b.seat_uid)
	await ticks(20)
	check(b.eva.active and ppl.addressed()!=ID,"On the handrail E belongs to the rail")
	b.eva.held = false
	b.player.holding_rail = false
	b.eva.drift = Vector3.ZERO
	var ship: RocketBody = f.rocket
	var spot: Vector3 = ship.to_global(o.face(ship))+o.global_basis*(o.Model.WINDOW+o.Model.GAZE*2.2)
	b.player.global_position = spot
	b.player.reset_physics_interpolation()
	await ticks(2)
	check(ppl.latch.window()<6.5 and ppl.addressed()==ID,"On the cable, %.1f m from the glass" % ppl.latch.window())
	await key(KEY_E)
	check(ppl.talk.client==ID and not b.player.active,"E talks through the glass (%s, %s)" % [ppl.talk.client,b.player.active])
	ppl.talk.close()
	check(b.player.active,"And lets go again")
	b.eva.finish(b)
	await ticks(5)


func gone() -> void:
	ppl.talk.open(ID)
	o.undock()
	await ticks(5)
	check(o.state==o.LEAVING and ppl.talk.client==&"","Letting go ends the talk")
	check(ppl.caption_text.text in Lines.SAY[ID].leave,"\"%s\"" % ppl.caption_text.text)
	await until(func(): return o.state==o.FREE,60.)
	put(Vector3(0,-900,0),Vector3.ZERO)
	await ticks(40)
	check(not ppl.crew.has(ID) and is_instance_valid(ppl.latch.figure()),"Out of earshot at 900 m, still at the window")
