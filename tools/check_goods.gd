extends SceneTree
## The goods of v0.0.39.5 in the real launch scene: models fit their boxes, dynamite in the hands,
## on the ground and in a bay, eggs, glass, hens, balloon, lava, anvil, film, ice, pay by condition.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_goods.gd

var failures := 0
var f
var w: Node
var nav: Node
var yard
var care


func _initialize(): run.call_deferred()


func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func ticks(n: int):
	for i in n: await physics_frame


func pad(id := &""):
	if current_scene: unload_current_scene()
	await process_frame
	Contracts.decline()
	if id!=&"":
		var why: String = Contracts.accept(id)
		check(why=="","%s is taken %s" % [id,why])
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	f.faults.wait = 1e12
	yard = f.cargo
	care = yard.care
	await ticks(4)


## A crate `up` metres over the ground, `east` metres from the rocket.
func put(kind: String, east: float, up := .02) -> CargoCrate:
	var base: Vector3 = f.rocket.global_position
	var spot := base+Vector3(east,0,14)
	spot += f.world.up(spot)*(Cargo.SIZE[kind]*.5+up-f.ground.agl(spot))
	var crate: CargoCrate = yard.spawn(kind,Transform3D(Basis(),spot))
	await ticks(1)
	return crate


func models():
	for kind in Goods.TABLE:
		var node := Cargo.crate_model(kind)
		root.add_child(node)
		var box := AABB()
		for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
			for i in mesh.mesh.get_surface_count():       # turned parts: their points, not the box round them
				for v in mesh.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]: box = box.expand(mesh.global_transform*v)
		var most: float = Cargo.SIZE[kind]*.5+.035
		check(kind in ["scanner","drillhead"] or box.position[box.position.min_axis_index()]>-most and box.end[box.end.max_axis_index()]<most and box.size.y>Cargo.SIZE[kind]*.6,"%s fits %.2f m (%s)" % [kind,Cargo.SIZE[kind],box.size.snappedf(.01)])
		check(Cargo.KINDS.has(kind) and Cargo.TITLE.has(kind) and Cargo.SLOW.has(kind) and Cargo.MASS.has(kind),"%s is in the tables" % kind)
		node.free()


## Lifts a crate and lets it fall.
func drop(crate: CargoCrate, up: float):
	crate.global_position += Vector3.UP*up
	crate.linear_velocity = Vector3.ZERO
	crate.sleeping = false
	await ticks(1)


func outside():
	await pad()
	f.launched = true                # out of the pad supply's hands
	var calm := await put("dynamite",6.)
	await ticks(60)
	check(calm.cond>.98 and care.blasts==0,"Dynamite put down stays calm")
	await drop(calm,1.1)
	await ticks(50)
	check(is_instance_valid(calm),"A drop of a metre is not the end")
	if is_instance_valid(calm):
		var after: float = calm.cond
		check(after<.95 and care.blasts==0,"but it makes it nervous (%.2f)" % after)
		await ticks(300)
		check(calm.cond>after+.1,"and it calms down (%.2f)" % calm.cond)
	var second := await put("dynamite",8.)
	var eggs := await put("eggs",7.)
	var id: int = second.net_id
	await drop(calm,5.)
	await ticks(150)
	check(care.blasts==2 and not yard.crates.has(id),"Dropped from 5 m it goes off and takes the next one along (%d)" % care.blasts)
	check(eggs.cond<.3,"The eggs between them are gone (%.2f)" % eggs.cond)
	check(not f.rocket.broken,"The rocket 14 m away stands")
	yard.remove(eggs)
	for kind in ["glass","eggs"]:
		var c := await put(kind,6.)
		await ticks(50)
		var before: float = c.cond
		await drop(c,.7)
		await ticks(60)
		check(before>.99 and c.cond<.95 and c.cond>0.,"%s: down gently %.2f, dropped 0.7 m %.2f" % [kind,before,c.cond])
		yard.remove(c)
	nav.set_time(1)
	var hens := await put("hens",6.)
	var from := hens.global_position
	var high := 0.
	for i in 900:
		await physics_frame
		high = maxf(high,f.ground.agl(hens.global_position)-hens.half())
	var walked := hens.global_position.distance_to(from)
	check(high>.05 and walked>.15 and walked<12.,"Hens walk by day (%.1f m, %.2f m high)" % [walked,high])
	nav.set_time(3)
	await ticks(100)
	from = hens.global_position
	await ticks(400)
	check(hens.global_position.distance_to(from)<.05,"and sleep at night")
	yard.remove(hens)
	nav.set_time(1)
	var ball := await put("balloon",6.,3.)
	await ticks(400)
	var over: float = f.ground.agl(ball.global_position)-ball.half()
	check(over>.7 and over<1.5 and ball.linear_velocity.length()<.6,"The balloon hangs at %.2f m" % over)
	yard.remove(ball)


