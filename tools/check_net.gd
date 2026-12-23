extends SceneTree
## v0.0.13 online checks with real ENet processes on 127.0.0.1.
## Started by tools/run_net_checks.sh / .ps1, one process per role:
##   godot --headless --path . --script res://tools/check_net.gd -- --role host --port 7790
##   ... --role client --name Alfa --port 7790   (two clients: Alfa, Bravo)
##   ... --role full --name Charlie              (4th player: must be refused)
##   ... --role oldver --name Delta --net-version 0.0.1
## Optional --net-lag <ms> on every process; the host then also measures jitter.

const Probe := preload("net_probe.gd")

var failures := 0
var role := ""
var port := 7790
var probe: Node
var walk_left := 0.0
var track: Array = []
var tracking := false
var session: Node
var nav: Node
var workshop: Node


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var value := func(flag: String, fallback: String) -> String:
		var i := args.find(flag)
		return args[i+1] if i >= 0 and i+1 < args.size() else fallback
	role = value.call("--role", "host")
	port = int(value.call("--port", "7790"))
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


## Waits for `condition` up to `limit` seconds; true when it came true.
func until(condition: Callable, limit: float) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000)
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await process_frame
	return condition.call()


## Untyped on purpose: naming HallSession here would compile hall.gd before
## the autoloads exist in --script mode.
func hall() -> Node:
	return current_scene if current_scene and current_scene.scene_file_path == "res://scenes/hall.tscn" else null


func run() -> void:
	match role:
		"host": await host_run()
		"client": await client_run()
		"full", "oldver": await refused_run()


# ---------------------------------------------------------------- host


func ask(peer: int, command: String, args := [], limit := 10.0):
	var key := "%d:%s" % [peer, command]
	probe.replies.erase(key)
	probe.rpc_id(peer, "run", command, args)
	await until(func(): return probe.replies.has(key), limit)
	return probe.replies.get(key)


func peer_named(text: String) -> int:
	for peer in session.players:
		if session.players[peer].name == text:
			return peer
	return 0


