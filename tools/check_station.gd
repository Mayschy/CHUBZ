extends SceneTree
## v0.0.20 station: Kettle Flats plateau, landing and walking on the station pad,
## the fuel pump (RocketBody.refuel / refuel_full, S-04 grain untouched), the
## contract board in the hangar terminal, delivery in and outside the zone.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_station.gd

const R := Terrain.RADIUS
var failures := 0
var workshop: Node
var log_hook: Logger


class ErrorCount extends Logger:
	var count := 0
	var mutex := Mutex.new()
	var first := []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		count += 1
		if first.size() < 8:
			first.append("%s:%d %s %s %s" % [file, line, function, code, rationale])
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _initialize() -> void:
	log_hook = ErrorCount.new()
	OS.add_logger(log_hook)
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failures += int(not ok)


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await ticks(2)


func run() -> void:
	var clock := Time.get_ticks_msec()
	workshop = root.get_node("Workshop")
	terrain_checks()
	refuel_checks()
	await hall_checks()
	await flight_checks()
	print("  errors logged: ", log_hook.count, " ", log_hook.first)
	check(log_hook.count == 0, "No errors logged during the run")
	print("Elapsed %.1f s" % ((Time.get_ticks_msec() - clock) / 1000.0))
	print("Failures: ", failures)
	quit(1 if failures else 0)


# ---------------------------------------------------------------- terrain


func point(station: Dictionary, metres: float, angle: float) -> Vector3:
	var d := Stations.direction(station)
	var east := Vector3(0, 0, 1).cross(d).normalized()
	var north := d.cross(east)
	return (d + (east * cos(angle) + north * sin(angle)) * metres / R).normalized() * R


func terrain_checks() -> void:
	var t := Terrain.main()
	var view = preload("res://scripts/flight/terrain_view.gd").new()
	var expected := {&"polar": Terrain.Biome.SNOW, &"dune": Terrain.Biome.DESERT, &"ridge": Terrain.Biome.ALPINE, &"kettle": Terrain.Biome.TEMPERATE, &"volcano": Terrain.Biome.ALPINE}
	for station in Stations.LIST:
		var pos := Stations.surface(station)
		check(t.biome(pos.x,pos.y,pos.z) == expected[station.id] and t.elevation(pos.x,pos.y,pos.z) == station.level, "%s plateau in the correct biome" % station.title)
		var a := PackedFloat64Array([pos.x,pos.y,pos.z])
		var frame := Basis(Quaternion(Vector3.UP,pos.normalized()))
		var grass: Dictionary = view.flora.grass(a,frame,Vector2i.ZERO,1.0)
		var clear := true
		for data in grass.buffers.values():
			clear = clear and data.is_empty()
		for data in view.flora.scatter(a,frame,Vector2i.ZERO).buffers.values():
			for i in range(0,data.size(),16):
				clear = clear and Vector3(data[i+3],data[i+7],data[i+11]).length()>100
		check(clear, "%s free of ground cover, rocks and trees" % station.title)
	view.free()
	var s: Dictionary = Stations.by_id(&"kettle")
	check(not s.is_empty() and Stations.LIST.size() >= 1, "Kettle Flats is in Stations.LIST")
	var level := float(s.level)
	var flat := true
	for r in [0.0, 20.0, Stations.PAD, Stations.PAD * 1.42, 400.0, 900.0, Stations.FLAT - 5.0]:
		for k in 12:
			var p := point(s, r, k * TAU / 12)
			flat = flat and t.elevation(p.x, p.y, p.z) == level
	check(flat, "Plateau exactly level (%.0f m) out to FLAT" % level)
	# The blend back into the hills: no cliffs (rise per 50 m step).
	var worst := 0.0
	for k in 16:
		var last := level
		for step in range(int(Stations.FLAT), int(Stations.BLEND) + 50, 50):
			var p := point(s, step, k * TAU / 16)
			var e := t.elevation(p.x, p.y, p.z)
			worst = maxf(worst, absf(e - last))
			last = e
	check(worst < 30.0, "Smooth ramp from the plateau to the hills (max %.1f m per 50 m)" % worst)
	var surface := Stations.surface(s)
	check(absf(surface.length() - (R + level)) < .01 and Stations.at(surface) == s and Stations.at(Vector3.UP * R).is_empty(), "Stations.surface / at")
	var d := Stations.distance(s, Vector3.UP * R)
	check(absf(d - 150000.0) < 1.0, "150 km from the launch pad (%.1f m)" % d)


