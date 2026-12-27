extends "check_puffin.gd"
## The lands of Kryos (v0.0.44): shapes, geysers, the leap over the crack, the lake, the crystals, names.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_kryos_lands.gd

const Lands := preload("res://scripts/flight/kryos_lands.gd")


func at(q: Vector2, up := .2) -> Vector3:
	return f.world.local(f.lands.planet(q,up))


## Moves the rocket and everybody along: the scene has to stay near its origin.
func travel(q: Vector2):
	var c: PackedFloat64Array = f.lands.planet(q,1.)
	f.ground.reset_frame()
	f.world.origin = Vector3i((Vector3(c[0],c[1],c[2])-Vector3.UP*f.world.radius).round())
	f.rocket.freeze = true
	f.rocket.global_transform = Transform3D(f.world.tangent(c),f.world.local(c))
	f.rocket.reset_physics_interpolation()
	f.rocket.on_ground = true
	await ticks(4)


func sled(q: Vector2, to: Vector2, speed: float):
	for v in P.list.values(): P.remove(v)
	var from := at(q,.25)
	var v = P.spawn(Transform3D(Basis.looking_at((at(to,.25)-from).slide(f.world.up(from)).normalized(),f.world.up(from)),from))
	v.crew[0] = 77
	v.drive(true)
	v.mine = true
	v.freeze = false
	v.linear_velocity = -v.global_basis.z*speed
	return v


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	session.career = true
	session._own_career = true
	book()
	Contracts._own().puffin = 1
	check(w.decode(FileAccess.get_file_as_string("res://data/husky.json")) and w.valid() and Career.cost(w.layout)<40000,"Husky is a sound rocket, %s" % Career.cash(Career.cost(w.layout)))
	await pad("",&"polar_boots")
	P = f.puffins
	P.keys = false
	check(f.guided_design and f.express==&"kryos" and f.boarding.hatches().size()==3 and P.garages()[0].loaded(),"Three seats, a Puffin aboard, and it knows the way")
	take_off()
	f.world.select_body(true)
	Terrain.icy = true
	await travel(Vector2(30,0))
	var worst := 0.
	for i in 400:
		var q := Vector2.from_angle(i*2.4)*450.*sqrt(i/400.)
		var n := Lands.dir(q)
		var a := sin(n.x*24+n.z*14)*cos(32*n.y-8*n.x)
		var b := sin(n.z*91+n.x*47)*sin(n.y*76-n.z*34)
		var crags := absf(sin(n.z*370+n.y*80)*cos(n.x*210))
		worst = maxf(worst,absf(Terrain.frost(n)-(45.+pow(maxf(0,a+.28*b),2)*(620+48*crags)+4*b)))
	check(worst<.001,"The ground round the flag is as it was")
	var slope := 0.
	for i in 300:
		var q := Vector2.from_angle(i*2.4)*Lands.LAKE_R*.85*sqrt(i/300.)+Lands.LAKE
		slope = maxf(slope,absf(Terrain.frost(Lands.dir(q))-Lands.LAKE_LEVEL))
	check(slope<.01 and Lands.on_lake(Lands.dir(Lands.LAKE)) and not Lands.on_lake(Lands.dir(Lands.HUT)),"The lake is level")
	f.boarding.outside = false
	await ticks(40)
	check(f.lands.built and f.lands.vents.size()==12 and f.lands.clusters.size()>300,"%d geysers, %d crystals" % [f.lands.vents.size(),f.lands.clusters.size()])

	# A geyser.
	await travel(Lands.VENTS[3][0]+Vector2(25,0))
	f.rocket.on_ground = true
	f.rocket.linear_velocity = Vector3.ZERO
	f.boarding.disembark()
	await ticks(40)
	var p = f.boarding.player
	var v: Dictionary = f.lands.vents[3]
	nav.world_seconds = float(v.period)-float(v.shift)-2.
	P.stand(p,at(v.q,.3),Vector3.FORWARD)
	await ticks(60)
	check(f.lands.phase(v,nav.world_seconds)[2]>.2 and f.ground.clearance(p.global_position)<2.,"It rumbles first")
	var high := 0.
	for i in 60*14:
		await physics_frame
		high = maxf(high,f.ground.clearance(p.global_position))
	check(high>70. and high<200.,"Thrown %.0f m up" % high)
	for i in 60*30:
		await physics_frame
		if p.is_on_floor(): break
	check(p.is_on_floor() and f.boarding.player==p,"and down again on his feet")
	check(f.lands.found.has(&"valley"),"The valley has a name now")
	var s = sled(v.q,v.q+Vector2(5,5),0.)
	nav.world_seconds = float(v.period)-float(v.shift)-.1
	high = 0.
	for i in 60*8:
		await physics_frame
		high = maxf(high,f.ground.clearance(s.global_position))
	check(high>25.,"A Puffin goes %.0f m up" % high)

	# The crack.
	var c := Lands.crack(Lands.LEAP)
	for speed in [20.,29.]:
		await travel(Vector2(c.x-c.y-90.,Lands.LEAP))
		s = sled(Vector2(c.x-c.y-75.,Lands.LEAP),Vector2(c.x,Lands.LEAP),speed)
		s.gas = 1.
		s.charge = 1.
		s.boost = speed>25.
		var low := INF
		for i in 60*22:
			s.steer = 0.
			await physics_frame
			low = minf(low,f.world.altitude(s.global_position))
			if s.last_air>2. and s.air==0.: break
		var there: Vector2 = f.lands.where(s.global_position)
		print("  leap at %.0f: landed %.0f m past the far rim, lowest %.0f, air %.1f s" % [speed,there.x-c.x-c.y,low,s.last_air])
		if speed>25.: check(there.x>c.x+c.y and low>20.,"With boosters over the crack, %.1f s in the air" % s.last_air)
	await travel(Vector2(3000,-1060))
	c = Lands.crack(-1000.)
	s = sled(Vector2(c.x-c.y-40.,-1000),Vector2(c.x,-1000),16.)
	s.gas = .6
	var jump := 0.
	var last: float = f.world.altitude(s.global_position)
	for i in 60*25:
		await physics_frame
		var now: float = f.world.altitude(s.global_position)
		jump = maxf(jump,now-last)
		last = now
	check(last< -60. and jump<2. and f.ground.clearance(s.global_position)>-1.,"Over the edge without a ramp: %.0f m deep, never thrown back up (%.1f)" % [last,jump])
	# Up the long way out in the south.
	await travel(Vector2(Lands.crack(-1900.).x,-1900))
	s = sled(Vector2(Lands.crack(-1850.).x,-1850),Vector2(Lands.crack(-2000.).x,-2000),15.)
	for i in 60*110:
		var q: Vector2 = f.lands.where(s.global_position)
		var goal := at(Vector2(Lands.crack(q.y-40.).x,q.y-40.))
		var l: Vector3 = s.to_local(goal)
		s.steer = clampf(atan2(l.x,-l.z)*2.5,-1.,1.)
		s.gas = 1.
		await physics_frame
		if q.y<Lands.SOUTH-20.: break
		if i%600==599 and s.global_position.distance_to(f.rocket.global_position)>400.: pass
	check(f.lands.where(s.global_position).y<Lands.SOUTH-10. and f.world.altitude(s.global_position)>25.,"and there is a way out, at %s" % f.lands.where(s.global_position))

	# The lake.
	await travel(Lands.LAKE+Vector2(0,80))
	s = sled(Lands.LAKE,Lands.LAKE+Vector2(100,0),20.)
	await ticks(5)
	check(s.surface==&"ice","Ice under the skirt")
	s.gas = 1.
	s.steer = 1.
	await ticks(50)
	print("  ",s.mine," ",s.freeze," ",s.linear_velocity.length()," ",s.crew," ",s.steer," ",f.lands.where(s.global_position))
	check(s.slip>9.,"It hardly grips, %.0f m/s sideways" % s.slip)
	P.stand(p,at(Lands.LAKE+Vector2(8,8),.1),Vector3.FORWARD)
	await ticks(30)
	p.forced_move = Vector2.UP
	await ticks(60)
	p.forced_move = Vector2.ZERO
	var pace: float = p.velocity.length()
	await ticks(60)
	check(p.slick<.2 and p.velocity.length()>pace*.4,"Feet slide on, %.1f of %.1f m/s after a second" % [p.velocity.length(),pace])

	# The crystals.
	var little: Dictionary = f.lands.clusters.filter(func(k): return k.high<f.lands.SMALL)[5]
	var n := Vector3(little.at[0],little.at[1],little.at[2]).normalized()
	var q0 := Lands.spot(n)
	await travel(q0-Vector2(16,60))
	s = sled(q0-Vector2(12,0),q0,16.)
	s.gas = 1.
	await ticks(80)
	check(little.gone>0.,"A small crystal breaks under the hull")
	little.gone = .5
	await ticks(60)
	check(little.gone<=0.,"and grows back")
	# The old station: up the ramp, through the open door, to the middle of the room.
	await travel(Lands.HUT+Vector2(0,40))
	var hut: Node3D = f.lands.hut.node
	P.stand(p,hut.to_global(Vector3(-1.2,.1,6.)),-hut.global_basis.z)
	await ticks(45)
	check(f.lands.found.has(&"hut"),"The old station has a name")
	p.forced_move = Vector2.UP
	for i in 300:
		await physics_frame
		if hut.to_local(p.global_position).z<-.3: break
	p.forced_move = Vector2.ZERO
	await ticks(30)
	var stood := hut.to_local(p.global_position)
	check(stood.y>.8 and stood.y<1.2 and stood.z<.8 and p.is_on_floor(),"One can walk in, he stands at %s" % stood)
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)