func host_run() -> void:
	session.nick = "Hosty"
	session._own_career = false     # whatever the profile says
	session.career = false
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 20)
	check(hall() != null and hall().net != null, "Host is in the hangar with HallNet")
	var joined := await until(func(): return session.players.size() == 3, 60)
	check(joined, "Two clients joined (players %d)" % session.players.size())
	var a := peer_named("Alfa")
	var b := peer_named("Bravo")
	check(a != 0 and b != 0, "Client names arrive: %s" % str(session.players.values().map(func(p): return p.name)))
	print("READY_FOR_EXTRA")
	var refused := await until(func(): return session.refused >= 2, 45)
	check(refused and session.players.size() == 3, "4th player and old version refused, lobby stays at 3 (refused %d)" % session.refused)
	if a == 0 or b == 0:
		return finish()
	var net = hall().net
	await until(func(): return net.avatars.size() == 2, 10)
	check(net.avatars.size() == 2, "Host sees two remote Chubz")
	if not net.avatars.has(a) or not net.avatars.has(b):
		return finish()
	# Two guests stand within reach. The idle peer used to overwrite Q/E.
	var guests: Array = net.avatars.keys()
	var saved := {}
	for peer in guests:
		saved[peer] = net.avatars[peer].position
		net.avatars[peer].position = hall().PANEL
		net.receive_input(peer, Vector2.RIGHT, true, true, 0, 0, float(peer == guests[0]))
	net._host_step(0.0)
	check(hall().crane_input == 1.0, "An idle guest at the panel does not cancel the other guest's crane input")
	for peer in guests:
		net.inputs[peer].time -= 1.0
	net._host_step(0.0)
	check(hall().crane_input == 0.0 and net.avatars[a].forced_move == Vector2.ZERO and not net.avatars[a].forced_jump,
		"Lost guest input expires for movement, jump and crane")
	for peer in guests:
		net.avatars[peer].position = saved[peer]
	await until(func(): return net.ready_peers.has(a) and net.ready_peers.has(b), 30)
	var report = await ask(a, "report")
	for i in 30:
		if not report is Dictionary or (report.has_layout and report.states > 0 and report.names.size() == 2):
			break
		await seconds(.1)
		report = await ask(a, "report")
	check(report is Dictionary and report.has_layout and report.states > 0, "Alfa got layout and state")
	if not report is Dictionary or not report.has_layout:
		return finish()
	check(report is Dictionary and report.names.has("Hosty") and report.names.has("Bravo") and not report.names.has("Alfa"), "Alfa sees name signs of others only: %s" % str(report.get("names") if report is Dictionary else ""))

	# --- positions: the host walks, a client walks
	var player: CharacterBody3D = hall().player
	player.forced_move = Vector2(0,-1)
	await seconds(1.2)
	player.forced_move = Vector2.ZERO
	await seconds(.8)
	report = await ask(a, "report")
	var seen: Vector3 = report.others.get(1, [Vector3.INF])[0]
	check(seen.distance_to(player.global_position) < .35, "Alfa sees the host where it stands (%.2f m off)" % seen.distance_to(player.global_position))
	var start: Vector3 = net.avatars[a].global_position
	await ask(a, "walk", [Vector2(0,-1), 1.5])
	await seconds(2.4)
	var moved: float = net.avatars[a].global_position.distance_to(start)
	check(moved > 3.0, "Alfa's input moves its Chubz on the host (%.1f m)" % moved)
	report = await ask(b, "report")
	seen = report.others.get(a, [Vector3.INF])[0]
	check(seen.distance_to(net.avatars[a].global_position) < .35, "Bravo sees Alfa in the same place (%.2f m off)" % seen.distance_to(net.avatars[a].global_position))

	# --- grabbing: client alone, then two clients, then the host joins in
	var heavy: RigidBody3D = null
	for body in hall().free_parts.get_children():
		if body.get_meta("id") == "heavy":
			heavy = body
			break
	check(heavy != null, "Found the heavy engine on the floor")
	var id: int = net._net_id(heavy)
	for peer in [a, b]:
		var at := heavy.global_position + Vector3(2.2 if peer == a else -2.2, 0, 1.5)
		net.avatars[peer].global_position = Vector3(at.x, .2, at.z)
		var to: Vector3 = heavy.global_position - net.avatars[peer].global_position
		await ask(peer, "face", [atan2(-to.x, -to.z), -.25])
	await seconds(.5)
	await ask(a, "grab", [id, Vector3(0, .5, 0)])
	await until(func(): return net.holds.has(a), 3)
	check(net.holds.has(a) and net.holds[a].body == heavy, "Host gives the engine to Alfa")
	var flat := func(v: Vector3) -> Vector2: return Vector2(v.x, v.z)
	var from: Vector2 = flat.call(heavy.global_position)
	await ask(a, "walk", [Vector2(0,1), 1.2])
	await seconds(1.6)
	var solo_move: float = flat.call(heavy.global_position).distance_to(from)
	check(solo_move > 1.0 and heavy.gravity_scale == 0.0, "Alfa drags the engine along (%.1f m)" % solo_move)
	report = await ask(a, "report")
	check(report.holding == id, "Alfa's game knows it holds the engine")
	# R: the toss plays on the host, the part lands turned and everyone sees it fly.
	var turn0: float = heavy.get_meta("turn")
	await ask(b, "watch_start")
	await ask(a, "turn")
	await until(func(): return net.holds[a].toss > 0, 2)
	await seconds(.15)
	var spinning: float = absf(heavy.get_child(0).rotation.y) + heavy.get_child(0).position.y
	check(net.holds[a].toss > 0 and spinning > .05, "Alfa's R tosses the engine on the host")
	await seconds(.8)
	check(heavy.get_meta("turn") == fposmod(turn0 + 1., 4.) and net.holds[a].toss == 0. and heavy.get_child(0).position == Vector3.ZERO,
		"The engine lands turned and back in Alfa's hands (turn %d)" % int(heavy.get_meta("turn")))
	var seen_toss = await ask(b, "watch_end", [a, id])
	check(seen_toss is Array and seen_toss[0] > .5 and seen_toss[1] > .05 and seen_toss[2] == int(heavy.get_meta("turn")),
		"Bravo sees the toss in the air and the new turn (%s)" % str(seen_toss))
	await ask(b, "grab", [id, Vector3(0, .5, 0)])
	await until(func(): return net.holds.has(b), 3)
	check(net.holds.has(a) and net.holds.has(b) and net.holds[b].body == heavy, "Two players hold the same engine")
	from = flat.call(heavy.global_position)
	await ask(a, "walk", [Vector2(0,1), 1.2])
	await seconds(1.6)
	var duo_move: float = flat.call(heavy.global_position).distance_to(from)
	print("  engine %.0f kg: dragged %.1f m alone, %.1f m while Bravo also holds it" % [heavy.mass, solo_move, duo_move])
	check(heavy.gravity_scale == 0.0 and duo_move > .3, "Both players pull the same engine (moved %.1f m)" % duo_move)
	report = await ask(b, "report")
	check(report.others.get(a, [0,0,0,-1])[3] == id, "Bravo sees Alfa's hands on the engine")
	# The host grabs too, then lets go: the part must stay with the clients.
	player.global_position = heavy.global_position + Vector3(0, -heavy.global_position.y + .2, 2.4)
	await physics_frame
	hall().begin_carry(heavy, heavy.global_position)
	await seconds(.4)
	hall().end_carry()
	await seconds(.2)
	check(is_instance_valid(heavy) and heavy.get_parent() == hall().free_parts and heavy.gravity_scale == 0.0, "Host letting go leaves the engine with the clients")
	await ask(a, "release")
	await seconds(.3)
	check(net.holds.has(b) and not net.holds.has(a) and heavy.gravity_scale == 0.0, "Alfa lets go, Bravo still carries it")
	await ask(b, "release")
	await seconds(.3)
	check(net.holds.is_empty() and (not is_instance_valid(heavy) or heavy.gravity_scale == 1.0), "Last release drops or attaches the engine")

	# --- v0.0.15: the guest sees the snap ghost of the part it carries; the host attaches
	var fin: RigidBody3D = null
	for body in hall().free_parts.get_children():
		if body.get_meta("id") == "fin" and body.get_parent() == hall().free_parts:
			fin = body
			break
	check(fin != null and hall().hanging, "A fin on the floor and a rocket on the hook")
	if fin:
		fin.global_position = Vector3(-6, 1.6, 13)   # from its shelf under the gallery
		await seconds(.8)
		var fin_id: int = net._net_id(fin)
		var stand := fin.global_position + Vector3(0, 0, 2.0)
		net.avatars[a].global_position = Vector3(stand.x, .2, stand.z)
		await ask(a, "face", [0.0, -.35])
		await seconds(.5)
		await ask(a, "grab", [fin_id, Vector3.ZERO])
		await until(func(): return net.holds.has(a), 3)
		check(net.holds.has(a) and net.holds[a].body == fin, "Alfa holds the fin")
		var layout_size: int = workshop.layout.size()
		for n in 20:
			report = await ask(a, "ghost")
			if report is Dictionary and report.holding == fin_id:
				break
			await seconds(.1)
		check(report is Dictionary and report.holding == fin_id and not report.visible,
			"Alfa knows it holds the fin; no ghost far from the rocket (%s)" % str(report.get("label") if report is Dictionary else report))
		# Lift the fin before crossing the hall.
		await ask(a, "face", [0.0, .9])
		net.holds[a].distance = 4.0
		await seconds(.8)
		net.avatars[a].global_position = Vector3(0, .2, 5.2)
		var near := await until(func(): return not hall().assembly.best_snap(fin).is_empty(), 4)
		await seconds(.5)
		check(near, "Host: the fin is near a free socket (%s)" % str(fin.global_position))
		report = await ask(a, "ghost")
		check(report is Dictionary and report.visible and report.snap and report.label.contains("ttach"),
			"Alfa sees the green ghost and the attach hint (%s)" % str(report.get("label") if report is Dictionary else report))
		await ask(a, "release")
		await until(func(): return workshop.layout.size() > layout_size, 3)
		check(workshop.layout.size() == layout_size + 1 and (not is_instance_valid(fin) or fin.get_parent() != hall().free_parts),
			"Host attaches the fin on Alfa's release (layout %d -> %d)" % [layout_size, workshop.layout.size()])
		await seconds(.8)
		report = await ask(a, "ghost")
		check(report is Dictionary and not report.visible and report.layout == workshop.encode(), "Alfa's ghost hides after release and its rocket has the fin")

	# --- v0.0.15: the guest orders a part at the parts terminal; the host dispatches it
	var counter: Vector3 = hall().orders.DESK + Vector3.BACK * 2.7
	net.avatars[a].global_position = Vector3(counter.x, .2, counter.z)
	await seconds(.6)
	var stock: int = hall().free_parts.get_child_count()
	var ordered = await ask(a, "order", ["ladder"])
	check(ordered is Dictionary and ordered.opened and ordered.sent == 1, "Alfa opens the parts terminal and sends an order (%s)" % str(ordered))
	await until(func(): return hall().free_parts.get_child_count() > stock, 4)
	var newest: Node = hall().free_parts.get_child(-1)
	check(hall().free_parts.get_child_count() == stock + 1 and newest.get_meta("id") == "ladder", "Host delivers Alfa's ladder through the chute (%d -> %d)" % [stock, hall().free_parts.get_child_count()])
	ordered = await ask(a, "order_state")
	check(ordered is Dictionary and ordered.reply == "" and not ordered.open, "Alfa gets the host's OK and the menu closes (%s)" % str(ordered))
	var tube = await ask(a, "tube")
	check(tube is Dictionary and tube.id == "ladder" and tube.t > 0, "Alfa's tube plays the same delivery (%s)" % str(tube))
	tube = await ask(b, "tube")
	check(tube is Dictionary and tube.id == "ladder", "Bravo's tube plays it too")
	await seconds(1.8)
	report = await ask(a, "report")
	check(report.free == hall().free_parts.get_child_count(), "Alfa mirrors the delivered part (%d / %d)" % [report.free, hall().free_parts.get_child_count()])
	report = await ask(b, "report")
	check(report.free == hall().free_parts.get_child_count(), "Bravo mirrors the delivered part too")
	tube = await ask(b, "tube")
	check(tube is Dictionary and tube.id == "" and tube.parts.has("ladder") and tube.parts.ladder.distance_to(newest.global_position) < .1,
		"Bravo's tube is idle again and the ladder rests where the host has it (%s)" % str(tube))
	# The ladder still lies on the pad: the host refuses and Alfa reads why.
	await ask(a, "order", ["tank"])
	await seconds(.8)
	ordered = await ask(a, "order_state")
	check(ordered is Dictionary and ordered.reply.contains("blocked") and ordered.open and ordered.status.contains("blocked")
		and hall().free_parts.get_child_count() == stock + 1, "Host refuses a blocked pad and Alfa sees the reason (%s)" % str(ordered))
	await ask(a, "close_menu")
	net.avatars[a].global_position = Vector3(0, .2, 12)
	# --- v0.0.38: a heavy part comes down slowly; guests see it in the air
	newest.global_position = Vector3(-15, 2, 12)
	newest.sleeping = false
	await seconds(.5)
	var shop = hall().orders
	check(shop.request("titan") == "" and shop.request("lamp") == "", "Host orders a Titan and queues a lamp")
	await until(func(): return shop.tube.t > 1.5, 4)
	var tall: RigidBody3D = hall().free_parts.get_child(-1)
	var titan_net: int = net._net_id(tall)
	report = await ask(b, "tube")
	check(report is Dictionary and report.id == "titan" and report.queue == ["lamp"] and report.parts.has("titan")
		and report.parts.titan.y > 3.5 and report.parts.titan.y < 16.0, "Bravo sees the Titan in the air and the queue (%s)" % str(report))
	await until(func(): return shop.tube.id == "" and shop.tube.waiting, 5)
	await seconds(.4)
	report = await ask(b, "tube")
	check(report is Dictionary and report.id == "" and report.parts.has("titan") and report.parts.titan.distance_to(tall.global_position) < .05
		and net.parts[titan_net] == tall, "It stands on the platform for Bravo too (%s)" % str(report))
	tall.global_position = Vector3(-15, 4, 5)
	await until(func(): return shop.queue.is_empty() and shop.tube.id == "" and not shop.tube.waiting, 6)
	report = await ask(b, "tube")
	check(report is Dictionary and report.parts.has("lamp") and report.queue == [], "The lamp follows once the platform is clear (%s)" % str(report))

	# --- emotions and layout
	await ask(a, "emote", [3])
	await seconds(.6)
	report = await ask(b, "report")
	check(net.avatars[a].emotion == 3 and report.others.get(a, [0,0,0,0,-1])[4] == 3, "Alfa's emotion shows on the host and for Bravo")
	hall().assembly.spawn_part("capsule", Vector3(0,0,8))
	await seconds(2.0)
	var host_free: int = hall().free_parts.get_child_count()
	report = await ask(a, "report")
	check(report.free == host_free, "Clients mirror the free parts (%d / %d)" % [report.free, host_free])
	var before: String = workshop.encode()
	hall().dismantle_all()
	await seconds(1.6)
	report = await ask(a, "report")
	check(workshop.encode() != before and report.layout == workshop.encode(), "Layout change reaches the clients")

	# --- traffic
	var enet := root.multiplayer.multiplayer_peer as ENetMultiplayerPeer
	enet.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	await ask(a, "traffic_start")
	var frames := 0
	var busy := 0.0
	player.forced_move = Vector2(1,0)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 5000:
		var f0 := Time.get_ticks_usec()
		await process_frame
		busy += (Time.get_ticks_usec() - f0) / 1000.0
		frames += 1
	player.forced_move = Vector2.ZERO
	var sent := enet.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	var up = await ask(a, "traffic_end")
	print("NET_TRAFFIC host->each client %.1f KB/s, client->host %.1f KB/s, host frames %.0f/s (headless, 3 players)" % [sent / 2.0 / 5.0 / 1024.0, float(up) / 1024.0, frames / 5.0])

	# --- smoothness while the host walks steadily (uses the --net-lag of the run)
	await ask(a, "track_start")
	player.forced_move = Vector2(0,1)
	await seconds(3.0)
	player.forced_move = Vector2.ZERO
	var jitter = await ask(a, "track_end")
	print("NET_JITTER lag %d ms: %s" % [session.lag_ms, str(jitter)])
	check(jitter is Dictionary and jitter.reversals == 0 and jitter.worst < 2.5, "Host walking looks smooth on Alfa (no back steps, worst step %.2fx median)" % (jitter.worst if jitter is Dictionary else -1.0))

	# --- a client leaves, then the host leaves
	await ask(b, "quit")
	var gone := await until(func(): return session.players.size() == 2 and not net.avatars.has(b), 10)
	check(gone, "Bravo leaving removes its Chubz, host keeps running")
	report = await ask(a, "report")
	check(report is Dictionary and not report.others.has(b), "Alfa no longer sees Bravo")
	await ask(a, "expect_host_exit")
	await seconds(.3)
	session.leave("", false)
	await seconds(1.0)
	finish()