func by_hand():
	await pad()
	f.boarding.disembark()
	await ticks(40)
	f.launched = true
	var me: Node3D = yard.local_player()
	check(me!=null,"Chubz stands on the pad")
	if not me: return
	var at: Vector3 = me.global_position-me.global_basis.z.normalized()*1.
	var pot := yard.spawn("lava",Transform3D(Basis(),at+Vector3.UP*.4)) as CargoCrate
	await ticks(20)
	check(yard.do_take(1,pot.net_id)=="","The pot is in the hands")
	await ticks(180)
	check(pot.carrier==1 and care.burn[1]>.35,"3 s: warm (%.2f)" % care.burn[1])
	await ticks(270)
	check(pot.carrier==0 and care.hot.has(1),"After 7 s it is on the ground")
	check(yard.do_take(1,pot.net_id)=="Your gloves are still smoking","and not to be touched")
	await ticks(200)
	check(not care.hot.has(1) and yard.do_take(1,pot.net_id)=="","Later it is")
	yard.remove(pot)
	var iron := yard.spawn("anvil",Transform3D(Basis(),at+Vector3.UP*.5)) as CargoCrate
	await ticks(20)
	yard.do_take(1,iron.net_id)
	await ticks(3)
	check(is_equal_approx(me.carry_slow,.36) and is_equal_approx(me.carry_jump,.55),"The anvil is heavy")
	yard.remove(iron)
	var before: float = f.ground.agl(me.global_position)
	var high := before
	care.blast(me.global_position+me.global_basis.x.normalized()*2.)
	for i in 60:
		await physics_frame
		high = maxf(high,f.ground.agl(me.global_position))
	check(high>before+1.,"A blast throws Chubz up (%.1f m)" % (high-before))


func aboard():
	var s := Contracts._own()
	for client in Career.CLIENTS:
		s.rep[String(client)] = 150
		s.met.append(String(client))
	for row in CareerJobs.OFFICE: s.done[String(row.id)] = 1
	check(w.decode(FileAccess.get_file_as_string("res://data/hopper_xl.json")),"Hopper XL")
	await pad(&"dune_night")
	await ticks(70)
	check(yard.crates.size()==2 and yard.crates.values().all(func(c): return c.kind=="dynamite"),"Two crates of dynamite wait on the pad")
	var bay: Dictionary = f.rocket.stack.entries.filter(func(r): return r.id=="cargo")[0]
	for id in yard.crates.keys(): yard.remove(yard.crates[id])
	bay.cargo = ["dynamite","dynamite"]
	f.rocket.stack.refresh_cargo()
	await ticks(40)
	check(yard.crates.is_empty() and f.jobs.collected(),"Loaded")
	check(is_equal_approx(f.jobs.gentle(),5.),"The autopilot flies for 5 g")
	f.launched = true
	f.rocket.freeze = false
	f.rocket.position += f.rocket.up()*3000.
	f.rocket.linear_velocity = Vector3.ZERO
	await ticks(5)
	for i in 40:
		care.smooth[f.rocket] = 7.
		await physics_frame
	var nerve: float = Cargo.conditions(bay)[0]
	check(nerve<.95 and nerve>.1 and not f.rocket.broken,"7 g for a moment: %s (%.2f)" % [Goods.state_word("dynamite",nerve),nerve])
	for i in 300:
		if f.rocket.broken: break
		care.smooth[f.rocket] = 9.
		await physics_frame
	check(f.rocket.broken and care.blasts>=1,"9 g for longer: no rocket")
	await ticks(20)
	check(f.jobs.note!="" and Contracts.active(),"The contract stays open: %s" % f.jobs.note)
	await pad(&"dune_night")
	await ticks(70)
	var near: CargoCrate = yard.crates.values()[0]
	near.global_position = f.rocket.global_position+Vector3(1.9,.5,0)
	near.cond = 0.
	await ticks(40)
	check(f.rocket.broken,"Dynamite beside the hull takes the rocket along")
	Contracts.decline()
	var purse := Career.money()
	Contracts.accept(&"kettle_eggs")
	f.jobs.shares = [Goods.share(.5),1.]
	f.jobs._complete()
	var paid := Career.money()-purse
	check(paid>5400*.8 and paid<5400*.9 and Contracts.last_reward.quality<1.,"Half of a crate broken: %d of 5 400" % paid)
	await pad(&"ridge_dark")
	await ticks(170)
	var roll: CargoCrate = yard.crates.values()[0]
	check(roll.cond>.99,"Film waits on the pad unharmed")
	f.launched = true
	f.jobs.run.picked = true
	nav.set_time(1)
	care._weather(roll,10.)
	check(absf(roll.cond-.75)<.02,"10 s of sun: %.2f" % roll.cond)
	nav.set_time(3)
	care._weather(roll,10.)
	check(absf(roll.cond-.75)<.02,"The night does no harm")
	nav.set_time(1)


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	var session = root.get_node("Session")
	session.career = true
	Contracts.reset()
	models()
	await outside()
	await by_hand()
	await aboard()
	Contracts.reset()
	session.career = false
	print("Failures: ",failures)
	quit(failures)
