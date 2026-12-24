extends "res://tools/check_net_flight.gd"
## v0.0.19 COOP-QA: online co-op paths the older suites do not walk. Real ENet
## processes on 127.0.0.1, started by tools/run_net_coop_checks.sh:
##   godot --headless --path . --script res://tools/check_net_coop.gd -- --role host --scenario cargo --port 7880
##   ... --role client --name Alfa --port 7880          (and Bravo for --scenario three)
## Scenarios:
##   cargo   host + Alfa. A G-01 with an L crate rides to the pad. On the pad
##           Alfa opens the doors (R), unloads, loads back; launch, landing away
##           from the pad, Alfa unloads on the planet and puts the crate down,
##           both see it at the same planet spot (different floating origins),
##           the host picks it up and loads it, rocket mass follows every step.
##           Alfa boards with a crate in the hands: the host drops it. Alfa
##           leaves mid-flight with a crate in the hands: the host drops it,
##           Alfa comes back as a late joiner into the running flight.
##   hangar  host + Alfa in the hangar: Alfa leaves with a crate in the hands,
##           the crate lands on the floor at the host, Alfa joins again and
##           sees all four crates; nothing is sent to the peer that left.
##   three   host + Alfa + Bravo: hangar, pad with two crew pods, flight,
##           landing, everybody walks out, Alfa's jetpack (flame at the host
##           and at Bravo, no teleports, fuel), back to the seats, Bravo
##           drops out mid-flight and joins again.
##   station host + Alfa (v20): the host accepts the Kettle Flats contract in the
##           hangar, Alfa sees it (terminal read-only, HUD line); landing at
##           the station, Alfa holds E at the pump and the host's tanks fill,
##           both see the progress; Alfa unloads L + S onto the pad, the
##           contract completes on the host and the banner shows at Alfa.
##   warp    host + Alfa (v22): x2 / x4 warp by vote - refused with Alfa outside,
##           Y, N, timeout, agreeing with ., Alfa's , stops, staging stops both,
##           Alfa's copy of the Hopper smooth under x4.
##   far     host + Alfa (v22): Hopper on Kettle Flats (FAR_OUT=1: flown there
##           on the hop autopilot), no mission plate, Esc / F4 ways home only at
##           the host, Alfa steps out (held F) beside the pod, refuels at the
##           pump, climbs the ladders into the pod, the host into the capsule,
##           G home past 30 km (FAR_LAND=1: down at the pad).
## Extends check_net_flight.gd for its helpers (until, ask, land, design, ...).

var scenario := "cargo"
var leaving := false               # client: the host told this client to leave and come back
var rejoin_after := 0.0
var jet_track: Array = []          # client: [planet] of the own Chubz while the jetpack runs
var jet_on := false
var jet_min := 1.0                 # client: lowest jetpack fuel while it runs (it refills right after)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var value := func(flag: String, fallback: String) -> String:
		var i := args.find(flag)
		return args[i+1] if i >= 0 and i+1 < args.size() else fallback
	role = value.call("--role", "host")
	port = int(value.call("--port", "7880"))
	scenario = value.call("--scenario", "cargo")
	players_wanted = 3 if scenario == "three" else 2
	session = root.get_node("Session")
	nav = root.get_node("Navigation")
	workshop = root.get_node("Workshop")
	probe = Probe.new()
	probe.name = "NetProbe"
	root.add_child(probe)
	var late := LateSampler.new()
	late.name = "NetCoopSampler"
	late.tick = _late_tick
	root.add_child(late)
	# v22: the far scenario flies the Hopper home in real time (FAR_LAND=1: to the pad).
	var watchdog := 420.0
	if scenario == "far" or role == "client":   # clients do not know the scenario
		watchdog = 600.0 + (900.0 if OS.get_environment("FAR_LAND") == "1" else 0.0) + (900.0 if OS.get_environment("FAR_OUT") == "1" else 0.0)
	create_timer(watchdog, true, false, true).timeout.connect(func():
		if not done:
			check(false, "Watchdog: scenario %s did not finish in %.0f s" % [scenario, watchdog])
			finish())
	run.call_deferred()


func run() -> void:
	if role == "host":
		match scenario:
			"cargo": await host_cargo()
			"hangar": await host_hangar()
			"three": await host_three()
			"relaunch": await host_relaunch()
			"station": await host_station()
			"hop": await host_hop()
			"supply": await host_supply()
			"far": await host_far()
			"warp": await host_warp()
		finish()
	else:
		await client_loop()


# ---------------------------------------------------------------- shared helpers


func yard() -> Node:
	if flight():
		return flight().cargo
	if hall():
		return hall().cargo
	return null


func flight_player(f) -> Node3D:
	return f.boarding.player if f and f.boarding.outside and is_instance_valid(f.boarding.player) else null


func bay_of(y: Node) -> Node:
	var list: Array = y.bays() if y else []
	return list[0] if not list.is_empty() else null


func cells_of(f) -> Array:
	for row in f.rocket.stack.entries:
		if row.id == "cargo":
			return Cargo.contents(row)
	return ["", ""]


## Feet (planet coordinates) of a Chubz whose chest is in front of the bay mouth.
func bay_stand(f, bay: Node, out_m := 1.4) -> PackedFloat64Array:
	var mouth: Vector3 = bay.mouth_global(0)
	var up: Vector3 = f.world.up(mouth)
	var out: Vector3 = bay.forward().slide(up).normalized()
	return f.world.planet(mouth + out * out_m - up * .43)


func place_local(f, planet: PackedFloat64Array, frozen := true) -> void:
	var player = flight_player(f)
	if player == null:
		return
	player.set_physics_process(not frozen)
	player.global_position = f.world.local(planet)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()


## Turn the Chubz so it faces `target` (planet coordinates).
func face_local(f, target: PackedFloat64Array) -> void:
	var player = flight_player(f)
	if player == null:
		return
	var at: Vector3 = f.world.local(target)
	var up: Vector3 = f.world.up(player.global_position)
	var to: Vector3 = (at - player.global_position).slide(up)
	if to.length() > .05:
		player.look_at(player.global_position + to, up)
		player.rotate_object_local(Vector3.UP, PI)


func crate_list(y: Node, f) -> Dictionary:
	var list := {}
	for id in y.crates:
		var c = y.crates[id]
		list[id] = {"kind": c.kind, "carrier": c.carrier,
			"planet": f.world.planet(c.global_position) if f else PackedFloat64Array([c.global_position.x, c.global_position.y, c.global_position.z])}
	return list


