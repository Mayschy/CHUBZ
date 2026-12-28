extends "check_kryos_home.gd"
## Melter, shed, lights and decor of the base on Kryos (v0.0.47.5) in Solo.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_kryos_yard.gd

const IDS := ["lights","melt","shed"]


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	for row in KryosRegions.LIST:
		for seed in [5,77,4021]:
			Contracts._own().base = KryosBase.blank().merged({"site":String(row.id),"seed":seed,"found":[1,1,1],"drills":[1,1,1]},true)
			var pl: Dictionary = KryosBase.plots()
			var all := [pl.dome,pl.mast,pl.melt,pl.shed,pl.lights]
			var least := INF
			for i in 5:
				for j in i: least = minf(least,all[i].distance_to(all[j]))
			check(least>5. and pl.melt.length()<45. and pl.melt.length()>16. and pl.shed.length()>15. and all.all(func(q): return KryosBase._free(String(row.id),q)),"%s %d: melter %.0f m, shed %.0f m, lights %.0f m, closest two %.1f m" % [row.title,seed,pl.melt.length(),pl.shed.length(),pl.lights.length(),least])
	# Careers: whose Puffin is where.
	session.career = true
	session._own_career = true
	Contracts.reset()
	var s: Dictionary = Contracts._own()
	s.base = {"site":"violet","seed":9,"found":[1,1,1],"drills":[1,1,1],"mast":2,"dome":2,"wires":[3,3,3],"storms":2}
	check(Contracts.base().melt==0 and Contracts.base().decor==[0,1,1,0] and Contracts.base().dome==2,"A save of 0.47 is read")
	for client in Career.CLIENTS:
		s.rep[String(client)] = 100
		s.met.append(String(client))
	for row in CareerJobs.OFFICE: s.done[String(row.id)] = 1
	for d in [Vector3.UP,Vector3.DOWN,Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]: Contracts.add_scan(d)
	s.done.merge({"halfway_ice":1,"halfway_storm":1})
	check(Contracts.lock(Contracts.by_id(&"halfway_town"))=="First: Home, cold home",Contracts.lock(Contracts.by_id(&"halfway_town")))
	s.done["halfway_home"] = 1
	check(Contracts.accept(&"halfway_town")=="" and KryosBase.need()=={"lightbox":1,"meltbox":1,"shedbox":1} and Contracts.base().dome==2,"Then it opens: %s" % [KryosBase.need()])
	check(Career.at_hand()==1,"One is lent")
	s.puffin = 1
	var b0: Dictionary = Contracts.base().duplicate(true)
	b0.merge({"shed":2,"sleds":1},true)
	Contracts.set_base(b0)
	check(Career.at_hand()==0,"The own one is on Kryos")
	b0 = b0.duplicate(true)
	b0.gift = 1
	Contracts.set_base(b0)
	check(Career.at_hand()==1,"The borrowed one is on Kryos, the own one here")
	check(KryosBase.read({"mast":2,"dome":2,"melt":9,"tank":1e9,"sleds":44,"gift":9,"decor":[99,-4,"x",2]}).tank==7. and KryosBase.read({"sleds":2}).sleds==0,"Nonsense in a save is cut down")
	session.career = false
	Contracts.reset()
	Contracts.choose_site(&"glass")
	w.decode(FileAccess.get_file_as_string("res://data/colossus.json"))
	check(Contracts.accept(&"kryos_town")=="" and Contracts.base().dome==2 and Contracts.base().melt==0,"Creative: mast and dome stand already")
	await open_pad()
	await ticks(60)
	var kinds: Array = f.cargo.crates.values().map(func(c): return c.kind)
	kinds.sort()
	check(kinds==["lightbox","meltbox","shedbox"],"On the pad: %s" % [kinds])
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
	var Y = f.yard
	var p: CharacterBody3D = f.boarding.player
	var me: int = session.me()
	var up: Vector3 = f.world.up(p.global_position)
	var side: Vector3 = up.cross(Vector3.RIGHT).normalized()
	check(H.plots.size()==3 and I.task()=="Carry the box with the lights to its place" and H.mast and H.dome,I.task())
	for id in IDS:
		var c: CargoCrate = hold(H.BOX[id])
		await stand(H.here(id,.2)+side*1.4)
		f.cargo.run(me,"drop",[f.cargo._pack(f.cargo.hold_transform(p,c)),Vector3.ZERO,false])
		await ticks(90)
		check(I.what==["lever",H.ALL.find(id)],"%s: %s" % [id,I.words.text])
		I.act()
		await ticks(200)
		check(Contracts.base()[id]==H.READY[id] and H.more.has(id),"%s stands" % H.NAMES[id])
		await ticks(220)
	check(f.rocket.on_ground and not f.rocket.broken and f.rocket.linear_velocity.length()<.2,"The rocket did not mind the lights")
	# The melter.
	check(I.task()=="Run a cable from the mast to the melter",I.task())
	I.jam_in = [9999.,9999.,9999.]
	await stand(H.socket(3,1)+H.mast.node.global_basis.z*.9-up*.6)
	I.run(me,["cable",3])
	await stand(I._socket(I.MELT)+H.more.melt.node.global_basis.z*.9-up*.3)
	await ticks(4)
	check(I.what==["plug",I.MELT],str([I.what,I.words.text]))
	I.act()
	await ticks(5)
	check(Contracts.base().melt==2 and H.lead and Y.works(),"Power")
	f.rocket.fuel *= .4
	for row in f.rocket.stack.entries: row.remaining = row.get("remaining",0.)*.4
	f.rocket._update_mass()
	var empty: float = f.rocket.liquid_fuel()
	Y.tank = 0.
	check(I.task()=="Put a block of ice beside the funnel","%s, room %.2f" % [I.task(),Y.room()])
	var m: Node3D = H.more.melt.node
	f.cargo.spawn("core",Transform3D(m.global_basis.orthonormalized(),m.to_global(Vector3(.3,.4,1.3))))
	await ticks(60)
	check(Y.queue>.8 and f.cargo.crates.values().all(func(c): return c.kind!="core"),"It takes ice from the ground: %.2f" % Y.queue)
	f.cargo.spawn("core",Transform3D(m.global_basis.orthonormalized(),m.to_global(Y.MOUTH+Vector3(0,.8,0))))
	await ticks(90)
	check(Y.queue>1.4,"and out of the air: %.2f" % Y.queue)
	var soup: CargoCrate = f.cargo.spawn("soup",Transform3D(m.global_basis.orthonormalized(),m.to_global(Y.MOUTH+Vector3(0,.6,0))))
	await ticks(150)
	check(is_instance_valid(soup) and soup.global_position.distance_to(m.to_global(Y.MOUTH))>1.2,"Soup comes back, %.1f m" % soup.global_position.distance_to(m.to_global(Y.MOUTH)))
	f.cargo.remove(soup)
	await stand(m.to_global(Y.MOUTH)+up*.25)
	await ticks(12)
	check(p.tumble>0.,"So does he")
	await ticks(60*16)
	check(Y.tank>1.7 and Y.queue<.4,"Melted: %.2f, %.2f left" % [Y.tank,Y.queue])
	# The hose.
	await stand(I._socket(I.HOSE)+m.global_basis.z*1.0-up*.3)
	await ticks(4)
	check(I.what==["cable",I.HOSE],I.words.text)
	I.act()
	await ticks(4)
	check(I.plugs.get(me,-9)==I.HOSE and I.words.text.begins_with("Hose"),I.words.text)
	var foot: Vector3 = f.rocket.global_position+(m.global_position-f.rocket.global_position).slide(up).normalized()*4.4
	foot -= up*(f.ground.agl(foot)-.2)
	await stand(foot)
	await ticks(4)
	check(I.what==["plug",I.SHIP_PORT],I.words.text)
	I.act()
	await ticks(10)
	check(Y.hose and Y.line and not I.plugs.has(me),"The rocket drinks")
	await ticks(60*20)
	check(f.rocket.liquid_fuel()>empty+f.rocket.liquid_capacity()*.35,"Fuel %.0f, it was %.0f of %.0f" % [f.rocket.liquid_fuel(),empty,f.rocket.liquid_capacity()])
	check(Contracts.base().filled==1,"Counted")
	Y.tank = 6.
	await ticks(60*40)
	check(Y.full and Y.room()<.02,"To the brim, %.2f left in the tank" % Y.tank)
	check(Contracts.status()==Contracts.COMPLETE,"Done")
	I.jam = [false,false,false]
	var fed: float = Y.tank
	await ticks(60*30)
	check(Y.tank>fed+.1 and Y.tank<fed+1.,"The drills send some by themselves: +%.2f" % (Y.tank-fed))
	f.rocket.throttle = 0.
	# The shed.
	var P = f.puffins
	P.keys = false
	for v in P.list.values(): P.remove(v)
	var S: Node3D = H.more.shed.node
	var v = P.spawn(Transform3D(S.global_basis.orthonormalized(),S.to_global(Vector3(-.9,.25,4.6))))
	P.stand(p,S.to_global(Vector3(-2.4,.1,4.6)),-S.global_basis.z)
	await ticks(20)
	P.request("board",[v.id])
	await ticks(5)
	v.gas = .5
	for i in 240:
		if S.to_local(v.global_position).z<.5: break
		await physics_frame
	v.gas = 0.
	await ticks(60)
	P.request("leave")
	await ticks(150)
	check(Contracts.base().sleds==1 and S.to_local(v.global_position).z<1.8,"Driven in and counted: %s" % [S.to_local(v.global_position)])
	check(p.global_position.distance_to(S.global_position)<6.,"He gets out")
	# In the dome.
	for i in 4:
		await stand(at_home(Y.hand(i)-Vector3.UP*.40))
		await ticks(4)
		var before: int = Contracts.base().decor[i]
		check(I.what==["decor",i],"%d: %s" % [i,I.words.text])
		I.act()
		await ticks(3)
		check(Contracts.base().decor[i]==(before+1)%Y.COUNT[i],"changed")
	check(Y.decor.set.get_child_count()>=4,"%d things in the rooms" % Y.decor.set.get_child_count())
	# Another flight.
	await stand(at_home(Vector3(0,H.FLOOR+.05,.8)))
	Y.tank = 3.3
	Y.save()
	H.keep_ship()
	KryosBase.waking = true
	await open_pad()
	Y = f.yard
	await ticks(480)
	check(absf(Y.tank-3.3)<.2 and f.puffins.list.size()==1 and Contracts.base().sleds==1,"Tank %.2f, %d Puffin" % [Y.tank,f.puffins.list.size()])
	S = H.more.shed.node
	v = f.puffins.list.values()[0]
	check(absf(S.to_local(v.global_position).x)<1.6 and absf(S.to_local(v.global_position).y)<.8 and v.global_basis.z.dot(S.global_basis.z)<-.9,"It stands in the shed, nose out: %s" % [S.to_local(v.global_position)])
	v.freeze = true
	v.global_position = S.to_global(Vector3(0,.3,9.))
	await ticks(130)
	check(Contracts.base().sleds==0,"Taken out")
	check(f.rocket.on_ground and Y.room()<.05,"The rocket is still full")
	# It leaves with the hose on.
	Y._tell(["hose",me,[]])
	await ticks(3)
	check(Y.hose,"Hose on")
	f.boarding.enter_seat(f.boarding.hatches()[0].uid,"pilot")
	await ticks(20)
	f.pilot.toggle(f)
	await ticks(200)
	check(not Y.hose and f.airborne,"The hose lets go")
	KryosBase.waking = false
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)
