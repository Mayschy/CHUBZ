extends "check_jobs.gd"
## The Puffin and the Vehicle Bay in Solo: getting on, driving, the slide, the boosters, jumps on both
## worlds, the cradle, the deck, the rental at Polar Cap.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_puffin.gd

var P


func drive(v,gas: float, steer: float, seconds: float, wide := false, boost := false) -> Dictionary:
	v.gas = gas
	v.steer = steer
	v.wide = wide
	v.boost = boost
	var out := {"top":0.,"slip":0.,"air":0.,"high":0.,"from":v.global_position}
	for i in int(seconds*60.):
		await physics_frame
		out.top = maxf(out.top,absf(v.speed))
		out.slip = maxf(out.slip,v.slip)
		out.air = maxf(out.air,v.air)
		out.high = maxf(out.high,f.ground.clearance(v.global_position))
	out.way = v.global_position.distance_to(out.from)
	return out


func walk_to(v,side := Vector3(-1.2,.3,0)):
	var p: CharacterBody3D = f.boarding.player
	f.puffins.stand(p,v.global_transform*side,-v.global_basis.z)
	for i in 12:
		await physics_frame
	await process_frame


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	session.career = true
	session._own_career = true
	for part in [_pad,_bay,_polar,_kryos]:
		book()
		if part!=_pad: Contracts._own().puffin = true
		await part.call()
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)


func _pad():
	check(not Career.has_puffin(),"Nobody owns one at first")
	Contracts._own().money = 1000
	check(Career.buy_puffin().contains("short"),"Too poor")
	Contracts._own().money = 4000
	check(Career.buy_puffin()=="" and Career.money()==1500 and Career.has_puffin(),"Bought once")
	check(Career.buy_puffin()!="" and Career.money()==1500,"and only once")
	await pad("hopper",&"kettle_tea")
	await ticks(10)
	P = f.puffins
	P.keys = false
	check(P.list.size()==1,"It waits beside the launch pad")
	var v = P.list.values()[0]
	await ticks(90)
	check(v.freeze and v.global_position.distance_to(f.rocket.global_position)<25.,"parked and quiet")
	f.boarding.disembark()
	await ticks(40)
	await walk_to(v)
	check(P.focus.get("act","")=="board","The words: %s" % P.focus.get("text",""))
	P.request("board",[v.id])
	await ticks(3)
	await process_frame
	check(P.riding==v.id and P.seat==0 and v.mine and f.boarding.player.suit.seated and P.camera.is_current(),"At the bars")
	var r: Dictionary = await drive(v,1.,0.,3.)
	check(r.top>3.5 and r.top<5.5,"Grass: %.1f m/s" % r.top)
	P.request("board",[v.id,1])
	await ticks(3)
	check(P.seat==1 and v.crew==[0,1,0],"Moved to the back seat")
	P.request("leave")
	await ticks(20)
	var p = f.boarding.player
	check(P.riding<0 and v.empty() and not p.puppet and p.collision_layer==8 and not p.suit.seated and p.camera.is_current(),"On the feet again")
	check(p.global_position.distance_to(v.global_position)<3. and f.ground.clearance(p.global_position)<.6,"beside it")
	# The cradle.
	await ticks(60)
	var crate = f.cargo.spawn("eggs",p.global_transform.translated(Vector3.UP))
	crate.hold(1)
	await walk_to(v,Vector3(-1.2,.3,.6))
	check(P.focus.get("act","")=="stow","Crate in hand: %s" % P.focus.get("text",""))
	P.request("stow",[v.id])
	await ticks(3)
	await process_frame
	check(v.kind=="eggs" and f.cargo.carried_by(1)==null and v.has_node("Crate"),"Eggs in the cradle")
	await walk_to(v,Vector3(-1.2,.3,.6))
	check(P.focus.get("act","")=="take","and out again: %s" % P.focus.get("text",""))
	P.request("take",[v.id])
	await ticks(3)
	check(v.kind=="" and f.cargo.carried_by(1)!=null,"In the hands")


