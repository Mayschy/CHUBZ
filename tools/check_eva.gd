extends SceneTree

var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	failures += int(not ok)

func run():
	var w = root.get_node("Workshop")
	check(w.decode(FileAccess.get_file_as_string("res://data/polar.json")),"Polar Express")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 12: await physics_frame
	var b = f.boarding
	var r = f.rocket
	var eva = b.eva
	var original: int = b.seat_uid
	f.launched = true
	r.freeze = true
	r.on_ground = false
	r.position = Vector3.UP*79999
	r.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+80000))
	check(not b.can_exit(),"Below 80 km")
	r.position.y = 80000
	r.throttle = .1
	check(not b.can_exit(),"Engine interlock")
	r.throttle = 0
	r.angular_velocity = Vector3.UP*.1
	check(not b.can_exit(),"Spin interlock")
	r.angular_velocity = Vector3.ZERO
	var v: Vector3 = r.linear_velocity
	# v0.0.25: suborbital EVA is allowed with more than a minute before the air.
	r.linear_velocity = Vector3.UP*-500
	check(not b.can_exit() and "too soon" in str(b.exit_state()),"Falling suborbital: reentry too soon "+str(b.exit_state()))
	r.linear_velocity = Vector3.UP*600
	var left: float = eva.reentry_time(b)
	check(b.can_exit() and left>60 and left<INF,"Rising suborbital: EVA allowed, reentry in %.0f s" % left)
	r.linear_velocity = v
	check(eva.reentry_time(b)==INF,"Stable orbit has no reentry clock")
	check(b.can_exit(),"80 km stable orbit "+str(b.exit_state()))
	check(eva.hatch(b,original).kind=="pilot","The pilot leaves through the capsule")
	var pod = b.hatches()[1]
	b.enter_seat(pod.uid,pod.kind)
	original = pod.uid
	var row = r.stack.entries[pod.index]
	var turn = row.turn
	var normal = eva.outward(pod)
	row.turn = (int(turn)+1)%4
	check(absf(eva.outward(pod).dot(normal))<.001,"Rail follows module rotation")
	row.turn = turn
	var other = pod.duplicate()
	other.uid = pod.uid ^ (1<<32)
	check(eva.outward(other).dot(normal)<-.999,"Opposite lounge exit")
	var neighbor: int = (pod.index+1)%r.stack.parts.size()
	var saved = r.stack.positions[neighbor]
	r.stack.positions[neighbor] = pod.local+normal*(pod.radius+.6)
	check("blocked" in str(b.exit_state()) and not b.can_exit() and eva.mount(b,pod.uid)==null,"Obstructed hatch stays shut: "+str(b.exit_state()))
	r.stack.positions[neighbor] = saved
	b.disembark()
	check(eva.active and b.outside and eva.held and b.exit_uid==original,"Passenger hatch, initially gripping")
	if not eva.active: quit(1); return
	var stage: int = f.stage
	f._ignite()
	check(f.stage==stage and f.warp._outside(),"Stage and warp locked")
	var p = b.player
	check(p.holding_rail and p.camera.current,"Hands, EVA camera")
	eva.key(b,KEY_E)
	for i in 60: eva.move(p,1./60.,Vector3.BACK)
	check(p.jetpack.fuel<1 and eva.drift.z>1,"Jetpack impulse")
	var longest := 0.0
	var jerk := 0.0
	for i in 1500:
		var speed: Vector3 = eva.drift
		eva.move(p,1./60.,Vector3.ZERO)
		longest = maxf(longest,eva.cable.length)
		jerk = maxf(jerk,(eva.drift-speed).length()*60)
	check(longest>eva.Rope.DRUM and longest<eva.LIMIT and jerk<14,"Cable end is a soft spring: %.2f m, %.1f m/s2 at most" % [longest,jerk])
	# Full thrust against it: the host drops poses more than LIMIT+1 m from the drum.
	for i in 1500:
		p.jetpack.fuel = 1.0
		p.jetpack.locked = false
		eva.move(p,1./60.,Vector3.BACK)
		longest = maxf(longest,eva.cable.length)
	check(longest<eva.LIMIT+.5 and eva.drift.length()<.5,"Jetpack at full thrust against the cable: %.2f m" % longest)
	eva.key(b,KEY_F)
	check(eva.active,"Cannot board from a distance")
	p.jetpack.fuel = 0
	p.jetpack.locked = true
	eva.key(b,KEY_R)
	for i in 900: eva.move(p,1./60.,Vector3.ZERO)
	check(eva.held and eva.near(p),"Winch recovers without fuel")
	eva.key(b,KEY_F)
	check(not b.outside and b.seat_uid==original and b.seat=="passenger" and not f.eva_busy() and f.camera.current,"Seat, camera and controls restored")
	b.disembark()
	r.angular_velocity = Vector3.UP*.12
	eva.tick(b,.016)
	check(not eva.active and not b.outside,"Automatic recovery")
	r.angular_velocity = Vector3.ZERO
	# v0.0.25 suborbital: out on the way up, the winch pulls Chubz in 30 s
	# before the air, the crew is sat down 10 s before it.
	r.position = Vector3.UP*80000
	r.linear_velocity = Vector3.UP*600
	b.disembark()
	check(eva.active,"Suborbital EVA starts on the way up")
	if eva.active:
		var p2 = b.player
		eva.key(b,KEY_E)
		for i in 120: eva.move(p2,1./60.,Vector3.BACK)
		check(not eva.held and not eva.near(p2),"Drifted away from the hatch")
		eva.draw(b)
		check("REENTRY IN" in b.label.text,"HUD shows the reentry clock: "+b.label.text.get_slice("\n",0))
		# Fall: place the rocket ~25 s before the air, descending.
		r.position = Vector3.UP*(f.world.top+12000)
		r.linear_velocity = Vector3.UP*-400
		var t0: float = eva.reentry_time(b)
		eva.tick(b,1./60.)
		check(t0<eva.WINCH_AT and eva.winding,"Winch starts under 30 s (%.0f s)" % t0)
		for i in 300: eva.move(p2,1./60.,Vector3.ZERO)
		check(eva.held and eva.near(p2),"Winch brings Chubz back to the hatch")
		r.position = Vector3.UP*(f.world.top+3000)
		eva.tick(b,1./60.)
		check(not eva.active and not b.outside and b.seat_uid==original,"Sat back down before reentry (%.1f s left)" % eva.reentry_time(b))
	await seats()
	await circle("polar",1)
	await circle("kryos_express",1)
	await circle("kryos_express",0)
	await circle("small",0)
	print("Failures: ",failures)
	quit(int(failures>0))