func wait_flight(clients: Array, limit := 40.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < limit * 1000:
		var states := await ask_all(clients, "fstate")
		if states.values().all(func(s): return s is Dictionary and s.get("flight", false) and s.get("has_net", false)):
			return true
		await seconds(.5)
	return false


func errors_of(peers: Array) -> Dictionary:
	return await ask_all(peers, "errors")


# ---------------------------------------------------------------- scenario: cargo


func host_cargo() -> void:
	session.nick = "Hosty"
	design_cargo()
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 30)
	await until(func(): return session.players.size() == 2, 60)
	var a := peer_named("Alfa")
	if not check(a != 0, "Alfa joined"):
		return
	await until(func(): return hall().net.ready_peers.has(a), 30)
	await seconds(1.0)
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 20)
	var f = flight()
	if not check(f != null and await wait_flight([a]), "Host and Alfa on the pad"):
		return
	await until(func(): return f.cargo.net != null and f.cargo.net.ready_peers.has(a), 10)
	check(f.cargo.net != null and f.cargo.net.ready_peers.has(a), "Alfa's pad CargoNet said hello")
	var bay = bay_of(f.cargo)
	if not check(bay != null and cells_of(f) == ["L", ""], "The pad rocket has a G-01 with an L crate (%s)" % str(cells_of(f))):
		return
	var uid: int = bay.uid()
	var full: float = f.rocket.mass
	await seconds(1.0)
	var r = await ask(a, "creport")
	check(r is Dictionary and r.cells == ["L", ""], "Alfa's pad rocket shows the crate in the bay (%s)" % str(r.get("cells") if r is Dictionary else r))

	# ---- pad: Alfa steps out, opens, unloads, loads back
	f.boarding.disembark()
	await ask(a, "disembark")
	await seconds(1.0)
	await ask(a, "place", [bay_stand(f, bay), true])
	await until(func(): return f.cargo.body_of(a) != null and f.cargo.torso(f.cargo.body_of(a)).distance_to(bay.mouth_global(0)) < 2.0, 4)
	await ask(a, "cargo", ["doors", [uid]])
	var opened := await until(func(): return bay.open >= 1.0, 4)
	check(opened, "Pad: Alfa's R opens the G-01 doors on the host")
	await ask(a, "cargo", ["unload", [uid, 0]])
	var took := await until(func(): return f.cargo.carried_by(a) != null and cells_of(f) == ["", ""], 4)
	check(took, "Pad: Alfa takes the L crate out with the beam")
	await seconds(.6)
	check(absf(f.rocket.mass - (full - 80.0)) < .5, "Pad: host rocket loses 80 kg (%.1f -> %.1f kg)" % [full, f.rocket.mass])
	r = await ask(a, "creport")
	check(r is Dictionary and r.mine == "L" and r.cells == ["", ""] and r.hold_gap < .8,
		"Pad: Alfa holds the crate in front of its own Chubz (%s)" % str(r).left(160))
	var held = f.cargo.carried_by(a)
	var avatar = f.cargo.body_of(a)
	check(held and avatar and held.global_position.distance_to(avatar.global_position) < 1.0,
		"Pad: the host shows the crate in Alfa's hands (%.2f m)" % (held.global_position.distance_to(avatar.global_position) if held and avatar else INF))
	await ask(a, "cargo", ["load", [uid, 0]])
	var back := await until(func(): return cells_of(f) == ["L", ""] and f.cargo.carried_by(a) == null, 4)
	check(back, "Pad: Alfa loads it back")
	await seconds(.8)
	check(absf(f.rocket.mass - full) < .5, "Pad: host rocket mass back to %.1f kg (%.1f)" % [full, f.rocket.mass])
	r = await ask(a, "creport")
	check(r is Dictionary and r.cells == ["L", ""] and r.mine == "" and r.crates == 0, "Pad: Alfa sees it in the bay again (%s)" % str(r).left(160))
	# Doors stay open after the beam: close them again with R, Alfa back to the pod.
	await ask(a, "cargo", ["doors", [uid]])
	await until(func(): return bay.open <= 0.0, 3)
	check(not f.cargo.door_open.has(uid), "Pad: Alfa's second R closes the doors")
	await ask(a, "free")
	await ask(a, "reseat")
	f.boarding.net.request_seat(f.boarding.exit_uid)
	var seated := await until(func(): return not f.boarding.outside, 3)
	await seconds(1.0)
	var sa = await ask(a, "fstate")
	check(seated and sa is Dictionary and not sa.outside, "Both back in their seats")

	# ---- flight: launch, land 65 m east of the pad
	var pad: PackedFloat64Array = f.world.planet(f.rocket.global_position)
	f._ignite()
	await until(func(): return f.launched, 2)
	await seconds(3.0)
	check(not f.cargo.door_open.has(uid) and bay.open <= .01, "In flight the doors stay shut")
	await ask(a, "cargo", ["doors", [uid]])
	await seconds(.6)
	check(not f.cargo.door_open.has(uid), "In flight Alfa's R is refused")
	await land(f, pad)
	var landed := await until(func(): return f.rocket.on_ground and f.boarding.can_exit(), 20)
	check(landed, "Rocket landed away from the pad")
	await seconds(1.0)
	f.boarding.disembark()
	await ask(a, "disembark")
	await seconds(1.2)
	var origins = await ask(a, "origin")
	print("  floating origin: host %s, Alfa %s" % [str(f.world.origin), str(origins)])
	full = f.rocket.mass
	await ask(a, "place", [bay_stand(f, bay), true])
	await until(func(): return f.cargo.body_of(a) != null and f.cargo.torso(f.cargo.body_of(a)).distance_to(bay.mouth_global(0)) < 2.0, 4)
	await ask(a, "cargo", ["doors", [uid]])
	opened = await until(func(): return bay.open >= 1.0, 4)
	check(opened, "Planet: Alfa's R opens the doors after the landing")
	await ask(a, "cargo", ["unload", [uid, 0]])
	took = await until(func(): return f.cargo.carried_by(a) != null and cells_of(f) == ["", ""], 4)
	check(took, "Planet: Alfa unloads the crate")
	await seconds(.6)
	check(absf(f.rocket.mass - (full - 80.0)) < .5, "Planet: host rocket mass -80 kg (%.1f -> %.1f)" % [full, f.rocket.mass])
	# Put it down on the ground 2.5 m out from the bay.
	var mouth: Vector3 = bay.mouth_global(0)
	var up: Vector3 = f.world.up(mouth)
	var out: Vector3 = bay.forward().slide(up).normalized()
	var ground_spot: Vector3 = mouth + out * 2.6
	ground_spot -= up * f.ground.agl(ground_spot)
	await ask(a, "place", [f.world.planet(ground_spot + up * .05), true])
	await seconds(.5)
	await ask(a, "drop")
	var crate = null
	var down := await until(func(): return f.cargo.carried_by(a) == null and f.cargo.crates.size() == 1, 4)
	check(down, "Planet: Alfa puts the crate down")
	for id in f.cargo.crates:
		crate = f.cargo.crates[id]
	await seconds(2.5)
	if crate:
		var agl: float = f.ground.agl(crate.global_position)
		check(agl < .8 and agl > -.4 and crate.linear_velocity.length() < .3,
			"Planet: the crate rests on the ground at the host (agl %.2f m, %.2f m/s)" % [agl, crate.linear_velocity.length()])
		r = await ask(a, "creport")
		var off := INF
		if r is Dictionary and r.list.has(crate.net_id):
			off = dist64(r.list[crate.net_id].planet, f.world.planet(crate.global_position))
		check(off < .25, "Planet: Alfa sees the crate where the host has it (%.3f m)" % off)
		# Alfa's floating origin moves (as after a long walk or flight): the crate stays put.
		await ask(a, "shift_watch", [crate.net_id, Vector3i(300, 0, -200)])
		await seconds(1.0)
		var drift = await ask(a, "shift_result")
		if drift is Dictionary: drift.erase("crate")
		check(drift is Dictionary and drift.worst < .25, "Planet: after Alfa's floating origin moves 360 m the crate stays put on Alfa (worst %.2f m over %d frames)" % [drift.get("worst", INF) if drift is Dictionary else INF, drift.get("frames", 0) if drift is Dictionary else 0])
		await seconds(1.0)
		r = await ask(a, "creport")
		off = dist64(r.list[crate.net_id].planet, f.world.planet(crate.global_position)) if r is Dictionary and r.list.has(crate.net_id) else INF
		check(off < .25, "Planet: with another floating origin Alfa still sees the crate where the host has it (%.3f m, Alfa origin %s)" % [off, str(await ask(a, "origin"))])
	# The host picks it up and loads it.
	var me_body = flight_player(f)
	if crate and me_body:
		var near: Vector3 = crate.global_position + out * 1.4
		near -= up * f.ground.agl(near)
		place_local(f, f.world.planet(near + up * .05))
		await physics_frame
		f.cargo.request("take", [crate.net_id])
		check(f.cargo.carried_by(1) == crate, "Planet: the host picks the crate up")
		await seconds(.6)
		r = await ask(a, "creport")
		check(r is Dictionary and r.list.has(crate.net_id) and r.list[crate.net_id].carrier == 1 and r.host_gap < 1.0,
			"Planet: Alfa sees the crate in the host's hands (%s)" % str(r.get("host_gap") if r is Dictionary else r))
		place_local(f, bay_stand(f, bay, 1.2))
		await physics_frame
		f.cargo.request("load", [uid, 0])
		await until(func(): return cells_of(f) == ["L", ""], 3)
		check(cells_of(f) == ["L", ""] and f.cargo.carried_by(1) == null, "Planet: the host loads it into the bay")
		await seconds(.8)
		check(absf(f.rocket.mass - full) < .5, "Planet: host rocket mass back (%.1f / %.1f kg)" % [f.rocket.mass, full])
		r = await ask(a, "creport")
		check(r is Dictionary and r.cells == ["L", ""] and r.crates == 0, "Planet: Alfa sees the crate in the bay (%s)" % str(r).left(120))
		place_local(f, f.world.planet(near + up * .05), false)

	# ---- Alfa boards with a crate in the hands: it must not ride along frozen in the air
	await ask(a, "cargo", ["unload", [uid, 0]])
	took = await until(func(): return f.cargo.carried_by(a) != null, 4)
	check(took, "Planet: Alfa takes the crate out again")
	await seconds(.4)
	await ask(a, "free")
	await ask(a, "reseat")
	var boarded := await until(func(): return f.boarding.net.my_seat_of(a) != -999, 4)
	await seconds(1.0)
	var c = f.cargo.carried_by(a)
	check(boarded and c == null, "Planet: Alfa boarded with the crate, the host dropped it (carrier %s)" % str(c.carrier if c else 0))
	await seconds(1.5)
	r = await ask(a, "creport")
	check(r is Dictionary and r.mine == "" and r.crates == 1, "Planet: Alfa sees the dropped crate (%s)" % str(r).left(120))

	# ---- Alfa steps out, takes the crate and leaves the game with it
	await ask(a, "disembark")
	await seconds(1.0)
	var loose = null
	for id in f.cargo.crates:
		loose = f.cargo.crates[id]
	if loose:
		var near: Vector3 = loose.global_position + out * 1.4
		near -= up * f.ground.agl(near)
		await ask(a, "place", [f.world.planet(near + up * .05), true])
		await seconds(.5)
		await ask(a, "cargo", ["take", [loose.net_id]])
		await until(func(): return loose.carrier == a, 4)
		check(loose.carrier == a, "Planet: Alfa picks the crate up from the ground")
		var before: int = session.bytes_out
		probe.rpc_id(a, "run", "leave_rejoin", [6.0])
		var gone := await until(func(): return not session.players.has(a), 8)
		check(gone, "Alfa left the game")
		var dropped := await until(func(): return is_instance_valid(loose) and loose.carrier == 0, 3)
		check(dropped, "The host drops the crate Alfa carried when Alfa leaves")
		await seconds(2.0)
		if is_instance_valid(loose):
			var agl: float = f.ground.agl(loose.global_position)
			check(agl < .8 and agl > -.4, "The dropped crate lies on the ground (agl %.2f m)" % agl)
		print("  bytes sent while Alfa was away: %d" % (session.bytes_out - before))
		var back_in := await until(func(): return session.players.size() == 2, 30)
		var a2 := peer_named("Alfa")
		check(back_in and a2 != 0 and a2 != a, "Alfa joins the running flight again (peer %d -> %d)" % [a, a2])
		if a2:
			var follow := await wait_flight([a2], 40)
			check(follow, "Alfa follows into the flight as a late joiner")
			await until(func(): return f.cargo.net.ready_peers.has(a2), 10)
			await seconds(1.5)
			r = await ask(a2, "creport")
			check(r is Dictionary and r.crates == 1 and r.cells == ["", ""], "The late joiner sees the crate on the ground and the bay empty (%s)" % str(r).left(140))
			if r is Dictionary and is_instance_valid(loose) and r.list.has(loose.net_id):
				var off := dist64(r.list[loose.net_id].planet, f.world.planet(loose.global_position))
				check(off < .25, "The late joiner sees the crate where the host has it (%.3f m)" % off)
			var e = await ask(a2, "fstate")
			check(e is Dictionary and dist64(e.planet, f.world.planet(f.rocket.global_position)) < 1.0, "The late joiner sees the landed rocket in place")
			a = a2
	await host_leaves([a], "after cargo")


func design_cargo() -> void:
	var rows := []
	var y := 0.0
	for id in ["engine", "tank", "cargo", "passenger", "capsule"]:
		var h: float = workshop.CATALOG[id].height
		rows.append(workshop.item(id, Vector3.UP * (y + h / 2)))
		y += h
	for row in rows:
		if row.id == "cargo":
			Cargo.set_slot(row, 0, "L")
	workshop.layout = rows
	workshop.stages = 1


# ---------------------------------------------------------------- scenario: hangar


