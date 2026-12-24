extends "check_net_jobs.gd"
## Latch with two real processes, started by tools/run_net_latch_checks.sh: the guest hears the
## same radio, talks from the own seat and sees the contract the host takes at the port.

const Lines := preload("res://scripts/people/lines.gd")


func latch() -> Dictionary:
	var f=flight()
	if f==null: return {}
	var p=f.people
	return {"state":f.orbital.state,"seat":f.boarding.seat,"there":p.crew.has(&"halfway"),"addressed":String(p.addressed()),"talk":String(p.talk.client),
		"said":p.talk.line.text if p.talk.client!=&"" else "","caption":p.caption_text.text,"offers":p.talk.offers.size(),
		"shut":p.talk.go.disabled if p.talk.client!=&"" and p.talk.go else false,"note":p.talk.note.text if p.talk.client!=&"" else "","window":p.latch.window()}


func client_command(command:String,args:Array):
	match command:
		"latch": return latch()
		"talk":
			if args[0]: flight().people.talk.open(&"halfway")
			else: flight().people.talk.close()
			return latch()
		_: return super.client_command(command,args)


func host_run():
	session.nick="Hosty"
	session.career=true
	session._own_career=true
	Contracts.reset()
	var s:Dictionary=Contracts._own()
	for client in Career.CLIENTS: s.rep[String(client)]=80
	s.met=["halfway"]
	s.money=60000
	check(workshop.decode(FileAccess.get_file_as_string("res://data/courier.json")) and workshop.valid(),"Courier")
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.5)
	check(await on_pad(a),"On the pad")
	var f=flight()
	var o=f.orbital
	f.launched=true
	f.airborne=true
	f.stage=2
	f.rocket.freeze=false
	o.met=true
	o.phase=1.-o.rate()*o.clock
	var c:PackedFloat64Array=o.coords(o.clock)
	f.world.origin=Vector3i(int(c[0]),int(c[1]-Terrain.RADIUS),int(c[2]))
	if f.stage<3: f._ignite()
	await seconds(.2)
	var b=f.rocket
	await seconds(.5)
	var frame:Transform3D=o.frame(o.clock)
	b.global_transform=frame*Transform3D(Basis(),Vector3(0,-90,0)-o.face(b))
	b.linear_velocity=o.velocity(o.clock)+frame.basis.y*4.
	b.angular_velocity=Vector3.ZERO
	b.reset_physics_interpolation()
	check(await until(func(): return o.docked(),90),"Docked")
	await seconds(2.)
	var g:Dictionary=await ask(a,"latch")
	check(g.state==o.DOCKED and g.there and g.caption!="" and Lines.SAY[&"halfway"].values().any(func(list): return g.caption in list),"The guest is there and hears \"%s\""%g.get("caption"))
	check(g.caption in Lines.SAY[&"halfway"].landed and f.people.caption_text.text in Lines.SAY[&"halfway"].landed,"A slow approach gets no remark on either side")
	check(g.window<6.5 and g.addressed=="halfway","The guest may talk from the %s seat, %.1f m from the glass"%[g.seat,g.window])
	g=await ask(a,"talk",[true])
	check(g.talk=="halfway" and g.said!="" and g.offers>=2 and g.shut and g.note=="The host picks the contract.","Offers yes, accepting no: \"%s\", %d, %s"%[g.said,g.offers,g.note])
	await seconds(1.)
	check((await ask(a,"latch")).talk=="halfway","The window stays open")
	check(f.people.addressed()==&"halfway","The host talks at the same time")
	f.people.talk.open(&"halfway")
	f.people.talk.accept()
	await seconds(1.)
	g=await ask(a,"latch")
	check(Contracts.active() and g.note!="The host picks the contract.","The guest sees what was taken: %s"%g.note)
	f.people.talk.close()
	o.undock()
	await seconds(1.5)
	g=await ask(a,"latch")
	check(g.state==o.LEAVING and g.talk=="","Letting go closes the window for both")
	await host_leaves([a],"latch")
	finish()
