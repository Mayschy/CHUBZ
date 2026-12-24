extends SceneTree
## T lays a part on its side in 90 degree steps: carrying, snapping, saves and flight.
var failures := 0
var shop: Node

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ", label)
	if not ok: failures += 1

func ticks(n: int):
	for i in n: await physics_frame

func press(hall, key):
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	hall._input(event)

func near(a: Vector3, b: Vector3, slack := .002) -> bool:
	return a.distance_to(b)<slack

func lying(id: String, core: Vector3, dir: float, tilt: int, out: float) -> Dictionary:
	var row: Dictionary = shop.item(id,core+Vector3.RIGHT.rotated(Vector3.UP,dir)*out,fposmod(dir/(PI/2)+1.,4.))
	row.tilt = tilt
	return row

func run():
	shop = root.get_node("Workshop")
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	hall.tests = true
	await ticks(30)
	var part = hall.spawn_part("tank",Vector3(.32,0,18))
	await ticks(5)
	hall.click()
	check(hall.carried==part,"Picked the tank")
	var seen := []
	for k in 4:
		press(hall,KEY_T)
		await ticks(12)
		check(hall.toss>0 and part.get_child(0).position.y>.4,"T tosses it (%d)"%k)
		await ticks(43)
		seen.append(part.get_child(0).basis.y.normalized())
		check(part.get_child(1).basis.y.dot(seen[k])>.999,"The collider lies with the model (%d)"%k)
	check(near(seen[0],Vector3.BACK) and near(seen[1],Vector3.DOWN) and near(seen[2],Vector3.FORWARD) and near(seen[3],Vector3.UP),"90, 180, 270, 0: %s"%[seen])
	press(hall,KEY_T)
	await ticks(55)
	var yaw: float = part.get_meta("turn")
	press(hall,KEY_R)
	await ticks(55)
	check(part.get_meta("roll")==1 and part.get_meta("turn")==yaw and near(part.get_child(0).basis.y.normalized(),Vector3.BACK),"R rolls a lying part around its own axis")
	press(hall,KEY_T)
	await ticks(55)
	check(part.get_meta("roll")==0 and part.get_meta("flipped") and part.get_meta("turn")==fposmod(yaw-1.,4.),"Upside down the roll becomes a turn")
	hall.end_carry()
	part.queue_free()
	for id in ["ladder","crew_rail","fin","leg","ring","capsule"]:
		var fixed = hall.spawn_part(id,Vector3(8,0,10))
		hall.grip.turn_part(fixed,true)
		check(fixed.get_meta("flipped") and hall.grip.tilt_of(fixed)==2,"%s does not lie: T turns it over as before"%id)
		fixed.free()
	# Snapping: all 24 sides, both ends.
	var tank: Dictionary = shop.layout.filter(func(row): return row.id=="tank")[0]
	var core: Vector3 = tank.pos
	for tilt in [1,3]:
		var loose = hall.spawn_part("engine",Vector3(4,0,10))
		loose.set_meta("tilt",tilt)
		hall.grip.settle(loose)
		var spec: RocketPart = shop.CATALOG.engine
		var exact := 0
		var outwards := 0
		for k in 24:
			var dir := Vector3.RIGHT.rotated(Vector3.UP,k*TAU/24)
			var pos: Vector3 = core+dir*(shop.CATALOG.tank.radius+spec.height*.5)+Vector3.UP*.2
			loose.global_position = hall.rocket.to_global((pos-hall.assembly.capsule().pos)*hall.K)
			var hit: Dictionary = hall.best_snap(loose)
			if hit and near(hit.pos,pos): exact += 1
			if hit and near(RocketPart.orientation(hit).y,dir*(1 if tilt==1 else -1)): outwards += 1
		check(exact==24 and outwards==24,"Tilt %d: end face on the hull on all sides (%d, %d)"%[tilt,exact,outwards])
		loose.free()
	# The design.
	var out: float = shop.CATALOG.tank.radius+shop.CATALOG.engine.height*.5
	var side := lying("engine",core,0.,3,out)
	shop.layout.append(side)
	check(shop.valid() and shop.groups(shop.layout).size()==1,"A lying engine is joined")
	check(shop.part(side).sockets(side).size()==1,"Nothing finds a hold on it")
	shop.layout.append(shop.item("brace",core+Vector3(out+.82,0,0)))
	check(shop.groups(shop.layout).size()==2,"A brace beside it hangs in the air")
	shop.layout.pop_back()
	var twin := lying("engine",core,PI/12,1,out)
	check(shop.overlap(side,twin) and shop.overlap(twin,side),"Two lying neighbours 15 degrees apart collide")
	twin = lying("engine",core,PI,1,out)
	check(not shop.overlap(side,twin) and not shop.overlap(twin,tank) and not shop.overlap(tank,twin),"Opposite sides do not")
	twin.roll = 2
	shop.layout.append(twin)
	var saved: String = shop.encode()
	check(shop.decode(saved) and shop.encode()==saved and RocketPart.tilt(shop.layout[-1])==1 and shop.layout[-1].roll==2 and RocketPart.tilt(shop.layout[-2])==3,"JSON keeps tilt and roll")
	var bad := JSON.parse_string(saved) as Dictionary
	bad.lying[0][1] = 2.
	check(not shop.decode(JSON.stringify(bad)),"Nonsense is refused")
	shop.decode('{"version":2,"stages":1,"parts":[["tank",0.0,1.9,0.0,0.0,1.0,100.0,0.0,-1.0]],"flipped":[1.0]}')
	check(RocketPart.tilt(shop.layout[0])==2,"Old saves: flipped is 180")
	shop.decode(saved)
	hall.rebuild(true)
	check(hall.tree().size()==5,"Rebuilt on the crane")
	var uid: int = shop.layout[-2].uid
	check(hall.assembly.is_leaf(uid),"It comes off")
	hall.assembly.detach(uid)
	var off = hall.free_parts.get_child(-1)
	check(hall.grip.tilt_of(off)==3 and absf(off.get_child(0).basis.y.normalized().y)<.001,"and still lies when detached")
	# Flight: sideways thrust, torque, collider, plume, hatch.
	shop.decode(saved)
	shop.layout.pop_back()
	var body := RocketBody.new()
	body.configure(shop.flight_stack())
	body.position = Vector3(0,3000,0)
	root.add_child(body)
	var at := -1
	for i in body.stack.entries.size():
		if RocketPart.lying(body.stack.entries[i]): at = i
	check(absf(body.stack.parts[at].half(body.stack.entries[at])-body.stack.parts[at].radius)<.001,"Its half height is its radius")
	var flat := body.get_children().filter(func(n): return n is CollisionShape3D and n.position.is_equal_approx(body.stack.positions[at]))
	check(flat.size()==1 and absf(flat[0].basis.y.x)>.999,"Its collider lies too")
	# tilt 3 on +x: the bell looks away from the hull, the push goes into it.
	check(body.engines[at].global_basis.y.x< -.99 and body.engines[at].position.x>body.stack.positions[at].x,"The plume leaves sideways")
	body.stack.entries[at].active = true
	body.throttle = 1.
	body.stabilization = false
	await ticks(20)
	check(body.linear_velocity.x< -.5 and absf(body.angular_velocity.z)>.01,"It pushes the rocket sideways and turns it (%.2f m/s, %.3f rad/s)"%[body.linear_velocity.x,body.angular_velocity.z])
	var hull = load("res://scripts/flight/eva_hull.gd").new()
	var rail := Node3D.new()
	body.add_child(rail)
	hull.refresh(body,rail)
	var tip: Vector3 = body.stack.positions[at]+Vector3.RIGHT*(body.stack.parts[at].height*.5-.05)
	check(hull.distance(tip)<0 and hull.distance(tip+Vector3.RIGHT*.3)>0,"The cable meets it")
	var pod := lying("lounge",core,0.,1,3.)
	check(absf(load("res://scripts/flight/eva_hatch.gd").outward(pod,1).y)<.01,"The door of a lying module opens to the side")
	body.queue_free()
	print("Failures: ",failures)
	quit(1 if failures else 0)
