extends "check_net_storm.gd"
## The house on Kryos online (v0.0.47), started by tools/run_net_home_checks.sh: the guest pulls the lever,
## flies, brings the cable, walks in; then both begin a flight in the beds.

func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"home":
			if f==null or not f.launched: return {}
			var H=f.home
			var p=f.boarding.player
			return {"base":Contracts.base(),"mast":not H.mast.is_empty(),"dome":not H.dome.is_empty(),"fuses":H.fuses.size(),"plots":H.plots.size(),"task":f.jobs.task(),"what":f.ice.what,"words":f.ice.words.text,"cable":not H.cable.is_empty(),
				"at":f.world.planet(p.global_position) if is_instance_valid(p) else null,"tumble":p.tumble if is_instance_valid(p) else 0.,"inside":is_instance_valid(p) and H.inside(p.global_position+f.world.up(p.global_position)*.4),"power":f.ice.power,
				"cables":f.ice.cables.map(func(c): return c!=null),"light":H.dome.lights[0].light_energy if H.dome else 0.,"waking":KryosBase.waking,"icy":f.world.icy,"parts":f.rocket.stack.entries.size(),"turned":H.turned,"swell":H.dome.age if H.dome else 0.}
		"bolt":
			f.home.test_grip=args[0]
			if args[0]: f.ice.act()
			return true
		_: return super.client_command(command,args)


func host_run():
	session.nick="Hosty"
	session.career=false
	Contracts.reset()
	Contracts.choose_site(&"plain")
	workshop.decode(FileAccess.get_file_as_string("res://data/colossus.json"))
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.5)
	var f=await again(a,"colossus",&"kryos_home")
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
	b.incoming=Vector3.ZERO
	b.reset_physics_interpolation()
	check(await until(func(): return b.on_ground and b.linear_velocity.length()<.2,40),"Standing there, broken %s"%b.broken)
	await seconds(1.)
	await ask(a,"leave")
	f.boarding.disembark()
	check(await until(func(): return f.cargo.body_of(a)!=null and f.boarding.outside,8),"Both outside")
	var I=f.ice
	var H=f.home
	var up:Vector3=f.world.up(b.global_position)
	var side:Vector3=up.cross(Vector3.RIGHT).normalized()
	await seconds(.6)
	var g:Dictionary=await ask(a,"home")
	check(g.plots==2 and g.task=="Carry the folded mast to its place","The guest sees the places: %s"%g.task)
	f.cargo.spawn("mastbox",Transform3D(H.pose("mast").basis,H.here("mast",.4)))
	f.cargo.spawn("domebox",Transform3D(H.pose("dome").basis,H.here("dome",.4)))
	await seconds(1.5)
	await ask(a,"stand",[at(f,H.here("mast",.2)+side*1.4),-side])
	await seconds(.8)
	g=await ask(a,"home")
	check(g.what==["lever",0],g.words)
	await ask(a,"act")
	await seconds(.6)
	g=await ask(a,"home")
	check(g.fuses==1 and H.fuses.size()==1,"The fuse burns on both")
	await seconds(3.4)
	g=await ask(a,"home")
	check(g.base.mast==1 and g.mast and g.tumble>0.,"The guest flies")
	await seconds(3.)
	g=await ask(a,"home")
	check(f.world.local(g.at).distance_to(H.here("mast"))>4.,"%.1f m"%f.world.local(g.at).distance_to(H.here("mast")))
	await ask(a,"stand",[at(f,H.socket(3,1)+H.mast.node.global_basis.z*.9-up*.6),-H.mast.node.global_basis.z])
	await seconds(.8)
	await ask(a,"bolt",[true])
	await seconds(3.)
	g=await ask(a,"home")
	check(absf(g.turned-H.turned)<.15 and H.turned>.15,"He turns: %.2f, %.2f"%[g.turned,H.turned])
	H.turned=.98
	check(await until(func(): return Contracts.base().mast==2,3),"Tight")
	await ask(a,"bolt",[false])
	await ask(a,"stand",[at(f,H.here("dome",.2)+side*1.4),-side])
	await seconds(.8)
	await ask(a,"act")
	check(await until(func(): return Contracts.base().dome==1,6),"The dome opens")
	await seconds(4.)
	await ask(a,"stand",[at(f,H.socket(3,1)+H.mast.node.global_basis.z*.9-up*.6),-H.mast.node.global_basis.z])
	await seconds(.8)
	g=await ask(a,"home")
	check(g.what==["cable",3],g.words)
	await ask(a,"act")
	await seconds(.6)
	check(I.plugs.get(a,-9)==3,"The cable in his hands")
	await ask(a,"stand",[at(f,H.socket(4)+(H.socket(4)-H.here("dome",.5)).slide(up).normalized()-up*.4),side])
	await seconds(.9)
	await ask(a,"act")
	await seconds(3.)
	g=await ask(a,"home")
	check(Contracts.base().dome==2 and g.base.dome==2 and g.cable and g.light>1.4,"Light on both, %.1f"%g.light)
	I._tell(["plug",session.me(),0,3,[]])
	I._keep_wire(0,3)
	await ask(a,"stand",[at(f,H.dome.node.to_global(Vector3(0,H.FLOOR+.05,.9))),side])
	check(await until(func(): return Contracts.status()==Contracts.COMPLETE,4),"He is inside: done")
	g=await ask(a,"home")
	check(g.inside and g.power[0]==3,"On his screen too")
	await seconds(1.)
	H.keep_ship()
	check(KryosBase.can_wake(),"The rocket is kept")
	# Good morning, both of you.
	var parts:int=f.rocket.stack.entries.size()
	KryosBase.waking=true
	root.get_node("Navigation").to_bed=true
	root.get_node("Navigation").go("res://scenes/launch.tscn")
	await seconds(2.)
	check(await until(func(): return flight()!=null and flight()!=f and flight().launched and flight().home.in_bed,30),"The host is up")
	f=flight()
	var awake:=false
	for k in 40:
		await seconds(.5)
		g=await ask(a,"home")
		if g is Dictionary and g.get("inside",false):
			awake=true
			break
	check(awake and g.waking and g.icy and g.parts==parts,"The guest as well: %s"%[g])
	if awake:
		await seconds(1.5)
		g=await ask(a,"home")
		var body:Node3D=f.cargo.body_of(a)
		check(body!=null and body.global_position.distance_to(f.world.local(g.at))<1. and body.global_position.distance_to(f.boarding.player.global_position)>.5 and g.cables[0] and g.light>1.4,"Two beds, one cable, light")
		check(f.rocket.on_ground and not f.rocket.broken,"The rocket stands")
	await host_leaves([a],"probes")
	Contracts.reset()
	finish()
