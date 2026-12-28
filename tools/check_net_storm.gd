extends "check_net_ice.gd"
## The storm at the base online (v0.0.46), started by tools/run_net_storm_checks.sh: the guest is blown
## away, hangs on a cable, holds on to the host, two of them lift a drill, the guest brings the head home.

func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"storm":
			if f==null: return {}
			var S=f.storm
			var p=f.boarding.player
			return {"on":S.on(),"age":S.age(),"wind":S.wind,"words":f.ice.words.text,"what":f.ice.what,"holds":S.holds.size(),"base":Contracts.base(),"at":f.world.planet(p.global_position),"tumble":p.tumble,"task":f.jobs.task(),
				"chase":S.chasing,"litter":S.litter.size(),"head":S.head_crate()!=null,"power":f.ice.power,"work":S.work,"puffins":f.puffins.list.size()}
		"grip":
			f.storm.test_grip=args[0]
			if args[0]: f.ice.act()
			return true
		"calm":
			f.boarding.player.tumble=0.
			f.storm.blown=false
			return true
		_: return super.client_command(command,args)


func gap(f,g:Dictionary,p:Vector3) -> float: return f.world.local(g.at).distance_to(p)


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
	var f=await again(a,"colossus",&"kryos_storm")
	check(f.puffins.garages().any(func(x): return x.loaded()),"A Puffin is aboard")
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
	check(await until(func(): return b.on_ground and b.linear_velocity.length()<.2,40),"Standing there, broken %s"%b.broken)
	await seconds(1.)
	await ask(a,"leave")
	f.boarding.disembark()
	check(await until(func(): return f.cargo.body_of(a)!=null and f.boarding.outside,8),"Both outside")
	var I=f.ice
	var S=f.storm
	I.jam_in=[9999.,9999.,9999.]
	for i in 3: I._tell(["plug",session.me(),i,-1,[]])
	S.ready_in=.2
	check(await until(func(): return S.on(),6),"It begins")
	S.done_gust=99
	await seconds(1.)
	var g:Dictionary=await ask(a,"storm")
	check(g.on and absf(g.age-S.age())<.6 and g.words.begins_with("Storm in"),"The guest hears of it: %.1f and %.1f s, '%s'"%[S.age(),g.age,g.words])
	# In the open.
	var mid:Vector3=f.world.local(KryosBase.point(Vector2.ZERO,.2))
	var up:Vector3=f.world.up(mid)
	var aside:Vector3=S.way(up).cross(up)
	var body:Node3D=f.cargo.body_of(a)
	var jump:=func(age:float): S._tell(["storm","on",root.get_node("Navigation").world_seconds-age,77,S.goal])
	f.puffins.stand(f.boarding.player,b.global_position+aside*3.-up*(f.ground.agl(b.global_position+aside*3.)-.2),aside)
	var spot:Vector3=mid+aside*30.
	await ask(a,"stand",[at(f,spot),aside])
	jump.call(60.+11.+2.6)
	S.done_gust=99
	var rolled:=false
	for k in 40:
		await seconds(.1)
		rolled=rolled or body.tumble>0. and S.posed.has(body)
	g=await ask(a,"storm")
	check(rolled and g.chase,"The host sees him roll")
	await seconds(1.5)
	g=await ask(a,"storm")
	check(gap(f,g,spot)>18. and gap(f,g,spot)<120. and body.global_position.distance_to(f.world.local(g.at))<6.,"He is gone %.0f m, on both screens"%gap(f,g,spot))
	# On a cable.
	jump.call(60.+22.+.5)
	S.done_gust=99
	await ask(a,"calm")
	var c=I.cables[0]
	spot=c.node.global_position+c.line[c.line.size()/2]
	await ask(a,"stand",[at(f,spot+up*.2),aside])
	await seconds(.8)
	g=await ask(a,"storm")
	check(g.what.size()>0 and g.what[0]=="grab",g.words)
	await ask(a,"act")
	await seconds(4.5)
	g=await ask(a,"storm")
	check(S.holds.has(a) and g.holds==1 and gap(f,g,spot)<3.5 and f.ground.agl(body.global_position)>.2 and S.loops.has(a),"He hangs there, %.1f m off, %.1f m up here"%[gap(f,g,spot),f.ground.agl(body.global_position)])
	await ask(a,"act")
	await seconds(.6)
	check(not S.holds.has(a),"Let go")
	# On the host.
	jump.call(60.+33.+.5)
	S.done_gust=99
	var p=f.boarding.player
	f.puffins.stand(p,spot+up*.1,aside)
	await seconds(.6)
	check(I.what.size()>0 and I.what[0]=="grab","The host: %s"%I.words.text)
	I.act()
	await ask(a,"stand",[at(f,p.global_position+aside*.8),aside])
	await seconds(.7)
	f.cargo.run(a,"ice",["friend",session.me()])
	await seconds(4.)
	g=await ask(a,"storm")
	check(S.holds.size()==2 and gap(f,g,p.global_position)<3.5,"He holds the host, who holds the cable: %.1f m"%gap(f,g,p.global_position))
	# What it breaks.
	S._tell(["storm","holds",{}])
	await seconds(.3)
	S._hurt(0,3)
	S._hurt(1,4)
	await seconds(.6)
	for i in 3: I._tell(["off",i])
	var d:=Contracts.base().duplicate(true)
	d.storm=1
	Contracts.set_base(d)
	S._tell(["storm","on",root.get_node("Navigation").world_seconds-400.,77,S.goal])
	await seconds(1.)
	g=await ask(a,"storm")
	check(not g.on and g.base.hurt==[3,4,0] and g.litter==6 and g.power==[-2,-2,-2] and g.task=="Lift the drill that fell over","The guest sees the mess: %s"%[[g.base.hurt,g.litter,g.task]])
	f.puffins.stand(p,I.here(0,.2)+aside*1.8,-aside)
	await ask(a,"stand",[at(f,I.here(0,.2)-aside*1.8),aside])
	await seconds(1.)
	S.test_grip=true
	I.act()
	await ask(a,"grip",[true])
	check(await until(func(): return Contracts.base().hurt[0]==2,3.5),"Two lift it at once")
	check(await until(func(): return Contracts.base().hurt[0]==0,8),"and tighten it")
	S.test_grip=false
	await ask(a,"grip",[false])
	# The head.
	await ask(a,"stand",[at(f,f.world.local(KryosBase.point(KryosBase.lost()+Vector2(1.5,0),.3))),aside])
	check(await until(func(): return S.head_crate()!=null,8),"The head lies there")
	await seconds(1.2)
	await ask(a,"yard",["take",[S.head_crate().net_id]])
	await seconds(.8)
	g=await ask(a,"storm")
	check(S.head_crate().carrier==a and g.task.begins_with("Bring the drill head"),g.task)
	await ask(a,"stand",[at(f,I.here(1,.2)+aside*2.),-aside])
	await seconds(1.)
	S.head_crate().release(S.head_crate().global_transform)
	check(await until(func(): return KryosBase.lost()==Vector2.INF,6),"It is home")
	await seconds(.6)
	g=await ask(a,"storm")
	check(g.base.lost==[] and g.litter==0 and not g.head,"For the guest too")
	d=Contracts.base().duplicate(true)
	d.hurt=[0,0,0]
	Contracts.set_base(d)
	for i in 3: I._tell(["plug",session.me(),i,-1,[]])
	check(await until(func(): return Contracts.status()==Contracts.COMPLETE,5),"Done")
	await host_leaves([a],"probes")
	Contracts.reset()
	finish()