# ---------------------------------------------------------------- client


func client_run() -> void:
	check(session.join("127.0.0.1:%d" % port) == OK, "Joining 127.0.0.1:%d" % port)
	var inside := await until(func(): return hall() != null and hall().net != null, 40)
	check(inside, "%s follows the host into the hangar" % session.nick)
	# Wait for the host to finish the scenario (or drop us).
	while session.online():
		await process_frame
	if expecting_exit:
		check(session.last_message == "The host left the game.", "Host leaving returns %s to the menu with a message (%s)" % [session.nick, session.last_message])
		await until(func(): return current_scene and current_scene.scene_file_path == nav.MENU, 5)
		check(current_scene and current_scene.scene_file_path == nav.MENU, "%s is back in the main menu" % session.nick)
	finish()


var expecting_exit := false
var traffic_from := 0


func client_command(command: String, args: Array):
	var h := hall()
	match command:
		"report":
			var others := {}
			var names := []
			if h and h.net:
				for peer in h.net.avatars:
					var body = h.net.avatars[peer]
					others[peer] = [body.global_position, 0, 0, body.grip.body.get_meta("net") if body.grip.pulling() else -1, body.emotion]
					names.append(h.net.tags[peer].text)
			return {"has_layout": h != null and h.net != null and h.net.have_layout,
				"states": h.net.states_received if h and h.net else 0, "others": others, "names": names,
				"holding": h.net.holding if h and h.net else -1, "free": h.free_parts.get_child_count() if h else -1,
				"layout": workshop.encode()}
		"walk":
			h.player.forced_move = args[0]
			create_timer(args[1]).timeout.connect(func(): h.player.forced_move = Vector2.ZERO)
		"face":
			h.player.rotation.y = args[0]
			h.player.look_x = args[1]
			h.player.head.rotation.x = args[1]
		"grab":
			h.net.send_act("grab", args)
		"release":
			h.net.send_act("release", [])
		"emote":
			h.net.send_act("emote", args)
		"traffic_start":
			(root.multiplayer.multiplayer_peer as ENetMultiplayerPeer).host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
			traffic_from = Time.get_ticks_msec()
		"traffic_end":
			var sent := (root.multiplayer.multiplayer_peer as ENetMultiplayerPeer).host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
			return sent / maxf((Time.get_ticks_msec() - traffic_from) / 1000.0, .001)
		"turn":
			h.net.send_act("turn", [])
		"watch_start":
			watch = [0.0, 0.0]
			watching = true
		"watch_end":
			watching = false
			var part = h.net.parts.get(int(args[1]))
			return [watch[0], watch[1], int(part.get_meta("turn")) if part else -1]
		"track_start":
			track = []
			tracking = true
		"track_end":
			tracking = false
			return _jitter()
		"quit":
			create_timer(.2).timeout.connect(func():
				session.leave("", false)
				finish())
		"expect_host_exit":
			expecting_exit = true
		"ghost":
			return {"visible": h.ghost.visible, "snap": not h.net.snap.is_empty(), "label": h.target_label.text,
				"holding": h.net.holding, "layout": workshop.encode()}
		"order":
			var press := InputEventKey.new()
			press.keycode = KEY_E
			press.pressed = true
			root.push_input(press)
			var opened: bool = h.orders.ui.visible
			h.orders.order(String(args[0]))
			return {"opened": opened, "sent": h.net.orders_sent}
		"order_state":
			return {"reply": h.net.order_reply, "open": h.orders.ui.visible, "status": h.orders.status.text if h.orders.status else ""}
		"tube":
			var near := {}
			for part in h.free_parts.get_children():
				if Vector2(part.global_position.x - h.orders.DROP.x, part.global_position.z - h.orders.DROP.z).length() < 4:
					near[part.get_meta("id")] = part.global_position
			return {"id": h.orders.tube.id, "t": h.orders.tube.t, "queue": h.orders.waiting_ids(), "parts": near}
		"close_menu":
			h.close_console()
	return true


