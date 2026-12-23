extends "check_net_buddy_beat.gd"
## Jobs of the career with two real processes, started by tools/run_net_jobs_checks.sh: the guest
## sees offers, progress, the pay banner and what opened, and cannot sit on a passenger.

func jobs():
	return flight().jobs if flight() else null

func terminal() -> Dictionary:
	var desk=hall().contracts
	if not desk.board: desk.build_window()
	desk.refresh_board()
	var c=desk.career
	return {"career":c!=null,"rows":c.rows.keys() if c else [],"balance":c.balance.text if c else "","accept":c.accept_button.disabled if c else false,
		"offers":Contracts.offers(&"kettle").map(func(o): return [String(o.id),Contracts.lock(o)]),"refusal":Contracts.accept(&"kettle_tea"),
		"level":Career.level(&"kettle"),"met":Contracts.met(&"kettle")}

func view() -> Dictionary:
	var j=jobs()
	if j==null: return {}
	var st=flight().station
	return {"goal":String(j.goal()),"map":String(flight().chart.goal),"task":j.task(),"line":st.goal_line.text,"gauges":st.gauges.visible,"gauge":" | ".join(st.gauges.cells.map(func(c): return c.label.text)),
		"riding":String(j.riding),"seat":j.seat_uid,"run":j.run,"note":j.note,"banner":st.banner.visible,"title":st.banner_title.text,"sub":st.banner_sub.text,"pay":st.banner_pay.text,"pay_on":st.banner_pay.visible,
		"new":st.banner_new.text,"reward":Contracts.last_reward,"status":Contracts.status(),"money":Career.money(),"level":Career.level(&"kettle"),"mine":flight().boarding.seat_uid,
		"taken":flight().boarding.taken.keys(),"notice":flight().boarding.notice,"crates":flight().cargo.crates.size(),"goods":flight().cargo.crates.values().map(func(c): return [c.kind,c.cond]),"blasts":flight().cargo.care.shown,
		"bay":flight().rocket.stack.entries.filter(func(r): return r.id=="cargo").map(func(r): return Cargo.conditions(r))}

func client_command(command:String,args:Array):
	match command:
		"terminal": return terminal()
		"jobs": return view()
		"seat":
			flight().net.request_seat(args[0])
			return true
		_: return super.client_command(command,args)

func surface(id:StringName,metres:=20.) -> PackedFloat64Array:
	var s:=Stations.by_id(id) if id!=&"home" else {"dir":Vector3.UP,"level":0.}
	var d:=Stations.direction(s)
	d=(d+Vector3(0,0,1).cross(d).normalized()*metres/Terrain.RADIUS).normalized()
	var p:Vector3=d*(Terrain.RADIUS+float(s.level))
	return PackedFloat64Array([p.x,p.y,p.z])

func down(f) -> bool:
	return await until(func(): return f.jobs.rested>1.2,25)

func on_pad(a:int) -> bool:
	nav.go(nav.PAD)
	await until(func(): return jobs()!=null and flight().net!=null and flight().net.ready_peers.has(a),60)
	flight().faults.wait=1e12
	await seconds(1.)
	return flight()!=null

