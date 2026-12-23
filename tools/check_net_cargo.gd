extends SceneTree
## v0.0.18 online cargo in the hangar: a guest picks a crate up, loads it into
## the G-01 bay with the beam, takes it back out and puts it down. The host
## decides; the guest mirrors crates and bay cells (scripts/cargo/cargo_net.gd).
## Run with tools/run_net_cargo_checks.sh (host + one client on 127.0.0.1).

const Probe := preload("net_probe.gd")

var failures := 0
var role := ""
var port := 7870
var probe: Node
var session: Node
var workshop: Node


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var value := func(flag: String, fallback: String) -> String:
		var i := args.find(flag)
		return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
	role = value.call("--role", "host")
	port = int(value.call("--port", "7870"))
	session = root.get_node("Session")
	workshop = root.get_node("Workshop")
	probe = Probe.new()
	probe.name = "NetProbe"
	root.add_child(probe)
	run.call_deferred()


func check(ok: bool, test: String) -> void:
	print("[%s] %s %s" % [role, "PASS" if ok else "FAIL", test])
	failures += int(not ok)


func until(condition: Callable, limit: float) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000)
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await process_frame
	return condition.call()


func hall() -> Node:
	return current_scene if current_scene and current_scene.scene_file_path == "res://scenes/hall.tscn" else null


func yard() -> Node:
	return hall().cargo if hall() else null


func run() -> void:
	if role == "host":
		await host_run()
	else:
		await client_run()
	print("[%s] Failures: %d" % [role, failures])
	quit(1 if failures else 0)


func ask(peer: int, command: String, args := [], limit := 10.0):
	var key := "%d:%s" % [peer, command]
	probe.replies.erase(key)
	probe.rpc_id(peer, "run", command, args)
	await until(func(): return probe.replies.has(key), limit)
	return probe.replies.get(key)


func cargo_row() -> Dictionary:
	for row in workshop.layout:
		if row.id == "cargo":
			return row
	return {}


func host_run() -> void:
	var y := 0.0
	workshop.layout = []
	for id in ["engine", "tank", "cargo", "capsule"]:
		var h: float = workshop.CATALOG[id].height
		workshop.layout.append(workshop.item(id, Vector3.UP * (y + h / 2)))
		y += h
	workshop.stages = 1
	session.nick = "Hosty"
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and yard() != null and yard().net != null, 20)
	check(yard() != null and yard().net != null, "Host hangar has CargoNet")
	await until(func(): return session.players.size() == 2, 60)
	var a := 0
	for peer in session.players:
		if peer != 1: a = peer
	await until(func(): return yard().net.ready_peers.has(a) and hall().net.avatars.has(a), 20)
	check(yard().net.ready_peers.has(a), "Guest's CargoNet said hello")
	await until(func(): return false, 1.0)
	var report = await ask(a, "report")
	check(report is Dictionary and report.crates == 0 and report.states > 0, "v21: no crate stack in the hangar, the guest agrees (%s)" % str(report))
	# The test brings an L and an S onto the floor of the cargo corner (host).
	var k: float = hall().K
	yard().spawn("L", Transform3D(Basis(), Vector3(22.8, Cargo.SIZE.L * k * .5 + .05, 17.5)))
	yard().spawn("S", Transform3D(Basis(), Vector3(24.4, Cargo.SIZE.S * k * .5 + .05, 17.5)))
	await until(func(): return false, 1.0)
	report = await ask(a, "report")
	check(report is Dictionary and report.crates == 2, "Guest mirrors the 2 crates the host put down (%s)" % str(report))
	var avatar: CharacterBody3D = hall().net.avatars[a]
	var crate: CargoCrate = null
	for id in yard().crates:
		if yard().crates[id].kind == "L": crate = yard().crates[id]
	avatar.global_position = Vector3(crate.global_position.x, .05, crate.global_position.z + 1.9)
	await until(func(): return false, .5)
	await ask(a, "take", [crate.net_id])
	var held := await until(func(): return crate.carrier == a and avatar.carry_slow < 1.0, 4)
	check(held and avatar.carry_slow == Cargo.SLOW.L, "Host gives the guest the crate, guest walks slower")
	report = await until(func(): return false, .4)
	report = await ask(a, "report")
	check(report is Dictionary and report.mine == "L", "Guest sees the crate in its own hands (%s)" % str(report))
	var bay: CargoBay = yard().bays()[0]
	var out := bay.forward().slide(Vector3.UP).normalized()
	var feet := bay.mouth_global(0) + out * 3.2
	feet.y = .05
	avatar.global_position = feet
	var shut := await until(func(): return bay.open > 0.0, 1.0)
	check(not shut, "v19: doors stay shut with the guest in front of them")
	await ask(a, "doors", [bay.uid()])
	var opened := await until(func(): return bay.open >= 1.0, 5)
	check(opened, "Guest's R opens the doors")
	report = await ask(a, "report")
	check(report is Dictionary and report.get("doors", 0) == 1, "Guest sees the bay open (%s)" % str(report))
	await until(func(): return false, .4)
	await ask(a, "load", [bay.uid(), 0])
	var loaded := await until(func(): return Cargo.contents(cargo_row()).has("L"), 4)
	check(loaded and yard().carried_by(a) == null, "Host loads the guest's crate into the bay")
	await until(func(): return false, .8)
	report = await ask(a, "report")
	check(report is Dictionary and report.cells.has("L") and report.mine == "" and report.beams >= 1 and report.crates == 1,
		"Guest sees the crate in the cell, its hands empty (%s)" % str(report))
	await ask(a, "unload", [bay.uid(), 0])
	var back := await until(func(): return yard().carried_by(a) != null and Cargo.contents(cargo_row()) == ["", ""], 4)
	check(back, "Guest takes the crate back out with the beam")
	await until(func(): return false, .8)
	report = await ask(a, "report")
	check(report is Dictionary and report.mine == "L" and report.cells == ["", ""], "Guest holds it again (%s)" % str(report))
	await ask(a, "drop")
	var dropped := await until(func(): return yard().carried_by(a) == null, 4)
	check(dropped, "Guest puts the crate down")
	await until(func(): return false, 1.5)
	report = await ask(a, "report")
	check(report is Dictionary and report.mine == "" and report.crates == 2, "Guest sees it on the floor (%s)" % str(report))
	session.leave("", false)


func client_run() -> void:
	check(session.join("127.0.0.1:%d" % port) == OK, "Joining 127.0.0.1:%d" % port)
	var inside := await until(func(): return hall() != null and yard() != null, 40)
	check(inside, "Guest is in the hangar")
	while session.online():
		await process_frame


func client_command(command: String, args: Array):
	var y := yard()
	if not y:
		return null
	match command:
		"report":
			var mine: CargoCrate = y.carried_by(session.me())
			var cells := ["", ""]
			for row in workshop.layout:
				if row.id == "cargo": cells = Cargo.contents(row)
			return {"crates": y.crates.size(), "states": y.net.states if y.net else -1, "mine": mine.kind if mine else "",
				"cells": cells, "beams": y.net.beams if y.net else -1, "doors": y.door_open.size()}
		"take", "load", "unload", "doors":
			y.request(command, args)
			return true
		"drop":
			var crate: CargoCrate = y.carried_by(session.me())
			if crate:
				var at: Transform3D = y.aim.free_spot(hall().player, crate)
				if at == Transform3D():
					at = y.hold_transform(hall().player, crate)
				y.request("drop", [y._pack(at), Vector3.ZERO, false])
			return crate != null
	return null
