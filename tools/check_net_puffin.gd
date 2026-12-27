extends "check_net_duo.gd"
## One Puffin, two real processes (tools/run_net_puffin_checks.sh): the guest drives and the host
## rides along, then the other way round; cradle, jump for two, bay and hall from the guest's side.

func yard(): return flight().puffins if flight() else null

func ground_beside(v,side:Vector3) -> Vector3:
	return v.global_transform*side

func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"puffins":
			if f==null: return {}
			var out:=[]
			for v in yard().list.values():
				var q:PackedFloat64Array=f.world.planet(v.global_position)
				out.append({"id":v.id,"crew":v.crew,"kind":v.kind,"mine":v.mine,"at":q,"speed":v.speed,"air":v.air})
			var p=f.boarding.player if f.boarding.outside else null
			return {"list":out,"riding":yard().riding,"seat":yard().seat,"me":f.world.planet(p.global_position) if p else null,"seated":p.suit.seated if p else false,"puppet":p.puppet if p else false,
				"focus":yard().focus.get("act",""),"text":yard().prompt.text,"built":yard().field.built,"run":f.jobs.run,"held":f.cargo.carried_by(session.me())!=null,
				"decks":yard().garages().map(func(g): return [g.uid(),g.t,g.want,g.loaded()]),"task":f.jobs.task(),"camera":yard().camera.current,"notice":yard().notice}
		"stand":
			var v=yard().list.get(args[0])
			if v==null or f.boarding.player==null: return false
			yard().stand(f.boarding.player,ground_beside(v,args[1]),-v.global_basis.z)
			return true
		"wish":
			yard().request(args[0],args[1])
			return true
		"wheel":
			yard().keys=false
			var v=yard().list.get(args[0])
			if v==null: return false
			v.gas=args[1]; v.steer=args[2]; v.wide=args[3]; v.boost=args[4]
			return true
		"hall_puffin":
			var s=hall().puffin
			hall().player.global_position=s.global_position+Vector3(0,.3,4.6)
			var words=s.offer()
			if args[0]: s.press()
			return words
		"hall_state":
			return {"full":hall().puffin.full()!=null,"stand":hall().puffin.model.visible,"own":Career.has_puffin()}
		_: return super.client_command(command,args)

func gap(f,q) -> float:
	return f.world.local(q).distance_to(Vector3.ZERO) if q==null else 0.

func apart(f,q:PackedFloat64Array,p:Vector3) -> float: return f.world.local(q).distance_to(p)

func avatar(f,peer:int): return f.cargo.body_of(peer)

