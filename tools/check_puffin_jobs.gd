extends "check_puffin.gd"
## The jobs with a Puffin at the Polar Cap, driven by a simple pilot over the real snow.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_puffin_jobs.gd

var longest := 0.


## Drives at full speed to a point (scene frame is followed by the caller's callable).
func steer_to(v,spot: Callable, reach := 8., limit := 60., slow := false) -> float:
	var t := 0.
	var stuck := 0.
	while t<limit:
		var p: Vector3 = v.to_local(spot.call())
		p.y = 0.
		if p.length()<reach: return t
		var a := atan2(p.x,-p.z)
		v.steer = clampf(a*2.6,-1.,1.)
		v.wide = false      # since v0.0.43.5 Space lets the nose go right round
		v.gas = 1. if absf(a)<1.5 or v.speed<12. else .2
		if slow: v.gas = clampf((p.length()*.5+2.-v.speed)*.5,-1.,1.)
		v.boost = absf(a)<.2 and v.charge>.3 and not slow or v.boost and v.charge>.02 and absf(a)<.3 and not slow
		stuck = stuck+1./60. if absf(v.speed)<1. and not slow or stuck>1.5 and stuck<3.5 else 0.
		if stuck>1.5:                        # nose against a hut: back out
			v.gas = -1.
			v.steer = .7
		await physics_frame
		t += 1./60.
		longest = maxf(longest,v.air)
	return t


func at_polar(id: StringName):
	await pad("hopper_xl",id)
	P = f.puffins
	P.keys = false
	for v in P.list.values(): P.remove(v)
	take_off()
	await land(&"polar")
	await ticks(130)
	f.boarding.disembark()
	await ticks(40)
	var v = P.list.values()[0]
	await walk_to(v)
	P.request("board",[v.id])
	await ticks(3)
	return v


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	session.career = true
	session._own_career = true
	var only := OS.get_cmdline_user_args()
	for part in ["round","drops","breakfast","air"]:
		if only.size() and not part in only: continue
		book()
		await call("_"+part)
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)


func _round():
	var v = await at_polar(&"polar_round")
	var field = P.field
	check(field.built and field.gates.size()==field.GATES.size() and field.props.size()>field.KICKERS.size(),"%d gates, %d jumps, a camp" % [field.gates.size(),field.KICKERS.size()])
	check(f.jobs.task().contains("first gate"),f.jobs.task())
	var total := 0.
	for i in field.gates.size():
		var g: Node3D = field.gates[i]
		var t: float = await steer_to(v,func(): return g.to_global(Vector3(0,0,-1)),7.,40.)
		if i: total += t
		await ticks(3)
		if f.jobs.run.gate!=i+1 and Contracts.status()!=Contracts.COMPLETE:
			print("  gate ",i," missed, counter ",f.jobs.run.gate," lap ",f.jobs.run.lap," at ",g.to_local(v.global_position)," v ",v.speed)
	await ticks(60)
	print("  lap %.1f s of %.0f, longest jump %.1f s" % [total,field.LAP,longest])
	check(done(),"All gates in time, job done: %s" % f.jobs.run)


func _drops():
	var v = await at_polar(&"polar_drops")
	var field = P.field
	check(f.cargo.crates.size()==3 and field.markers.size()==3,"Three crates in the snow")
	await ticks(60)
	check(f.cargo.crates.values().all(func(c): return absf(f.ground.agl(c.global_position)-c.half())<.3),"resting there")
	for i in 3:
		var goal: Dictionary = field.target()
		var c = null
		for q in f.cargo.crates.values():
			if q.global_position.distance_to(f.rocket.global_position)>500. and (c==null or v.global_position.distance_to(q.global_position)<v.global_position.distance_to(c.global_position)): c = q
		if c==null:
			check(false,"crate %d is gone" % i)
			break
		check(goal.get("title","")=="Lost crate","The arrow shows %s" % goal.get("title","-"))
		await steer_to(v,func(): return c.global_position,40.,80.)
		await steer_to(v,func(): return c.global_position,3.2,30.,true)
		P.request("leave")
		await ticks(20)
		c.hold(1)
		await walk_to(v,Vector3(-1.2,.3,.6))
		P.request("stow",[v.id])
		await ticks(3)
		P.request("board",[v.id])
		await ticks(3)
		check(v.kind!="" and P.riding==v.id,"%s aboard, %.0f m out" % [v.kind,field.away(v.global_position)])
		await steer_to(v,func(): return field.point(35.,-20.+i*8.),40.,80.)
		await steer_to(v,func(): return field.point(35.,-20.+i*8.),4.,30.,true)
		P.request("leave")
		await ticks(20)
		await walk_to(v,Vector3(-1.2,.3,.6))
		P.request("take",[v.id])
		await ticks(3)
		var held = f.cargo.carried_by(1)
		if held: held.release(held.global_transform,Vector3.ZERO)
		await ticks(60)
		if i<2:
			P.request("board",[v.id])
			await ticks(3)
	await ticks(120)
	check(done(),"Job done: %s" % f.station.zone_counts)


