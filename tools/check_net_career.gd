extends "check_net_buddy_beat.gd"
## Career rules and breakdowns with two real processes, started by tools/run_net_career_checks.sh.

func faults():
	return flight().faults if flight() else null

func rules_state() -> Dictionary:
	var x=faults()
	if x==null: return {"career":session.career}
	return {"career":session.career,"book":Contracts.book(),"money":Career.money(),"level":Career.level(&"kettle"),"list":x.packed(),"signs":x.signs.size(),"repairs":x.repairs,
		"engine":x.engine_out(),"dark":x.lights_out(LEFT),"rating":flight().rocket.bus.rating()}

func client_command(command:String,args:Array):
	match command:
		"now": return rules_state()
		"hold": key(args[0],args[1])
		"seat": flight().net.request_seat(args[0])
		"again": come_back.call_deferred()
		"own": return session._own_career
		_: return super.client_command(command,args)
	return true

func come_back():
	came_back=true
	session.leave("",false)
	await seconds(1.)
	check(session.join("127.0.0.1:%d"%port)==OK,"Joining again")
	await until(func(): return session.online() and faults()!=null,30)
	came_back=false

func host_run():
	session.nick="Hosty"
	session.career=true      # not stored: both processes share one profile here
	session._own_career=true
	Contracts.reset()
	Contracts._own().money=100000
	for client in Career.CLIENTS: Contracts._own().rep[String(client)]=100
	check(workshop.decode(FileAccess.get_file_as_string("res://data/kryos_express.json")) and workshop.valid(),"Kryos Express")
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.)
	var g:Dictionary=await ask(a,"now")
	check(g.career and not await ask(a,"own"),"The guest plays by the host's rules and keeps the own choice")
	var cost:=Career.cost(workshop.layout)
	nav.go(nav.PAD)
	await until(func(): return faults()!=null and flight().net!=null and flight().net.ready_peers.has(a),60)
	var f=flight()
	var x=f.faults
	await ask(a,"seat",[LEFT])
	check(await until(func(): return f.net.seats.get(LEFT)==a,5),"Guest sits in Horizon")
	check(x._manned(LEFT),"The host knows Horizon is manned")
	var wing:int=f.rocket.bus.panels[0].uid
	g=await ask(a,"now")
	check(Career.money()==100000-cost and g.money==Career.money() and g.level==5,"The guest sees the till after the rocket is paid: %s"%[g.get("money")])
	x.strike("lights",LEFT)
	x.strike("solar",wing)
	await seconds(.6)
	g=await ask(a,"now")
	check(g.dark and g.signs==2 and g.list.size()==2 and g.book==Contracts.CAREER,"Both faults reach the guest: %s"%[g.list])
	check(is_equal_approx(g.rating,f.rocket.bus.rating()),"Same power on both computers")

	# From a seat with K: slow, and the bar runs on both computers.
	await ask(a,"hold",[KEY_K,true])
	await seconds(4.)
	g=await ask(a,"now")
	check(x.list[0].fix>.1 and x.list[0].fix<.5 and absf(g.list[0][2]-x.list[0].fix)<.12,"The guest's repair counts: %.2f here, %.2f there"%[x.list[0].fix,g.list[0][2]])
	check(await until(func(): return x.list.size()==1,25),"The guest repairs the lights")
	await ask(a,"hold",[KEY_K,false])
	await seconds(.5)
	g=await ask(a,"now")
	check(not g.dark and g.repairs==1 and x.repairs==1,"Light again on both computers")

	# A guest who comes back finds the fault still there.
	probe.rpc_id(a,"run","again",[])
	await until(func(): return session.players.size()==1,20)
	await until(func(): return peer_named("Alfa") not in [0,a] and f.net.ready_peers.has(peer_named("Alfa")),40)
	a=peer_named("Alfa")
	await seconds(1.5)
	g=await ask(a,"now")
	check(g.career and g.list.size()==1 and g.list[0][0]=="solar","A late guest sees the broken wing: %s"%[g.get("list")])
	x._hold(1,wing,"solar",.4)
	check(await until(func():
		x._hold(1,wing,"solar",.4)
		return x.list.is_empty(),5),"The host repairs the wing")
	await seconds(.5)
	g=await ask(a,"now")
	check(g.list.is_empty() and g.signs==0,"Nothing broken on the guest's side")
	await host_leaves([a],"Career")
	finish()
