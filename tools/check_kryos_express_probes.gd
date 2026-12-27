extends "check_kryos_probes.gd"
## The whole flight: the Express with a rack takes off by itself, waits in orbit of Kryos, the crew maps it, then it lands.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_kryos_express_probes.gd

func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	session.career = false
	Contracts.reset()
	w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	check(Contracts.accept(&"kryos_probes")=="","Taken")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	await ticks(90)
	var crate = f.cargo.crates.values().filter(func(c): return c.kind=="probes")[0]
	var bay: CargoBay = f.cargo.bays()[0]
	Cargo.set_slot(bay.row,0,"probes")
	f.cargo.remove(crate)
	f.cargo._mass_changed(bay)
	f.pilot.toggle(f)
	for i in 60*60*30:
		await physics_frame
		if f.rocket.broken or f.world.icy and f.pilot.mode=="" : break
	print("  ",f.duration," s, ",f.rocket.altitude()," m, ",f.pilot.status," charge ",f.rocket.bus.charge)
	check(f.world.icy and not f.rocket.broken and f.pilot.resume=="Kryos orbit","It waits in orbit")
	await ticks(60*150)
	check(f.pilot.mode=="" and f.rocket.altitude()>11000.,"and goes on waiting, %.0f m" % f.rocket.altitude())
	var b = f.boarding
	check(b.eva.unsafe(b)=="","The way out is free: '%s'" % b.eva.unsafe(b))
	b.eva.start(b,b.seat_uid)
	await ticks(5)
	bay = f.cargo.bays()[0]
	var P = f.probes
	b.eva.held = false
	for k in 4:
		for i in 90:
			b.eva.drift = Vector3.ZERO
			b.player.global_position = bay.to_global(Vector3(0,-1.2,2.2))
			await physics_frame
			if P.what=="open": P.act()
			if P.what=="take": break
		P.act()
		await ticks(3)
		var up: Vector3 = f.world.radial(b.player.global_position).normalized()
		var way: Vector3 = -up if k==0 else (-up).rotated(Vector3.BACK.cross(up).normalized(),.9).rotated(up,TAU*k/3.)
		P.run(1,["push",f.world.planet(b.player.global_position),way])
		await ticks(60*8)
	check(Contracts.mapped() and Contracts.status()==Contracts.COMPLETE,"Mapped and paid, %.0f%%" % (Contracts.coverage()*100.))
	b.eva.finish(b)
	await ticks(30)
	f.pilot.toggle(f)
	for i in 60*60*30:
		await physics_frame
		if f.rocket.broken or f.rocket.on_ground and f.rocket.linear_velocity.length()<.2: break
	check(not f.rocket.broken and f.rocket.on_ground,"Down beside the flag at %.1f m/s, %.0f m" % [f.rocket.touchdown,KryosLands.spot(f.world.up(f.rocket.global_position)).length()])
	Contracts.reset()
	print("Failures: ",failures)
	quit(failures)