## Scores of the current leg: [suit into hull, line into hull, longest cable, biggest suit step].
var worst := [INF,INF,0.0,0.0]
var spent := 0
var inside := 0
var query := PhysicsPointQueryParameters3D.new()


func solid(eva, spot: Vector3) -> bool:
	query.position = spot
	for hit in eva.rail.get_world_3d().direct_space_state.intersect_point(query,4):
		if hit.collider is RocketBody:
			# Side parts have a stand-in cylinder fatter than the part; the hull follows the part.
			var holder: Node3D = hit.collider.shape_owner_get_owner(hit.collider.shape_find_owner(hit.shape))
			if holder.shape is CylinderShape3D and Vector2(holder.position.x,holder.position.z).length()>.05: continue
			return true
	return false


func score(eva, p, from: Vector3) -> void:
	var rope = eva.cable
	worst[0] = minf(worst[0],rope.hull.distance(p.position+eva.BELT))
	spent += 1
	# The line as it is drawn: the shader's curve through the knots.
	if spent%3==0:
		rope.paint_at(1.0)
		var k: PackedVector3Array = rope.knots[rope.turn]
		for i in range(1,k.size()-2):
			for part in 3: worst[1] = minf(worst[1],rope.hull.distance(k[i].cubic_interpolate(k[i+1],k[i-1],k[i+2],part/3.)))
	# And both against the colliders the ship really has.
	if spent%5==0:
		var world: Transform3D = eva.rail.global_transform
		inside += int(solid(eva,world*(p.position+eva.BELT)))
		for i in range(1,rope.POINTS-1,2): inside += int(solid(eva,world*rope.points[i]))
	worst[2] = maxf(worst[2],rope.length)
	worst[3] = maxf(worst[3],from.distance_to(p.position))


## Flies the way a player would: thrust towards the point, brake near it. Returns the miss.
func fly(eva, p, goal: Vector3, seconds := 40.0) -> float:
	for i in int(seconds*60):
		var way: Vector3 = goal-p.position-eva.BELT
		if way.length()<.8: return way.length()
		var wish: Vector3 = way.limit_length(1.0)*minf(3.0,way.length()*.8+.4)
		p.jetpack.fuel = 1.0
		p.jetpack.locked = false
		var from: Vector3 = p.position
		eva.move(p,1./60.,(wish-eva.drift).limit_length(1.0))
		score(eva,p,from)
	return (goal-p.position-eva.BELT).length()