func _bay():
	await pad("sherpa",&"polar_boots")
	await ticks(10)
	P = f.puffins
	P.keys = false
	check(P.list.is_empty(),"The Puffin is in the rocket, none on the pad")
	check(f.hopper and f.guided_design,"Sherpa knows the way")
	var g = P.garages()[0]
	check(g.loaded() and g.load_model!=null and g.t==0.,"One bay, one Puffin")
	for tag in ["Door","Deck","ArmL","ArmR","Hook0","Hook3"]:
		if not g.nodes.has(tag): check(false,"Model node %s" % tag)
	var heavy: float = f.rocket.mass
	f.boarding.disembark()
	await ticks(30)
	var p = f.boarding.player
	var spot: Vector3 = g.to_global(Vector3(1.6,0,4.6))
	P.stand(p,spot-Vector3.UP*(f.ground.clearance(spot)-.1),Vector3.FORWARD)
	await ticks(15)
	await process_frame
	check(P.focus.get("act","")=="deck","The words: %s" % P.focus.get("text",""))
	P.request("deck",[g.uid()])
	for i in 60*20:
		await physics_frame
		if P.list.size(): break
	check(P.list.size()==1 and g.down() and not g.loaded(),"The deck brings it down, %.1f m" % g.depth)
	check(absf(f.rocket.mass-heavy+260.)<1.,"%.0f kg lighter" % (heavy-f.rocket.mass))
	var v = P.list.values()[0]
	await ticks(60)
	var under: float = f.ground.clearance(v.global_position)
	check(under<.6 and P.on_deck(g)==v,"It stands on the deck, %.2f m" % under)
	P.stand(p,v.global_position+Vector3(1.4,.2,0),Vector3.FORWARD)
	await ticks(10)
	P.request("board",[v.id])
	await ticks(3)
	await drive(v,1.,0.,2.)
	check(P.on_deck(g)==null,"Down from the deck, %.1f m" % v.global_position.distance_to(g.landing()))
	check(P.focus.is_empty() or P.focus.act!="deck","No deck out here: %s" % P.focus.get("text",""))
	# Backwards onto it again.
	for i in 60*9:
		var gap: float = (g.to_local(v.global_position)-g.deck().origin).z
		v.gas = clampf(-gap*.8-v.speed,-1.,1.)
		v.steer = 0.
		await physics_frame
		if absf(gap)<1.2 and absf(v.speed)<1.: break
	v.gas = 0.
	await ticks(20)
	await process_frame
	check(P.on_deck(g)==v,"Back on the deck")
	v.kind = "eggs"
	P.request("deck",[g.uid()])
	await ticks(5)
	check(P.list.is_empty() and g.loaded() and P.riding<0 and f.boarding.player!=null,"Aboard, the driver stands outside")
	for i in 60*20:
		await physics_frame
		if g.t<=0.: break
	check(g.t==0. and absf(f.rocket.mass-heavy)<1.,"Door shut, %.0f kg" % f.rocket.mass)
	check(g.row.get("towed",["",1.])[0]=="eggs","The eggs came along")
	check(w.decode(w.encode()) and w.layout.any(func(r): return r.id=="garage" and Cargo.contents(r)==["puffin"]),"Saved with the design")


