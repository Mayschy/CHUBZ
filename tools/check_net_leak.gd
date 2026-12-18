extends SceneTree
## v0.0.15 co-op hangar leak check (client's 2nd hangar visit rendered ~5x the host's).
## Host + one client on 127.0.0.1: hangar -> host loads data/orbiter.json, goes to
## the pad, the client follows -> back to the hangar. Compares node / mesh counts
## of the client's hangar with the host's, before and after the flight.
##   godot --headless --path . --script res://tools/check_net_leak.gd -- --role host --port 7995
##   godot --headless --path . --script res://tools/check_net_leak.gd -- --role client --name Alfa --port 7995
## (start the host first, the client ~3 s later; or tools/run_net_leak.sh)

const Probe := preload("res://tools/net_probe.gd")

var failures := 0
var role := ""
var port := 7995
var probe: Node
var session: Node
var nav: Node
var workshop: Node


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var value := func(flag: String, fallback: String) -> String:
		var i := args.find(flag)
		return args[i+1] if i >= 0 and i+1 < args.size() else fallback
	role = value.call("--role", "host")
	port = int(value.call("--port", "7995"))
	session = root.get_node("Session")
	nav = root.get_node("Navigation")
	workshop = root.get_node("Workshop")
	probe = Probe.new()
	probe.name = "NetProbe"
	root.add_child(probe)
	run.call_deferred()


func check(ok: bool, test: String) -> void:
	print("[%s] %s %s" % [role, "PASS" if ok else "FAIL", test])
	if not ok:
		failures += 1


func finish() -> void:
	print("[%s] Failures: %d" % [role, failures])
	quit(1 if failures else 0)


func seconds(time: float) -> void:
	await create_timer(time, true, false, true).timeout


func until(condition: Callable, limit: float) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000)
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await process_frame
	return condition.call()


func scene_is(path: String) -> bool:
	return current_scene != null and current_scene.scene_file_path == path


func hall():
	return current_scene if scene_is("res://scenes/hall.tscn") else null


func run() -> void:
	if role == "host":
		await host_run()
	else:
		await client_run()


## Counts that track what the GPU gets: meshes in the tree, hangar parts, scenes under root.
func counts() -> Dictionary:
	var h = hall()
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	var visible := 0
	var by_owner := {}
	for mesh: MeshInstance3D in meshes:
		if mesh.is_visible_in_tree():
			visible += 1
		var top: Node = mesh
		while top.get_parent() and top.get_parent() != current_scene and top.get_parent() != root:
			top = top.get_parent()
		var key := String(top.name).rstrip("0123456789").trim_suffix("@").trim_suffix("_")
		by_owner[key] = by_owner.get(key, 0) + 1
	var avatars := 0
	if h and h.net:
		avatars = h.net.avatars.size()
	return {"scene": current_scene.scene_file_path if current_scene else "",
		"root_children": root.get_child_count(),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"meshes": meshes.size(), "visible_meshes": visible,
		"free_parts": h.free_parts.get_child_count() if h else -1,
		"rocket_children": h.rocket.get_child_count() if h else -1,
		"hall_children": h.get_child_count() if h else -1,
		"net_parts": h.net.parts.size() if h and h.net else -1,
		"avatars": avatars, "layout_rows": workshop.layout.size(),
		"render": render_state(),
		"by_owner": by_owner}


## What decides how much the GPU draws besides the node count.
func render_state() -> Dictionary:
	var h = hall()
	var views := []
	for v in root.find_children("*", "SubViewport", true, false):
		views.append("%s:%d" % ["mirror" if v.get_parent().has_method("_process") and v.get_parent().get("eye") != null else String(v.get_parent().name), v.render_target_update_mode])
	var cams := []
	for c: Camera3D in root.find_children("*", "Camera3D", true, false):
		if c.current:
			cams.append("%s/%s" % [c.get_parent().name, c.name])
	var shadow_lights := 0
	var lights := 0
	for l: Light3D in root.find_children("*", "Light3D", true, false):
		if l.is_visible_in_tree():
			lights += 1
			if l.shadow_enabled:
				shadow_lights += 1
	var mm := 0
	for m: MultiMeshInstance3D in root.find_children("*", "MultiMeshInstance3D", true, false):
		if m.multimesh and m.is_visible_in_tree():
			mm += m.multimesh.visible_instance_count if m.multimesh.visible_instance_count >= 0 else m.multimesh.instance_count
	var out := {"views": views, "cams": cams, "lights": lights, "shadow_lights": shadow_lights, "multimesh": mm,
		"dc": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)}
	if h:
		out["me"] = h.player.global_position
		out["cam"] = h.player.camera.global_position
		out["cam_current"] = h.player.camera.current
		out["player_visible"] = h.player.is_visible_in_tree()
		out["rocket_visible"] = h.rocket.is_visible_in_tree()
	return out


func show(label: String, c: Dictionary) -> void:
	var short := c.duplicate()
	short.erase("by_owner")
	print("[%s] %s %s" % [role, label, str(short)])
	var owners: Dictionary = c.by_owner
	var keys := owners.keys()
	keys.sort_custom(func(a, b): return owners[a] > owners[b])
	var top := []
	for k in keys.slice(0, 8):
		top.append("%s=%d" % [k, owners[k]])
	print("[%s]    meshes by top node: %s" % [role, ", ".join(top)])


# ---------------------------------------------------------------- host