func home(eva, p) -> float:
	eva.reel()
	for i in 60*60:
		var from: Vector3 = p.position
		eva.move(p,1./60.,Vector3.ZERO)
		if eva.held: return i/60.
		score(eva,p,from)
	return INF


func report(what: String, ok: bool) -> void:
	check(ok and worst[0]>.27 and worst[1]>-.02 and worst[2]<46 and worst[3]<.12 and inside==0,
		"%s (suit %.2f m, line %.3f m off the hull, cable %.1f m, step %.3f m, %d points in colliders)" % [what,worst[0],worst[1],worst[2],worst[3],inside])
	worst = [INF,INF,0.0,0.0]
	inside = 0


## Capsule with a parachute on one tank: nobody but the pilot.
func small() -> void:
	var w = root.get_node("Workshop")
	var rows := []
	var y := 0.0
	for id in ["engine","tank","capsule","chute"]:
		var h: float = w.CATALOG[id].height
		rows.append(w.item(id,Vector3.UP*(y+h*.5)))
		y += h
	w.layout = rows
	w.stages = 1


func open(craft: String) -> bool:
	var w = root.get_node("Workshop")
	if craft=="small":
		small()
		return w.valid()
	return w.decode(FileAccess.get_file_as_string("res://data/%s.json" % craft))


## In orbit, engines off, on the pad's scene.
func orbit(craft: String):
	check(open(craft),craft)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 12: await physics_frame
	var r = f.rocket
	f.launched = true
	r.freeze = true
	r.on_ground = false
	r.position = Vector3.UP*90000
	r.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+90000))
	r.angular_velocity = Vector3.ZERO
	r.throttle = 0
	return f


## Every seat of every kind has its own hatch, its bar outside the hull and its way back.
func seats() -> void:
	for craft in ["small","orbiter","hopper","polar","kryos_express","kryos_vista"]:
		var f = await orbit(craft)
		var b = f.boarding
		var eva = b.eva
		var spots := []
		f.rocket.stabilization = false
		for h in b.hatches():
			b.enter_seat(h.uid,h.kind)
			var name := "%s, %s" % [craft,f.rocket.stack.parts[h.index].id]
			check(b.can_exit(),name+": "+str(b.exit_state()))
			b.disembark()
			if not eva.active: check(false,name+" outside"); continue
			var at: Vector3 = f.rocket.to_local(eva.rail.to_global(eva.REST+eva.BELT))
			for i in 4: await physics_frame
			check(f.eva_busy() and f.rocket.stabilization and b.seat=="" and b.exit_uid==h.uid and not solid(eva,eva.rail.to_global(eva.REST+eva.BELT)) and eva.cable.hull.distance(eva.REST+eva.BELT)>.27,name+": at the bar, clear of the hull, attitude held")
			for other in spots: check(at.distance_to(other)>.9,name+": room beside the others (%.2f m)" % at.distance_to(other))
			spots.append(at)
			eva.key(b,KEY_F)
			check(not b.outside and b.seat==h.kind and b.seat_uid==h.uid,name+": back in the same seat")


