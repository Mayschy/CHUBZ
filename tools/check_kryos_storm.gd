extends "check_kryos_ice.gd"
## The storm at the base on Kryos (v0.0.46) in Solo: the contract, the warning, who is blown away and
## who is not, what breaks, the lost head, the repairs, old saves, the Puffin that comes along.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_kryos_storm.gd

var S


## Jumps to `t` seconds of the storm (0: the warning begins).
func clock_to(t: float): S.began = nav.world_seconds-t


## Walks nobody: the body is put there and left alone for `n` ticks. How far the wind took it.
func leave(at: Vector3, n: int) -> float:
	var p: CharacterBody3D = f.boarding.player
	await stand(at)
	p.tumble = 0.
	S.blown = false
	S.look_in = 0.
	var from: PackedFloat64Array = f.world.planet(p.global_position)
	await ticks(n)
	return p.global_position.distance_to(f.world.local(from))


func ways():
	for row in KryosRegions.LIST:
		Contracts._own().base = KryosBase.blank().merged({"site":String(row.id),"seed":5,"found":[1,1,1],"drills":[1,1,1]},true)
		var worst := 0.
		var t := Time.get_ticks_usec()
		for i in 6: worst = maxf(worst,S._steep(S._leeward()))
		check(worst<.85,"%s: steepest piece of the way to the head %.2f (%d ms each)" % [row.title,worst,(Time.get_ticks_usec()-t)/6000])


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	# Careers.
	session.career = true
	session._own_career = true
	Contracts.reset()
	var s: Dictionary = Contracts._own()
	s.base = {"site":"steam","seed":9,"found":[1,1,1],"drills":[1,1,0],"out":4}
	check(Contracts.base().hurt==[0,0,0] and Contracts.base().lost==[] and Contracts.base().site=="steam","A save of 0.45 is read")
	for client in Career.CLIENTS:
		s.rep[String(client)] = 100
		s.met.append(String(client))
	for row in CareerJobs.OFFICE: s.done[String(row.id)] = 1
	for d in [Vector3.UP,Vector3.DOWN,Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]: Contracts.add_scan(d)
	check(Contracts.lock(Contracts.by_id(&"halfway_storm"))=="First: Something to drink",Contracts.lock(Contracts.by_id(&"halfway_storm")))
	s.done["halfway_ice"] = 1
	check(Contracts.accept(&"halfway_storm")=="" and Contracts.base().drills==[1,1,1] and Contracts.base().site=="steam" and KryosBase.stormy(),"Then it opens, the base stays where it is")
	check(w.decode(FileAccess.get_file_as_string("res://data/colossus.json")),"Colossus")
	var loaded: Array = w.flight_stack(true).entries.filter(func(r): return r.id=="garage" and Cargo.contents(r)[0]=="puffin")
	check(Career.puffins()==0 and loaded.size()==1,"Owns none, one is in the bay")
	check(not w.layout.any(func(r): return r.id=="garage" and r.has("cargo")),"The saved design is not changed")
	check(KryosBase.read({"site":"plain","drills":[1,1,1],"hurt":[4,0,99],"lost":[9e9,0]}).lost==[1800.,0.],"Nonsense in a save is cut down")
	check(KryosBase.read({"site":"plain","drills":[1,1,1],"hurt":[4,0,0]}).hurt==[0,0,0],"A head without a place is not lost")
	session.career = false
	Contracts.reset()
	Contracts.choose_site(&"plain")
	check(Contracts.accept(&"kryos_storm")=="" and Contracts.base().drills==[1,1,1] and KryosBase.need()=={},"Creative starts with three drills")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	I = f.ice
	S = f.storm
	await ticks(60)
	check(f.cargo.crates.is_empty() and f.puffins.garages().any(func(g): return g.loaded()),"Nothing on the pad, a Puffin aboard")
	var keep: Dictionary = Contracts.base().duplicate(true)
	ways()
	Contracts._own().base = keep
	f._ignite(); f.throttle_command = 0; f._ignite(); f.throttle_command = 0; f._ignite()
	await ticks(2)
	f.throttle_command = 0
	f.rocket.throttle = 0
	f.switch_frame(true)
	if not f.rocket.gear_down: f.rocket.toggle_legs()
	await travel(KryosBase.landing(),6.)
	await ticks(500)
	check(f.rocket.on_ground and I.drills.all(func(d): return d!=null),"Landed, three drills stand there")
	f.mission.hide()
	f.boarding.disembark()
	await ticks(40)
	var p: CharacterBody3D = f.boarding.player
	check(I.task()=="Run cables from the rocket to the drills",I.task())
	I.power[0] = -1
	I._lay(0,[])
	await ticks(400)
	check(not S.on(),"One drill: no storm")
	I.power[1] = -1
	I._lay(1,[])
	I.power[2] = -1
	I._lay(2,[])
	I.jam_in = [999.,999.,999.]
	await ticks(400)
	check(S.on() and not S.blowing() and I.words.text.begins_with("Storm in"),"Two drills: '%s'" % I.words.text)
	check(S.thick<.1 and S.wind==0.,"Quiet at first")
	S.rng.seed = 3
	S.key = 77
	clock_to(50.)
	await ticks(3)
	check(S.thick>.3 and I.task()=="Find something to hold on to","The horizon goes: %.2f" % S.thick)
	# A gust in the open.
	var mid: Vector3 = f.world.local(KryosBase.point(Vector2.ZERO,.2))
	var up: Vector3 = f.world.up(mid)
	var aside: Vector3 = S.way(up).cross(up)
	S.done_gust = 99
	clock_to(60.+11.+.3)
	var lull: float = await leave(mid+aside*32.,150)
	check(lull<9. and not S.blown,"Between the gusts he stands: %.1f m" % lull)
	clock_to(60.+11.+3.2)
	var gone: float = await leave(mid+aside*32.,330)
	check(gone>25. and gone<110.,"One gust takes him %.0f m" % gone)
	await ticks(100)
	check(p.tumble<=0. and not S.chasing and p.camera.is_current(),"Then he gets up")
	# Behind something.
	clock_to(60.+22.+3.2)
	var behind: Vector3 = f.rocket.global_position+S.way(up)*4.0
	behind -= up*(f.ground.agl(behind)-.2)
	var safe: float = await leave(behind,290)
	check(safe<6.,"Behind the rocket %.1f m, cover %.0f" % [safe,S.cover])
	# On a cable.
	clock_to(60.+33.+2.)
	var line: Array = I.cables[0].line
	var spot: Vector3 = I.cables[0].node.global_position+line[line.size()/2]
	await stand(spot+up*.1)
	await ticks(3)
	check(I.what.size() and I.what[0]=="grab" and I.words.text=="E   Hold on",str([I.what,I.words.text]))
	I.act()
	await ticks(3)
	check(S.holds.size()==1 and p.cargo_hands.size()==2,"He holds it")
	var high := 0.
	for i in 330:
		await physics_frame
		high = maxf(high,f.ground.agl(p.global_position))
	check(p.global_position.distance_to(spot)<3. and high>.15,"He is still there, up to %.2f m in the air" % high)
	check(I.what==["loose"],I.words.text)
	I.act()
	await ticks(3)
	check(S.holds.is_empty(),"Let go")
	# The far edge.
	clock_to(60.+44.+3.2)
	var edge: float = await leave(f.world.local(KryosBase.point(S.goal.normalized()*320.,.2)),330)
	check(edge<25.,"Nobody is carried farther than 300 m: %.0f" % edge)
	# Damage: once more from the start.
	var ice_block: CargoCrate = f.cargo.spawn("core",Transform3D(p.global_basis.orthonormalized(),mid+aside*30.+up*.4))
	var from: PackedFloat64Array = f.world.planet(ice_block.global_position)
	await stand(behind)
	S.done_gust = -1
	clock_to(60.)
	await ticks(60*60)
	check(Contracts.base().hurt.count(3)==1 and I.task()=="Hold on","A drill lies there: %s" % [Contracts.base().hurt])
	var rolled: float = ice_block.global_position.distance_to(f.world.local(from))
	check(rolled>4. and rolled<200.,"The block of ice rolled %.0f m" % rolled)
	await ticks(60*66)
	check(not S.on() and I.power==[-2,-2,-2] and Contracts.base().storm==1 and Contracts.base().storms==1,"All over, the cables are off: %s" % [I.power])
	check(Contracts.base().hurt.count(4)==1 and KryosBase.lost().length()>950. and KryosBase.lost().length()<1500.,"One head lies %.0f m away" % KryosBase.lost().length())
	check(S.litter.size()==6 and not I.done(),"%d things along the way" % S.litter.size())
	# Lifting and tightening.
	var a: int = Contracts.base().hurt.find(3)
	var h: int = Contracts.base().hurt.find(4)
	await stand(I.here(a,.2)+aside*1.8)
	await ticks(3)
	check(I.what==["hands",a] and I.task()=="Lift the drill that fell over",I.words.text)
	S.test_grip = true
	I.act()
	await ticks(240)
	check(S.work[a]>.4 and S.work[a]<.6,"Alone: %.2f after 4 s" % S.work[a])
	await ticks(260)
	check(Contracts.base().hurt[a]==2,"It stands")
	await ticks(660)
	check(Contracts.base().hurt[a]==0,"Tightened by hand")
	S.test_grip = false
	await ticks(5)
	check(S.gripping<0 and S.hands.is_empty(),"Hands free")
	# The head.
	var q: PackedFloat64Array = f.world.planet(p.global_position)
	var to: Dictionary = I.target(Vector3(q[0],q[1],q[2]))
	check(to.title=="Drill head" and to.metres>800.,"%s %.0f m" % [to.title,to.metres])
	await stand(f.world.local(KryosBase.point(KryosBase.lost()+Vector2(1.5,0),.3)))
	await ticks(90)
	var head: CargoCrate = S.head_crate()
	check(head!=null and head.global_position.distance_to(p.global_position)<12. and I.built!="","It lies there")
	if head: f.cargo.run(session.me(),"take",[head.net_id])
	await ticks(5)
	check(S.carried() and I.task().begins_with("Bring the drill head"),I.task())
	await stand(I.here(h,.2)+aside*2.2)
	f.cargo.run(session.me(),"drop",[f.cargo._pack(f.cargo.hold_transform(p,head)),Vector3.ZERO,false])
	await ticks(150)
	check(Contracts.base().hurt[h]==2 and KryosBase.lost()==Vector2.INF and S.head_crate()==null and S.litter.is_empty(),"Back on")
	S.test_grip = true
	S.grip(h)
	await ticks(660)
	check(KryosBase.whole(),"Whole again")
	for i in 3:
		check(not I.done(),"Not done with %d cables" % i)
		I.power[i] = -1
	await ticks(60)
	check(Contracts.status()==Contracts.COMPLETE,"Done")
	# Later ones come by themselves.
	await ticks(5)
	check(S.next_in>470. and S.next_in<721.,"The next one in %.0f s" % S.next_in)
	S.next_in = .1
	await ticks(30)
	check(S.on(),"And there it is")
	Contracts._loaded = ""
	check(Contracts.base().storms==1 and Contracts.base().hurt==[0,0,0],"Saved")
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)
