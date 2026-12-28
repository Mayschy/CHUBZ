extends "check_net_home.gd"
## Melter, hose, shed and decor online (v0.0.47.5), started by tools/run_net_yard_checks.sh: the guest feeds
## the melter, carries the hose, parks a Puffin and hangs another picture.

func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"yard":
			if f==null or not f.launched: return {}
			var Y=f.yard
			var p=f.boarding.player
			return {"base":Contracts.base(),"more":f.home.more.keys(),"tank":Y.tank,"queue":Y.queue,"hose":Y.hose,"line":not Y.line.is_empty(),"what":f.ice.what,"words":f.ice.words.text,"task":f.jobs.task(),"plug":f.ice.plugs.get(session.me(),-9),
				"fuel":f.rocket.fuel,"puffins":f.puffins.list.size(),"riding":f.puffins.riding,"lead":not f.home.lead.is_empty(),"tumble":p.tumble if is_instance_valid(p) else 0.,"decor":Y.decor.get("state",[[]])[0]}
		"drive":
			f.puffins.keys=false
			var v=f.puffins.list.get(f.puffins.riding)
			if v: v.gas=args[0]
			return v!=null
		"sled": 
			f.puffins.keys=false
			f.puffins.request(args[0],args[1])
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
	var f=await again(a,"colossus",&"kryos_town")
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
	var Y=f.yard
	var up:Vector3=f.world.up(b.global_position)
	var side:Vector3=up.cross(Vector3.RIGHT).normalized()
	I.jam_in=[9999.,9999.,9999.]
	for id in ["lights","melt","shed"]: f.cargo.spawn(H.BOX[id],Transform3D(H.pose(id).basis,H.here(id,.4)))
	await seconds(1.5)
	await ask(a,"stand",[at(f,H.here("melt",.2)+side*1.4),-side])
	await seconds(.8)
	var g:Dictionary=await ask(a,"yard")
	check(g.what==["lever",3],g.words)
	await ask(a,"act")
	I.run(session.me(),["lever",2])
	for id in ["lights","shed"]: H._tell(["fuse",id,f.world.planet(H.here(id,.3)),H.pose(id).basis])
	await seconds(7.)
	g=await ask(a,"yard")
	check(g.more.size()==3 and g.base.melt==1 and g.base.shed==2 and g.base.lights==2,"All three stand for the guest: %s"%[g.more])
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	await ask(a,"stand",[at(f,H.socket(3,1)+H.mast.node.global_basis.z*.9-up*.6),-H.mast.node.global_basis.z])
	await seconds(.8)
	await ask(a,"act")
	await seconds(.5)
	var m:Node3D=H.more.melt.node
	await ask(a,"stand",[at(f,I._socket(I.MELT)+m.global_basis.z*.9-up*.3),-m.global_basis.z])
	await seconds(.8)
	await ask(a,"act")
	await seconds(.7)
	g=await ask(a,"yard")
	check(Contracts.base().melt==2 and g.base.melt==2 and g.lead,"Power on both")
	b.fuel*=.4
	for row in b.stack.entries: row.remaining=row.get("remaining",0.)*.4
	b._update_mass()
	var low:float=b.fuel
	for i in 2:
		f.cargo.spawn("core",Transform3D(m.global_basis.orthonormalized(),m.to_global(Vector3(.3,.4,1.3))))
		await seconds(1.)
	await seconds(16.)
	g=await ask(a,"yard")
	check(Y.tank>1.2 and absf(g.tank-Y.tank)<.2,"Tank %.2f, for the guest %.2f"%[Y.tank,g.tank])
	await ask(a,"stand",[at(f,I._socket(I.HOSE)+m.global_basis.z*1.0-up*.3),-m.global_basis.z])
	await seconds(.8)
	g=await ask(a,"yard")
	check(g.what==["cable",I.HOSE],g.words)
	await ask(a,"act")
	await seconds(.6)
	var foot:Vector3=b.global_position+(m.global_position-b.global_position).slide(up).normalized()*4.4
	foot-=up*(f.ground.agl(foot)-.2)
	await ask(a,"stand",[at(f,foot),side])
	await seconds(.9)
	g=await ask(a,"yard")
	check(g.plug==I.HOSE and g.what==["plug",I.SHIP_PORT],g.words)
	await ask(a,"act")
	await seconds(8.)
	g=await ask(a,"yard")
	check(Y.hose and g.hose and g.line and b.fuel>low+300. and absf(g.fuel-b.fuel)<300.,"Fuel %.0f, for the guest %.0f, before %.0f"%[b.fuel,g.fuel,low])
	# The shed.
	var S:Node3D=H.more.shed.node
	var v=f.puffins.spawn(Transform3D(S.global_basis.orthonormalized(),S.to_global(Vector3(-.9,.25,4.4))))
	f.puffins._share()
	await seconds(1.)
	await ask(a,"stand",[at(f,S.to_global(Vector3(-2.4,.1,4.4))),-S.global_basis.z])
	await seconds(.8)
	await ask(a,"sled",["board",[v.id]])
	await seconds(.8)
	g=await ask(a,"yard")
	check(g.riding==v.id,"The guest drives")
	await ask(a,"drive",[.45])
	await until(func(): return S.to_local(v.global_position).z<.7,6)
	await ask(a,"drive",[0.])
	await seconds(1.)
	await ask(a,"sled",["leave",[]])
	check(await until(func(): return Contracts.base().sleds==1,6),"In the shed: %s"%[S.to_local(v.global_position)])
	# A picture.
	await ask(a,"stand",[at(f,H.dome.node.to_global(Y.hand(1)-Vector3.UP*.40)),side])
	await seconds(.9)
	g=await ask(a,"yard")
	check(g.what==["decor",1],g.words)
	await ask(a,"act")
	await seconds(.7)
	g=await ask(a,"yard")
	check(Contracts.base().decor[1]==2 and g.decor[1]==2,"Another picture on both")
	Y.tank=5.
	check(await until(func(): return Contracts.status()==Contracts.COMPLETE,20),"Done")
	await host_leaves([a],"probes")
	Contracts.reset()
	finish()