func host_hangar() -> void:
	session.nick = "Hosty"
	var y := 0.0
	workshop.layout = []
	for id in ["engine", "tank", "capsule"]:
		var h: float = workshop.CATALOG[id].height
		workshop.layout.append(workshop.item(id, Vector3.UP * (y + h / 2)))
		y += h
	workshop.stages = 1
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and yard() != null and yard().net != null, 30)
	await until(func(): return session.players.size() == 2, 60)
	var a := peer_named("Alfa")
	await until(func(): return yard().net.ready_peers.has(a) and hall().net.avatars.has(a), 20)
	check(yard().net.ready_peers.has(a), "Alfa's hangar CargoNet said hello")
	# v21: no crate stack in the hangar; the host puts an L and an S down.
	check(yard().crates.is_empty(), "v21: no crate stack in the hangar (%d)" % yard().crates.size())
	yard().spawn("L", Transform3D(Basis(), Vector3(22.8, Cargo.SIZE.L * hall().K * .5 + .05, 17.5)))
	yard().spawn("S", Transform3D(Basis(), Vector3(24.4, Cargo.SIZE.S * hall().K * .5 + .05, 17.5)))
	await seconds(1.0)
	var crate = null
	for id in yard().crates:
		if yard().crates[id].kind == "S": crate = yard().crates[id]
	var avatar = hall().net.avatars[a]
	avatar.global_position = Vector3(crate.global_position.x, .05, crate.global_position.z + 1.9)
	await seconds(.5)
	await ask(a, "cargo", ["take", [crate.net_id]])
	await until(func(): return crate.carrier == a, 4)
	check(crate.carrier == a, "Hangar: Alfa holds an S crate")
	# Walk away from the stack so the crate falls on the open floor.
	avatar.global_position = Vector3(14.0, .05, 10.0)
	await seconds(.6)
	probe.rpc_id(a, "run", "leave_rejoin", [5.0])
	var gone := await until(func(): return not session.players.has(a), 8)
	check(gone, "Hangar: Alfa left")
	var dropped := await until(func(): return is_instance_valid(crate) and crate.carrier == 0, 3)
	check(dropped, "Hangar: the host drops Alfa's crate")
	await seconds(2.5)
	if is_instance_valid(crate):
		check(crate.global_position.y < 1.0 and crate.global_position.y > 0.0 and crate.linear_velocity.length() < .3,
			"Hangar: the crate rests on the floor (y %.2f, %.2f m/s)" % [crate.global_position.y, crate.linear_velocity.length()])
	check(yard().crates.size() == 2, "Hangar: still two crates (%d)" % yard().crates.size())
	var back_in := await until(func(): return session.players.size() == 2, 30)
	var a2 := peer_named("Alfa")
	check(back_in and a2 != a, "Hangar: Alfa joins again")
	await until(func(): return yard().net.ready_peers.has(a2), 30)
	await seconds(1.5)
	var r = await ask(a2, "creport")
	check(r is Dictionary and r.crates == 2, "Hangar: Alfa sees both crates again (%s)" % str(r).left(120))
	if r is Dictionary and r.list.has(crate.net_id):
		var p: PackedFloat64Array = r.list[crate.net_id].planet
		var off := Vector3(p[0], p[1], p[2]).distance_to(crate.global_position)
		check(off < .2, "Hangar: Alfa sees the dropped crate where it fell (%.3f m)" % off)
	# Again with the crate in the hands and the host reloading the hangar right after.
	await host_leaves([a2], "hangar")


# ---------------------------------------------------------------- scenario: three


func host_three() -> void:
	session.nick = "Hosty"
	var lounge := OS.get_environment("CHUBZ_LOUNGE") == "1"
	if lounge:
		workshop.layout = []
		workshop.stages = 1
		var y := 0.0
		for id in ["heavy", "wide", "lounge", "collar", "capsule"]:
			var h: float = workshop.CATALOG[id].height
			workshop.layout.append(workshop.item(id, Vector3.UP * (y + h / 2)))
			y += h
	else:
		design(2)
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 30)
	var joined := await until(func(): return session.players.size() == 3, 60)
	check(joined, "Three players in the hangar")
	var a := peer_named("Alfa")
	var b := peer_named("Bravo")
	if not check(a != 0 and b != 0, "Alfa and Bravo joined"):
		return
	await until(func(): return hall().net.ready_peers.has(a) and hall().net.ready_peers.has(b), 40)
	var ha = null
	var hb = null
	var t_view := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_view < 6000:
		ha = await ask(a, "hall_view")
		hb = await ask(b, "hall_view")
		if ha is Dictionary and ha.avatars == 2 and hb is Dictionary and hb.avatars == 2:
			break
		await seconds(.3)
	check(ha is Dictionary and ha.avatars == 2 and hb is Dictionary and hb.avatars == 2,
		"Hangar: each guest sees the two other Chubz (Alfa %s, Bravo %s)" % [str(ha), str(hb)])
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 20)
	var f = flight()
	if not check(f != null and await wait_flight([a, b]), "All three on the pad"):
		return
	await seconds(1.0)
	var sa = await ask(a, "fstate")
	var sb = await ask(b, "fstate")
	var alfa_seat = sa.seat_uid
	check(sa.seat == "passenger" and sb.seat == "passenger" and sa.seat_uid != sb.seat_uid and seat_of(f) == "pilot",
		"Host pilot, Alfa and Bravo in separate seats (%s / %s)" % [str(sa.seat_uid), str(sb.seat_uid)])
	if lounge:
		check((sa.seat_uid ^ sb.seat_uid) == RocketStack.OPPOSITE, "Both guests share one C-04")
		var ca = await ask(a, "lounge_view")
		var cb = await ask(b, "lounge_view")
		if check(ca is Dictionary and cb is Dictionary, "Both guests can enter the Vista interior"):
			check(ca.clear_hud and cb.clear_hud, "F4 available without persistent passenger text")
			var sight: Vector3 = ca.eye.direction_to(cb.eye)
			check(ca.eye.distance_to(cb.eye) > .5 and ca.forward.dot(sight) > .9 and cb.forward.dot(sight) < -.9,
				"C-04 guests face one another (%s / %s)" % [ca.eye, cb.eye])
	var la = await ask(a, "lift")
	check(la is Dictionary and not la.shown and not lift_info(f).shown, "Pad: all seated, the shared lift is hidden")
	var pad: PackedFloat64Array = f.world.planet(f.rocket.global_position)
	f._ignite()
	await until(func(): return f.launched, 2)
	await seconds(4.0)
	if lounge:
		check(await ask(a, "quiet_flight"), "Guest in external flight view has no walking or passenger text")
	await land(f, pad)
	var landed := await until(func(): return f.rocket.on_ground and f.boarding.can_exit(), 20)
	check(landed, "Landed with three aboard")
	await seconds(1.0)
	f.boarding.disembark()
	await ask(a, "disembark")
	await ask(b, "disembark")
	await seconds(1.5)
	sa = await ask(a, "fstate")
	sb = await ask(b, "fstate")
	check(f.boarding.outside and sa.outside and sb.outside, "Everybody walks out on the planet")
	check(not lift_info(f).shown, "After the launch the pad lift stays hidden")
	if lounge:
		check(await ask(a, "walk_hint"), "Walking prompt at bottom of guest screen after exit")
	# Alfa's jetpack: the host and Bravo see the flame, Alfa does not jump around.
	await ask(a, "walk", [Vector2(0, -1), 1.0])
	await seconds(1.6)
	var body_h = avatar_of(f, a)
	await ask(a, "jet", [1.4])
	var pack_h: Node = body_h.get("jetpack") if body_h else null
	var lit_h := await until(func(): return pack_h != null and pack_h.remote_flags & 1 and pack_h.cones[0].visible, 2.0)
	var jb = null
	var t_jet := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_jet < 1500:
		jb = await ask(b, "jet_seen", [a])
		if jb is Dictionary and jb.lit:
			break
	check(lit_h, "Host sees Alfa's jetpack flame")
	check(jb is Dictionary and jb.lit, "Bravo sees Alfa's jetpack flame (%s)" % str(jb))
	await seconds(2.5)
	var ja = await ask(a, "jet_report")
	check(ja is Dictionary and ja.max_step < .6 and ja.rise > .5, "Alfa hops with the jetpack without teleports (rise %.2f m, worst step %.2f m)" % [ja.get("rise", -1), ja.get("max_step", -1)])
	# v22: the lowest level during the hop (since v21 the pack refills as soon as it stops).
	check(ja is Dictionary and ja.fuel < .95, "Alfa's jetpack burnt fuel (down to %.2f)" % ja.get("fuel", -1))
	var off := dist64(f.world.planet(body_h.global_position), ja.player) if body_h and ja is Dictionary else INF
	check(off < .5, "Host shows Alfa where Alfa stands after the hop (%.2f m)" % off)
	jb = await ask(b, "jet_seen", [a])
	var off_b := dist64(jb.get("planet"), ja.player) if jb is Dictionary and ja is Dictionary else INF
	check(off_b < .5, "Bravo shows Alfa where Alfa stands (%.2f m)" % off_b)
	# Bravo drops out while outside and joins again.
	probe.rpc_id(b, "run", "leave_rejoin", [5.0])
	var gone := await until(func(): return not session.players.has(b), 8)
	await seconds(.5)
	check(gone and avatar_of(f, b) == null and f.net.my_seat_of(b) == -999, "Bravo left: avatar and seat are gone on the host")
	var sees = await ask(a, "avatars")
	check(sees is Array and not sees.has(b), "Alfa no longer shows Bravo (%s)" % str(sees))
	var back_in := await until(func(): return session.players.size() == 3, 30)
	var b2 := peer_named("Bravo")
	check(back_in and b2 != 0 and b2 != b, "Bravo joins the running flight again")
	if b2:
		check(await wait_flight([b2], 40), "Bravo follows into the flight")
		await seconds(2.0)
		sb = await ask(b2, "fstate")
		check(sb is Dictionary and dist64(sb.planet, f.world.planet(f.rocket.global_position)) < 1.0, "Bravo sees the landed rocket in place")
		check(f.net.seats.get(alfa_seat, 0) != b2, "Bravo did not get Alfa's seat (seats %s)" % str(f.net.seats))
		var seen_b = await ask(b2, "avatars")
		check(seen_b is Array and seen_b.has(a), "Bravo sees Alfa outside again (%s)" % str(seen_b))
	# Everybody back in: Alfa and the host take seats, Bravo takes the free pod.
	await ask(a, "reseat")
	f.boarding.net.request_seat(f.boarding.exit_uid)
	await seconds(1.0)
	sa = await ask(a, "fstate")
	check(sa is Dictionary and not sa.outside and not f.boarding.outside, "Host and Alfa back in their seats")
	await host_leaves([a, b2] if b2 else [a], "three")


# ---------------------------------------------------------------- scenario: relaunch


## Host relaunches from the pad (flight.relaunch, behind the loading screen):
## after a flight, twice in a row, and once more right after a cargo request.
func host_relaunch() -> void:
	session.nick = "Hosty"
	design_cargo()
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 30)
	await until(func(): return session.players.size() == 2, 60)
	var a := peer_named("Alfa")
	await until(func(): return hall().net.ready_peers.has(a), 30)
	await seconds(1.0)
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 20)
	var f = flight()
	check(f != null and await wait_flight([a]), "Pad: host and Alfa")
	await seconds(1.0)
	f._ignite()
	await seconds(3.0)
	for round in 3:
		var old_id: int = f.get_instance_id()
		f.relaunch()
		if round == 1:
			nav.go(nav.PAD)       # a second relaunch while the first one loads
		await until(func(): return flight() != null and flight().get_instance_id() != old_id and flight().net != null, 20)
		f = flight()
		var follow := await wait_flight([a], 30)
		await until(func(): return f.net.ready_peers.has(a) and f.cargo.net != null and f.cargo.net.ready_peers.has(a), 15)
		await seconds(1.5)
		var sa = await ask(a, "fstate")
		var r = await ask(a, "creport")
		check(follow and sa is Dictionary and sa.seat == "passenger" and not sa.launched,
			"Relaunch %d: Alfa is back in the crew pod on a fresh pad (%s)" % [round + 1, str(sa.get("seat") if sa is Dictionary else sa)])
		check(r is Dictionary and r.cells == ["L", ""] and r.crates == 0, "Relaunch %d: the G-01 holds its L crate again on both (%s)" % [round + 1, str(r).left(80)])
		check(cells_of(f) == ["L", ""] and not f.launched, "Relaunch %d: host pad is fresh" % [round + 1])
		check(dist64(sa.planet, f.world.planet(f.rocket.global_position)) < .5 if sa is Dictionary else false,
			"Relaunch %d: Alfa sees the rocket on the pad" % [round + 1])
		if round == 2:
			break
		# Alfa steps out and asks for the doors just as the host relaunches.
		await ask(a, "disembark")
		await seconds(.6)
		await ask(a, "cargo", ["doors", [f.cargo.bays()[0].uid() if not f.cargo.bays().is_empty() else -1]])
	check(session.scene_calls_dropped >= 0, "Scene calls the host dropped after leaving a scene: %d" % session.scene_calls_dropped)
	await host_leaves([a], "relaunch")


