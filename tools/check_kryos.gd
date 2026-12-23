extends SceneTree

func _init():
	run.call_deferred()

func run():
	var w = root.get_node("Workshop")
	if not w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json")) or not w.valid():
		quit(1)
		return
	if OS.has_environment("CHUBZ_RCS") and not load("res://tools/gear_design.gd").refit(w):   # the autopilot with four R-4 on
		push_error("No room for R-4 blocks")
		quit(1)
		return
	if OS.has_environment("TEST_FREIGHT"):
		if Contracts.active():
			push_error("Use an isolated test profile without an active contract")
			quit(1)
			return
		for row in w.layout:
			if row.id=="cargo": row.cargo=["L","S"]
	root.get_node("Navigation").world_seconds = float(OS.get_environment("KRYOS_EPOCH"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 12: await physics_frame
	var p = f.pilot
	if OS.has_environment("KRYOS_DEAD_WING"): f.rocket.bus.panels[0].fault = true   # career: one wing broken all the way
	print("Design ",f.express," fuel ",f.rocket.fuel," mass ",f.rocket.mass)
	# Exercise the real flight controller, Jolt, tank draining and contact patches.
	f.set_process(false)
	for c in f.get_children():
		if c!=f.rocket and c!=f.staging and c!=f.ground and c!=f.warp:
			c.process_mode = Node.PROCESS_MODE_DISABLED
	var last := ""
	var orbit := false
	var landed := false
	var worst := 0.
	var lowest := 1e9
	var peak := ""
	p.toggle(f)
	for i in 450000:
		await physics_frame
		var b = f.rocket
		if landed and b.recovery.heat_load>worst:
			worst = b.recovery.heat_load
			peak = "%s h %.0f v %.0f flux %.0f thrust %.0f"%[p.mode,b.altitude(),b.linear_velocity.length(),b.recovery.flux,b.throttle]
		if landed and p.mode=="Home approach": lowest = minf(lowest,b.altitude())
		if OS.has_environment("KRYOS_WARP") and f.warp.factor<10 and f.warp.blocker(10)=="" and not f.world.icy:
			f.warp.ask("propose")
		if i%3600==0 or last!=p.mode or b.broken:
			print("%.1f %s h %.1f v %.2f vr %.2f fuel %.1f spin %.2f stage %d m %.0f agl %.1f tilt %.2f" % [f.duration,p.mode,b.altitude(),b.linear_velocity.length(),b.linear_velocity.dot(b.up()),b.fuel,b.angular_velocity.length(),f.stage,b.mass,f.ground.agl(b.position),b.up().dot(b.basis.y)])
			print("Battery ",b.bus.charge," solar ",b.bus.generation)
			last = p.mode
		if b.broken or b.fuel<=0: break
		if p.mode=="Kryos orbit": orbit = true
		if f.finished:
			if not f.success: break
			if f.world.icy and not landed:
				landed = true
				for j in 180: await physics_frame
				p.toggle(f)
			elif not f.world.icy and orbit and landed:
				for j in 100: await physics_frame
				if not f.can_return_home(): break
				print("PASS Kryos round trip, return heat %.2f at %s, approach not below %.0f"%[worst,peak,lowest])
				quit()
				return
			else: break
	print("FAIL Kryos round trip, return heat %.2f at %s, approach not below %.0f"%[worst,peak,lowest])
	quit(1)
