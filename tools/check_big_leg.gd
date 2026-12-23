extends SceneTree
## K-9: folds flat, telescopes without gaps, holds a Titan rocket clear of its engine,
## lands harder than the K-4, survives saving, staging rows and snapshots.
const Gear := preload("res://tools/gear_design.gd")
const Leg := preload("res://scripts/parts/titan_leg.gd")
var failures := 0
var w: Node
var Packet: GDScript     # needs the autoloads, so not a preload

func _initialize():
	run.call_deferred()

func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)

func ticks(n: int):
	for i in n: await physics_frame

func bounds(model: Node3D) -> AABB:
	var box := AABB()
	for m: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		var at: Transform3D = model.global_transform.affine_inverse()*m.global_transform
		for v in m.mesh.get_faces():
			box = AABB(at*v,Vector3.ZERO) if box==AABB() else box.expand(at*v)
	return box

func pad():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	await ticks(8)
	return current_scene

## Free fall onto flat ground at `speed`; returns the rocket.
func drop(id: String, speed: float):
	Gear.lander(w,"quad",id!="",false)
	if id=="leg":
		for row in w.layout.duplicate():
			if row.id=="big_leg": w.layout.erase(row)
		# As low as a K-4 goes: its feet still end above the bells.
		for k in 4: Gear.hang(w,"leg",w.layout[1],k,-1.45)
	var f = await pad()
	var b = f.rocket
	b.toggle_legs()
	await ticks(110)
	f._ignite()
	f.throttle_command = 0
	b.throttle = 0
	b.fuel = 900.
	var base: float = -b.stack.hardware.lowest_y()
	b.position.y = base+1.2
	b.incoming = Vector3.DOWN*speed
	b.linear_velocity = Vector3.DOWN*speed
	b.reset_physics_interpolation()
	f.airborne = true
	b.touchdown = 0
	await ticks(240)
	return f

func run():
	w = root.get_node("Workshop")
	Packet = load("res://scripts/net/flight_packet.gd")
	var part: RocketPart = w.CATALOG.big_leg
	var model: Node3D = part.model.instantiate()
	root.add_child(model)
	var rest := {}
	for n in model.get_children(): rest[n.name] = n.transform
	Leg.pose(model,0.)
	check(model.get_children().all(func(n): return n.transform.is_equal_approx(rest[n.name]) or n.transform.origin.distance_to(rest[n.name].origin)<.002 and n.transform.basis.x.dot(rest[n.name].basis.x)>.9999),"The model rests in the folded pose")
	var box := bounds(model)
	print("  folded ",box)
	check(box.end.x<=.302 and box.position.y>=-1.32 and box.end.y<=1.32 and box.size.z<=1.24,"Folds into its own envelope, flat on the hull")
	var gaps := -INF
	var links := 0.
	for i in 101:
		var t := i/100.
		Leg.pose(model,t)
		var hip: Vector3 = Leg.HIP
		var reach := [hip.distance_to(model.get_node("First").position),hip.distance_to(model.get_node("Second").position),hip.distance_to(model.get_node("Ram").position)]
		# Tube tops: 1.45, 1.45 and 1.60 m above their collars; mouths of the tubes around them.
		gaps = maxf(gaps,maxf(reach[0]-1.45-1.60,maxf(reach[1]-1.45-reach[0],reach[2]-1.60-reach[1])))
		for side in ["L","R"]:
			var a: Node3D = model.get_node("Strut"+side+"A")
			var b: Node3D = model.get_node("Strut"+side+"B")
			links = maxf(links,(a.transform*(Vector3.DOWN*Leg._strut)).distance_to(b.transform*(Vector3.DOWN*Leg._strut)))
	check(gaps<-.25,"Slides overlap by %.2f m at the worst moment" % -gaps)
	check(links<.001,"Side struts keep their elbows together (%.4f m)" % links)
	print("  strut length ",Leg._strut)
	# Clearance under every big engine, tank in the middle of its rail.
	for engine in ["quad","aurora"]:
		var h: float = w.CATALOG[engine].height
		var gap: float = -Leg.sole(1.).y-1.5-h
		check(gap>=.35,"%.2f m of air under the %s" % [gap,w.CATALOG[engine].title])
	print("  stance radius %.2f m" % (1.55+.3+Leg.sole(1.).x))
	model.free()
	# Rails.
	Gear.lander(w)
	check(w.valid() and w.groups(w.layout).size()==1,"Four legs and four blocks join the Titan tank")
	var small := {"id":"tank","pos":Vector3.ZERO,"turn":0.,"uid":1}
	var leg := {"id":"big_leg","pos":Vector3(.98,0,0),"turn":0.,"uid":2}
	var fits := func(host): return w.part(host).sockets(host).any(func(s): return w.part(leg).sockets(leg).any(func(p): return RocketPart.compatible(s,p)))
	check(not fits.call(small),"Not on a 1.3 m tank")
	for id in ["wide","titan","lounge","horizon"]:
		check(fits.call({"id":id,"pos":Vector3.ZERO,"turn":0.,"uid":1}),"Fits "+id)
	var saved: String = w.encode()
	check(w.decode(saved) and w.valid() and w.layout.filter(func(r): return r.id=="big_leg").size()==4,"Saved and loaded")
	# Hall.
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	hall.tests = true
	hall.hook_goal = 15.
	await ticks(200)
	check(hall.rig.legs.size()==4,"Four legs in the hall")
	hall.toggle_legs()
	await ticks(100)
	check(hall.rig.legs.all(func(l): return l.value==1.),"They unfold on the hook")
	hall.toggle_legs()
	await ticks(100)
	check(hall.rig.legs.all(func(l): return l.value==0.),"And fold again")
	# Pad.
	var f = await pad()
	var b = f.rocket
	check(is_equal_approx(b.position.y,.02) or b.position.y>0.,"Folded on the pad at %.2f m" % b.position.y)
	b.toggle_legs()
	await ticks(95)
	check(b.stack.hardware.legs[0].value==1.,"Open in 1.5 s")
	var bells: float = b.position.y-.02
	check(bells>=.35,"The pad is %.2f m below the bells" % bells)
	b.freeze = false
	await ticks(180)
	check(not b.broken and b.on_ground and b.basis.y.dot(Vector3.UP)>.999 and absf(b.position.y-.02-bells)<.06,"%.1f t stand on four feet (%.2f m)" % [b.mass/1000.,b.position.y])
	# Snapshot.
	b.set_meta("net_id",1)
	var packet: Array = Packet.encode(f,1.,[b])
	var data: Dictionary = Packet.samples(packet[0],packet[1],packet[2])[1][4]
	check(data.flags&1==1,"Snapshot carries the gear")
	f._ignite()
	await ticks(120)
	check(not b.broken and not b.on_ground,"Lifts off from the open legs")
	b.toggle_legs()
	await ticks(95)
	check(b.stack.hardware.legs[0].value==0. and not b.broken,"Folds in flight")
	# Hard landings.
	for test in [["big_leg",13.,true,true],["big_leg",17.,true,false],["big_leg",21.,false,false],["leg",13.,false,false]]:
		f = await drop(test[0],test[1])
		b = f.rocket
		print("  %s at %.0f m/s: broken %s success %s touchdown %.1f upright %.3f" % [test[0],test[1],b.broken,f.success,b.touchdown,b.basis.y.dot(b.up())])
		check(b.broken!=test[2] and f.success==test[3],"%s at %.0f m/s: %s" % [w.CATALOG[test[0]].title,test[1],"safe landing" if test[3] else "hard landing" if test[2] else "wreck"])
	print("Failures: ",failures)
	quit(int(failures>0))