# ---------------------------------------------------------------- scenario: station (v20)


func host_station() -> void:
	session.nick = "Hosty"
	Contracts.reset()
	design_cargo()
	for row in workshop.layout:
		if row.id == "cargo":
			Cargo.set_slot(row, 1, "S")
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 30)
	await until(func(): return session.players.size() == 2, 60)
	var a := peer_named("Alfa")
	if not check(a != 0, "Alfa joined"):
		return
	await until(func(): return hall().net.ready_peers.has(a), 30)
	var r = await ask(a, "contract")
	check(r is Dictionary and r.status == "", "Alfa: no contract yet (%s)" % str(r))
	check(Contracts.accept(&"supply_kettle") == "", "Host accepts Supply run")
	await seconds(.8)
	r = await ask(a, "contract")
	check(r is Dictionary and r.status == "active" and r.id == "supply_kettle", "Alfa sees the accepted contract (%s)" % str(r))
	check(r is Dictionary and r.accept_disabled and r.decline_disabled and r.refusal != "", "Alfa's terminal is read-only (%s)" % str(r.get("refusal") if r is Dictionary else r))
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 20)
	var f = flight()
	if not check(f != null and await wait_flight([a]), "Host and Alfa on the pad"):
		return
	await until(func(): return f.cargo.net != null and f.cargo.net.ready_peers.has(a), 10)
	r = await ask(a, "station")
	check(r is Dictionary and r.goal.contains("SUPPLY RUN") and r.nav.contains("150.0 km"), "Alfa's HUD: objective and distance (%s / %s)" % [r.get("goal") if r is Dictionary else r, r.get("nav") if r is Dictionary else ""])
	# Fly (teleport) to Kettle Flats and land on the pad.
	f._ignite()
	await until(func(): return f.launched, 2)
	await seconds(1.0)
	var s: Dictionary = Stations.by_id(&"kettle")
	var d := Stations.direction(s)
	var top := d * (Terrain.RADIUS + float(s.level))
	await land(f, PackedFloat64Array([top.x, top.y, top.z]))
	var landed := await until(func(): return f.rocket.on_ground and f.boarding.can_exit(), 20)
	check(landed and f.station.site_at(f.rocket.global_position) == 0, "Rocket landed on the Kettle Flats plateau")
	await seconds(1.5)
	# A contract starts with an empty bay (workshop.flight_stack): load the manifest here.
	var loaded = bay_of(f.cargo)
	Cargo.set_slot(loaded.row, 0, "L")
	Cargo.set_slot(loaded.row, 1, "S")
	f.cargo._mass_changed(loaded)
	# Alfa refuels: hold E at the pump.
	var b: RocketBody = f.rocket
	b.fuel = b.liquid_capacity() * .2
	await ask(a, "disembark")
	await seconds(1.0)
	var site: Node3D = f.station.sites[0].node
	var pump_at: Vector3 = site.to_global(StationSite.PUMP + Vector3(1.4, 0, 0))
	await ask(a, "place", [f.world.planet(pump_at + f.world.up(pump_at) * .05), false])
	await seconds(1.0)
	await ask(a, "hold", [KEY_E, 9.0])
	var seen_by_host := await until(func(): return f.station.pumping and f.station.pumper == a, 3)
	check(seen_by_host, "Host: Alfa's E runs the pump")
	await seconds(1.5)
	r = await ask(a, "station")
	check(r is Dictionary and r.pumping and r.fill > .25 and r.fill < 1.0 and r.bar, "Alfa sees the fuel flowing (%s)" % str(r.get("pump") if r is Dictionary else r))
	check(f.station.pump_text.text.contains("REFUELLING"), "Host sees who is refuelling (%s)" % f.station.pump_text.text)
	var full := await until(func(): return b.liquid_fuel() >= b.liquid_capacity() - .01, 9)
	check(full, "Host rocket tanks full after Alfa's refuel (%.0f / %.0f kg)" % [b.liquid_fuel(), b.liquid_capacity()])
	await seconds(3.0)
	check(not f.station.pumping, "Pump stops after Alfa lets go")
	r = await ask(a, "station")
	check(r is Dictionary and r.fuel > b.liquid_capacity() - 1.0, "Alfa's rocket copy shows the full tank (%s kg)" % str(r.get("fuel") if r is Dictionary else r))
	# Alfa unloads both crates onto the pad.
	var bay = bay_of(f.cargo)
	var uid: int = bay.uid()
	await ask(a, "place", [bay_stand(f, bay), true])
	await until(func(): return f.cargo.body_of(a) != null and f.cargo.torso(f.cargo.body_of(a)).distance_to(bay.mouth_global(0)) < 2.0, 4)
	await ask(a, "cargo", ["doors", [uid]])
	check(await until(func(): return bay.open >= 1.0, 4), "Alfa opens the doors at the station")
	for slot in 2:
		await ask(a, "place", [bay_stand(f, bay), true])
		await seconds(.3)
		await ask(a, "cargo", ["unload", [uid, slot]])
		var took := await until(func(): return f.cargo.carried_by(a) != null, 4)
		await seconds(.5)
		var mouth: Vector3 = bay.mouth_global(0)
		var up: Vector3 = f.world.up(mouth)
		var out: Vector3 = bay.forward().slide(up).normalized().rotated(up, .8 * (slot * 2 - 1))
		var spot: Vector3 = mouth + out * 3.0
		spot -= up * f.ground.agl(spot)
		await ask(a, "place", [f.world.planet(spot + up * .05), true])
		await seconds(.4)
		await ask(a, "drop")
		var down := await until(func(): return f.cargo.carried_by(a) == null, 4)
		check(took and down, "Alfa unloads crate %d and puts it down" % (slot + 1))
		if slot == 0:
			await seconds(2.0)
			check(Contracts.active() and f.station.completions == 0, "One crate on the pad does not complete the contract")
	await ask(a, "free")
	var done := await until(func(): return f.station.completions == 1, 8)
	check(done and Contracts.status() == Contracts.COMPLETE, "Host: CONTRACT COMPLETE with L + S on the pad (zone L %d S %d)" % [f.station.zone_counts.L, f.station.zone_counts.S])
	check(f.station.banner.visible, "Host shows the banner")
	# v22 (owner): the banner came up right over the objective plate.
	var over := over_chip(f)
	check(over.is_empty() and not f.station.banner.get_global_rect().intersects(f.station.chip.get_global_rect()),
		"Host: nothing covers the objective plate while the banner shows (%s)" % str(over))
	await seconds(1.0)
	r = await ask(a, "station")
	check(r is Dictionary and r.completions == 1 and r.banner and r.status == "complete" and r.logged >= 1, "Alfa sees CONTRACT COMPLETE and logs it (%s)" % str(r).left(200))
	check(r is Dictionary and r.over.is_empty(), "Alfa: nothing covers the objective plate while the banner shows (%s)" % str(r.get("over") if r is Dictionary else r))
	check(session.scene_calls_dropped == 0, "No scene calls dropped (%d)" % session.scene_calls_dropped)
	await host_leaves([a], "station")
	Contracts.reset()


# ---------------------------------------------------------------- scenario: supply (v21)


## v21 (owner): crates are not in the hangar; with the contract taken they wait
## on the pad beside the rocket. The host decides, Alfa sees the same crates at
## the same planet spots; Alfa carries the S into the bay; no new ones appear.
## Declined: a fresh pad has none, on both machines.
func host_supply() -> void:
	session.nick = "Hosty"
	Contracts.reset()
	design_cargo()
	for row in workshop.layout:
		if row.id == "cargo":
			Cargo.set_slot(row, 0, "")
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null and yard() != null and yard().net != null, 30)
	await until(func(): return session.players.size() == 2, 60)
	var a := peer_named("Alfa")
	if not check(a != 0, "Alfa joined"):
		return
	await until(func(): return hall().net.ready_peers.has(a) and yard().net.ready_peers.has(a), 30)
	await seconds(1.0)
	var r = await ask(a, "creport")
	check(yard().crates.is_empty() and r is Dictionary and r.crates == 0, "Hangar: no crates on either machine (%s)" % str(r).left(80))
	check(Contracts.accept(&"supply_kettle") == "", "Host accepts Supply run")
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 20)
	var f = flight()
	if not check(f != null and await wait_flight([a]), "Host and Alfa on the pad"):
		return
	await until(func(): return f.cargo.net != null and f.cargo.net.ready_peers.has(a), 10)
	await seconds(2.0)
	var kinds := {}
	for id in f.cargo.crates: kinds[f.cargo.crates[id].kind] = true
	check(f.cargo.crates.size() == 2 and kinds.has("L") and kinds.has("S"), "Host: L + S wait on the pad (%s)" % str(kinds))
	r = await ask(a, "creport")
	var same: bool = r is Dictionary and r.crates == 2
	if same:
		for id in f.cargo.crates:
			same = same and r.list.has(id) and dist64(r.list[id].planet, f.world.planet(f.cargo.crates[id].global_position)) < .3
	check(same, "Alfa sees both crates at the same pad spots (%s)" % str(r).left(160))
	# Alfa carries the S into the bay.
	var bay = bay_of(f.cargo)
	var small = null
	for id in f.cargo.crates:
		if f.cargo.crates[id].kind == "S": small = f.cargo.crates[id]
	await ask(a, "disembark")
	await seconds(1.0)
	var up: Vector3 = f.world.up(small.global_position)
	var feet: Vector3 = small.global_position - up * small.half() + (f.rocket.global_position - small.global_position).slide(up).normalized() * 1.0
	await ask(a, "place", [f.world.planet(feet + up * .05), true])
	await seconds(.5)
	await ask(a, "cargo", ["take", [small.net_id]])
	var held := await until(func(): return is_instance_valid(small) and small.carrier == a, 4)
	check(held, "Alfa picks up the S on the pad")
	await ask(a, "place", [bay_stand(f, bay), true])
	await until(func(): return f.cargo.body_of(a) != null and f.cargo.torso(f.cargo.body_of(a)).distance_to(bay.mouth_global(0)) < 2.0, 4)
	await ask(a, "cargo", ["doors", [bay.uid()]])
	await until(func(): return bay.open >= 1.0, 4)
	await ask(a, "cargo", ["load", [bay.uid(), 1]])
	var loaded := await until(func(): return cells_of(f).has("S"), 4)
	await seconds(2.5)
	check(loaded and f.cargo.crates.size() == 1 and f.cargo.supplied == {"L": 1, "S": 1}, "S in the bay, the L still waits, nothing new (%s, %d loose)" % [str(cells_of(f)), f.cargo.crates.size()])
	r = await ask(a, "creport")
	check(r is Dictionary and r.crates == 1 and r.cells.has("S"), "Alfa: S in the bay, one crate on the pad (%s)" % str(r).left(120))
	await ask(a, "free")
	# Declined: a fresh pad brings none.
	Contracts.decline()
	var old_id: int = f.get_instance_id()
	f.relaunch()
	await until(func(): return flight() != null and flight().get_instance_id() != old_id and flight().net != null, 20)
	f = flight()
	await wait_flight([a], 30)
	await until(func(): return f.cargo.net != null and f.cargo.net.ready_peers.has(a), 15)
	await seconds(2.0)
	r = await ask(a, "creport")
	check(f.cargo.crates.is_empty() and r is Dictionary and r.crates == 0, "No contract: no crates on the pad, host and Alfa (%d / %s)" % [f.cargo.crates.size(), str(r.get("crates") if r is Dictionary else r)])
	await host_leaves([a], "supply")
	Contracts.reset()


