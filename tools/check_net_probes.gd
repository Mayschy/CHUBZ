extends "check_net_duo.gd"
## Scan probes over Kryos online (v0.0.44.5), started by tools/run_net_probes_checks.sh: the guest
## opens the bay, takes a probe and pushes it; the map is the same on both machines.

func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"probes":
			if f==null: return {}
			return {"icy":f.world.icy,"eva":f.boarding.eva.active,"held":f.probes.held.keys(),"models":f.probes.models.size(),"cover":Contracts.coverage(),"flying":f.probes.flying.size(),"open":f.cargo.door_open.size(),
				"left":f.probes.left(f.rocket.stack.entries.filter(func(r): return r.id=="cargo")[0])}
		"probe":
			if args[0]=="push": args=["push",f.world.planet(f.boarding.player.global_position),args[1]]
			f.probes._ask(args)
			return true
		_: return super.client_command(command,args)


func host_run():
	session.nick="Hosty"
	session.career=true
	session._own_career=true
	Contracts.reset()
	var s:Dictionary=Contracts._own()
	for client in Career.CLIENTS:
		s.rep[String(client)]=100
		s.met.append(String(client))
	s.money=90000
	for row in CareerJobs.OFFICE: s.done[String(row.id)]=1
	workshop.decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.5)
	var f=await again(a,"kryos_express",&"halfway_eyes")
	check(await until(func(): return f.cargo.crates.values().any(func(c): return c.kind=="probes"),4),"The rack waits on the pad")
	Cargo.set_slot(f.rocket.stack.entries.filter(func(r): return r.id=="cargo")[0],0,"probes")
	await lift_off(f)
	f.switch_frame(true)
	var b=f.rocket
	b.freeze=false
	b.global_transform=Transform3D(Basis(),f.world.local(PackedFloat64Array([0.,92000.,0.])))
	b.linear_velocity=Vector3(318,0,0)
	b.angular_velocity=Vector3.ZERO
	for property in ["incoming","incoming_spin","residual"]:
		if property in b: b.set(property,Vector3.ZERO if property!="incoming" else b.linear_velocity)
	b.reset_physics_interpolation()
	f.airborne=true
	await seconds(1.5)
	var g:Dictionary=await ask(a,"probes")
	check(g.icy and g.left==6,"The guest is over Kryos with six probes: %s"%g)
	await ask(a,"leave")
	check(await until(func(): return f.net.eva_crew.has(a),5),"The guest is outside")
	await seconds(.6)
	var uid:int=f.cargo.bays()[0].uid()
	await ask(a,"probe",["open",uid])
	check(await until(func(): return f.cargo.bays()[0].open>.8,4),"He opened the bay")
	await ask(a,"probe",["take",uid])
	await seconds(.7)
	g=await ask(a,"probes")
	check(f.probes.held.has(a) and f.probes.models.size()==1 and g.held==[a] and g.models==1 and g.left==5,"A probe in his hands on both screens: %s"%g)
	var up:Vector3=b.world.radial(b.global_position).normalized()
	await ask(a,"probe",["push",-up])
	await seconds(1.)
	g=await ask(a,"probes")
	check(f.probes.flying.size()==1 and g.flying==1 and g.models==0,"Both see it go")
	await seconds(8.)
	g=await ask(a,"probes")
	check(Contracts.coverage()>.3 and absf(g.cover-Contracts.coverage())<.001,"The same map: %.2f"%g.cover)
	for k in 3:
		await ask(a,"probe",["take",uid])
		await seconds(.5)
		up=b.world.radial(b.global_position).normalized()
		await ask(a,"probe",["push",(-up).rotated(Vector3.BACK.cross(up).normalized(),.9).rotated(up,TAU*k/3.)])
		await seconds(8.5)
	g=await ask(a,"probes")
	check(Contracts.mapped() and g.cover>=.8,"Mapped together: %.2f"%g.cover)
	check(await done_in(5.),"Latch pays: %s"%[Contracts.last_reward])
	await host_leaves([a],"probes")
	Contracts.reset()
	finish()