func circle(craft: String, seat: int) -> void:
	check(open(craft),craft)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 12: await physics_frame
	var b = f.boarding
	var r = f.rocket
	var eva = b.eva
	f.launched = true
	r.freeze = true
	r.on_ground = false
	r.position = Vector3.UP*90000
	r.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+90000))
	r.angular_velocity = Vector3.ZERO
	r.throttle = 0
	var chair: Dictionary = b.hatches()[seat]
	b.enter_seat(chair.uid,chair.kind)
	craft += " "+chair.kind
	if not b.can_exit(): check(false,craft+" exit "+str(b.exit_state())); return
	for open in 2:
		if open==1:
			if r.wings.is_empty() and not r.stack.entries.any(func(e): return e.id=="leg"): continue
			r.bus.opened = true
			r.bus.extension = 1.0
			r.gear_down = true
		var tag: String = craft+(" unfolded" if open else "")
		b.disembark()
		check(eva.active,tag+" EVA")
		if not eva.active: return
		var p = b.player
		eva.key(b,KEY_E)
		eva.cable.hull.refresh(r,eva.rail)
		var hull = eva.cable.hull
		var top := -INF
		var bottom := INF
		for i in hull.count:
			top = maxf(top,hull.high[i])
			bottom = minf(bottom,hull.low[i])
		var axis := Vector3(hull.heart.x,0,hull.heart.y)
		print("     %s: %.1f m above, %.1f m below the hatch, %d hull sections, widest %.1f m" % [tag,top,-bottom,hull.count,hull.spin])
		var ring: float = hull.spin+1.4
		var close := 2.6
		for i in 3: await physics_frame
		var clock := Time.get_ticks_usec()
		for i in 600: eva.cable.step(p.position+eva.BELT,1./60.)
		print("     rope step %.3f ms" % ((Time.get_ticks_usec()-clock)/600000.))
		check(solid(eva,eva.rail.global_transform*axis),tag+": colliders found")
		# All the way round, both ways, close to the hull, then behind it.
		var miss := 0.0
		for turn in [1.0,-1.0]:
			for i in range(1,9):
				var a: float = PI/4*i*turn
				miss = maxf(miss,fly(eva,p,axis+Vector3(sin(a),0,cos(a))*(close if open==0 else ring)))
			report(tag+": full circle",miss<1)
			var shake := 0.0
			var last: PackedVector3Array = eva.cable.points.duplicate()
			var older := last
			for i in 240:
				eva.move(p,1./60.,Vector3.ZERO if eva.drift.length()<.05 else -eva.drift)
				if i>120:
					for k in last.size(): shake = maxf(shake,(eva.cable.points[k]-last[k]*2.0+older[k]).length())
				older = last
				last = eva.cable.points.duplicate()
			check(shake<.004,tag+": the line rests without a tremble (%.1f mm a tick)" % (shake*1000))
			var t := home(eva,p)
			report(tag+": winch unwinds the circle in %.0f s" % t,t<30)
			eva.key(b,KEY_E)
		for spot in [["behind",Vector3(0,0,-close)],["nose, far side",Vector3(0,top+1.0,-1.2)],["engine, far side",Vector3(.3,bottom-1.4,-.6)],["side of the engine",Vector3(-close,bottom+.8,0)]]:
			var goal: Vector3 = hull.push(axis+spot[1],1.0,.3)
			var way := [axis+Vector3(ring,0,.5),axis+Vector3(ring*.8,goal.y,-ring*.7),goal]
			if spot[1].x<-1: way.insert(2,axis+Vector3(-ring,goal.y,-ring*.7))
			for leg in way: miss = fly(eva,p,leg)
			report(tag+": "+spot[0],miss<1)
			var t := home(eva,p)
			report(tag+": winch home from there in %.0f s" % t,t<30 and eva.rescues==0)
			eva.key(b,KEY_E)
		# A crooked pilot: straight at the hull from everywhere, it must slide, never stick.
		seed(7)
		var start := spent
		for i in 24:
			fly(eva,p,axis+Vector3(randf_range(-4,4),randf_range(maxf(bottom,-14),minf(top,14)),randf_range(-4,4)),6)
		report(tag+": random flight, %d s" % ((spent-start)/60),true)
		var t := home(eva,p)
		report(tag+": winch home after it in %.0f s" % t,t<45)
		# The safety sequence with Chubz behind the ship.
		eva.key(b,KEY_E)
		for leg in [axis+Vector3(ring,0,.5),axis+Vector3(ring*.7,-6,-ring*.7),axis+Vector3(0,-9,-close)]: fly(eva,p,leg)
		var velocity: Vector3 = r.linear_velocity
		# The floating origin has moved by now: heights go through altitude().
		var up: Vector3 = r.up()
		r.position += up*(f.world.top+12000-r.altitude())
		r.linear_velocity = up*-400
		var left: float = eva.reentry_time(b)
		eva.tick(b,1./60.)
		var pulled: bool = eva.winding
		t = home(eva,p)
		report(tag+": safety winch from behind, %.0f s of %.0f" % [t,left-eva.BOARD_AT],pulled and t<left-eva.BOARD_AT)
		r.position += up*(f.world.top+3000-r.altitude())
		eva.tick(b,1./60.)
		check(not eva.active and not b.outside,tag+": seated before the air")
		r.position += up*(90000-r.altitude())
		r.linear_velocity = velocity

