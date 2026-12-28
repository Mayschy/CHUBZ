extends "check_puffin.gd"
## The search for ice on Kryos (v0.0.45) in Solo: the choice of the place, the veins, the scanner, the
## drills, the cable, a drill that stops, the blocks, what stays in the save.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_kryos_ice.gd

var I


func travel(n: Vector3, up := 7.0):
	var r: float = 75000.0+Terrain.frost(n)+up
	var c := PackedFloat64Array([n.x*r,n.y*r,n.z*r])
	f.ground.reset_frame()
	f.world.origin = Vector3i((Vector3(c[0],c[1],c[2])-Vector3.UP*f.world.radius).round())
	f.rocket.global_transform = Transform3D(f.world.tangent(c),f.world.local(c))
	f.rocket.linear_velocity = Vector3.ZERO
	f.rocket.angular_velocity = Vector3.ZERO
	f.rocket.reset_physics_interpolation()
	await ticks(4)


func hold(kind: String) -> CargoCrate:
	var p: CharacterBody3D = f.boarding.player
	var c: CargoCrate = f.cargo.spawn(kind,p.global_transform.orthonormalized())
	c.hold(1 if not session.online() else session.me())
	c.carrier = session.me()
	return c


func stand(at: Vector3, way := Vector3.ZERO):
	var p: CharacterBody3D = f.boarding.player
	f.puffins.stand(p,at,way if way!=Vector3.ZERO else p.global_basis.z*-1.0)
	await ticks(14)
	await process_frame