# ---------------------------------------------------------------- scenario: hop (v21)


## Host side G press as a player would (launch.gd _unhandled_key_input).
func host_key(f, code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	f._unhandled_key_input(e)


## Watches the hop autopilot on the host for up to `limit` s: true once the
## rocket is above `goal` m AGL with the autopilot still in Climb / Coast.
func watch_hop(f, title: String, goal: float, limit: float) -> bool:
	var t0 := Time.get_ticks_msec()
	var last := -1.0
	var worst_mode := ""
	while Time.get_ticks_msec() - t0 < limit * 1000:
		await physics_frame
		var b = f.rocket
		var agl: float = f.ground.agl(b.position)
		var t := (Time.get_ticks_msec() - t0) / 1000.0
		if t - last >= 2.0:
			last = t
			print("[host] %s t %.0f agl %.0f mode '%s' vr %.1f thr %.2f airborne %s on_ground %s finished %s landings %d chute %s fuel %.0f" % [title, t, agl,
				f.pilot.mode, b.linear_velocity.dot(b.up()), b.throttle, f.airborne, b.on_ground, f.finished, f.landings, b.recovery.chute_state, b.fuel])
		if b.broken:
			return check(false, "%s: the Hopper broke (mode '%s', %.0f m)" % [title, f.pilot.mode, agl])
		if f.pilot.mode == "" and t > .5:
			worst_mode = "off at %.0f m AGL (%.1f s, landings %d, chute %s, %s)" % [agl, t, f.landings, b.recovery.chute_state, f.pilot.status]
			break
		if agl > goal and f.pilot.mode in ["Climb", "Coast"]:
			return check(true, "%s: above %.0f km AGL in %.0f s, autopilot %s, chute %s, landings %d" % [title, goal / 1000.0, t, f.pilot.mode, b.recovery.chute_state, f.landings])
	return check(false, "%s: the hop autopilot does not climb past %.0f km (%s)" % [title, goal / 1000.0, worst_mode if worst_mode else "mode '%s'" % f.pilot.mode])


## v21: the owner's bug - in co-op the Hopper's G hopped a couple of metres,
## opened the chute and stopped (Solo was fine). Host pilot + Alfa in the C-02
## crew pod, then (relaunch) Alfa pilot + host in the pod.
func host_hop() -> void:
	session.nick = "Hosty"
	Contracts.reset()
	check(workshop.decode(FileAccess.get_file_as_string("res://data/hopper.json")), "Hopper design loads")
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 30)
	await until(func(): return session.players.size() == 2, 60)
	var a := peer_named("Alfa")
	if not check(a != 0, "Alfa joined"):
		return
	await until(func(): return hall().net.ready_peers.has(a), 30)
	await seconds(1.0)
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 20)
	var f = flight()
	if not check(f != null and await wait_flight([a]), "Host and Alfa on the Hopper pad"):
		return
	await until(func(): return f.net.ready_peers.has(a), 10)
	await seconds(1.5)
	var sa = await ask(a, "fstate")
	check(f.hopper and seat_of(f) == "pilot" and sa is Dictionary and sa.seat == "passenger",
		"Hopper: host pilot, Alfa in the C-02 pod (%s)" % str(sa.get("seat") if sa is Dictionary else sa))
	host_key(f, KEY_G)
	check(f.pilot.mode == "Climb", "Host pilot: G starts the hop (%s)" % f.pilot.status)
	if await watch_hop(f, "Host pilot", 5000.0, 150.0):
		var coast := await until(func(): return f.pilot.mode == "Coast" or f.rocket.broken, 120)
		check(coast and not f.rocket.broken, "Host pilot: engine cut, Coast (%s, %.0f km AGL)" % [f.pilot.mode, f.ground.agl(f.rocket.position) / 1000.0])
		sa = await ask(a, "fstate")
		check(sa is Dictionary and sa.alt > 5000.0, "Alfa sees the Hopper up high (%.0f m)" % (sa.alt if sa is Dictionary else -1.0))
	# ---- relaunch: Alfa flies, the host rides in the pod
	var old_id: int = f.get_instance_id()
	f.relaunch()
	await until(func(): return flight() != null and flight().get_instance_id() != old_id and flight().net != null, 20)
	f = flight()
	check(await wait_flight([a], 30), "Relaunch: both on a fresh Hopper pad")
	await until(func(): return f.net.ready_peers.has(a), 15)
	await seconds(1.5)
	var pod := -999
	for seat in f.net.seat_list:
		if seat.kind == "passenger": pod = seat.uid
	f.boarding.disembark()
	await seconds(.5)
	await ask(a, "seat", [f.net.pilot_uid])
	await until(func(): return f.net.pilot_peer() == a, 3)
	f.net.request_seat(pod)
	var swapped := await until(func(): return f.net.pilot_peer() == a and seat_of(f) == "passenger", 5)
	sa = await ask(a, "fstate")
	if not check(swapped and sa is Dictionary and sa.seat == "pilot", "Alfa pilot, host in the pod (%s / %s)" % [seat_of(f), str(sa.get("seat") if sa is Dictionary else sa)]):
		return
	await ask(a, "tap", [KEY_G])
	var started := await until(func(): return f.pilot.mode == "Climb", 3)
	check(started, "Alfa's G starts the hop on the host (%s)" % f.pilot.status)
	if started and await watch_hop(f, "Alfa pilot", 5000.0, 150.0):
		var coast := await until(func(): return f.pilot.mode == "Coast" or f.rocket.broken, 120)
		check(coast and not f.rocket.broken, "Alfa pilot: engine cut, Coast (%s)" % f.pilot.mode)
	await host_leaves([a], "hop")
	Contracts.reset()


# ---------------------------------------------------------------- scenario: far (v22)


## v22: puts the Hopper down on the Kettle Flats plateau `metres` east of the
## station centre, legs down, like the hop autopilot's landing (teleport from
## 20 m, 4 m/s until the legs touch). Host only.
func land_far(f, metres := 200.0) -> void:
	var b = f.rocket
	if not b.gear_down:
		b.toggle_legs()
	var s: Dictionary = Stations.by_id(&"kettle")
	var d := Stations.direction(s)
	var east := Vector3.RIGHT.slide(d).normalized()
	var spot := (d * (Terrain.RADIUS + float(s.level)) + east * metres).normalized() * (Terrain.RADIUS + float(s.level) + 20.0)
	b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, spot.normalized())), f.world.local(PackedFloat64Array([spot.x, spot.y, spot.z])))
	b.linear_velocity = -b.up() * 4.0
	b.angular_velocity = Vector3.ZERO
	b.reset_physics_interpolation()
	for i in 1200:
		await physics_frame
		if b.on_ground or b.broken:
			break
		b.linear_velocity = -b.up() * 4.0
		b.angular_velocity = Vector3.ZERO


## Visible on-screen plates of the flight scene: [{text, rect}] for every shown
## Control larger than `share` of the 1920x1080 canvas or with "MISSION" in it.
func big_plates(f, share := .05) -> Array:
	var list := []
	for node in f.find_children("*", "Control", true, false):
		var c := node as Control
		if not c.is_visible_in_tree():
			continue
		var r := c.get_global_rect()
		var text := String(c.get("text")) if c.get("text") != null else ""
		# Plates and buttons only: full-screen layout Controls and the HUD frames draw nothing.
		if not (c is PanelContainer or c is Panel or c is Button):
			continue
		if r.get_area() > 1920.0 * 1080.0 * share or text.contains("MISSION"):
			list.append({"name": String(c.name), "class": c.get_class(), "text": text.left(40), "rect": r})
	return list


## Visible top-centre plates (station chip, contract banner, ...) overlapping the
## objective chip: [{name, text, rect}].
func over_chip(f) -> Array:
	var list := []
	var chip: Control = f.station.chip
	if not chip.is_visible_in_tree():
		return list
	var area := chip.get_global_rect()
	for node in f.find_children("*", "Control", true, false):
		var c := node as Control
		if c == chip or chip.is_ancestor_of(c) or c.is_ancestor_of(chip) or not c.is_visible_in_tree():
			continue
		if c is Container or c is Label or c is Button or c is Panel:
			var r := c.get_global_rect()
			if r.get_area() > 1.0 and r.intersects(area) and c.modulate.a > .05:
				list.append({"name": String(c.name), "text": String(c.get("text")).left(40) if c.get("text") != null else "", "rect": r})
	return list


## Texts of visible buttons under `node` (`own`: not hidden themselves, the
## panel around them may be folded).
func button_texts(node: Node, own := false) -> Array:
	var list := []
	if node == null:
		return list
	for b in node.find_children("*", "Button", true, false):
		if b.visible if own else b.is_visible_in_tree():
			list.append(String(b.text))
	return list


## The pause menu's buttons (opened and closed again) and the CONTROLS panel's.
func menus(f) -> Dictionary:
	nav.pause_game()
	var pause := button_texts(nav.overlay)
	nav.resume()
	return {"pause": pause, "controls": button_texts(f.hud.controls, true)}


## Planet position of the hatch of seat `uid` as this machine shows it.
func hatch_planet(f, uid: int) -> PackedFloat64Array:
	for h in f.boarding.hatches():
		if h.uid == uid:
			return f.world.planet(h.position)
	return PackedFloat64Array()