# ---------------------------------------------------------------- refuel (unit)


func refuel_checks() -> void:
	# Plain stack: one shared tank level.
	var body := RocketBody.new()
	body.freeze = true
	body.configure(RocketStack.from_rows([workshop.item("engine", Vector3(0, .5, 0)), workshop.item("tank", Vector3(0, 1.9, 0)),
		workshop.item("capsule", Vector3(0, 3.42, 0))], workshop.CATALOG))
	root.add_child(body)
	var cap := body.liquid_capacity()
	body.fuel = 0.0
	var got := body.refuel(100.0)
	check(cap > 100.0 and is_equal_approx(got, 100.0) and is_equal_approx(body.fuel, 100.0), "refuel(kg) adds exactly that much (%.0f / %.0f)" % [body.fuel, cap])
	var dry: float = body.stack.dry_mass
	body.refuel_full()
	check(is_equal_approx(body.fuel, cap) and is_equal_approx(body.mass, dry + cap), "refuel_full fills the tank, mass follows (%.0f kg)" % body.mass)
	check(body.refuel(50.0) == 0.0, "A full tank takes nothing more")
	body.free()
	# Per-part tanks with a solid booster: liquid tanks fill bottom first, S-04 not at all.
	var booster: Dictionary = workshop.item("booster", Vector3(1.2, 1.0, 0))
	var low: Dictionary = workshop.item("tank", Vector3(0, 1.9, 0))
	var high: Dictionary = workshop.item("tank", Vector3(0, 3.3, 0))
	body = RocketBody.new()
	body.freeze = true
	body.configure(RocketStack.from_rows([workshop.item("engine", Vector3(0, .5, 0)), low, high, booster,
		workshop.item("capsule", Vector3(0, 4.8, 0))], workshop.CATALOG))
	root.add_child(body)
	var grain: float = booster.remaining
	check(body.priority and grain > 0.0, "Booster stack uses per-part propellant (S-04 %.0f kg)" % grain)
	for row in body.stack.entries:
		row.remaining = 0.0
	booster.remaining = 37.0
	body.fuel = 37.0
	var tank_kg: float = workshop.CATALOG["tank"].propellant
	body.refuel(tank_kg * .5)
	var bottom_first: bool = is_equal_approx(low.remaining, tank_kg * .5) and high.remaining == 0.0
	if low.pos.y > high.pos.y:
		bottom_first = is_equal_approx(high.remaining, tank_kg * .5) and low.remaining == 0.0
	check(bottom_first, "Partial refuel fills the bottom tank first (%.0f / %.0f)" % [low.remaining, high.remaining])
	var pumped := body.refuel_full()
	check(is_equal_approx(low.remaining, tank_kg) and is_equal_approx(high.remaining, tank_kg), "refuel_full fills every liquid tank")
	check(is_equal_approx(booster.remaining, 37.0), "S-04 grain is not refilled (%.1f kg)" % booster.remaining)
	check(is_equal_approx(body.fuel, 37.0 + 2 * tank_kg) and is_equal_approx(pumped, tank_kg * 1.5), "Total fuel = grain + tanks (%.0f kg)" % body.fuel)
	check(is_equal_approx(body.liquid_fuel(), body.liquid_capacity()), "liquid_fuel == liquid_capacity when full")
	body.free()


# ---------------------------------------------------------------- hangar terminal


