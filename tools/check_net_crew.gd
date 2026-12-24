extends "check_net_buddy_beat.gd"

const Rail=preload("res://tools/check_crew_chairs.gd")
var crowd:=int(OS.get_cmdline_user_args()[OS.get_cmdline_user_args().find("--players")+1]) if "--players" in OS.get_cmdline_user_args() else 2
## The crew of v0.0.40 with two real processes, started by tools/run_net_crew_checks.sh.

func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"out":
			f.boarding.disembark()
			return true
		"me":
			if f==null: return {}
			var p=f.boarding.player
			return {"out":f.boarding.outside,"at":f.world.planet(p.global_position) if p else null,"far":p.global_position.distance_to(f.rocket.global_position) if p else 0.,
				"agl":f.ground.agl(p.global_position) if p else 0.,"remote":f.boarding.remote,"spool":f.ignite_wait.shown,"banner":f.station.banner_title.text if f.station.banner.visible else "","title":f.mission.outcome}
		"seat":
			f.net.request_seat(args[0])
			return true
		"drive":
			f.chairs.test_drive=Vector2(args[0],args[1])
			return true
		"item":
			f.social.request("slot",args[0])
			return true
		"use":                       # the left mouse button
			f.social.test_use=args[0]
			return true
		"key":
			var e:=InputEventKey.new()
			e.physical_keycode=args[0]
			e.keycode=args[0]
			e.pressed=args[1]
			Input.parse_input_event(e)
			return true
		"chair":
			var c:Dictionary=f.chairs.of(args[0])
			return {"seat":f.boarding.seat,"active":f.chairs.active,"section":c.section,"y":c.y,"angle":c.angle,"closed":c.closed,"hood":c.hood,"words":f.chairs.hint.text,"in":f.chairs.way_in(),"out":f.chairs.way_out(),
				"job":f.faults.job.get("text",""),"broken":f.faults.list.size(),"tip":f.social.hint,"persons":f.chairs.list.filter(func(x): return x.person!=null).size()}
		_: return super.client_command(command,args)

## The jump seat: the guest leaves his module for it, drives, repairs, feels the heat, goes away with a stage.
func chair(a:int):
	var b:=peer_named("Bruno") if crowd>2 else 0
	var made:int=Rail.rail(workshop,1./3.,3.2,4)
	Rail.rail(workshop,7./3.,3.2,4)       # with two players it is the host's

	nav.go(nav.HALL)
	await seconds(3.)
	await on_pad(a)
	var f=flight()
	check(f.chairs.list.size()==2 and f.chairs.list[0].sections.size()==made,"A rail of %d sections"%made)
	if f.chairs.list.is_empty(): return
	var c:Dictionary=f.chairs.list[0]
	if b and f.net.kind_of(f.net.my_seat_of(a))=="chair":      # the module goes to the lower id
		var other:=a
		a=b
		b=other
	if b:
		check(f.net.seats.values().count(b)==1 and f.net.kind_of(f.net.my_seat_of(b))=="chair","No module left: Bruno starts in a jump seat")
		c=f.chairs.list.filter(func(x): return not f.net.seats.has(x.uid))[0]
	var g:Dictionary=await ask(a,"chair",[c.uid])
	check(g.seat=="passenger" and g.out==c.uid,"The guest starts in the module and may climb out (%s, %s)"%[g.seat,g.out])
	await ask(a,"key",[KEY_E,true])
	await ask(a,"key",[KEY_E,false])
	await until(func(): return f.net.seats.get(c.uid,0)==a,5)
	await seconds(.5)
	g=await ask(a,"chair",[c.uid])
	check(g.seat=="chair" and g.active,"E: in the jump seat, first person")
	check(c.person!=null and g.persons==1+int(b>0),"Both see him in it")
	await ask(a,"drive",[1.,1.])
	await seconds(2.)
	await ask(a,"drive",[0.,0.])
	await seconds(1.)
	g=await ask(a,"chair",[c.uid])
	check(g.angle>.8 and absf(g.angle-c.angle)<.02 and g.section==c.section and absf(g.y-c.y)<.03,"He drives, the host sees the same: %.2f / %.2f rad, %.2f / %.2f m"%[g.angle,c.angle,g.y,c.y])
	if b:
		g=await ask(b,"chair",[c.uid])
		check(absf(g.angle-c.angle)<.02 and g.section==c.section and g.persons==2,"Bruno sees both chairs: %.2f rad, %d sitters"%[g.angle,g.persons])
	# P is his too.
	await ask(a,"key",[KEY_P,true])
	await ask(a,"key",[KEY_P,false])
	await seconds(.6)
	check(f.rocket.recovery.chute_state=="Armed" and f.social.hint.begins_with(session.player_name(a)+" armed"),"P by Alfa, everybody reads it: %s"%f.social.hint)
	f.jobs.key(1,"chute")
	# Into the air, a leak beside him.
	f.guide()
	await until(func(): return f.launched and f.ground.agl(f.rocket.position)>300,40)
	check(f.watch.gap(a)==0. and not f.watch.lost,"He flies with the rocket")
	var tank:=-1
	for i in f.rocket.stack.entries.size():
		if f.rocket.stack.entries[i].id=="wide" and (tank<0 or absf(f.rocket.stack.positions[i].y-f.rocket.stack.positions[c.index].y)<absf(f.rocket.stack.positions[tank].y-f.rocket.stack.positions[c.index].y)): tank=i
	f.faults.strike("leak",int(f.rocket.stack.entries[tank].uid))
	await seconds(.6)
	g=await ask(a,"chair",[c.uid])
	check(g.broken==1 and g.job=="2   Take the wrench","The leak is within his reach: %s"%g.job)
	await ask(a,"item",[6])
	await seconds(.4)
	await ask(a,"use",[true])
	await seconds(.8)
	check(c.work==2 and f.social.spraying(a) and f.faults.list[0].fix<.01,"Powder does nothing for a leak, but everybody sees it")
	await ask(a,"use",[false])
	await ask(a,"item",[1])
	await seconds(.6)
	g=await ask(a,"chair",[c.uid])
	check(c.work==4 and g.job=="Hold LMB   Repair","The wrench in his hand: %s"%g.job)
	await ask(a,"use",[true])
	await seconds(1.5)
	check(c.work==1,"The host sees it turn")
	await until(func(): return f.faults.list.is_empty(),9)
	await ask(a,"use",[false])
	check(f.faults.list.is_empty() and f.faults.mended==1,"Repaired from the jump seat in flight")
	# Heat.
	f.chairs.test_heat=140.
	await seconds(2.)
	g=await ask(a,"chair",[c.uid])
	check(g.closed and g.hood>.9,"The hood closes on both machines")
	f.chairs.test_heat=60.
	await seconds(2.)
	g=await ask(a,"chair",[c.uid])
	check(not g.closed and g.hood<.1,"and opens in the cold")
	f.chairs.test_heat=-1.
	# The host leaves his cockpit for a chair: nobody else gets it.
	f.pilot.mode=""
	f.throttle_command=0.
	await seconds(.5)
	var other:Array=f.chairs.list.filter(func(x): return not f.net.seats.has(x.uid))
	if other:
		var own:int=f.net.my_seat_of(1)
		f.chairs.ride(other[0].uid)
		await seconds(.4)
		check(f.boarding.seat=="chair" and f.eva_busy() and f.chairs.pilot_out(),"The host rides, the engines are locked")
		await ask(a,"seat",[own])
		await seconds(.5)
		check(not f.net.seats.has(own),"His cockpit waits for him")
		f.chairs.return_home()
		await seconds(.4)
		check(f.net.seats.get(own,0)==1 and f.boarding.seat=="pilot","and he is back in it")
	# Home through the module, then away with a dropped stage.
	await ask(a,"drive",[-.6,1.])
	await seconds(5.)
	await ask(a,"drive",[0.,0.])
	g=await ask(a,"chair",[c.uid])
	check(g.in>=0,"At the top the module is within reach")
	await ask(a,"key",[KEY_E,true])
	await ask(a,"key",[KEY_E,false])
	await until(func(): return f.net.seats.get(int(g.in),0)==a,5)
	await seconds(.4)
	g=await ask(a,"chair",[c.uid])
	check(g.seat=="passenger" and not g.active and g.persons==int(b>0) and c.person==null,"E: inside again, the chair is empty")

