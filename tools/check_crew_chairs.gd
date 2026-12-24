extends SceneTree
## The jump seat in flight on one machine: seats, travel, obstacles, staging, hood, first person.
## godot --headless --fixed-fps 60 --script tools/check_crew_chairs.gd

const Seats = preload("res://scripts/flight/seats.gd")
var bad := 0

func check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ")+text)
	if not ok: bad += 1

func _initialize() -> void:
	run.call_deferred()

## Adds a column of rail sections to the loaded rocket, on the side `turn`, from `low` up as far as it goes.
static func rail(w: Node, turn: float, low: float, most := 20) -> int:
	var core := {}
	for row in w.layout:
		if row.id in ["wide","tank"] and Vector2(row.pos.x,row.pos.z).length()<.01 and (core.is_empty() or row.pos.y<core.pos.y): core = row
	if core.is_empty(): return 0
	var out: float = w.CATALOG[core.id].radius+.085
	var made := 0
	for i in most:
		var at := Vector3(out,0,0).rotated(Vector3.UP,turn*PI/2)+Vector3.UP*(low+1.9*i)
		var row: Dictionary = w.item("crew_rail",at)
		row.turn = turn
		if w.layout.any(func(o): return w.overlap(o,row)): break
		w.layout.append(row)
		made += 1
	if w.has_method("connect_all"): w.connect_all()
	return made

func fly(turn: float, low: float, count: int, file := "res://data/hopper.json"):
	var w = root.get_node("Workshop")
	w.decode(FileAccess.get_file_as_string(file))
	var made := rail(w,turn,low,count)
	print("rails ",made," valid ",w.valid())
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	for j in 10: await physics_frame
	return current_scene

func ride(f, c, wish: Vector2, seconds: float) -> void:
	f.chairs.test_drive = wish
	for i in int(seconds*60): await physics_frame
	f.chairs.test_drive = Vector2.ZERO
	for i in 40: await physics_frame

func run() -> void:
	root.get_node("Session").career = false
	root.get_node("Session")._own_career = false
	var w = root.get_node("Workshop")
	w.decode(FileAccess.get_file_as_string("res://data/hopper.json"))
	for row in w.layout: print(row.id," ",row.pos," ",row.turn)
	var f = await fly(1./3.,3.2,3)
	var s = f.chairs
	check(s.list.size()==1 and s.list[0].sections.size()==3,"One chair on three sections")
	var c: Dictionary = s.list[0]
	check(absf(c.radius-f.rocket.stack.parts[c.index].radius)>.1,"Hull radius %.2f" % c.radius)
	check(not f.boarding.hatches().filter(func(h): return h.kind=="chair").is_empty(),"It is a seat")
	check(f.boarding.boardable().filter(func(h): return h.kind=="chair").is_empty(),"nobody boards it in Solo")
	# Sit down anyway, as the net would.
	f.boarding.enter_seat(c.uid,"chair")
	await process_frame
	await process_frame
	check(s.active and s.camera.is_current(),"First person from the chair")
	var low: float = f.rocket.stack.positions[c.index].y+c.y
	await ride(f,c,Vector2(0,1),6.)
	var high: float = f.rocket.stack.positions[c.index].y+c.y
	check(absf(high-low-(3*1.9-2*s.END))<.02 and c.section==c.sections[2],"Along the whole rail: %.2f m" % (high-low))
	await ride(f,c,Vector2(1,0),5.)
	var right: float = c.angle
	await ride(f,c,Vector2(-1,0),9.)
	print("angles %.2f %.2f %s" % [right,c.angle,s.stopped])
	check(right>1. and c.angle<-1.,"Around the hull on both sides")
	check(s.sitter(c)==root.get_node("Session").me() and c.person!=null,"His suit is drawn")
	var eye: Vector3 = s.camera.global_position
	var ahead: Vector3 = -s.camera.global_basis.z
	var axis: Vector3 = f.rocket.global_position+f.rocket.global_basis.y*high
	check(ahead.dot((axis-eye).normalized())>.8,"He looks at the hull")
	# Down again at that angle: legs and fins are not run through.
	await ride(f,c,Vector2(0,-1),7.)
	var h: float = f.rocket.stack.positions[c.index].y+c.y
	var room: Array = s._room(c,h,c.angle,s._walls(c))
	check(c.angle>=room[0]-.001 and c.angle<=room[1]+.001,"The arm is free at %.2f m, %.2f rad" % [h,c.angle])
	# The hood.
	check(not c.closed,"Open in the cold")
	# A first person view never survives the exit.
	s.toggle()
	check(not s.active and f.camera.is_current(),"I: the camera outside")
	s.toggle()
	check(s.active,"and back")
	f.boarding.disembark()
	await process_frame
	check(f.boarding.outside and not s.active,"F on the pad: on foot")
	check(f.boarding.levels.size()<=1 or not f.boarding.levels.has(c.uid),"The lift does not stop at chairs")
	# On the first stage of the Orbiter: he goes away with it.
	f = await fly(1./3.,3.4,2,"res://data/orbiter.json")
	c = f.chairs.list[0]
	f.boarding.enter_seat(c.uid,"chair")
	await physics_frame
	check(f.boarding.seat_body()==f.rocket,"In the chair on the first stage")
	f.world.origin = Vector3i(0,30000,0)
	f.launched = true
	f.airborne = true
	f.rocket.freeze = false
	var stay = f.rocket
	for k in 3:
		f.staging.ignite()
		for i in 20: await physics_frame
		if f.detached.any(func(d): return is_instance_valid(d) and d==f.boarding.seat_body()): break
	check(f.boarding.seat_body()!=f.rocket and f.chairs._find(c) and c.body==f.boarding.seat_body(),"The dropped stage takes the chair along")
	for i in 5: await process_frame
	check(c.chair.visible and c.chair.global_position.distance_to(c.body.global_position)<30. and f.chairs.active,"and he sits in it, looking on")
	print("Failures: ",bad)
	quit(bad)
