extends "check_puffin.gd"
## Probes, the map of Kryos and the six countries (v0.0.44.5).
## godot --headless --path . --fixed-fps 60 --script res://tools/check_kryos_probes.gd

func at(n: Vector3, up := .2) -> Vector3:
	var r := 75000.+Terrain.frost(n)+up
	return f.world.local(PackedFloat64Array([n.x*r,n.y*r,n.z*r]))


func travel(n: Vector3, up := 1.):
	var r := 75000.+Terrain.frost(n)+up
	var c := PackedFloat64Array([n.x*r,n.y*r,n.z*r])
	f.ground.reset_frame()
	f.world.origin = Vector3i((Vector3(c[0],c[1],c[2])-Vector3.UP*f.world.radius).round())
	f.rocket.freeze = up<100.
	f.rocket.global_transform = Transform3D(f.world.tangent(c),f.world.local(c))
	f.rocket.linear_velocity = Vector3.ZERO
	f.rocket.angular_velocity = Vector3.ZERO
	f.rocket.reset_physics_interpolation()
	f.rocket.on_ground = up<100.
	await ticks(4)


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	session.career = true
	session._own_career = true
	book()
	check(not CareerJobs.find(&"halfway_eyes").is_empty() and Contracts.by_id(&"kryos_probes").need.probes==1,"Latch and Creative both have the job")
	# The map itself.
	var up := Vector3(0,0,1)
	var r := up*92000.
	w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	await pad("",&"polar_boots")
	var P = f.probes
	check(P.course(r,-up).dir.is_equal_approx(up),"Straight down maps what is below")
	var horizon := asin(75./92.)
	var far: Dictionary = P.course(r,(-up).rotated(Vector3.RIGHT,horizon*.99))
	check(far.hit and rad_to_deg(up.angle_to(far.dir))>110.,"Along the horizon it reaches %.0f degrees round" % rad_to_deg(up.angle_to(far.dir)))
	check(not P.course(r,(-up).rotated(Vector3.RIGHT,horizon*1.1)).hit,"Past the horizon it is gone")
	take_off()
	f.world.select_body(true)
	Terrain.icy = true
	f.throttle_command = 0.
	f.rocket.throttle = 0.
	await travel(KryosRegions.B,17000.)
	f.rocket.linear_velocity = f.rocket.global_basis.x*sqrt(1.65*75000.*75000./92000.)
	for i in 30: await physics_frame
	f.rocket.delivered_thrust = 0.
	check(P._orbit(),"In orbit, %.0f m" % f.rocket.altitude())
	var b = f.boarding
	var uid: int = b.seat_uid
	print("  eva: ",b.eva.unsafe(b)," shut: ",b.eva.shut(b,uid)," time ",Engine.time_scale)
	for x in f.cargo.bays(): Cargo.set_slot(x.row,0,"probes")
	b.eva.start(b,uid)
	await ticks(5)
	check(b.eva.active,"Outside")
	var bay: CargoBay = f.cargo.bays().filter(func(x): return P.left(x.row)>0)[0]
	var p = b.player
	b.eva.held = false
	p.global_position = bay.to_global(Vector3(0,-1.2,2.2))
	await ticks(3)
	check(P.what=="open","At the bay, %.1f m: %s" % [bay.reach(p.global_position),P.what])
	P.act()
	await ticks(80)
	check(bay.open>.9 and P.what=="take","The doors open in orbit")
	P.act()
	await ticks(3)
	check(P.held.has(1) and P.left(bay.row)==5 and P.models.size()==1 and p.cargo_hands.size()==2,"A probe in the hands, five left")
	P.act(true)
	await ticks(3)
	check(P.held.is_empty() and P.left(bay.row)==6,"and back into the rack")
	var from: Vector3 = f.world.radial(f.rocket.global_position).normalized()
	var ways := [-from]
	for k in 4: ways.append((-from).rotated(from.cross(Vector3.RIGHT).normalized(),horizon*.96).rotated(from,TAU*k/3.) if k<3 else from)
	for k in ways.size():
		b.eva.drift = Vector3.ZERO
		p.global_position = bay.to_global(Vector3(0,-1.2,2.2))
		await ticks(2)
		P.act()
		await ticks(2)
		p.camera.global_transform = Transform3D(Basis.looking_at(ways[k],Vector3.UP if absf(ways[k].y)<.9 else Vector3.RIGHT),p.camera.global_position)
		P._look()
		P.act()
		await ticks(3)
		check(P.held.is_empty() and P.flying.size()>0,"Pushed %d, map %.0f%%" % [k,Contracts.coverage()*100.])
		await ticks(60*8)
	print("  coverage ",Contracts.coverage()," left ",P.left(bay.row))
	check(Contracts.mapped() and Contracts.scan().size()==4,"Four probes, one lost in space: Kryos is mapped")
	b.eva.finish(b)
	await ticks(10)
	check(not f.cargo.door_open.has(bay.uid()),"The doors close behind the crew")
	Contracts._loaded = ""
	check(Contracts.mapped(),"and the map is in the save")
	# The countries.
	for row in KryosRegions.LIST:
		var fr := KryosRegions.frame(row.dir)
		var worst := 0.
		for i in 60: worst = maxf(worst,absf(Terrain.frost(KryosRegions.dir(fr,Vector2.from_angle(i*2.4)*row.flat*.95*sqrt(i/60.)))-row.up))
		check(worst<.6,"%s: level ground for a base (%.2f m)" % [row.title,worst])
		var t := Time.get_ticks_msec()
		await travel(row.dir)
		b.outside = false
		await ticks(200)
		check(f.lands.live.has(String(row.id)),"%s stands: %d sets, %d vents, %d clusters, %d ms" % [row.title,f.lands.live.size(),f.lands.vents.size(),f.lands.clusters.size(),Time.get_ticks_msec()-t])
	await travel(KryosRegions.site(&"caves").dir)
	b.disembark()
	await ticks(60)
	p = b.player
	check(f.lands.found.has(&"caves"),"Hollow Ice has a name")
	var cave: Node3D = f.lands.beds.filter(func(x): return x.set=="caves")[0].node
	f.puffins.stand(p,cave.to_global(Vector3(-1.2,.2,27)),(cave.to_global(Vector3(1.6,0,14))-cave.to_global(Vector3(-1.2,0,27))).normalized())
	await ticks(20)
	p.forced_move = Vector2.UP
	for i in 500:
		await physics_frame
		if cave.to_local(p.global_position).z<14.: break
	f.puffins.stand(p,p.global_position,(cave.to_global(Vector3(-.4,0,-3))-p.global_position).normalized())
	for i in 500:
		await physics_frame
		if cave.to_local(p.global_position).z<-3.: break
	p.forced_move = Vector2.ZERO
	await ticks(30)
	var q := cave.to_local(p.global_position)
	check(q.z<-1. and q.y>-.3 and q.y<1.2,"One can walk into the hall: %s" % q)
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)
