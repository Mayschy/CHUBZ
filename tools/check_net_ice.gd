extends "check_net_duo.gd"
## The search for ice on Kryos online (v0.0.45), started by tools/run_net_ice_checks.sh: the guest
## finds a vein with the scanner, puts the drill down, brings the cable and kicks the drill.

func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"ice":
			if f==null: return {}
			var I=f.ice
			var p=f.boarding.player
			return {"icy":f.world.icy,"built":I.built,"base":Contracts.base(),"out":f.boarding.outside,"what":I.what,"words":I.words.text,"marks":I.marks.filter(func(m): return m!=null).size(),
				"drills":I.drills.filter(func(m): return m!=null).size(),"power":I.power,"jam":I.jam,"prog":I.prog,"plugs":I.plugs.size(),"cable":I.cables[0]!=null,"loud":I.strength,"task":f.jobs.task(),
				"hands":p.cargo_hands.size() if is_instance_valid(p) else -1,"cores":f.cargo.crates.values().filter(func(c): return c.kind=="core").size(),"title":KryosBase.site().title}
		"stand":
			var q:PackedFloat64Array=args[0]
			var at:Vector3=f.world.local(q)
			f.puffins.stand(f.boarding.player,at,args[1])
			return true
		"act":
			f.ice.act()
			return true
		"yard":
			f.cargo.request(args[0],args[1])
			return true
		_: return super.client_command(command,args)


func at(f,p:Vector3) -> PackedFloat64Array: return f.world.planet(p)


func host_run():
	session.nick="Hosty"
	session.career=true
	session._own_career=true
	Contracts.reset()
	var s:Dictionary=Contracts._own()
	for client in Career.CLIENTS:
		s.rep[String(client)]=100
		s.met.append(String(client))
	s.money=190000
	for row in CareerJobs.OFFICE: s.done[String(row.id)]=1
	check(Contracts.lock(Contracts.by_id(&"halfway_ice"))=="Map Kryos first","Without a map: %s"%Contracts.lock(Contracts.by_id(&"halfway_ice")))
	for d in [Vector3.UP,Vector3.DOWN,Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]: Contracts.add_scan(d)
	check(Contracts.lock(Contracts.by_id(&"halfway_ice"))=="","With one it is open %s"%Contracts.lock(Contracts.by_id(&"halfway_ice")))
	Contracts.choose_site(&"glass")
	workshop.decode(FileAccess.get_file_as_string("res://data/colossus.json"))
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.5)
	var f=await again(a,"colossus",&"halfway_ice")
	check(await until(func(): return f.cargo.crates.values().filter(func(c): return c.kind=="drill").size()==3,4),"Three drills on the pad")
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	f._ignite(); f.throttle_command=0.; f._ignite(); f.throttle_command=0.; f._ignite(); f.throttle_command=0.
	await seconds(.4)
	f.switch_frame(true)
	var b=f.rocket
	b.freeze=false
	if not b.gear_down: b.toggle_legs()
	var n:Vector3=KryosBase.landing()
	var r:float=75000.0+Terrain.frost(n)+6.
	f.airborne=true
	b.global_transform=Transform3D(f.world.tangent(PackedFloat64Array([n.x*r,n.y*r,n.z*r])),f.world.local(PackedFloat64Array([n.x*r,n.y*r,n.z*r])))
	b.linear_velocity=Vector3.ZERO
	b.angular_velocity=Vector3.ZERO
	b.reset_physics_interpolation()
	check(await until(func(): return b.on_ground and b.linear_velocity.length()<.2,40),"Standing on Glass Island, broken %s"%b.broken)
	await seconds(2.)
	var g:Dictionary=await ask(a,"ice")
	check(g.icy and g.title=="Glass Island" and g.built==f.ice.built and g.task=="Find ice with the scanner: 0 of 3","The guest sees the same place: %s"%[[g.built,g.task]])
	await ask(a,"leave")
	check(await until(func(): return f.cargo.body_of(a)!=null,6),"The guest is outside")
	await seconds(.5)
	var I=f.ice
	var body:Node3D=f.cargo.body_of(a)
	var way:Vector3=(I.here(0)-b.global_position).slide(f.world.up(b.global_position)).normalized()
	# The scanner in the guest's hands.
	var spot:Vector3=I.here(0,.2)-way*22.
	await ask(a,"stand",[at(f,spot),way])
	await seconds(1.)
	var c:CargoCrate=f.cargo.spawn("scanner",Transform3D(f.world.tangent(at(f,spot)),spot+way*1.2+f.world.up(spot)*.4))
	await seconds(1.2)
	await ask(a,"yard",["take",[c.net_id]])
	await seconds(1.)
	g=await ask(a,"ice")
	check(c.carrier==a and g.loud>.7 and g.words!="","He hears it: %.2f '%s'"%[g.loud,g.words])
	await ask(a,"stand",[at(f,I.here(0,.2)-way*.9),way])
	check(await until(func(): return Contracts.base().found[0]==1,6),"He found it")
	await seconds(.8)
	g=await ask(a,"ice")
	check(g.base.found==[1,0,0] and g.marks==1 and I.marks[0]!=null,"A flag on both screens")
	# A drill beside it.
	f.cargo.remove(c)
	f.cargo.spawn("drill",Transform3D(f.world.tangent(at(f,I.here(0))),I.here(0,.6)+way*2.))
	check(await until(func(): return I.drills[0]!=null,5),"The drill unfolds")
	await seconds(.8)
	g=await ask(a,"ice")
	check(g.drills==1 and g.task=="Run a cable from the rocket to the drill","There as well: %s"%g.task)
	# The cable.
	var foot:Vector3=b.global_position+way*4.
	foot-=f.world.up(foot)*(f.ground.agl(foot)-.2)
	await ask(a,"stand",[at(f,foot),way])
	await seconds(1.)
	g=await ask(a,"ice")
	check(g.what==["cable",-1],"At the rocket: %s"%[[g.what,g.words]])
	await ask(a,"act")
	await seconds(.8)
	g=await ask(a,"ice")
	check(I.plugs.has(a) and g.plugs==1 and g.hands==2,"The end of it in his hands")
	for k in range(1,9):
		await ask(a,"stand",[at(f,foot.lerp(I._socket(0),k/8.)-(way*.9 if k==8 else Vector3.ZERO)),way])
		await seconds(.25)
	await seconds(1.)
	await ask(a,"act")
	check(await until(func(): return I.power[0]==-1,4),"He plugged it in")
	await seconds(1.5)
	g=await ask(a,"ice")
	check(g.power[0]==-1 and g.cable and g.plugs==0 and g.prog[0]>0. and absf(g.prog[0]-I.prog[0])<.05,"It drills on both: %.2f %.2f"%[g.prog[0],I.prog[0]])
	I.jam_in[0]=.01
	await seconds(1.2)
	g=await ask(a,"ice")
	check(I.jam[0] and g.jam[0] and g.what==["kick",0],"It stops: %s"%g.words)
	await ask(a,"act")
	await seconds(1.)
	g=await ask(a,"ice")
	check(not I.jam[0] and not g.jam[0],"He kicked it")
	I.jam_in[0]=999.
	I.prog[0]=.99
	await seconds(2.)
	g=await ask(a,"ice")
	check(g.cores==1 and g.base.out==1,"A block on both screens")
	var bay:CargoBay=f.cargo.bays()[0]
	for i in 3: Cargo.set_slot(bay.row,i,"core")
	check(await done_in(5.),"Latch pays: %s"%[Contracts.last_reward])
	await host_leaves([a],"probes")
	Contracts.reset()
	finish()
