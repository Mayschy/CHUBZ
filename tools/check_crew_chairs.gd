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
	check(f.boarding.boardable().any(func(h): return h.kind=="chair"),"also for whoever flies alone")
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
	for row in f.rocket.stack.entries:         # alone nobody stages from a chair, so cut it directly
		if row.id=="wide_ring" or row.id=="ring":
			f.staging.separate([row.uid])
			break
	for i in 20: await physics_frame
	check(f.boarding.seat_body()!=f.rocket and f.chairs._find(c) and c.body==f.boarding.seat_body(),"The dropped stage takes the chair along")
	for i in 5: await process_frame
	check(c.chair.visible and c.chair.global_position.distance_to(c.body.global_position)<30. and f.chairs.active,"and he sits in it, looking on")
	await alone()
	print("Failures: ",bad)
	quit(bad)


func tap(code: Key) -> void:
	for down in [true,false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = down
		root.push_input(e)
	for i in 3: await physics_frame


## Flying alone: on the pad, collision, out of the cockpit and back, the cable.
func alone() -> void:
	var f = await fly(1./3.,3.2,3)
	var s = f.chairs
	var b = f.boarding
	var c: Dictionary = s.list[0]
	var bare: Dictionary = {}
	for row in f.rocket.stack.entries:
		if row.id=="crew_rail": bare[int(row.uid)] = f.rocket.stack.load_of(f.rocket.stack.entries.find(row))
	check(bare[c.uid]==57. and bare.values().count(0.)==2,"The chair weighs on its first section only")
	check(root.get_node("Workshop").matches_file("res://data/hopper.json"),"With rails it is still the Hopper")
	check(f.hopper,"and the autopilot takes it")
	b.disembark()
	for i in 10: await physics_frame
	var p = b.player
	p.position = s.step_off(c)
	for i in 30: await physics_frame
	check(p.is_on_floor() and p.global_position.y<1.2,"On the ground beside the chair, %.2f m" % p.global_position.y)
	check(c.wall.collision_layer==32 and f.rocket.collision_mask&32==0 and p.collision_mask&32,"The arm is there for him, not for the rocket")
	# He walks into the seat.
	var seat: Transform3D = c.wall.seat.global_transform
	var foot: float = p.global_position.y
	c.y = 0.
	for i in 3: await physics_frame
	s._stand(c,f.rocket.stack.positions[c.index].y+c.y)
	seat = c.wall.seat.global_transform
	var level: float = seat.origin.y-.45
	var query := PhysicsShapeQueryParameters3D.new()
	var body := CapsuleShape3D.new()
	body.radius = .21
	body.height = .87
	query.shape = body
	query.collision_mask = 32
	query.transform = Transform3D(Basis(),seat.origin)
	check(not f.get_world_3d().direct_space_state.intersect_shape(query).is_empty(),"The seat is solid")
	# The arm swings into him: he is pushed along, slowly, on the ground.
	c.section = c.sections[0]
	c.index = -1
	s._find(c)
	c.y = -.95+s.END
	for i in 3: await physics_frame
	seat = c.wall.seat.global_transform
	var under: float = seat.origin.y-c.wall.TALL*.5
	# A floor at the height of the seat, as on a slope or a station deck.
	var deck := StaticBody3D.new()
	deck.collision_layer = 16
	var plate := CollisionShape3D.new()
	plate.shape = BoxShape3D.new()
	plate.shape.size = Vector3(30,.2,30)
	deck.add_child(plate)
	f.add_child(deck)
	deck.global_position = Vector3(0,under-.15,0)
	foot = under-.05
	var fast := 0.
	var high := 0.
	var from: Vector3 = p.global_position
	if true:
		var side := Basis(Vector3.UP,.75)
		var axis: Vector3 = f.rocket.global_position
		p.global_position = Vector3(axis.x,foot,axis.z)+side*Vector3(seat.origin.x-axis.x,0,seat.origin.z-axis.z)
		from = p.global_position
		for i in 5: await physics_frame
		for i in 90:
			var was: Vector3 = p.global_position
			c.angle = minf(1.3,c.angle+s.SWING/60.)
			await physics_frame
			fast = maxf(fast,(p.global_position-was).length()*60.)
			high = maxf(high,absf(p.global_position.y-foot))
		check(p.global_position.distance_to(from)>.4 and fast<4. and high<.35,"The arm shoves him aside: %.2f m, at most %.1f m/s, %.2f m up" % [p.global_position.distance_to(from),fast,high])
	print("push ",p.global_position.distance_to(from)," ",fast," ",high)
	c.angle = 0.
	for i in 3: await physics_frame
	# Under the seat nothing comes down.
	seat = c.wall.seat.global_transform
	c.y = .5
	for i in 3: await physics_frame
	p.global_position = Vector3(c.wall.seat.global_position.x,foot,c.wall.seat.global_position.z)
	p.velocity = Vector3.ZERO
	var before: float = c.y
	s.test_drive = Vector2(0,-1)
	for i in 120: s.drive(c,Vector2(0,-1),1./60)
	check(c.y>before-1. and s.stopped!="" and p.global_position.y>foot-.05,"The seat stops above his head: %s, %.2f of %.2f m" % [s.stopped,c.y,before])
	s.test_drive = null
	deck.free()
	# F at the rail, E into the cockpit.
	c.y = -.95+s.END
	p.position = s.step_off(c)
	for i in 5: await physics_frame
	check(b.near_seat().get("kind","")=="chair","In reach of the jump seat")
	b.board()
	for i in 3: await physics_frame
	check(b.seat=="chair" and s.active and s.pilot_out(),"F: the lone pilot sits in it")
	f.launch_or_stage()
	check(not f.ignite_wait.running(),"Nobody starts the engines from there")
	await tap(KEY_E)
	check(b.seat=="pilot" and not s.pilot_out(),"E: into the cockpit")
	# In flight.
	f.launched = true
	f.airborne = true
	f.faults.wait = 1e12
	f.world.origin = Vector3i(0,90000,0)
	f.rocket.freeze = false
	f.rocket.linear_velocity = Vector3.UP*600.
	f.throttle_command = .5
	for i in 5: await physics_frame
	check(s.pilot_way()<0,"Engines on: he stays inside")
	f.throttle_command = 0.
	for i in 40: await physics_frame
	f.pilot.mode = "Coast"
	check(s.pilot_way()==c.uid,"Engines off: the way is open")
	await tap(KEY_E)
	check(b.seat=="pilot","E only rolls the ship")
	await tap(KEY_U)
	check(b.seat=="chair" and s.pilot_out() and f.eva_busy(),"U: out in the chair")
	f.throttle_command = 1.
	f.guide()
	var stage: int = f.stage
	f.launch_or_stage()
	for i in 3: await physics_frame
	check(f.rocket.throttle==0. and f.pilot.mode=="" and f.stage==stage,"Engines, staging, autopilot are locked")
	await tap(KEY_U)
	check(b.seat=="pilot" and f.pilot.mode!="","U: back, the autopilot goes on (%s)" % f.pilot.mode)
	f.pilot.mode = ""
	await tap(KEY_U)
	s.test_heat = 150.
	for i in 5: await physics_frame
	check(b.seat=="pilot","Heat brings him in")
	s.test_heat = -1.
	c.closed = false
	c.hood = 0.
	for i in 3: await physics_frame
	# The cable.
	await tap(KEY_U)
	f.rocket.angular_velocity = Vector3.ZERO
	for i in 3: await physics_frame
	check(b.exit_state()[0]=="ok","F lets go of the chair: %s" % [b.exit_state()])
	b.disembark()
	for i in 5: await physics_frame
	check(b.eva.active and b.eva.home_kind=="chair" and s.sitter(c)==0 and s.pilot_out() or b.eva.active and f.eva_busy(),"On the cable, the seat is empty")
	b.eva.grip(b.player)
	b.eva.key(b,KEY_E)
	b.player.position += Vector3(0,0,2.)
	for i in 5: await physics_frame
	check(b.eva.cable.length>1. and not b.eva.near(b.player),"Floating off: %.1f m of cable" % b.eva.cable.length)
	b.player.position = b.eva.REST
	b.eva.key(b,KEY_F)
	for i in 3: await physics_frame
	check(b.seat=="chair" and s.active,"F: in the chair again")
	# Out of the hatch, in by the chair.
	await tap(KEY_E)
	b.disembark()
	for i in 5: await physics_frame
	if b.eva.active:
		b.eva.key(b,KEY_E)
		b.player.global_position = s.belt(c)+b.eva.outward(b.eva.hatch(b,c.uid))*.7-b.player.global_basis*b.eva.BELT*2.
		check(b.eva_door().get("kind","")=="chair","Near the chair F takes it")
		b.eva.key(b,KEY_F)
		for i in 3: await physics_frame
		check(b.seat=="chair","From the cable into the chair")
	else: check(false,"EVA from the cockpit")
	f.world.origin = Vector3i(0,1000,0)
	f.rocket.linear_velocity = Vector3.DOWN*50.
	for i in 4: await physics_frame
	check(b.seat=="pilot","Low and falling: back in the cockpit by itself")