func hall_checks() -> void:
	Contracts.reset()
	check(Contracts.status() == Contracts.IDLE and Contracts.objective() == "", "No contract at the start")
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	hall.tests = true
	var orders = hall.orders
	hall.player.position = orders.DESK + Vector3.BACK * 2.7
	await ticks(10)
	orders.open()
	await ticks(2)
	check(orders.ui.visible and orders.grid.visible and not orders.board.visible, "Terminal opens on the Parts tab")
	orders.tabs["contracts"].pressed.emit()
	await ticks(2)
	check(orders.board.visible and not orders.grid.visible and orders.board_title.text.contains("Supply run"), "Contracts tab shows Supply run")
	check(orders.board_goal.text.contains("1 L + 1 S") and orders.board_goal.text.contains("Kettle Flats"), "Goal names the crates and the station")
	orders.decline_button.pressed.emit()
	check(orders.decline_button.disabled and Contracts.status() == Contracts.IDLE, "Decline is idle without a contract")
	orders.accept_button.pressed.emit()
	await ticks(2)
	check(Contracts.active() and Contracts.current().id == &"supply_kettle", "Accept starts the contract")
	check(orders.accept_button.disabled and orders.board_status.text.begins_with("ACCEPTED"), "Board shows ACCEPTED")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(Contracts.SAVE))
	check(saved is Dictionary and saved.get("status") == "active" and saved.get("id") == "supply_kettle", "Contract saved to %s" % Contracts.SAVE)
	orders.decline_button.pressed.emit()
	check(Contracts.status() == Contracts.IDLE, "Drop contract clears it")
	for i in range(1,Contracts.LIST.size()):
		orders.routes[i].pressed.emit()
		orders.accept_button.pressed.emit()
		var route: Dictionary = Contracts.LIST[i]
		check(Contracts.active() and Contracts.current().id == route.id and orders.board_title.text.contains(route.client), "Board selects %s" % route.title)
		check(Contracts.accept(&"supply_kettle") != "", "An active contract cannot be overwritten")
		check(workshop.decode(FileAccess.get_file_as_string(Contracts.hopper_design())) and workshop.valid(), "Long range Hopper loads and assembles")
		orders.decline_button.pressed.emit()
	orders.routes[0].pressed.emit()
	orders.accept_button.pressed.emit()
	orders.show_tab("parts")
	check(orders.grid.visible and Contracts.active(), "Parts tab again, contract kept")
	hall.close_console()
	await ticks(2)


# ---------------------------------------------------------------- flight


func site_point(f, local: Vector3) -> Vector3:
	return f.station.sites[0].node.to_global(local)