func on_pad(a:int) -> bool:
	nav.go(nav.PAD)
	await until(func(): return flight()!=null and flight().net!=null and flight().net.ready_peers.has(a),60)
	flight().faults.wait=1e12
	await seconds(1.)
	return flight()!=null

func host_run():
	session.nick="Hosty"
	session.career=false
	session._own_career=false
	Contracts.reset()
	check(workshop.decode(FileAccess.get_file_as_string("res://data/hopper.json")) and workshop.valid(),"Hopper")
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==crowd,60),"Everybody joined")
	var a:=peer_named("Alfa")
	await seconds(1.5)
	await on_pad(a)
	# The rocket leaves without Alfa.
	await ask(a,"out")
	await seconds(1.)
	var f=flight()
	f.guide()
	check(f.ignite_wait.running() and not f.launched,"The engines spool up first (%s %s %s %s)"%[f.guided_design,f.pilot.mode,f.pilot.status,f.staging.ready()])
	await seconds(1.5)
	var g:Dictionary=await ask(a,"me")
	check(not f.launched and g.spool,"The guest sees and hears it")
	check(await until(func(): return f.launched,4),"Then it goes")
	var deep:=0.
	var high:=0.
	var most:=0.
	for i in 70:
		await seconds(.7)
		if flight()!=f or f.watch.lost: break
		g=await ask(a,"me")
		if g.is_empty() or not g.out: break
		deep=minf(deep,g.agl)
		if i>12: high=maxf(high,g.agl)
		most=maxf(most,g.far)
	check(deep>-.5 and high<1. and most>1500.,"Alfa stands on the ground all the time (%.1f..%.1f m), the rocket %.0f m away"%[deep,high,most])
	check(await until(func(): return f.watch.lost==a,25),"Too far: crew lost at %.0f m"%f.watch.far.get(a,0.))
	await seconds(.5)
	g=await ask(a,"me")
	check(g.title=="CREW LOST" and g.banner=="CREW LOST","Both read it: %s"%g.banner)
	check(await until(func(): return flight()!=null and flight()!=f and flight().net!=null and flight().net.ready_peers.has(a),60),"Everybody is back on the pad")
	await seconds(1.)
	g=await ask(a,"me")
	check(not g.is_empty() and not g.out,"in the seat")
	await chair(a)
	await host_leaves([a]+([peer_named("Bruno")] if crowd>2 else []),"crew")
	finish()