func host_run():
	session.nick="Hosty"
	session.career=true
	session._own_career=true
	Contracts.reset()
	var s:Dictionary=Contracts._own()
	for client in Career.CLIENTS:
		s.rep[String(client)]=150
		s.met.append(String(client))
	s.money=90000
	for row in CareerJobs.OFFICE: s.done[String(row.id)]=1
	workshop.decode(FileAccess.get_file_as_string("res://data/sherpa.json"))
	for r in workshop.layout: r.erase("cargo")
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(2.)
	var words=await ask(a,"hall_puffin",[true])
	check(words[0]=="" and String(words[1]).contains("host pays"),"The guest cannot buy: %s"%[words])
	check(Career.buy_puffin()=="","The host buys")
	await seconds(1.)
	hall().net.avatars[a].global_position=hall().puffin.global_position+Vector3(0,.3,4.6)
	await seconds(.5)
	words=await ask(a,"hall_puffin",[true])
	check(words[0]=="swap","The guest loads it: %s"%words[1])
	await seconds(3.)
	var g:Dictionary=await ask(a,"hall_state")
	check(hall().puffin.full()!=null and g.full and not g.stand and g.own,"Aboard on both screens %s"%g)

	if "short" in OS.get_cmdline_user_args(): return finish()
	# On the pad: the bay.
	Contracts.accept(&"polar_air")
	await on_pad(a)
	var f=flight()
	await seconds(1.)
	var P=f.puffins
	P.keys=false
	g=await ask(a,"puffins")
	check(P.garages().size()==1 and g.decks.size()==1 and g.decks[0][3] and g.list.is_empty(),"The guest sees it in the bay")
	await ask(a,"leave")
	f.boarding.disembark()
	await seconds(1.5)
	await ask(a,"wish",["deck",[P.garages()[0].uid()]])
	check(await until(func(): return P.list.size()==1,25),"The guest lowers the deck")
	await seconds(1.)
	g=await ask(a,"puffins")
	check(g.list.size()==1 and g.decks[0][1]>=1. and not g.decks[0][3],"and it stands there for both: %s"%[g.decks])
	var v=P.list.values()[0]
	check(apart(f,g.list[0].at,v.global_position)<.3,"in the same place, %.2f m"%apart(f,g.list[0].at,v.global_position))
	await ask(a,"wish",["deck",[P.garages()[0].uid()]])
	check(await until(func(): return P.garages()[0].t<=0.,25) and P.list.is_empty(),"and takes it back")
	await seconds(.5)
	g=await ask(a,"puffins")
	check(g.list.is_empty() and g.decks[0][3],"for both")

	# At the Polar Cap. Its own Puffin is taken out by hand here.
	f._ignite()
	f.throttle_command=0.
	await seconds(.6)
	await land(f,surface(&"polar",30.))
	await seconds(3.)
	f.boarding.disembark()
	await ask(a,"leave")
	await seconds(1.5)
	Cargo.set_slot(P.garages()[0].row,0,"")
	P._weigh(P.garages()[0])
	check(await until(func(): return P.list.size()==1,6),"One for rent")
	v=P.list.values()[0]
	await seconds(1.)
	g=await ask(a,"puffins")
	check(g.list.size()==1 and g.built,"The guest has it and the snow park")

	# The guest drives, the host rides along.
	await ask(a,"stand",[v.id,Vector3(-1.3,.3,0)])
	await seconds(.8)
	await ask(a,"wish",["board",[v.id]])
	check(await until(func(): return v.crew[0]==a,3),"Alfa at the bars")
	P.stand(f.boarding.player,ground_beside(v,Vector3(1.3,.3,0)),Vector3.FORWARD)
	await seconds(.3)
	P.request("board",[v.id])
	await seconds(.6)
	g=await ask(a,"puffins")
	check(v.crew==[a,1,0] and P.seat==1 and not v.mine and g.list[0].mine and g.list[0].crew==[a,1,0] and g.seated and g.puppet and g.camera,"Two aboard, the guest's machine drives")
	await ask(a,"wheel",[v.id,1.,0.,false,false])
	var worst:=0.
	var before:Vector3=v.global_position
	var last:=before
	for i in 90:
		await physics_frame
		worst=maxf(worst,v.global_position.distance_to(last))
		last=v.global_position
	await seconds(1.5)
	check(v.speed>10. and v.global_position.distance_to(before)>25.,"It moves on the host's screen: %.0f m/s, %.0f m"%[v.speed,v.global_position.distance_to(before)])
	check(worst<1.6,"smoothly, longest step %.2f m"%worst)
	var p=f.boarding.player
	check(p.global_position.distance_to(v.global_position)<1.3 and avatar(f,a).global_position.distance_to(v.global_position)<1.3 and avatar(f,a).suit.seated,"Both sit on it (%.1f, %.1f)"%[p.global_position.distance_to(v.global_position),avatar(f,a).global_position.distance_to(v.global_position)])
	g=await ask(a,"puffins")
	check(apart(f,g.me,f.world.local(g.list[0].at))<1.3,"on the guest's screen too")
	await ask(a,"wheel",[v.id,1.,1.,true,false])
	await seconds(.7)
	check(v.slip>6.,"The slide is seen: %.0f m/s"%v.slip)

	# A jump for two, seen by the host, driven by the guest.
	await ask(a,"wheel",[v.id,0.,0.,false,false])
	P.jumps=[[1.2,2]]
	await seconds(.6)
	check(absf(f.jobs.run.air-1.2)<.01 and not Contracts.status()==Contracts.COMPLETE,"A short jump does not count")
	P.jumps=[[3.1,1]]
	await seconds(.6)
	check(Contracts.status()!=Contracts.COMPLETE,"nor one alone")
	P.jumps=[[3.1,2]]
	check(await done_in(3.),"Three seconds for two")
	await seconds(1.)
	g=await ask(a,"puffins")

	# A passenger has his hands free: the host packs and throws from the back seat.
	f.social.decide(1,"slot",3)
	await seconds(.4)
	check(P.passenger(1) and p.cargo_hands.is_empty(),"Hands off the grip with a snowball chosen")
	f.social.decide(1,"use",0)
	await seconds(.5)
	check(f.social.state.crew[1].packed,"Snow scooped up from the seat")
	f.social.decide(1,"use",f.social.aim())
	await seconds(.1)
	check(f.social.snow.flying.size()==1 and not f.social.state.crew[1].packed,"and thrown")
	f.social.decide(1,"slot",0)
	await seconds(2.7)      # the throw plays out first
	check(p.cargo_hands.size()==2,"Empty hands hold on again")

	# Changing places: the guest gets off, the host takes the bars.
	await seconds(3.)
	await ask(a,"wish",["leave",[]])
	await seconds(.8)
	g=await ask(a,"puffins")
	check(g.riding==-1 and not g.seated and not g.puppet and v.mine and v.crew==[0,1,0],"Alfa on foot, the host's machine looks after it")
	check(apart(f,g.me,v.global_position)<12. and absf(f.ground.clearance(avatar(f,a).global_position))<.8,"beside it, %.1f m"%apart(f,g.me,v.global_position))
	check(not avatar(f,a).suit.seated,"and standing on the host's screen")
	P.request("board",[v.id,0])
	await seconds(.4)
	check(v.crew==[1,0,0] and P.seat==0,"The host moves up")
	v.gas=1.
	await seconds(2.)
	g=await ask(a,"puffins")
	check(g.list[0].speed>13. and not g.list[0].mine,"The guest sees it go, %.0f m/s"%g.list[0].speed)
	v.gas=0.
	P.request("leave")
	await seconds(1.)

	# The guest and the cradle.
	v.linear_velocity=Vector3.ZERO
	await seconds(2.)
	await ask(a,"stand",[v.id,Vector3(-1.3,.3,.6)])
	await seconds(.8)
	var crate=f.cargo.spawn("eggs",v.global_transform.translated_local(Vector3(-2,1,.6)))
	crate.hold(a)
	await seconds(1.)
	g=await ask(a,"puffins")
	check(g.held and g.focus=="stow","Eggs in Alfa's hands: %s, %.1f m from the Puffin"%[g.text,apart(f,g.me,v.global_position)])
	await ask(a,"wish",["stow",[v.id]])
	await seconds(.8)
	g=await ask(a,"puffins")
	check(v.kind=="eggs" and g.list[0].kind=="eggs" and not g.held,"In the cradle for both")
	await ask(a,"wish",["take",[v.id]])
	await seconds(1.)
	g=await ask(a,"puffins")
	check(v.kind=="" and g.held and g.list[0].kind=="","and out again")

	# v0.0.43.5: Alfa on skis behind the Puffin of the host.
	f.cargo.remove(f.cargo.carried_by(a))
	f.social.state.crew[a].bag[4]=7
	f.social.decide(a,"slot",4)
	await ask(a,"stand",[v.id,Vector3(0,.3,2.6)])
	await seconds(1.)
	g=await ask(a,"puffins")
	check(g.text.contains("tow rope"),"Skis on: %s"%g.text)
	await ask(a,"wish",["tow",[v.id]])
	check(await until(func(): return v.tow==a,3),"Alfa holds the rope")
	P.stand(f.boarding.player,ground_beside(v,Vector3(-1.3,.3,0)),Vector3.FORWARD)
	await seconds(.3)
	P.request("board",[v.id])
	await seconds(.4)
	P.keys=false
	v.gas=1.
	await seconds(3.)
	var far:=0.
	var jump:=0.
	var from:Vector3=avatar(f,a).global_position-v.global_position
	for i in 120:
		await process_frame
		var off:Vector3=avatar(f,a).global_position-v.global_position
		far=maxf(far,off.length())
		jump=maxf(jump,off.distance_to(from))
		from=off
	check(v.speed>13. and v.tow==a and far<11.,"He follows on the host's screen, %.0f m/s, at most %.1f m behind"%[v.speed,far])
	check(jump<1.2,"smoothly, longest step %.2f m"%jump)
	check(avatar(f,a).skis.size()==2 and avatar(f,a).cargo_hands.size()==2 and P.tow.lines.size()==1,"with skis and the rope")
	v.gas=0.
	await ask(a,"wish",["untow",[]])
	check(await until(func(): return v.tow==0,3),"and lets go")
	P.request("leave")
	f.social.decide(a,"slot",0)
	v.linear_velocity=Vector3.ZERO
	await seconds(3.)
	await ask(a,"stand",[v.id,Vector3(-1.3,.3,0)])
	await seconds(.8)
	var egg=f.cargo.spawn("eggs",v.global_transform.translated_local(Vector3(-2,1,.6)))
	egg.hold(a)
	await seconds(.5)

	# Whoever leaves the session leaves the seat.
	await ask(a,"wish",["board",[v.id]])
	await seconds(.6)
	check(v.crew==[0,0,0],"Not with a crate in the hands")
	f.cargo.remove(f.cargo.carried_by(a))
	await seconds(.4)
	await ask(a,"wish",["board",[v.id]])
	check(await until(func(): return v.crew[0]==a,3),"Alfa sits again")
	await host_leaves([a],"puffin")
	Contracts.reset()
	finish()
