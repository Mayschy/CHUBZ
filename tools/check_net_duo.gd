extends "check_net_jobs.gd"
## Contracts for two and the parts of v0.0.42 with two real processes, started by
## tools/run_net_duo_checks.sh: both sit in one Duo, six crates in one hold, the jump seat.

const Rail=preload("res://tools/check_crew_chairs.gd")

func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"duo":
			if f==null: return {}
			return {"seat":f.boarding.seat,"uid":f.boarding.seat_uid,"out":f.boarding.outside,"eva":f.boarding.eva.active,"cells":f.rocket.stack.entries.filter(func(r): return r.id=="hold").map(func(r): return Cargo.contents(r)),
				"task":f.jobs.task(),"run":f.jobs.run,"status":Contracts.status(),"faults":f.faults.list.map(func(x): return x.kind),"carried":f.cargo.carried_by(session.me())!=null}
		"move":
			f.social.request("move",args[0])
			return true
		"cargo":
			f.cargo.run(session.me(),args[0],args[1]) if session.is_host() else f.cargo.request(args[0],args[1])
			return true
		"leave":
			f.boarding.disembark()
			return true
		_: return super.client_command(command,args)

func lift_off(f):
	f._ignite()
	f.throttle_command=0.
	await seconds(.6)

func hover(f,metres:float):
	var b=f.rocket
	var r:=Terrain.RADIUS+metres
	b.global_transform=Transform3D(Basis(),f.world.local(PackedFloat64Array([0.,r,0.])))
	b.linear_velocity=Vector3(900,300,0)
	b.angular_velocity=Vector3.ZERO
	for property in ["incoming","incoming_spin","residual"]:
		if property in b: b.set(property,Vector3.ZERO if property!="incoming" else b.linear_velocity)
	b.reset_physics_interpolation()
	f.airborne=true
	await seconds(.4)

func again(a:int,design:String,id:StringName,rail:=false):
	Contracts.decline()
	if flight():
		nav.go(nav.HALL)
		await until(func(): return hall()!=null and hall().net!=null and hall().net.ready_peers.has(a),60)
	workshop.decode(FileAccess.get_file_as_string("res://data/%s.json"%design))
	if rail: Rail.rail(workshop,1./3.,3.2,4)
	var why:=Contracts.accept(id)
	check(why=="" and workshop.valid(),"%s accepted %s"%[id,why])
	await on_pad(a)
	return flight()

func to_chair(f,a:int) -> bool:
	if f.chairs.list.is_empty(): return false
	var uid:int=f.chairs.list[0].uid
	if f.net.seats.get(uid,0)!=a: await ask(a,"seat",[uid])
	return await until(func(): return f.net.seats.get(uid,0)==a,4)

func done_in(limit:=12.) -> bool:
	return await until(func(): return Contracts.status()==Contracts.COMPLETE,limit)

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
	check(Contracts.lock(Contracts.by_id(&"duo_wave"))=="Takes two","Alone: %s"%Contracts.lock(Contracts.by_id(&"duo_wave")))
	workshop.decode(FileAccess.get_file_as_string("res://data/freighter.json"))
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.5)
	check(Contracts.lock(Contracts.by_id(&"duo_wave"))=="" and Contracts.offers(&"office").any(func(c): return c.id==&"duo_wave"),"With a friend it is on the list")

	# One capsule, two seats, six crates.
	var f=await again(a,"freighter",&"duo_sign")
	var duo:Dictionary=f.rocket.stack.entries.filter(func(r): return r.id=="duo")[0]
	var g:Dictionary=await ask(a,"duo")
	check(f.boarding.seat=="pilot" and f.boarding.seat_uid==int(duo.uid) and g.seat=="passenger" and int(g.uid)==(int(duo.uid) | RocketStack.OPPOSITE),"Pilot and friend in one Duo (%s, %s)"%[g.seat,g.uid])
	check(f.cockpit.enable() and is_instance_valid(f.cockpit.interior),"The pilot has a cabin")
	var hold:Dictionary=f.rocket.stack.entries.filter(func(r): return r.id=="hold")[0]
	var goods:=["L","S","eggs","L","","S"]
	for i in 6: Cargo.set_slot(hold,i,goods[i],.5 if i==2 else 1.)
	f.rocket.stack.refresh_cargo()
	f.rocket._update_mass()
	await seconds(1.)
	g=await ask(a,"duo")
	check(g.cells==[goods],"Six cells on the guest's screen: %s"%[g.cells])
	var bay=f.cargo.bays()[0]
	check(bay.slots.size()==6 and bay.beams.size()==6 and bay.doors.size()==2,"Six beams, two doors")
	for i in 6: Cargo.set_slot(hold,i,"")
	await lift_off(f)
	await hover(f,72000.)
	await land(f,surface(&"home",80.))
	check(await done_in() and Contracts.last_reward.friends==1,"Two signatures")
	await seconds(.6)
	g=await ask(a,"duo")
	check(g.status=="complete","The guest signed too")

	# The jump seat.
	f=await again(a,"hopper",&"duo_wave",true)
	check(await to_chair(f,a),"Alfa sits outside")
	await lift_off(f)
	await hover(f,3000.)
	await ask(a,"move",[5])
	await seconds(1.)
	check(not f.jobs.run.waved,"Too low for a wave")
	await seconds(4.)
	await hover(f,8000.)
	await ask(a,"move",[5])
	await seconds(1.)
	check(f.jobs.run.waved,"Waved at %d m"%f.rocket.altitude())
	await land(f,surface(&"home",80.))
	check(await done_in(),"Fresh air")

	f=await again(a,"hopper",&"kettle_outside",true)
	check(f.jobs.goal()==&"kettle","The way is on the screen: %s"%f.jobs.goal())
	await to_chair(f,a)
	await lift_off(f)
	await hover(f,9000.)
	await land(f,surface(&"kettle",60.))
	check(f.jobs.run.outside and await done_in(),"Open-top")
	f=await again(a,"hopper",&"kettle_outside",true)
	await lift_off(f)
	await hover(f,9000.)
	await land(f,surface(&"kettle",60.))
	await seconds(3.)
	check(not f.jobs.run.outside and Contracts.active(),"Inside does not count")

	f=await again(a,"hopper",&"duo_fire",true)
	await to_chair(f,a)
	await lift_off(f)
	await hover(f,11000.)
	check(await until(func(): return not f.faults.list.is_empty(),4) and f.faults.list[0].kind=="fire","The engine burns on request")
	g=await ask(a,"duo")
	check(g.faults==["fire"],"and the guest sees it")
	f.faults.list[0].fix=.999
	f.faults.holders[a]=["fire",f.faults.list[0].uid,1.,f.faults.clock+9.]
	check(await until(func(): return f.faults.mended>0,4),"Out")
	await land(f,surface(&"home",80.))
	check(await done_in(),"Fire drill")

	f=await again(a,"freighter",&"halfway_photo")
	await lift_off(f)
	await hover(f,120000.)
	await ask(a,"leave")
	f.boarding.disembark()
	check(await until(func(): return f.net.eva_crew.size()==2,5),"Both are outside: %s"%f.net.eva_crew)
	await seconds(.6)
	f.social.request("move",5)
	await seconds(1.)
	check(Contracts.active(),"One wave is no group")
	await seconds(4.)
	f.social.request("move",5)
	await ask(a,"move",[5])
	check(await done_in(3.),"Group photo")
	await host_leaves([a],"duo")
	Contracts.reset()
	finish()
