extends "check_kryos_ice.gd"
## The house on Kryos (v0.0.47) in Solo: the contract, the places, lever and bang, wrench, cable, the
## rooms, shelter, what is saved, and a flight that begins in the beds.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_kryos_home.gd

var H


func at_home(q: Vector3) -> Vector3: return H.dome.node.to_global(q)


## Walks `n` ticks towards the scene point and says how far it is then.
func walk(to: Vector3, n: int) -> float:
	var p: CharacterBody3D = f.boarding.player
	for i in n:
		var up: Vector3 = f.world.up(p.global_position)
		var way: Vector3 = (to-p.global_position).slide(up)
		if way.length()<.12: break
		var local: Vector3 = p.level_basis().transposed()*way.normalized()
		p.rotation.y = atan2(-local.x,-local.z)
		p.forced_move = Vector2(0,-1)
		await physics_frame
	p.forced_move = Vector2.ZERO
	return (to-p.global_position).slide(f.world.up(to)).length()


func open_pad():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	I = f.ice
	H = f.home


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	# The places.
	for row in KryosRegions.LIST:
		for seed in [5,77,4021]:
			Contracts._own().base = KryosBase.blank().merged({"site":String(row.id),"seed":seed,"found":[1,1,1],"drills":[1,1,1]},true)
			var t := Time.get_ticks_usec()
			var pl: Dictionary = KryosBase.plots()
			var look: Vector3 = Basis(Vector3.UP,pl.turn)*KryosBase.WINDOW
			var to := Vector3(-pl.dome.x,0,-pl.dome.y).normalized()
			check(pl.rough<1.2 and pl.dome.length()>28. and pl.mast.length()>17. and look.dot(to)>.99,"%s %d: rough %.2f m, dome %.0f m, mast %.0f m (%d ms)" % [row.title,seed,pl.rough,pl.dome.length(),pl.mast.length(),(Time.get_ticks_usec()-t)/1000])
	# Careers.
	session.career = true
	session._own_career = true
	Contracts.reset()
	var s: Dictionary = Contracts._own()
	s.base = {"site":"violet","seed":9,"found":[1,1,1],"drills":[1,1,1],"out":4,"hurt":[0,0,0],"lost":[],"storm":1,"storms":2}
	check(Contracts.base().mast==0 and Contracts.base().wires==[-2,-2,-2] and Contracts.base().storms==2,"A save of 0.46 is read")
	for client in Career.CLIENTS:
		s.rep[String(client)] = 100
		s.met.append(String(client))
	for row in CareerJobs.OFFICE: s.done[String(row.id)] = 1
	for d in [Vector3.UP,Vector3.DOWN,Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]: Contracts.add_scan(d)
	s.done["halfway_ice"] = 1
	check(Contracts.lock(Contracts.by_id(&"halfway_home"))=="First: After the storm",Contracts.lock(Contracts.by_id(&"halfway_home")))
	s.done["halfway_storm"] = 1
	check(Contracts.accept(&"halfway_home")=="" and Contracts.base().site=="violet" and KryosBase.need()=={"mastbox":1,"domebox":1},"Then it opens: %s" % [KryosBase.need()])
	check(KryosBase.read({"site":"plain","drills":[1,1,1],"mast":0,"dome":2,"wires":[3,3,3]}).dome==1 and KryosBase.read({"mast":2,"drills":[1,0,1],"wires":[3,3,9]}).wires==[3,-2,-2],"Nonsense in a save is cut down")
	check(BaseShip.read({"rows":[["nothing",0,0,0,0,1,1,0,0,0,0,0,0,[]]]})=={} and BaseShip.read("x")=={},"No rocket out of nonsense")
	session.career = false
	Contracts.reset()
	Contracts.choose_site(&"plain")
	w.decode(FileAccess.get_file_as_string("res://data/colossus.json"))
	check(Contracts.accept(&"kryos_home")=="" and not KryosBase.can_wake(),"Accepted")
	await open_pad()
	await ticks(60)
	var kinds: Array = f.cargo.crates.values().map(func(c): return c.kind)
	kinds.sort()
	check(kinds==["domebox","mastbox"] and f.puffins.garages().any(func(g): return g.loaded()),"On the pad: %s, a Puffin aboard" % [kinds])
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	f._ignite(); f.throttle_command = 0; f._ignite(); f.throttle_command = 0; f._ignite()
	await ticks(2)
	f.throttle_command = 0
	f.rocket.throttle = 0
	f.switch_frame(true)
	if not f.rocket.gear_down: f.rocket.toggle_legs()
	await travel(KryosBase.landing(),6.)
	await ticks(500)
	f.mission.hide()
	f.boarding.disembark()
	await ticks(40)
	var p: CharacterBody3D = f.boarding.player
	var me: int = session.me()
	var up: Vector3 = f.world.up(p.global_position)
	check(H.plots.size()==2 and I.task()=="Carry the folded mast to its place",I.task())
	# The mast.
	var c: CargoCrate = hold("mastbox")
	await stand(H.here("mast",.2)+up.cross(Vector3.RIGHT).normalized()*9.)
	await ticks(4)
	check(I.words.text.begins_with("Its place"),I.words.text)
	var q: PackedFloat64Array = f.world.planet(p.global_position)
	check(I.target(Vector3(q[0],q[1],q[2])).title=="Mast","The arrow: %s" % [I.target(Vector3(q[0],q[1],q[2]))])
	await stand(H.here("mast",.2)+up.cross(Vector3.RIGHT).normalized()*1.4)
	f.cargo.run(me,"drop",[f.cargo._pack(f.cargo.hold_transform(p,c)),Vector3.ZERO,false])
	await ticks(90)
	check(I.what==["lever",3] and I.task().begins_with("Pull the lever"),str([I.what,I.words.text]))
	I.act()
	await ticks(10)
	check(H.fuses.has("mast") and H._box("mast")==null and I.task()=="Run","The fuse burns")
	var from: PackedFloat64Array = f.world.planet(p.global_position)
	await ticks(190)
	check(Contracts.base().mast==1 and p.tumble>0.,"It opens, he flies")
	await ticks(200)
	check(p.global_position.distance_to(f.world.local(from))>4. and p.tumble<=0. and H.plots.size()==1,"%.0f m away" % p.global_position.distance_to(f.world.local(from)))
	await stand(H.socket(3,1)+H.mast.node.global_basis.z*.9-up*.6)
	await ticks(4)
	check(I.what==["bolt",1],I.words.text)
	H.test_grip = true
	I.act()
	await ticks(640)
	check(Contracts.base().mast==2 and H.mast.charge.visible,"Tight")
	H.test_grip = false
	# Drills on the mast.
	await ticks(4)
	check(I.what==["cable",3],str([I.what,I.words.text]))
	for i in 3:
		await stand(H.socket(3,1)+H.mast.node.global_basis.z*.9-up*.6)
		I.run(me,["cable",3])
		await stand(I._socket(i)+up.cross(Vector3.RIGHT).normalized()*1.2-up*.4)
		I.run(me,["plug",i])
		await ticks(3)
	check(I.power==[3,3,3] and Contracts.base().wires==[3,3,3] and I.running_drill(0),"Three drills on the mast: %s" % [I.power])
	# The dome.
	c = hold("domebox")
	await stand(H.here("dome",.2)+up.cross(Vector3.RIGHT).normalized()*1.4)
	f.cargo.run(me,"drop",[f.cargo._pack(f.cargo.hold_transform(p,c)),Vector3.ZERO,false])
	await ticks(90)
	check(I.what==["lever",4],str([I.what,I.words.text]))
	I.act()
	await ticks(200)
	check(Contracts.base().dome==1,"The dome opens")
	await ticks(260)
	var gap: float = p.global_position.distance_to(H.here("dome"))
	check(gap>3.3 and H.dome.body.process_mode==Node.PROCESS_MODE_INHERIT and not H.inside(p.global_position+up*.4),"He is outside, %.1f m" % gap)
	check(I.task()=="Run a cable from the mast to the dome" and H.dome.lights[0].light_energy==0.,"Dark")
	await stand(H.socket(3,1)+H.mast.node.global_basis.z*.9-up*.6)
	I.run(me,["cable",3])
	await stand(H.socket(4)+(H.socket(4)-H.here("dome",.5)).slide(up).normalized()*1.0-up*.4)
	await ticks(4)
	check(I.what==["plug",4],str([I.what,I.words.text]))
	I.act()
	await ticks(130)
	check(Contracts.base().dome==2 and H.cable and H.dome.lights[0].light_energy>1.4 and not I.done(),"Light")
	# In through the door.
	await stand(at_home(Vector3(0,.1,H.DOOR+2.2)))
	await ticks(20)
	check(H.dome.open<.1,"The door is shut")
	var left := await walk(at_home(Vector3(0,.3,1.2)),420)
	check(left<.3 and H.inside(p.global_position+up*.4),"He walks in: %.1f m left, inside %s" % [left,H.inside(p.global_position+up*.4)])
	await ticks(30)
	check(Contracts.status()==Contracts.COMPLETE,"Done")
	check(absf(H.dome.node.to_local(p.global_position).y-H.FLOOR)<.05,"On the floor: %.2f" % H.dome.node.to_local(p.global_position).y)
	# No way out but the door.
	var out := 0
	for k in 10:
		var a := TAU*k/10.+.3
		await stand(at_home(Vector3(cos(a)*.4,H.FLOOR+.05,sin(a)*.4)))
		await walk(at_home(Vector3(cos(a),0,sin(a))*7.),110)
		if k!=2 and not H.inside(p.global_position+up*.4): out += 1      # that way is the door
	check(out==0,"Walls hold in ten directions, %d leaks" % out)
	# A storm outside.
	await stand(at_home(Vector3(0,H.FLOOR+.05,.8)))
	f.storm.start(0.)
	f.storm.done_gust = -1
	var there: PackedFloat64Array = f.world.planet(p.global_position)
	await ticks(60*10)
	check(f.storm.wind>0. and p.global_position.distance_to(f.world.local(there))<.3 and p.tumble<=0.,"No wind in here")
	await ticks(60*98)
	check(I.power.count(-2)>=1 and I.power.count(-2)<=2 and Contracts.base().wires==I.power,"The storm took %d cables: %s %s" % [I.power.count(-2),I.power,Contracts.base().wires])
	await ticks(60*18)
	var b: Dictionary = Contracts.base().duplicate(true)
	b.hurt = [0,0,0]
	Contracts.set_base(b)
	# The rocket is remembered.
	var ship: Dictionary = Contracts.base().ship
	check(not ship.is_empty() and ship.rows.size()==f.rocket.stack.entries.size() and ship.kryos and KryosBase.can_wake(),"The rocket is in the save, %d parts, %d bytes" % [ship.get("rows",[]).size(),str(ship).length()])
	f.rocket.refuel(1e9)
	var fuel: float = f.rocket.fuel
	var mass: float = f.rocket.mass
	var stage: int = f.stage
	H.keep_ship()
	var before: Array = w.snapshot()
	var wires: Array = Contracts.base().wires.duplicate()
	Contracts._loaded = ""
	check(Contracts.base().ship==BaseShip.read(Contracts.base().ship) and not Contracts.base().ship.is_empty() and Contracts.base().mast==2,"Saved and read again")
	# Good morning.
	KryosBase.waking = true
	await open_pad()
	await ticks(420)
	check(f.launched and f.world.icy and f.rocket.on_ground and not f.rocket.broken and f.stage==stage,"The rocket stands on Kryos, stage %d" % f.stage)
	check(absf(f.rocket.fuel-fuel)<fuel*.01+1. and absf(f.rocket.mass-mass)<mass*.02,"Fuel %.0f of %.0f, mass %.0f of %.0f" % [f.rocket.fuel,fuel,f.rocket.mass,mass])
	check(f.boarding.outside and H.inside(f.boarding.player.global_position+f.world.up(f.boarding.player.global_position)*.4) and H.dome.lights[0].light_energy>1.4,"He wakes up in the dome")
	check(I.power==wires,"The cables lie where they were: %s" % [I.power])
	check(w.snapshot()==before,"The design in the hangar is not touched")
	left = await walk(at_home(Vector3(0,.3,1.0)),200)
	left = await walk(at_home(Vector3(0,.3,H.DOOR+2.4)),420)
	check(left<.4,"He walks out: %.1f m left" % left)
	# And home with it.
	f.boarding.exit_uid = f.boarding.hatches()[0].uid
	f.boarding.board()
	await ticks(30)
	f.pilot.toggle(f)
	await ticks(60*45)
	check(f.airborne and f.pilot.mode!="" and f.ground.agl(f.rocket.global_position)>1500.,"The autopilot takes it up: %s, %.0f m" % [f.pilot.mode+f.pilot.status,f.ground.agl(f.rocket.global_position)])
	check(Contracts.base().ship.is_empty() and not KryosBase.can_wake(),"Nothing stands there now")
	KryosBase.waking = false
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)