func spots_are_sound():
	for row in KryosRegions.LIST:
		var near := INF
		var far := 0.
		var steep := 0.
		for s in range(1,60):
			Contracts._own().base = {"site":String(row.id),"seed":s,"found":[0,0,0],"drills":[0,0,0],"out":0}
			var q := KryosBase.spots()
			for i in 3:
				far = maxf(far,q[i].length())
				near = minf(near,q[i].distance_to(q[(i+1)%3]))
				var a := KryosBase.point(q[i])
				var b := KryosBase.point(q[i]+Vector2(3,0))
				var c := KryosBase.point(q[i]+Vector2(0,3))
				var ha := Vector3(a[0],a[1],a[2]).length()
				steep = maxf(steep,maxf(absf(Vector3(b[0],b[1],b[2]).length()-ha),absf(Vector3(c[0],c[1],c[2]).length()-ha))/3.)
		check(near>45. and steep<.35,"%s: veins at least %.0f m apart, at most %.0f m away, slope up to %.2f" % [row.title,near,far,steep])


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	session.career = false
	Contracts.reset()
	spots_are_sound()
	Contracts.reset()
	check(Contracts.choose_site(&"summit")=="" and KryosBase.site().title=="The Crown" and not KryosBase.chosen(),"The Crown is picked, nobody flies there without the contract")
	check(Contracts.hopper_design()!="res://data/colossus.json" and Contracts.accept(&"kryos_ice")=="" and Contracts.hopper_design()=="res://data/colossus.json","The contract names the Colossus")
	check(KryosBase.chosen() and KryosBase.landing().distance_to(KryosRegions.A.normalized())<.0001 and KryosBase.need()=={"scanner":1,"drill":3},"Autopilot to the Crown, four crates to bring")
	check(Contracts.choose_site(&"plain")=="","Changed his mind")
	check(w.decode(FileAccess.get_file_as_string("res://data/colossus.json")),"Colossus")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	I = f.ice
	await ticks(100)
	var here := {}
	for id in f.cargo.crates: here[f.cargo.crates[id].kind] = here.get(f.cargo.crates[id].kind,0)+1
	check(here=={"scanner":1,"drill":3},"On the pad: %s" % here)
	check(f.jobs.task()=="Fly to Quiet Plain","Task: %s" % f.jobs.task())
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	# The upper stage stands at the site.
	f._ignite(); f.throttle_command = 0; f._ignite(); f.throttle_command = 0; f._ignite()
	await ticks(2)
	f.throttle_command = 0
	f.rocket.throttle = 0
	f.switch_frame(true)
	if not f.rocket.gear_down: f.rocket.toggle_legs()
	await travel(KryosBase.landing(),6.)
	await ticks(500)
	check(f.rocket.on_ground and not f.rocket.broken and I.built!="","Landed, the place is built: %s" % I.built)
	f.mission.hide()
	f.boarding.disembark()
	await ticks(40)
	var p: CharacterBody3D = f.boarding.player
	check(p!=null and I.task()=="Find ice with the scanner: 0 of 3",I.task())
	# The scanner.
	var c := hold("scanner")
	await ticks(4)
	var before: float = I.signal_at(p.global_position,Vector3.RIGHT)
	var way: Vector3 = (I.here(0)-p.global_position).normalized()
	await stand(I.here(0,.2)-way*30.,way)
	var closer: float = I.signal_at(p.global_position,way)
	check(closer>before+.2 and closer<.95 and I.layer.visible and I.gauge.visible,"Louder on the way: %.2f, then %.2f, words '%s'" % [before,closer,I.words.text])
	check(I.signal_at(p.global_position,-way)<closer,"Weaker with the back to it")
	await stand(I.here(0,.2)-way*1.0,way)
	await ticks(150)
	check(Contracts.base().found[0]==1 and I.marks[0]!=null and I.words.text!="","Found after standing there, a flag")
	check(Contracts.choose_site(&"glass")!="" ,"The place is fixed now")
	check(I.task()=="Put a drill beside the flag",I.task())
	for i in [1,2]:
		await stand(I.here(i,.2),way)
		await ticks(150)
	check(Contracts.base().found==[1,1,1] and KryosBase.need()=={"drill":3},"All three")
	f.cargo.remove(c)
	# The drills.
	for i in 2:
		var d: CargoCrate = f.cargo.spawn("drill",Transform3D(p.global_basis.orthonormalized(),I.here(i,.6)+way*2.))
		await ticks(120)
	check(Contracts.base().drills==[1,1,0] and I.drills[0]!=null and not f.cargo.crates.values().any(func(x): return x.kind=="drill"),"Two drills unfolded, their crates are gone")
	check(I.task()=="Put a drill beside the flag" and I.target(Vector3(I.flight.world.planet(p.global_position)[0],I.flight.world.planet(p.global_position)[1],I.flight.world.planet(p.global_position)[2])).metres<400.,I.task())
	# The cable, walked.
	var up: Vector3 = f.world.up(f.rocket.global_position)
	var foot: Vector3 = f.rocket.global_position+(I.here(0)-f.rocket.global_position).slide(up).normalized()*4.2
	foot -= up*(f.ground.agl(foot)-.2)
	await stand(foot,way)
	if not f.puffins.focus.is_empty():        # right under the vehicle bay E is for the deck
		foot = f.rocket.global_position+(foot-f.rocket.global_position).rotated(up,1.6)
		await stand(foot,way)
	check(I.what==["cable",-1],"At the rocket: '%s' %s focus %s" % [I.words.text,I.what,f.puffins.focus])
	I.act()
	await ticks(5)
	check(I.plugs.size()==1 and p.cargo_hands.size()==2,"In the hands")
	for k in range(1,13):
		await stand(foot.lerp(I._socket(0),k/12.)-(way*1.0 if k==12 else Vector3.ZERO),way)
	check(I.what==["plug",0],"At the drill: '%s'" % I.words.text)
	var trail: int = I._trail(session.me()).size()
	I.act()
	await ticks(5)
	check(I.power[0]==-1 and I.plugs.is_empty() and I.cables[0]!=null and trail>8,"Connected over %d points" % trail)
	await ticks(200)
	check(I.prog[0]>.03 and I.prog[1]==0. and I.running_drill(0),"It drills: %.2f" % I.prog[0])
	# On to the second one.
	check(I.what==["cable",0],"'%s'" % I.words.text)
	I.act()
	await ticks(3)
	for k in range(1,13): await stand(I._socket(0).lerp(I._socket(1),k/12.)-(way if k==12 else Vector3.ZERO),way)
	I.act()
	await ticks(5)
	check(I.power[1]==0 and I.running_drill(1),"The second one from the first")
	# It stops, a kick helps.
	I.jam_in[1] = .01
	await ticks(5)
	check(I.jam[1] and not I.running_drill(1) and I.task()=="A drill has stopped. Kick it","Stopped")
	await ticks(3)
	check(I.what==["kick",1],"'%s'" % I.words.text)
	I.act()
	await ticks(4)
	check(not I.jam[1] and I.running_drill(1),"Kicked")
	I.jam_in = [999.,999.,999.]
	I.prog = [.99,.99,0.]
	await ticks(260)
	var blocks: Array = f.cargo.crates.values().filter(func(x): return x.kind=="core")
	check(blocks.size()==2 and blocks.all(func(b): return f.ground.agl(b.global_position)<.6 and b.linear_velocity.length()<.4),"Two blocks lie there: %s" % str(blocks.map(func(b): return snappedf(f.ground.agl(b.global_position),.01))))
	# Three aboard.
	var bay: CargoBay = f.cargo.bays()[0]
	for i in 2: Cargo.set_slot(bay.row,i,"core")
	await ticks(60)
	check(Contracts.active() and I.task()=="Ice aboard: 2 of 3",I.task())
	Cargo.set_slot(bay.row,2,"core")
	await ticks(60)
	check(Contracts.status()==Contracts.COMPLETE and Contracts.times_done(&"kryos_ice")==1,"Done")
	check(KryosBase.chosen() and not KryosBase.running(),"The autopilot still knows the base")
	# The rocket leaves.
	f.rocket.on_ground = false
	f.rocket.freeze = false
	I.receive(["off",0])
	check(I.cables[0]==null,"Cable off")
	var text := FileAccess.get_file_as_string(Contracts.book())
	Contracts._loaded = ""
	check(Contracts.base().drills==[1,1,0] and text.contains("\"base\""),"Saved and read back")
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)