func host_run():
	session.nick="Hosty"
	session.career=true      # not stored: both processes share one profile here
	session._own_career=true
	Contracts.reset()
	var s:Dictionary=Contracts._own()
	for client in Career.CLIENTS: s.rep[String(client)]=80
	s.rep["kettle"]=20
	s.met=["kettle"]
	s.money=60000
	for row in CareerJobs.OFFICE: s.done[String(row.id)]=1
	check(workshop.decode(FileAccess.get_file_as_string("res://data/hopper.json")) and workshop.valid(),"Hopper")
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.5)
	var t:Dictionary=await ask(a,"terminal")
	var mine:Array=Contracts.offers(&"kettle").map(func(o): return [String(o.id),Contracts.lock(o)])
	check(t.career and t.offers==mine and t.level==1 and t.met,"The guest sees the same offers: %s"%[t.offers])
	check(t.balance.contains("60 000") and t.accept and t.refusal!="","Balance yes, accepting no: %s, %s"%[t.balance.strip_edges(),t.refusal])

	# Crates from the station, 26 reputation after it: the next level opens.
	check(Contracts.accept(&"kettle_dishes")=="","The host takes the plates")
	await on_pad(a)
	var f=flight()
	var g:Dictionary=await ask(a,"jobs")
	check(g.goal=="kettle" and g.map=="kettle" and g.line.contains("LOST PROPERTY") and g.crates==0,"The guest is sent to Kettle Flats: %s"%g.line)
	f._ignite()
	f.throttle_command=0.
	await seconds(.5)
	await land(f,surface(&"kettle"))
	check(await down(f),"Down at Kettle Flats")
	await until(func(): return f.cargo.crates.size()==2,6)
	await seconds(1.)
	g=await ask(a,"jobs")
	check(f.cargo.crates.size()==2 and g.crates==2,"Both see two crates")
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	for row in f.rocket.stack.entries:
		if row.id=="cargo": row.cargo=["hens","S"]
	f.rocket.stack.refresh_cargo()
	await seconds(1.5)
	g=await ask(a,"jobs")
	check(f.jobs.collected() and g.goal=="home" and g.run.picked,"Loaded: the guest is sent home (%s)"%g.task)
	await land(f,surface(&"home",60.))
	check(await down(f),"Down at the spaceport")
	for row in f.rocket.stack.entries:
		if row.id=="cargo": row.erase("cargo")
	f.rocket.stack.refresh_cargo()
	for i in 2:
		var spot:Vector3=f.world.local(surface(&"home",20.+2.*i))
		spot-=f.world.up(spot)*(f.ground.agl(spot)-.5)
		f.cargo.spawn(["hens","S"][i],Transform3D(Basis(),spot))
	var purse:=Career.money()
	check(await until(func(): return Contracts.status()==Contracts.COMPLETE,12),"The plates are home")
	await seconds(1.)
	g=await ask(a,"jobs")
	check(g.banner and g.pay_on and g.pay.contains("3 500") and g.pay.contains("Crumb"),"Pay banner on the guest's screen: %s"%g.pay)
	check(g.new.contains(workshop.CATALOG["titan"].title) and g.reward.get("opened")==["titan"],"And what opened: %s"%g.new)
	check(g.money==Career.money() and g.money==purse+3500 and g.level==2,"Same money and level (%d, %d)"%[g.money,g.level])

	# A passenger takes a seat nobody else can have.
	Contracts._own().rep["kettle"]=75
	Contracts.decline()
	nav.go(nav.HALL)
	await until(func(): return hall()!=null and hall().net!=null and hall().net.ready_peers.has(a),60)
	workshop.decode(FileAccess.get_file_as_string("res://data/polar.json"))
	check(Contracts.accept(&"kettle_holiday")=="","The host takes Crumb along")
	await on_pad(a)
	f=flight()
	f._ignite()
	f.throttle_command=0.
	await seconds(.5)
	await land(f,surface(&"kettle"))
	check(await until(func(): return f.jobs.riding==&"kettle",30),"Crumb is aboard")
	await seconds(1.)
	var uid:int=f.jobs.seat_uid
	g=await ask(a,"jobs")
	check(g.riding=="kettle" and g.seat==uid and uid in g.taken and g.mine!=uid,"The guest knows who sits where")
	check(g.goal=="home" and g.task.contains("Crumb is aboard"),"And where to: %s"%g.task)
	await ask(a,"seat",[uid])
	await seconds(.8)
	g=await ask(a,"jobs")
	check(g.mine!=uid and not f.net.seats.has(uid),"The guest cannot sit on Crumb: %s"%g.notice)
	# The rocket is lost: Crumb turns up at home, the contract runs on.
	f.rocket._break_up(f.rocket.position)
	check(await until(func(): return f.jobs.riding==&"",5),"Rocket lost")
	await seconds(.8)
	g=await ask(a,"jobs")
	check(g.riding=="" and g.seat==-1 and g.status=="active" and g.title=="PASSENGER LOST" and g.sub.contains("Crumb"),"The guest hears about Crumb: %s"%g.sub)
	Contracts.decline()

	# A limit fails for both.
	check(Contracts.accept(&"kettle_soup")=="","Soup")
	await on_pad(a)
	f=flight()
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	for row in f.rocket.stack.entries:
		if row.id=="cargo": row.cargo=["soup","soup"]
	f.rocket.stack.refresh_cargo()
	await seconds(1.)
	f._ignite()
	await seconds(3.)
	g=await ask(a,"jobs")
	check(g.gauges and g.gauge.contains("left") and g.run.clock>.5,"The guest sees the clock: %s"%g.gauge)
	f.jobs.run.clock=18.*60.
	await seconds(1.)
	g=await ask(a,"jobs")
	check(g.note==f.jobs.note and g.note!="" and g.title=="NOT THIS TIME","And that it is too late: %s"%g.note)
	# The goods on the guest's screen.
	for row in f.rocket.stack.entries:
		if row.id=="cargo": Cargo.set_condition(row,1,.5)
	var spot:Vector3=f.world.local(surface(&"home",40.))
	spot-=f.world.up(spot)*(f.ground.agl(spot)-.3)
	var tnt:CargoCrate=f.cargo.spawn("dynamite",Transform3D(Basis(),spot))
	await seconds(.4)
	tnt.cond=.4
	await seconds(.5)
	g=await ask(a,"jobs")
	check(g.goods.any(func(c): return c[0]=="dynamite" and c[1]<.7),"The guest sees nervous dynamite: %s"%[g.goods])
	check(g.bay.size()==1 and absf(g.bay[0][1]-.5)<.06,"and what happened in the bay: %s"%[g.bay])
	tnt.cond=0.
	await seconds(1.)
	g=await ask(a,"jobs")
	check(g.blasts==1 and f.cargo.care.shown==1 and not g.goods.any(func(c): return c[0]=="dynamite"),"Both see it go off (%d)"%g.blasts)
	await host_leaves([a],"jobs")
	Contracts.reset()
	finish()