var watch := [0.0, 0.0]
var watching := false


func _process(_delta: float) -> bool:
	if watching and hall() and hall().net:
		for peer in hall().net.avatars:
			var grip = hall().net.avatars[peer].grip
			watch[0] = maxf(watch[0], grip.toss_t)
			if grip.pulling():
				watch[1] = maxf(watch[1], absf(grip.body.get_child(0).rotation.y) + grip.body.get_child(0).position.y)
	if tracking and hall() and hall().net and hall().net.avatars.has(1):
		track.append(hall().net.avatars[1].global_position)
	return false


## Frame-to-frame steps of the host's Chubz while it walks straight at a steady pace.
func _jitter() -> Dictionary:
	var steps := []
	var reversals := 0
	var direction := Vector3.ZERO
	for i in range(1, track.size()):
		var step: Vector3 = track[i] - track[i-1]
		var flat := Vector2(step.x, step.z).length()
		if flat > .0005:
			if direction != Vector3.ZERO and step.dot(direction) < 0:
				reversals += 1
			direction = step
			steps.append(flat)
	if steps.size() < 10:
		return {"reversals": 0, "worst": 99.0, "frames": steps.size()}
	var middle := steps.slice(int(steps.size() * .2), int(steps.size() * .8))
	var sorted := middle.duplicate()
	sorted.sort()
	var median: float = sorted[sorted.size() / 2]
	return {"reversals": reversals, "worst": middle.max() / median, "frames": steps.size()}


# ---------------------------------------------------------------- refused players


func refused_run() -> void:
	check(session.join("127.0.0.1:%d" % port) == OK, "%s tries to join" % session.nick)
	await until(func(): return not session.online(), 20)
	var expected := "Version mismatch" if role == "oldver" else "full"
	check(session.last_message.contains(expected), "%s is refused with a clear text: %s" % [session.nick, session.last_message])
	check(current_scene == null or current_scene.scene_file_path != nav.HALL, "%s never enters the hangar" % session.nick)
	finish()