## The local Chubz climbs the lowest ladder of the rocket to a hatch (as
## tools/check_hop.gd climb()) and boards there. Async: the result lands in
## climb_note (clients) and is returned.
func climb_board(f, kind := "passenger", repack := false) -> Dictionary:
	var bd = f.boarding
	var b = f.rocket
	var note := {"outside": bd.outside, "rails": 0, "top": -INF, "near": "", "seat": ""}
	if not bd.outside or not is_instance_valid(bd.player):
		return note
	var rail: Node3D = null
	var low := INF
	for r in get_nodes_in_group("chubz_ladder"):
		if not b.is_ancestor_of(r):
			continue
		note.rails += 1
		var y: float = b.to_local(r.global_position).y
		if y < low:
			low = y
			rail = r
	if rail == null:
		return note
	var p = bd.player
	var out: Vector3 = rail.global_basis.x.normalized()
	var foot: Vector3 = rail.global_position + out * .3
	foot -= b.up() * (b.up().dot(foot - b.global_position) - b.up().dot(b.to_global(Vector3(0, b.stack.hardware.lowest_y(), 0)) - b.global_position))
	p.global_position = foot + b.up() * .2
	p.look_at(p.global_position - out, b.up())
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	for i in 30:
		await physics_frame
	note.start = b.to_local(p.global_position).y
	p.forced_move = Vector2(0, -1)
	p.forced_jump = true
	for i in 12:
		await physics_frame
	p.forced_jump = false
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 16000:
		await physics_frame
		if not is_instance_valid(p):
			break
		note.top = maxf(note.top, b.to_local(p.global_position).y)
		if String(bd.near_seat().get("kind", "")) == kind:
			break
	if is_instance_valid(p):
		p.forced_move = Vector2.ZERO
	if repack and is_instance_valid(p):
		# Hold R by the chute at the top of the ladders (5 s), as a player would.
		key(KEY_R, true)
		await seconds(5.6)
		key(KEY_R, false)
		note.chute = b.recovery.chute_state
	note.near = String(bd.near_seat().get("kind", ""))
	note.climbing = is_instance_valid(p) and p.climbing
	bd.board()
	await until(func(): return not bd.outside, 3)
	note.outside = bd.outside
	note.seat = bd.seat
	return note


var climb_note: Dictionary = {}


func _climb_async(f, kind: String) -> void:
	climb_note = {"pending": true}
	climb_note = await climb_board(f, kind)


## Tangent (along the ground) and vertical distance between two planet points.
func flat_gap(a: PackedFloat64Array, b: PackedFloat64Array) -> Vector2:
	if a.size() < 3 or b.size() < 3:
		return Vector2(INF, INF)
	var d := Vector3(a[0] - b[0], a[1] - b[1], a[2] - b[2])
	var up := Vector3(b[0], b[1], b[2]).normalized()
	return Vector2(d.slide(up).length(), d.dot(up))


## v22 (owner, after playing v0.0.21 as two): far from home the guest
## (1) had a mission plate over half the screen, (4) stepped out 100-150 m
## from the crew pod, (5) could not use the Hopper's ladders, and (6) the
## Hopper's G home climbed, wobbled, opened the chute and stopped. Hopper on
## Kettle Flats; host pilot, Alfa in the C-02 pod.
func host_far() -> void:
	session.nick = "Hosty"
	Contracts.reset()
	check(workshop.decode(FileAccess.get_file_as_string("res://data/hopper.json")), "Hopper design loads")
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 30)
	await until(func(): return session.players.size() == 2, 60)
	var a := peer_named("Alfa")
	if not check(a != 0, "Alfa joined"):
		return
	await until(func(): return hall().net.ready_peers.has(a), 30)
	await seconds(1.0)
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 20)
	var f = flight()
	if not check(f != null and await wait_flight([a]), "Host and Alfa on the Hopper pad"):
		return
	await until(func(): return f.net.ready_peers.has(a), 10)
	await seconds(1.5)
	var pod := -999
	for seat in f.net.seat_list:
		if seat.kind == "passenger": pod = seat.uid
	# ---- out: G, a short climb, then put down on Kettle Flats
	host_key(f, KEY_G)
	await until(func(): return f.launched, 6)      # the engines spool up first
	await seconds(3.0)
	check(f.pilot.mode == "Climb" and f.ground.agl(f.rocket.position) > 5.0, "G: the Hopper climbs (%s, %.0f m)" % [f.pilot.mode, f.ground.agl(f.rocket.position)])
	var b: RocketBody = f.rocket
	if OS.get_environment("FAR_OUT") == "1":
		# The whole way out on the hop autopilot, as the owner flew it (~8 min).
		var t1 := Time.get_ticks_msec()
		var last := 0.0
		while f.pilot.mode != "" and not b.broken and Time.get_ticks_msec() - t1 < 900000:
			await physics_frame
			var t := (Time.get_ticks_msec() - t1) / 1000.0
			if t - last >= 10.0:
				last = t
				print("[host] out t %.0f agl %.0f mode '%s' chute %s fuel %.0f" % [t, f.ground.agl(b.position), f.pilot.mode, b.recovery.chute_state, b.fuel])
		check(not b.broken and f.pilot.mode == "", "Out on the hop autopilot: %s (chute %s, fuel %.0f kg)" % [f.pilot.status, b.recovery.chute_state, b.fuel])
	else:
		f.pilot.mode = ""
		await land_far(f)
	var down := await until(func(): return b.on_ground and f.boarding.can_exit() and f.finished, 20)
	var sa = null
	for i in 20:
		sa = await ask(a, "fstate")
		if sa is Dictionary and sa.exit is Array and sa.exit[0] == "ok":
			break
		await seconds(.5)
	check(down and not b.broken and f.station.site_at(b.global_position) == 0 and sa is Dictionary and sa.exit is Array and sa.exit[0] == "ok",
		"Hopper down on the Kettle Flats plateau, exit open for both (%s / %s)" % [str(f.boarding.exit_state()), str(sa.get("exit") if sa is Dictionary else sa)])
	await seconds(1.5)
	# ---- (6) the tanks are not full yet: G refuses, both HUDs say why
	host_key(f, KEY_G)
	var said: String = f.pilot.status
	await seconds(1.0)
	var told = await ask(a, "hop_status")
	check(f.pilot.mode == "" and said.to_lower().contains("refuel first") and told == said,
		"(6) G before refuelling: no take-off, the host and Alfa read '%s' / '%s'" % [said, str(told)])
	# ---- (1) no mission plate; the ways home are the host's, in Esc and F4
	var ui = await ask(a, "ui")
	var mine := big_plates(f)
	check(ui is Dictionary and ui.plates.is_empty(), "Alfa: no big plate after the touchdown (%s)" % str(ui.get("plates") if ui is Dictionary else ui))
	check(mine.is_empty(), "Host: no big plate after the touchdown (%s)" % str(mine))
	var m := menus(f)
	check(m.pause.has("Relaunch from Pad") and not m.pause.has("Return to Workshop") and m.controls.has("Relaunch from Pad") and not m.controls.has("Return to Workshop"),
		"Host: only relaunch at a distant station in Esc and F4 (%s / %s)" % [str(m.pause), str(m.controls)])
	check(ui is Dictionary and not ui.pause.has("Relaunch from Pad") and not ui.pause.has("Return to Workshop") and ui.controls.is_empty(),
		"Alfa: no Relaunch / Return in Esc or F4, the host decides (%s / %s)" % [str(ui.get("pause") if ui is Dictionary else ""), str(ui.get("controls") if ui is Dictionary else "")])
	# ---- (4) Alfa steps out beside the crew pod, on both machines. Hold F like
	# a player: disembark() then runs inside a physics tick (the bug was there).
	await ask(a, "hold", [KEY_F, 1.3])
	await until(func(): return f.net.outside_of.get(a, false), 5)
	await seconds(1.5)
	# On the ground under the hatch: along the ground within 3 m of the pod's hatch.
	var gap = await ask(a, "exit_gap")
	var g2: Vector2 = flat_gap(gap.player, gap.hatch) if gap is Dictionary else Vector2(INF, INF)
	check(g2.x <= 3.0, "(4) Alfa steps out %.1f m from the C-02 hatch along the ground, %.1f m below it (Alfa's view)" % [g2.x, -g2.y])
	var seen = avatar_of(f, a)
	var h2: Vector2 = flat_gap(f.world.planet(seen.global_position), hatch_planet(f, pod)) if seen else Vector2(INF, INF)
	check(h2.x <= 3.0, "(4) Host sees Alfa %.1f m from the C-02 hatch along the ground, %.1f m below it" % [h2.x, -h2.y])
	# ---- refuel at the pump (Alfa holds E), repack, both back in by the ladders
	f.boarding.disembark()
	await seconds(1.0)
	var site: Node3D = f.station.sites[0].node
	var pump_at: Vector3 = site.to_global(StationSite.PUMP + Vector3(1.4, 0, 0))
	await ask(a, "place", [f.world.planet(pump_at + f.world.up(pump_at) * .05), false])
	await seconds(1.0)
	await ask(a, "hold", [KEY_E, 9.0])
	var pumped := await until(func(): return b.liquid_fuel() >= b.liquid_capacity() - .01, 10)
	await seconds(1.0)
	check(pumped, "Alfa refuels the Hopper at the pump (%.0f / %.0f kg)" % [b.liquid_fuel(), b.liquid_capacity()])
	if not pumped:
		b.refuel_full()
	# FAR_SWAP=1: Alfa takes the capsule and flies, the host rides in the pod.
	var swap := OS.get_environment("FAR_SWAP") == "1"
	var alfa_seat := "pilot" if swap else "passenger"
	var host_seat := "passenger" if swap else "pilot"
	var alfa_uid: int = f.net.pilot_uid if swap else pod
	await ask(a, "climb", [alfa_seat])
	var note = null
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 25000:
		await seconds(.5)
		note = await ask(a, "climb_note")
		if note is Dictionary and not note.get("pending", false):
			break
	check(note is Dictionary and note.get("top", -INF) > 10.0, "(5) Alfa climbs the Hopper's ladder line (%s)" % str(note))
	check(note is Dictionary and note.get("seat", "") == alfa_seat and await until(func(): return f.net.seats.get(alfa_uid, 0) == a, 3),
		"(5) ...and boards the %s seat from the ladder (%s)" % [alfa_seat, str(note.get("seat") if note is Dictionary else note)])
	var mine_climb := await climb_board(f, host_seat, b.recovery.chute_state == "Cut")
	check(mine_climb.top > 10.0 and mine_climb.seat == host_seat, "Host climbs the ladders and boards the %s seat (%s)" % [host_seat, str(mine_climb)])
	await seconds(1.0)
	# ---- (6) G home
	if OS.get_environment("FAR_QUICK") == "1":   # debugging the ground part only
		await host_leaves([a], "far")
		return
	if swap:
		await ask(a, "tap", [KEY_G])
		await until(func(): return f.pilot.mode != "", 3)
	else:
		host_key(f, KEY_G)
	check(f.pilot.mode == "Climb" and f.pilot.target_name == "Launch pad", "G at the station: hop to %s (%s)" % [f.pilot.target_name, f.pilot.status])
	# (3) Alfa looks out of the pod window on the way up: smooth against the ground?
	var cam_ok = await ask(a, "cam_start")
	var cam_timer := create_timer(25.0, true, false, true)
	cam_timer.timeout.connect(func():
		if cam_ok:
			var r = await ask(a, "cam_report")
			check(r is Dictionary and r.frames > 600 and r.shifts >= 1 and r.spikes == 0 and r.worst_mm < 50.0,
				"(3) Alfa's cabin view (%s) climbing: worst step off the track %.1f mm, %d frames over 50 mm, %d frames, %d origin shifts" % [
				r.get("kind"), r.get("worst_mm", INF), r.get("spikes", -1), r.get("frames", 0), r.get("shifts", 0)]))
	if await watch_hop(f, "Home", 30000.0, 240.0):
		if OS.get_environment("FAR_LAND") == "1":
			var landed := await until(func(): return f.pilot.mode == "" or f.rocket.broken, 900)
			var here: Vector3 = b.world.radial(b.position).normalized()
			var miss: float = here.angle_to(Vector3.UP) * Terrain.RADIUS
			check(landed and not b.broken and miss < Stations.FLAT, "Home: landed %.0f m from the pad (%s)" % [miss, f.pilot.status])
	await host_leaves([a], "far")
	Contracts.reset()


