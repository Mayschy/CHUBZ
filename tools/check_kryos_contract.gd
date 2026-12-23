extends SceneTree
## The flag on Kryos: a flat spot, the contract, and repairs reached from the EVA cable.
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)

func ticks(n: int):
	for i in n: await physics_frame

func run():
	var w = root.get_node("Workshop")
	Contracts.reset()
	check(Contracts.accept(&"kryos_flag")=="","Kryos contract accepted")
	check(Contracts.hopper_design().ends_with("kryos_express.json"),"It asks for the Kryos Express")
	check(w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json")),"Express loads")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	await ticks(10)
	check(f.cargo.loose().size()==2,"Both crates wait on the pad")
	for i in 3: await process_frame
	check(f.station.chip.visible and "Kryos Express" in f.station.nav_line.text,"The pad HUD says how to get there: "+f.station.nav_line.text)
	check(not f.station.flag.visible,"No flag on Chubterra")
	# Every engine and wing can be reached on the EVA cable.
	var eva = f.boarding.eva
	var Hull = load("res://scripts/flight/eva_hull.gd")
	f.staging.separate([f.rocket.stack.entries.filter(func(r): return r.id=="titan_ring")[0].uid])
	await ticks(3)
	var rail: Node3D = null
	for h in f.boarding.hatches():
		if h.kind=="passenger" and not rail: rail = eva.mount(f.boarding,h.uid)
	check(rail!=null,"EVA rail")
	var hull = Hull.new()
	hull.refresh(f.rocket,rail)
	for row in f.rocket.stack.entries:
		if not row.id in ["aurora","sunbook"]: continue
		var i: int = f.faults._index(row.uid)
		var part = f.rocket.stack.parts[i]
		var near := INF
		for k in 16:
			var out: Vector3 = Vector3.RIGHT.rotated(Vector3.UP,k*TAU/16)*(part.radius+.5)
			var at: Vector3 = rail.to_local(f.rocket.to_global(f.rocket.stack.positions[i]+out))
			var body: Vector3 = hull.body(at)
			near = minf(near,f.faults._gap({"uid":row.uid},rail.to_global(body)))
		check(near<f.faults.REACH-.3,"%s can be reached outside (%.2f m)" % [row.id,near])
	# On Kryos beside the flag.
	f.launched = true
	f.rocket.freeze = true
	f.switch_frame(true)
	var p: Vector3 = Stations.flag_point(Stations.FLAG_SPOT)
	f.world.origin = Vector3i((p-Vector3.UP*f.world.radius).round())
	f.rocket.position = f.world.local(PackedFloat64Array([p.x,p.y,p.z]))
	f.rocket.basis = f.world.tangent(PackedFloat64Array([p.x,p.y,p.z]))
	f.ground.reset_frame()
	await ticks(20)
	var flag: Node3D = f.station.flag
	check(flag.visible and absf(f.ground.agl(flag.global_position))<.05,"The flag stands on the ice")
	check(absf(flag.global_position.distance_to(f.rocket.position)-Stations.FLAG_SPOT)<1.5,"%.0f m from the landing spot" % Stations.FLAG_SPOT)
	var worst := 0.
	for k in 24:
		var q: Vector3 = flag.global_position+(flag.global_basis.x*cos(k*TAU/24)+flag.global_basis.z*sin(k*TAU/24))*60.
		worst = maxf(worst,absf(f.ground.agl(q)))
	check(worst<1.2,"Flat enough to land around it (%.2f m over 60 m)" % worst)
	for i in 3: await process_frame
	check("KRYOS FLAG" in f.station.nav_line.text or "AT THE FLAG" in f.station.nav_line.text,"HUD points at the flag: "+f.station.nav_line.text)
	for c in f.cargo.loose(): c.queue_free()
	f.cargo.crates.clear()
	var up: Vector3 = f.world.up(flag.global_position)
	var n := 0
	for kind in ["L","S"]:
		var spot: Vector3 = flag.global_position+flag.global_basis.x*(3.+2.*n)
		spot -= up*(f.ground.agl(spot)-1.)
		f.cargo.spawn(kind,Transform3D(flag.global_basis,spot))
		n += 1
	await ticks(420)
	check(Contracts.status()==Contracts.COMPLETE and f.station.completions==1,"Two crates beside the flag complete it (%s)" % str(f.station.zone_counts))
	Contracts.reset()
	print("Failures: ",failures)
	quit(failures)