func ask(peer: int, command: String, args := [], limit := 10.0):
	var key := "%d:%s" % [peer, command]
	probe.replies.erase(key)
	probe.rpc_id(peer, "run", command, args)
	await until(func(): return probe.replies.has(key), limit)
	return probe.replies.get(key)


func host_run() -> void:
	session.nick = "Hosty"
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 20)
	var joined := await until(func(): return session.players.size() == 2, 60)
	check(joined, "Client joined")
	if not joined:
		return finish()
	var peer := 0
	for p in session.players:
		if p != 1:
			peer = p
	await until(func(): return hall().net.ready_peers.has(peer), 20)
	await seconds(3)
	var c1 = await ask(peer, "counts")
	var h1 := counts()
	show("HOST   hangar #1", h1)
	if c1 is Dictionary:
		show("CLIENT hangar #1", c1)
	# bench.gd's hall_run reloads the hangar while everyone is in it (Navigation.go(HALL)).
	nav.go(nav.HALL)
	await until(func(): return hall() != null and hall().net != null, 20)
	await seconds(4)
	var n1 = await ask(peer, "net")
	await seconds(2)
	var n2 = await ask(peer, "net")
	print("[host] client after the host reloaded the hangar: %s -> %s" % [str(n1), str(n2)])
	check(n1 is Dictionary and n2 is Dictionary and n2.states > n1.states and not n2.disabled,
		"Host reloads the hangar: the client still gets state (%s -> %s)" % [str(n1.states if n1 is Dictionary else "?"), str(n2.states if n2 is Dictionary else "?")])
	check(hall().net.ready_peers.has(peer), "Host's new HallNet knows the client is ready")
	await seconds(1)
	c1 = await ask(peer, "counts")
	var h1r := counts()
	show("HOST   hangar #1 reloaded", h1r)
	if c1 is Dictionary:
		show("CLIENT hangar #1 reloaded", c1)
		check(c1.net_parts == h1r.free_parts and c1.free_parts == h1r.free_parts, "After the reload the client mirrors the host's free parts (%d / %d)" % [c1.free_parts, h1r.free_parts])
	# Big rocket, pad, back.
	check(workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json")), "Host loads data/orbiter.json")
	hall().assembly.rebuild(true)
	await seconds(1.5)
	var c1b = await ask(peer, "counts")
	var h1b := counts()
	show("HOST   hangar #1 orbiter", h1b)
	if c1b is Dictionary:
		show("CLIENT hangar #1 orbiter", c1b)
	nav.go(nav.PAD)
	var on_pad := false
	var end := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < end:
		var r = await ask(peer, "scene", [], 2.0)
		if r == nav.PAD:
			on_pad = true
			break
		await seconds(.5)
	check(on_pad, "Client follows to the pad")
	await seconds(5)
	nav.go(nav.HALL)
	await until(func(): return hall() != null and hall().net != null, 20)
	var back := false
	end = Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < end:
		var r = await ask(peer, "scene", [], 2.0)
		if r == nav.HALL:
			back = true
			break
		await seconds(.5)
	check(back, "Client follows back to the hangar")
	await until(func(): return hall().net.ready_peers.has(peer), 20)
	await seconds(4)
	var c2 = await ask(peer, "counts")
	var h2 := counts()
	show("HOST   hangar #2", h2)
	if not c2 is Dictionary:
		check(false, "Client answers in hangar #2")
		return finish()
	show("CLIENT hangar #2", c2)
	# The client sees the same hangar: free parts, rocket and meshes match the
	# host's (the client has one more remote Chubz: the host; the host has the client).
	check(c2.free_parts == h2.free_parts, "Free parts: client %d = host %d" % [c2.free_parts, h2.free_parts])
	check(c2.net_parts == h2.free_parts, "Client net parts %d = host free parts %d" % [c2.net_parts, h2.free_parts])
	check(c2.rocket_children == h2.rocket_children, "Rocket children: client %d = host %d" % [c2.rocket_children, h2.rocket_children])
	check(absi(c2.meshes - h2.meshes) <= 40, "Meshes: client %d ~ host %d" % [c2.meshes, h2.meshes])
	check(c2.meshes <= c1b.meshes + 40, "Client hangar #2 meshes %d ~ hangar #1 with orbiter %d" % [c2.meshes, c1b.meshes])
	# The hangar mirror (hall_mirror.gd) re-renders the whole hangar while it is
	# in view: at the spawn heading it must be off for the guest like for the host.
	check(c2.render.views == ["mirror:0"] and h2.render.views == ["mirror:0"], "Mirror idle at spawn: client %s, host %s" % [str(c2.render.views), str(h2.render.views)])
	check(c2.root_children == c1.root_children, "No scene stacked under root on the client (%d / %d)" % [c2.root_children, c1.root_children])
	session.leave("", false)
	finish()


# ---------------------------------------------------------------- client


func client_run() -> void:
	check(session.join("127.0.0.1:%d" % port) == OK, "Joining 127.0.0.1:%d" % port)
	await until(func(): return hall() != null and hall().net != null, 40)
	while session.online():
		await process_frame
	finish()


func client_command(command: String, _args: Array):
	match command:
		"counts":
			return counts()
		"scene":
			return current_scene.scene_file_path if current_scene else ""
		"net":
			var h = hall()
			if h == null or h.net == null:
				return {"states": -1, "disabled": true}
			return {"states": h.net.states_received, "disabled": not h.net.can_process(), "me": h.player.global_position}
	return null