# ---------------------------------------------------------------- scenario: warp (v22)


## A warp key on the host's Warp node, as a player would press it.
func host_warp_key(f, code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	f.warp._unhandled_key_input(e)


## This machine's warp as the player sees it (host and clients).
func warp_view(f) -> Dictionary:
	f.warp._process(0.0)   # the HUD from the state just received, not one frame late
	var hands := {}
	var panel = f.flight_hud.crew_panel
	for peer in session.players:
		var view = panel.portrait(peer)
		hands[peer] = view.hand_up if view else null
	return {"factor": f.warp.factor, "scale": Engine.time_scale, "ticks": Engine.physics_ticks_per_second,
		"plate": f.warp.plate.visible, "text": f.warp.plate_text.text if f.warp.plate.visible else "",
		"note": f.warp.line.text if f.warp.line.visible else "", "badge": f.warp.badge.text if f.warp.badge.visible else "",
		"hands": hands, "chip": f.warp.plate.get_global_rect().intersects(f.station.chip.get_global_rect()) and f.station.chip.is_visible_in_tree()}


## Waits until Alfa's warp view satisfies `test` (Callable(view) -> bool), up to `limit` s.
func alfa_warp(a: int, test: Callable, limit := 4.0) -> Variant:
	var t0 := Time.get_ticks_msec()
	var v = null
	while Time.get_ticks_msec() - t0 < limit * 1000:
		v = await ask(a, "warp")
		if v is Dictionary and test.call(v):
			return v
		await seconds(.2)
	return v


## v22 (owner): x2 / x4 warp in flight; online by vote. Host pilot + Alfa in
## the pod: no warp while Alfa is outside; the host proposes, Alfa agrees (Y);
## Alfa proposes, the host declines (N); a vote runs out; agreeing with . ;
## Alfa's , stops at once; staging stops it for both; Alfa's copy of the
## Hopper glides under x4.
func host_warp() -> void:
	session.nick = "Hosty"
	Contracts.reset()
	check(workshop.decode(FileAccess.get_file_as_string("res://data/hopper.json")), "Hopper design loads")
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 30)
	await until(func(): return session.players.size() == 2, 60)
	var a := peer_named("Alfa")
	if not check(a != 0, "Alfa joined"):
		return
	await until(func(): return hall().net.ready_peers.has(a), 30)
	await seconds(1.0)
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 20)
	var f = flight()
	if not check(f != null and await wait_flight([a]), "Host and Alfa on the Hopper pad"):
		return
	await until(func(): return f.net.ready_peers.has(a), 10)
	await seconds(1.5)
	# ---- Alfa stays on the pad: no warp with somebody outside
	await ask(a, "disembark")
	await until(func(): return f.net.outside_of.get(a, false), 5)
	host_key(f, KEY_G)
	await until(func(): return f.ground.agl(f.rocket.position) > 80.0, 30)
	host_warp_key(f, KEY_PERIOD)
	await seconds(.5)
	var v = await ask(a, "warp")
	check(f.warp.factor == 1 and f.warp.proposal.is_empty() and f.warp.reason.contains("everybody seated first") and v is Dictionary and v.factor == 1 and v.note.contains("everybody seated first"),
		"Alfa left on the pad: no warp, both read why (%s / %s)" % [f.warp.reason, str(v.get("note") if v is Dictionary else v)])
	# ---- a fresh pad, both seated, G
	var old_id: int = f.get_instance_id()
	f.relaunch()
	await until(func(): return flight() != null and flight().get_instance_id() != old_id and flight().net != null, 20)
	f = flight()
	check(await wait_flight([a], 30), "Relaunch: both on a fresh Hopper pad")
	await until(func(): return f.net.ready_peers.has(a), 15)
	await seconds(1.5)
	check(Engine.time_scale == 1.0, "Relaunch: x1")
	host_key(f, KEY_G)
	await until(func(): return f.ground.agl(f.rocket.position) > 120.0, 40)
	# ---- host proposes x2, Alfa agrees with Y
	host_warp_key(f, KEY_PERIOD)
	v = await alfa_warp(a, func(w): return w.plate)
	var mine := warp_view(f)
	check(v is Dictionary and v.plate and v.text.contains("×2") and v.text.contains("Hosty") and v.text.contains("Y agree"),
		"Alfa: the plate (%s)" % str(v.get("text") if v is Dictionary else v))
	check(v is Dictionary and not v.chip, "Alfa: the plate leaves the objective line free")
	check(v is Dictionary and v.factor == 1 and mine.factor == 1, "No warp before Alfa answers")
	check(v is Dictionary and v.hands.get(1) == true and v.hands.get(a) == false and mine.hands.get(1) == true and mine.hands.get(a) == false,
		"Hands: Hosty's up, Alfa's down, on both screens (%s / %s)" % [str(v.get("hands") if v is Dictionary else v), str(mine.hands)])
	await ask(a, "tap", [KEY_Y])
	v = await alfa_warp(a, func(w): return w.factor == 2)
	check(f.warp.factor == 2 and Engine.time_scale == 2.0 and Engine.physics_ticks_per_second == 120 and v is Dictionary and v.factor == 2 and v.scale == 2.0 and v.ticks == 120 and not v.plate,
		"Y: x2 on both machines (%s)" % str(v).left(160))
	mine = warp_view(f)
	check(mine.badge.contains("×2") and v.badge.contains("×2") and not mine.hands.values().has(true), "WARP ×2 on both HUDs, hands down")
	# ---- Alfa proposes x4, the host declines with N
	await ask(a, "tap", [KEY_PERIOD])
	await until(func(): return not f.warp.proposal.is_empty(), 3)
	mine = warp_view(f)
	check(mine.plate and mine.text.contains("×4") and mine.text.contains("Alfa") and mine.hands.get(a) == true, "Host: Alfa proposes ×4, Alfa's hand up (%s)" % mine.text)
	host_warp_key(f, KEY_N)
	v = await alfa_warp(a, func(w): return not w.plate and w.note.contains("declined"))
	check(f.warp.factor == 2 and v is Dictionary and v.factor == 2 and v.note.contains("declined"), "N: still x2, Alfa reads '%s' (host %s, Alfa %s)" % [str(v.get("note") if v is Dictionary else v), str(warp_view(f)).left(200), str(v).left(200)])
	# ---- nobody answers: the vote runs out after 10 s
	await ask(a, "tap", [KEY_PERIOD])
	await until(func(): return not f.warp.proposal.is_empty(), 3)
	var gone := await until(func(): return f.warp.proposal.is_empty(), 12)
	v = await alfa_warp(a, func(w): return not w.plate and w.note.contains("ran out"))
	check(gone and f.warp.factor == 2 and f.warp.reason.contains("ran out") and v is Dictionary and not v.plate, "No answer in 10 s: the vote runs out (%s)" % f.warp.reason)
	# ---- the host proposes x4, Alfa agrees with .
	host_warp_key(f, KEY_PERIOD)
	await alfa_warp(a, func(w): return w.plate)
	await ask(a, "tap", [KEY_PERIOD])
	v = await alfa_warp(a, func(w): return w.factor == 4)
	check(f.warp.factor == 4 and Engine.physics_ticks_per_second == 240 and v is Dictionary and v.factor == 4 and v.ticks == 240, "Alfa agrees with . : x4 on both")
	check(f.pilot.mode == "Climb" and absf(f.get_physics_process_delta_time() - 1.0 / 60.0) < 1e-6, "The hop autopilot keeps climbing, step 1/60 s (%s)" % f.pilot.mode)
	# ---- Alfa's copy of the Hopper under x4, seen from the pod window
	var cam_ok = await ask(a, "cam_start")
	await seconds(6.0)
	var r = await ask(a, "cam_report")
	print("[host] Alfa's x4 window: %s" % str(r))
	# Per frame the view moves 4x as far as at x1 while the copy still bends at
	# every 20 Hz state sample, so the same smoothness reads ~4x the x1 figure
	# (x1: < 20 mm). Before the v22 warp clock: rms 849 mm, worst 4.4 m.
	check(cam_ok and r is Dictionary and r.frames > 300 and r.rms_mm < 30.0 and r.worst_mm < 200.0 and r.ticks >= int(r.game * 60.0) - 2,
		"Alfa's cabin view under x4: rms %.1f mm, worst step off the track %.1f mm, %d frames, %d ticks for %.1f game s" % [r.get("rms_mm", INF), r.get("worst_mm", INF), r.get("frames", 0), r.get("ticks", 0), r.get("game", 0.0)])
	# ---- Alfa's , stops it at once
	await ask(a, "tap", [KEY_COMMA])
	v = await alfa_warp(a, func(w): return w.factor == 1, 2.0)
	check(f.warp.factor == 1 and Engine.time_scale == 1.0 and v is Dictionary and v.factor == 1 and v.scale == 1.0 and f.warp.reason.contains("Alfa stopped"),
		", from Alfa: x1 at once on both (%s)" % f.warp.reason)
	# ---- automatic stop for both: the chute opens
	host_warp_key(f, KEY_PERIOD)
	await alfa_warp(a, func(w): return w.plate)
	await ask(a, "tap", [KEY_Y])
	await alfa_warp(a, func(w): return w.factor == 2)
	# (A chute forced open at this speed shreds before the warp sees it: Solo
	# check_warp covers the canopy; here the next stage, as if Space was hit.)
	f.stage += 1
	v = await alfa_warp(a, func(w): return w.factor == 1 and w.note.contains("staging"))
	check(f.warp.factor == 1 and Engine.time_scale == 1.0 and v is Dictionary and v.factor == 1 and v.note.contains("staging"),
		"Staging stops the warp for both, Alfa reads '%s'" % str(v.get("note") if v is Dictionary else v))
	# Warp again, then the host leaves mid-warp: x1 everywhere (Alfa checks hers in the menu).
	host_warp_key(f, KEY_PERIOD)
	await alfa_warp(a, func(w): return w.plate)
	await ask(a, "tap", [KEY_Y])
	var again = await alfa_warp(a, func(w): return w.factor == 2)
	await host_leaves([a], "warp")
	check(again is Dictionary and again.factor == 2 and Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 60,
		"Session ends at x2: the host is back at x1 (%s)" % str(Engine.time_scale))
	Contracts.reset()