func flight_checks() -> void:
	workshop.layout = [workshop.item("engine", Vector3(0, .5, 0)), workshop.item("tank", Vector3(0, 1.9, 0)),
		workshop.item("capsule", Vector3(0, 3.42, 0))]
	workshop.stages = 1
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	await ticks(4)
	var f = current_scene
	var st = f.station
	check(st != null and st.name == "Station" and st.get_parent() == f and st.sites.size() == Stations.LIST.size(), "Station node in the flight scene")
	check(Contracts.active(), "Contract survives the hangar -> pad scene change")
	await ticks(2)
	check(st.goal_line.visible and st.goal_line.text.contains("SUPPLY RUN"), "HUD objective line (%s)" % st.goal_line.text)
	check(st.nav_line.text.contains("150.0 km") and absf(st.bearing_deg - 165.0) < 1.0, "Distance and bearing from the pad (%s)" % st.nav_line.text)
	var props: StaticBody3D = st.sites[0].node.solid
	check(props.get_child_count() >= 10 and props.collision_layer == 1, "Station props have collisions (%d shapes)" % props.get_child_count())
	# Land on the station, as check_landing does on a hill.
	var b: RocketBody = f.rocket
	var s: Dictionary = Stations.by_id(&"kettle")
	f._ignite()
	f.throttle_command = 0
	b.throttle = 0
	var d := Stations.direction(s)
	var r: float = R + float(s.level) + 30.0
	var origin: Vector3i = f.world.origin
	b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, d)), Vector3(d.x * r - origin.x, d.y * r - R - origin.y, d.z * r - origin.z))
	b.linear_velocity = -d * 4.0
	b.angular_velocity = Vector3.ZERO
	b.incoming = b.linear_velocity
	b.incoming_spin = Vector3.ZERO
	b.residual = Vector3.ZERO
	b.reset_physics_interpolation()
	for i in 1500:
		await physics_frame
		if f.ground.agl(b.position) > .3 and not b.on_ground:
			b.linear_velocity = -b.up() * 4.0
			b.angular_velocity = Vector3.ZERO
		if f.finished and f.boarding.exit_state()[0] == "ok":
			break
	await ticks(60)
	var before: PackedFloat64Array = f.world.planet(b.global_position)
	await ticks(120)
	var after: PackedFloat64Array = f.world.planet(b.global_position)
	var drift := Vector3(after[0] - before[0], after[1] - before[1], after[2] - before[2]).length()
	var agl: float = f.ground.agl(b.position)
	print("  origin %s  agl %.3f  touchdown %.2f  drift %.4f m in 2 s  site %d" % [f.world.origin, agl, b.touchdown, drift, st.site_at(b.global_position)])
	check(f.world.origin.length() > 100000, "Floating origin moved to the station")
	check(f.finished and f.success and not b.broken, "Safe landing on the station pad")
	check(absf(agl) < .15 and b.on_ground and drift < .02 and b.up().dot(b.basis.y) > .999, "Rocket stands still and upright on the asphalt (drift %.1f mm)" % (drift * 1000.0))
	check(st.site_at(b.global_position) == 0 and st.distance_to(0, b.global_position) < 1.0, "Rocket is on the Kettle Flats plateau")
	var slab: Vector3 = st.sites[0].node.global_position
	check(absf(f.ground.agl(slab)) < .01 and absf(f.world.altitude(slab) - float(s.level)) < .01, "Pad surface sits on the plateau level in planet coordinates")
	check(st.nav_line.text.begins_with("AT KETTLE FLATS"), "HUD: at the station (%s)" % st.nav_line.text)
	# Step out and walk across the pad.
	f.boarding.disembark()
	await ticks(30)
	var player: CharacterBody3D = f.boarding.player
	check(f.boarding.outside and f.boarding.remote and player != null, "Chubz outside on the station")
	var start := player.global_position
	var off := 0
	var low := INF
	player.forced_move = Vector2(0, 1)
	for i in 240:
		await physics_frame
		low = minf(low, f.ground.agl(player.global_position))
		off += int(not player.is_on_floor())
	player.forced_move = Vector2(1, 0)
	for i in 120:
		await physics_frame
		low = minf(low, f.ground.agl(player.global_position))
		off += int(not player.is_on_floor())
	player.forced_move = Vector2.ZERO
	await ticks(60)
	var walked := player.global_position.distance_to(start)
	var pagl: float = f.ground.agl(player.global_position)
	var where: Vector3 = st.sites[0].node.to_local(player.global_position)
	print("  walk %.2f m  agl %.3f  lowest %.3f  off-floor ticks %d / 360  at %s" % [walked, pagl, low, off, where.round()])
	# The planet Chubz loses the floor for a few ticks when it starts walking
	# from rest on level ground (also on the launch pad); not a station issue.
	check(walked > 5.0 and player.is_on_floor() and absf(pagl) < .3 and low > -.3 and off < 36, "Chubz walks on the pad (%.1f m, agl %.2f)" % [walked, pagl])
	# Fuel pump.
	b.fuel = b.liquid_capacity() * .1
	await key(KEY_E, true)
	await ticks(60)
	await key(KEY_E, false)
	check(not st.pumping and absf(b.fuel - b.liquid_capacity() * .1) < .01, "E away from the pump pumps nothing")
	var up: Vector3 = f.world.up(player.global_position)
	player.global_position = site_point(f, StationSite.PUMP + Vector3(1.4, 0, 0)) + up * .05
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	await ticks(10)
	check(st.pump_in_reach(player) == 0 and st.pump_panel.visible and st.pump_text.text.contains("Hold E"), "Pump prompt next to the pump")
	await key(KEY_E, true)
	var start_kg := b.fuel
	var steps := 0
	var bar_seen := false
	var hose_seen := false
	while b.fuel < b.liquid_capacity() - .01 and steps < 900:
		await physics_frame
		steps += 1
		bar_seen = bar_seen or (st.pump_bar.visible and st.pump_text.text.contains("REFUELLING"))
		hose_seen = hose_seen or st.hose.visible
	await key(KEY_E, false)
	var seconds := steps / 60.0
	print("  refuel %.0f -> %.0f kg in %.2f s (capacity %.0f)" % [start_kg, b.fuel, seconds, b.liquid_capacity()])
	check(is_equal_approx(b.fuel, b.liquid_capacity()), "Holding E fills the tank")
	check(seconds > 5.0 and seconds < 7.5, "Full refuel from 10%% takes ~6.3 s (%.2f s)" % seconds)
	check(bar_seen and hose_seen, "Progress bar and hose shown while pumping")
	await ticks(30)
	check(not st.pumping and not st.hose.visible, "Pump stops when E is released")
	# Contract: crates out of the zone, one crate, then both.
	var yard = f.cargo
	var away: Array = []
	for kind in ["L", "S"]:
		var spot := site_point(f, Vector3(300.0 if kind == "L" else 302.0, 1.0, 40.0))
		away.append(yard.spawn(kind, Transform3D(f.station.sites[0].node.global_basis, spot)))
	await ticks(150)
	var rest: bool = away.all(func(c): return absf(f.ground.agl(c.global_position) - c.half()) < .2)
	check(rest, "Crates rest on the plateau 300 m out")
	check(Contracts.active() and st.completions == 0 and st.zone_counts.L == 0 and st.zone_counts.S == 0, "Crates outside the zone do not complete the contract")
	var big = yard.spawn("L", Transform3D(f.station.sites[0].node.global_basis, site_point(f, Vector3(8, 1.0, 6))))
	await ticks(90)
	check(Contracts.active() and st.zone_counts.L == 1 and st.zone_counts.S == 0, "One L crate in the zone is not enough")
	check(st.nav_line.text.contains("L 1/1") and st.nav_line.text.contains("S 0/1"), "HUD crate counter (%s)" % st.nav_line.text)
	var small = yard.spawn("S", Transform3D(f.station.sites[0].node.global_basis, site_point(f, Vector3(10, 1.0, 6))))
	small.linear_velocity = Vector3.ZERO
	var done := false
	for i in 240:
		await physics_frame
		if st.completions > 0:
			done = true
			break
	check(done and Contracts.status() == Contracts.COMPLETE, "L + S on the pad complete the contract")
	check(st.banner.visible and st.banner_title.text == "CONTRACT COMPLETE", "CONTRACT COMPLETE banner")
	check(Contracts.times_done(&"supply_kettle") == 1, "Completion counted")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(Contracts.SAVE))
	check(saved is Dictionary and saved.status == "complete" and saved.log.size() >= 1 and saved.log[-1].id == "supply_kettle", "Completion logged in the profile")
	await ticks(60)
	check(st.completions == 1, "Completes once")
	check(st.goal_line.text.contains("DELIVERED"), "Objective shows DELIVERED")
	# Map: the station marker on the globe and the flat chart.
	f.chart.show()
	await ticks(10)
	f.chart.flat = true
	f.chart.refresh()
	await ticks(10)
	f.chart.hide()
	check(big.carrier == 0 and small.carrier == 0, "Crates still on the ground")
	Contracts.reset()
	# The contract plate stays away from flights that have no business here.
	f.hopper = false
	await ticks(3)
	check(st.chip.visible, "Plate shown near the station without a contract")
	workshop.decode(FileAccess.get_file_as_string("res://data/hopper.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	await ticks(4)
	check(f.hopper and f.station.chip.visible, "Plate shown on a Hopper at the spaceport")
	f.hopper = false
	await ticks(3)
	check(not f.station.chip.visible, "No plate far away without a contract")
	Contracts.accept(&"supply_kettle")
	await ticks(3)
	check(f.station.chip.visible, "Plate shown for an active contract")
	Contracts.reset()