func _polar():
	await pad("hopper_xl",&"polar_boots")
	P = f.puffins
	P.keys = false
	for v in P.list.values(): P.remove(v)
	take_off()
	await land(&"polar")
	await ticks(80)
	check(P.list.size()==1 and P.list.values()[0].rental,"One for rent at Polar Cap")
	var v = P.list.values()[0]
	f.boarding.disembark()
	await ticks(40)
	await walk_to(v)
	P.request("board",[v.id])
	await ticks(3)
	var r: Dictionary = await drive(v,1.,0.,5.)
	check(r.top>18. and r.top<22.,"Snow: %.1f m/s, a Chubz runs 14.7" % r.top)
	r = await drive(v,1.,1.,2.5,true)
	check(r.slip>11.,"It slides, %.0f m/s sideways" % r.slip)
	check(Vector2(v.speed,v.slip).length()>14.,"and keeps its pace, %.0f m/s" % Vector2(v.speed,v.slip).length())
	check(v.charge>.95,"The slide fills the boosters")
	r = await drive(v,1.,0.,1.2)
	check(v.slip<7.,"Straight again after a second, %.1f m/s sideways" % v.slip)
	# The nose goes right round, the motion does not.
	r = await drive(v,1.,0.,2.)
	var way: Vector3 = v.linear_velocity.normalized()
	var turned := false
	v.wide = true
	v.steer = 1.
	v.gas = 0.
	for i in 150:
		await physics_frame
		turned = turned or (-v.global_basis.z).dot(way)<-.9
	check(turned and v.linear_velocity.normalized().dot(way)>.8 and v.linear_velocity.length()>10.,"Space: round by 180 degrees, still %.0f m/s the same way" % v.linear_velocity.length())
	# The rudder let go: the nose comes to rest by itself.
	v.wide = true
	v.steer = 0.
	await ticks(45)
	check(absf(v._yaw)<.15,"and stops turning without the rudder, %.2f rad/s" % v._yaw)
	r = await drive(v,1.,0.,4.)
	v.charge = 1.
	r = await drive(v,1.,0.,2.5,false,true)
	check(r.top>26. and r.top<31.,"Boosters: %.0f m/s" % r.top)
	r = await drive(v,-1.,0.,4.)
	check(v.speed<-5.,"Stops and backs up, %.0f m/s" % v.speed)
	r = await drive(v,0.,0.,5.)
	check(absf(v.speed)<4.,"Rolls out, %.1f m/s" % v.speed)
	var home: float = v.global_position.distance_to(f.rocket.global_position)
	P.field.set_physics_process(false)
	P.jumps.clear()
	v.linear_velocity += f.world.up(v.global_position)*6.
	r = await drive(v,0.,0.,3.)
	check(r.air>.7 and r.air<1.6 and P.jumps.size()==1,"A jump at home: %.1f s, %.1f m high, %s" % [r.air,r.high,P.jumps])
	P.request("leave")
	await ticks(60)
	check(f.ground.clearance(f.boarding.player.global_position)<.6,"Off, %.0f m from the rocket" % home)
	nav.weather_seed = nav.weather_seed


func _kryos():
	await pad("kryos_express",&"polar_boots")
	P = f.puffins
	P.keys = false
	for v in P.list.values(): P.remove(v)
	take_off()
	var stations := Stations.FLAG
	f.world.select_body(true)
	Terrain.icy = true
	var d: Vector3 = stations.dir.normalized()
	var level: float = Terrain.main().elevation_v(d)
	var rr: float = f.world.radius+level+2.
	f.ground.reset_frame()
	f.world.origin = Vector3i((d*rr-Vector3.UP*f.world.radius).round())
	var pp := PackedFloat64Array([d.x*rr,d.y*rr,d.z*rr])
	f.rocket.global_transform = Transform3D(f.world.tangent(pp),f.world.local(pp))
	f.rocket.linear_velocity = Vector3.ZERO
	f.rocket.angular_velocity = Vector3.ZERO
	f.rocket.reset_physics_interpolation()
	await ticks(5)
	var t: Basis = f.world.tangent(pp)
	var at: Vector3 = f.rocket.global_position+t.x*40.
	at -= f.world.up(at)*(f.ground.clearance(at)-.2)
	var v = P.spawn(Transform3D(t,at))
	v.crew[0] = 1
	v.drive(true)
	P.riding = -1
	var r: Dictionary = await drive(v,1.,0.,5.)
	check(r.top>18.,"Kryos: %.0f m/s as at home" % r.top)
	r = await drive(v,1.,1.,2.,true)
	check(r.slip>12.,"slides there too, %.0f m/s" % r.slip)
	v.linear_velocity += f.world.up(v.global_position)*6.
	r = await drive(v,0.,0.,9.)
	check(r.air>4.,"but a jump lasts %.1f s and goes %.0f m up" % [r.air,r.high])