# ---------------------------------------------------------------- client


func client_loop() -> void:
	check(session.join("127.0.0.1:%d" % port) == OK, "Joining 127.0.0.1:%d" % port)
	var inside := await until(func(): return hall() != null, 40)
	check(inside, "%s follows the host into the hangar" % session.nick)
	while true:
		while session.online():
			await process_frame
		if not leaving:
			break
		leaving = false
		await seconds(rejoin_after)
		await until(func(): return current_scene and current_scene.scene_file_path == nav.MENU, 5)
		check(session.join("127.0.0.1:%d" % port) == OK, "%s joins again" % session.nick)
		await until(func(): return session.online() and session.players.size() > 0, 20)
	if expecting_exit:
		check(session.last_message == "The host left the game.", "%s returns to the menu when the host leaves (%s)" % [session.nick, session.last_message])
	else:
		check(false, "%s lost the session unexpectedly (%s)" % [session.nick, session.last_message])
	check(Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 60, "%s back at x1 after the flight" % session.nick)
	# Quit only once the menu is in (a threaded load cut off by quit() prints a parse error).
	await until(func(): return current_scene and current_scene.scene_file_path == nav.MENU and not nav.loading(), 10)
	finish()


var errors_seen := 0
var shift_probe: Dictionary = {}
const Jitter = preload("res://tools/jitter.gd")
var cam_rec: Array = []           # v22: cockpit camera track, see "cam_start"
var cam_on := false
var cam_clock := 0.0
var cam_shifts := 0
var cam_origin := Vector3i.ZERO
var cam_ticks := 0


func _late_tick() -> void:
	sample_rocket()
	if cam_on and flight():
		var cf = flight()
		var cam: Camera3D = root.get_viewport().get_camera_3d()
		cam_clock += root.get_process_delta_time()
		if cam:
			cam_rec.append([cam_clock, cf.world.planet(cam.global_position), -cam.global_basis.z])
		if cf.world.origin != cam_origin:
			cam_shifts += 1
			cam_origin = cf.world.origin
	if shift_probe.has("crate") and shift_probe.frames < 40:
		var f0 = flight()
		if f0 and is_instance_valid(shift_probe.crate):
			shift_probe.worst = maxf(shift_probe.worst, dist64(f0.world.planet(shift_probe.crate.global_position), shift_probe.still))
			shift_probe.frames += 1
	if jet_on:
		var f = flight()
		var player = flight_player(f)
		if player:
			jet_track.append(f.world.planet(player.global_position))
			if player.jetpack:
				jet_min = minf(jet_min, player.jetpack.fuel)


func client_command(command: String, args: Array):
	var f = flight()
	var y := yard()
	match command:
		"place":
			if f:
				place_local(f, args[0], args[1])
				return true
		"free":
			var player = flight_player(f)
			if player:
				player.set_physics_process(true)
			return true
		"origin":
			return f.world.origin if f else null
		"cargo":
			if y:
				y.request(args[0], args[1])
				return true
		"drop":
			var crate = y.carried_by(session.me()) if y else null
			var player = flight_player(f) if f else (hall().player if hall() else null)
			if crate and player:
				var at: Transform3D = y.aim.free_spot(player, crate)
				if at == Transform3D():
					at = y.hold_transform(player, crate)
				y.request("drop", [y._pack(at), Vector3.ZERO, false])
			return crate != null
		"creport":
			if not y:
				return null
			var mine = y.carried_by(session.me())
			var me_body = y.local_player()
			var host_crate = y.carried_by(1)
			var host_body = y.body_of(1)
			var cells := ["", ""]
			if f:
				cells = cells_of(f)
			else:
				for row in workshop.layout:
					if row.id == "cargo": cells = Cargo.contents(row)
			return {"crates": y.crates.size(), "mine": mine.kind if mine else "", "cells": cells,
				"doors": y.door_open.size(), "list": crate_list(y, f), "states": y.net.states if y.net else -1,
				"hold_gap": mine.global_position.distance_to(me_body.global_position) if mine and me_body else INF,
				"host_gap": host_crate.global_position.distance_to(host_body.global_position) if host_crate and host_body else INF}
		"jet":
			var player = flight_player(f)
			if player:
				jet_track = []
				jet_min = 1.0
				jet_on = true
				player.forced_jump = true
				create_timer(args[0], true, false, true).timeout.connect(func():
					if is_instance_valid(player): player.forced_jump = false)
				create_timer(args[0] + 2.0, true, false, true).timeout.connect(func(): jet_on = false)
			return player != null
		"jet_report":
			var player = flight_player(f)
			var worst := 0.0
			var rise := 0.0
			if jet_track.size() > 1:
				var base: PackedFloat64Array = jet_track[0]
				var up := Vector3(base[0], base[1], base[2]).normalized()
				for i in range(1, jet_track.size()):
					worst = maxf(worst, dist64(jet_track[i], jet_track[i - 1]))
					var p: PackedFloat64Array = jet_track[i]
					rise = maxf(rise, (Vector3(p[0], p[1], p[2]) - Vector3(base[0], base[1], base[2])).dot(up))
			return {"max_step": worst, "rise": rise, "samples": jet_track.size(),
				"fuel": jet_min if player and player.jetpack else -1.0,
				"player": f.world.planet(player.global_position) if player else null}
		"jet_seen":
			var body = avatar_of(f, args[0]) if f else null
			var pack = body.get("jetpack") if body else null
			if not pack:
				return {"lit": false, "planet": null}
			return {"lit": bool(pack.remote_flags & 1) and pack.cones[0].visible, "flags": pack.remote_flags,
				"planet": f.world.planet(body.global_position)}
		"avatars":
			var list := []
			if f and f.net and f.net.avatars:
				for peer in f.net.avatars.avatars:
					if f.net.avatars.avatars[peer].frame.visible:
						list.append(peer)
			return list
		"hall_view":
			if hall() and hall().net:
				return {"avatars": hall().net.avatars.size()}
			return null
		"shift_watch":
			if not f or not y or not y.crates.has(args[0]):
				return null
			var crate = y.crates[args[0]]
			var still: PackedFloat64Array = f.world.planet(crate.global_position)
			var step: Vector3i = args[1]
			# The same move as launch.gd's floating origin shift.
			f.world.origin += step
			for node in f.get_children():
				if node is Node3D:
					node.position -= Vector3(step)
					node.reset_physics_interpolation()
			for node in f.site.get_children():
				if node is Node3D:
					node.position -= Vector3(step)
			f.camera_target -= Vector3(step)
			shift_probe = {"crate": crate, "still": still, "worst": 0.0, "frames": 0}
			return true
		"shift_result":
			return {"worst": shift_probe.get("worst", INF), "frames": shift_probe.get("frames", 0)}
		"contract":   # v20 station
			var desk = hall().contracts if hall() else null
			var info := {"status": Contracts.status(), "id": String(Contracts.current().get("id", "")),
				"accept_disabled": false, "decline_disabled": false, "refusal": Contracts.accept(&"supply_kettle")}
			if desk:
				if not desk.board:
					desk.build_window()
				desk.refresh_board()
				info.accept_disabled = desk.accept_button.disabled
				info.decline_disabled = desk.decline_button.disabled
			return info
		"station":   # v20 station
			if not f or not f.station:
				return null
			var st = f.station
			return {"goal": st.goal_line.text, "nav": st.nav_line.text, "pumping": st.pumping, "fill": st.fill,
				"bar": st.pump_bar.visible, "pump": st.pump_text.text, "completions": st.completions,
				"banner": st.banner.visible, "status": Contracts.status(), "logged": Contracts._own().log.size(),
				"fuel": f.rocket.fuel, "over": over_chip(f)}
		"ui":   # v22 far: plates on screen, Esc and F4 buttons
			if not f:
				return null
			var m := menus(f)
			return {"plates": big_plates(f), "pause": m.pause, "controls": m.controls, "over_chip": over_chip(f)}
		"exit_gap":   # v22 far: own Chubz vs the hatch it left
			if not f or not f.boarding.outside or not is_instance_valid(f.boarding.player):
				return null
			var hatch := hatch_planet(f, f.boarding.exit_uid)
			var me: PackedFloat64Array = f.world.planet(f.boarding.player.global_position)
			return {"gap": dist64(me, hatch), "player": me, "hatch": hatch, "remote": f.boarding.remote}
		"climb":   # v22 far: up the ladder and into the seat (async, see climb_note)
			if f:
				_climb_async(f, args[0])
			return f != null
		"climb_note":
			return climb_note
		"warp":   # v22 warp
			return warp_view(f) if f else null
		"hop_status":   # v22 far
			return String(f.pilot.get("status")) if f else null
		"quiet_flight":
			return f.launched and not f.boarding.outside and not f.boarding.label.visible and not f.boarding.label.text.contains("WASD")
		"walk_hint":
			var hint = f.boarding.label
			return hint.is_visible_in_tree() and hint.text.contains("WASD") and absf(hint.get_global_rect().end.y-hint.get_viewport_rect().size.y+18)<2
		"lounge_view":
			if not f or not f.cockpit.enable():
				return false
			var cabin = f.cockpit
			if not cabin.interior.scene_file_path.ends_with("lounge_interior.glb"):
				return false
			f.hud.toggle_panel(3)
			f.hud.set_panel(-1,true)
			var eye = cabin.local_eye()
			var forward = cabin.interior.global_basis.inverse() * -cabin.camera.global_basis.z
			cabin.disable()
			return {"clear_hud": f.hud.controls.visible and f.hud.controls.open and not f.boarding.label.visible, "eye": eye, "forward": forward}
		"cam_start":   # v22 far: cabin view on, every frame sampled (tools/jitter.gd)
			if not f or not f.cockpit.enable():
				return false
			Engine.max_fps = 144
			cam_rec = []
			cam_clock = 0.0
			cam_shifts = 0
			cam_origin = f.world.origin
			cam_ticks = Engine.get_physics_frames()
			cam_on = true
			return true
		"cam_report":
			cam_on = false
			var r := Jitter.stats(cam_rec, 50.0)   # the copy follows 10 Hz samples: centimetre bends
			r.game = cam_clock
			r.ticks = Engine.get_physics_frames() - cam_ticks
			r.shifts = cam_shifts
			r.kind = f.cockpit.kind if f else ""
			return r
		"seat":   # v21: ask the host for a seat (moves from the current one)
			if f and f.net:
				f.net.request_seat(args[0])
				return true
		"leave_rejoin":
			leaving = true
			rejoin_after = args[0]
			create_timer(.3, true, false, true).timeout.connect(session.leave.bind("Test: leaving for a moment."))
			return true
	return super.client_command(command, args)