func _breakfast():
	var v = await at_polar(&"polar_breakfast")
	var field = P.field
	check(f.cargo.crates.size()==1 and f.jobs.goal()==&"polar","Eggs at the station")
	P.request("leave")
	await ticks(10)
	f.cargo.crates.values()[0].hold(1)
	await walk_to(v,Vector3(-1.2,.3,.6))
	P.request("stow",[v.id])
	await ticks(3)
	P.request("board",[v.id])
	await ticks(70)
	check(f.jobs.run.picked and f.jobs.goal()==&"camp","On the way to the camp")
	await steer_to(v,func(): return field.camp.to_global(Vector3(0,0,12)),45.,110.)
	await steer_to(v,func(): return field.camp.to_global(Vector3(0,0,12)),4.,40.,true)
	P.request("leave")
	await ticks(20)
	await walk_to(v,Vector3(-1.2,.3,.6))
	P.request("take",[v.id])
	await ticks(3)
	var held = f.cargo.carried_by(1)
	check(held!=null and held.cond>.3,"Eggs %.0f %%" % (held.cond*100. if held else 0.))
	if held: held.release(held.global_transform,Vector3.ZERO)
	await ticks(150)
	print("  %.0f m from the camp" % v.global_position.distance_to(field.camp.global_position))
	check(done(),"Job done, paid %s" % Contracts.last_reward)


func _air():
	var v = await at_polar(&"polar_round")
	var field = P.field
	var tried := 0
	var k: Node3D = field.props[1]
	for n in 3:
		longest = 0.
		k = field.props[[1,4,0][n]]
		var at: Vector3 = k.to_global(Vector3(0,0,90))
		at -= f.world.up(at)*(f.ground.clearance(at)-.2)
		v.global_transform = Transform3D(Basis.looking_at(-k.global_basis.z.normalized(),f.world.up(at)),at)
		v.linear_velocity = -k.global_basis.z.normalized()*30.
		await ticks(2)
		v.charge = 1.
		var top := 0.
		for i in 60*9:
			var p: Vector3 = v.to_local(k.to_global(Vector3(0,0,-12)))
			v.steer = clampf(atan2(p.x,-p.z)*3.,-1.,1.) if p.z<-4. and v.air==0. else 0.
			v.gas = 1.
			v.boost = k.to_local(v.global_position).z>-8.
			await physics_frame
			if OS.has_environment("DEBUG") and k.to_local(v.global_position).z<12. and i%4==0: print("   z %.1f v %.1f up %.1f air %.2f n %.2f" % [k.to_local(v.global_position).z,v.speed,v.linear_velocity.dot(f.world.up(v.global_position)),v.air,(-v.global_basis.z).dot(f.world.up(v.global_position))])
			longest = maxf(longest,v.air)
			top = maxf(top,f.ground.clearance(v.global_position))
			if longest>.8 and v.air==0.: break
		print("  jump %d: %.1f s, %.0f m high, landed at %.0f m/s, %s" % [n,longest,top,v.speed,v.global_basis.y.dot(f.world.up(v.global_position))])
		tried += int(longest>=field.AIR)
	check(tried>0,"A second and a half in the air is possible")
