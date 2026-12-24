extends SceneTree
## Agent D self-test for the online flight (v0.0.14): host + one client on
## 127.0.0.1. Not the official suite (agent E writes tools/check_net_flight.gd).
##   godot --headless --path . --script res://tools/check_net_flight_d.gd -- --role host --port 7840
##   godot --headless --path . --script res://tools/check_net_flight_d.gd -- --role client --port 7840
## Untyped on purpose: naming FlightSession here would compile launch.gd
## before the autoloads exist in --script mode.

const Probe := preload("net_probe.gd")
const PAD := "res://scenes/launch.tscn"
const HALL := "res://scenes/hall.tscn"

var failures := 0
var role := ""
var scenario := "orbiter"
var port := 7840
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
	port = int(value.call("--port", "7840"))
	scenario = value.call("--scenario", "orbiter")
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


func pad() -> Node:
	return current_scene if current_scene and current_scene.scene_file_path == PAD else null


func run() -> void:
	if role == "host" and scenario == "pod":
		await pod_run()
	elif role == "host":
		await host_run()
	else:
		await client_run()


func ask(peer: int, command: String, args := [], limit := 10.0):
	var key := "%d:%s" % [peer, command]
	probe.replies.erase(key)
	probe.rpc_id(peer, "run", command, args)
	await until(func(): return probe.replies.has(key), limit)
	return probe.replies.get(key)


## Client planet of body `id` against the host's trace at the time the client shows.
func compare(peer: int, id: int, label: String, limit := .5) -> void:
	var seen = await ask(peer, "where", [id])
	var net = pad().net
	if not seen is Array or seen[1].size() != 3:
		check(false, "%s: client has body %d (%s)" % [label, id, str(seen)])
		return
	var truth: PackedFloat64Array = net.traced(id, seen[0])
	if truth.size() != 3:
		check(false, "%s: host trace covers client time %.3f (clock %.3f)" % [label, seen[0], net.clock])
		return
	var p: PackedFloat64Array = seen[1]
	var off := Vector3(p[0]-truth[0], p[1]-truth[1], p[2]-truth[2]).length()
	var now: PackedFloat64Array = net.planet_of(id)
	var lag := Vector3(p[0]-now[0], p[1]-now[1], p[2]-now[2]).length() if now.size() == 3 else -1.0
	var speed: float = net.bodies[id].linear_velocity.length() if net.bodies.has(id) else 0.0
	check(off < limit, "%s: client body %d within %.2f m of the host at the shown time (%.3f m; behind now by %.1f m at %.0f m/s, delay %.3f s)" % [label, id, limit, off, lag, speed, net.clock - seen[0]])


func host_run() -> void:
	session.nick = "Hosty"
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return session.players.size() == 2, 40)
	check(session.players.size() == 2, "Client joined")
	var client := 0
	for peer in session.players:
		if peer != 1:
			client = peer
	check(workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json")) and workshop.valid(), "Orbiter layout")
	await seconds(.6)
	nav.go(PAD)
	await until(func(): return pad() != null and pad().net != null, 20)
	var f = pad()
	var net = f.net
	check(net != null, "Host pad has FlightNet")
	check(session.host_scene == "pad", "Host scene is pad")
	await until(func(): return net.ready_peers.has(client), 40)
	check(net.ready_peers.has(client), "Client pad is up (hello_flight)")
	var report = await ask(client, "report")
	check(report is Dictionary and report.scene == PAD and report.net, "Client loaded the launch pad with FlightNet")
	await until(func(): return report is Dictionary and report.states > 0, 1)
	report = await ask(client, "report")
	check(report.states > 0 and report.bodies == [1], "Client gets state, one body id 1 (%s)" % str(report.bodies))
	check(report.seats == net.seats and report.my_seat == -999, "Client has the seat map, no passenger pod -> spectator (%s)" % str(report.seats))
	check(not report.pilot and net.local_pilot(), "Host pilots, client does not")
	# --- liftoff
	net.trace_on = true
	f._manual_stage()
	check(not f.launched and f.ignite_wait.running(), "Host starts the engines, the clamps hold")
	await until(func(): return f.launched, 6)
	check(f.launched, "Host ignites")
	await seconds(1.0)
	await compare(client, 1, "After 1 s")
	report = await ask(client, "report")
	check(report.launched and report.stage == 1, "Client sees launched, stage 1 (%s %d)" % [report.launched, report.stage])
	await until(func(): return f.rocket.linear_velocity.length() > 100, 80)
	check(f.rocket.linear_velocity.length() > 100, "Ascent passes 100 m/s (%.0f m/s after %.1f s flight time, %d ms real)" % [f.rocket.linear_velocity.length(), f.duration, Time.get_ticks_msec()])
	await compare(client, 1, "Ascent")
	report = await ask(client, "report")
	check(absf(report.speed - f.telemetry.speed) < 15, "Client HUD speed follows the host (%.1f vs %.1f)" % [report.speed, f.telemetry.speed])
	# --- stage 1: booster split
	f._manual_stage()
	var ids: Array = net._live().map(func(b): return b.get_meta("net_id"))
	check(ids.size() == 2, "Host has two bodies after stage 1 (%s)" % str(ids))
	await seconds(1.0)
	report = await ask(client, "report")
	check(report.applied.has("split") and report.bodies.size() == 2, "Client split too (%s, %s)" % [str(report.applied), str(report.bodies)])
	var same := true
	for id in ids:
		same = same and id in report.bodies
	check(same and report.rocket == f.rocket.get_meta("net_id"), "Same body ids, same cockpit body (%s / rocket %d vs %d)" % [str(report.bodies), report.rocket, f.rocket.get_meta("net_id")])
	for id in ids:
		await compare(client, id, "After split")
	# --- stage 2 and 3 (chute armed)
	await seconds(1.5)
	f._manual_stage()
	await seconds(.5)
	f._manual_stage()
	f.rocket.recovery.toggle_arm()      # P: the chute is not on a stage any more
	check(f.rocket.recovery.chute_state == "Armed", "Host chute armed (%s)" % f.rocket.recovery.chute_state)
	f.throttle_command = 0
	await seconds(1.0)
	report = await ask(client, "report")
	check(report.bodies.size() == net._live().size(), "Client body count follows (%d vs %d)" % [report.bodies.size(), net._live().size()])
	check(report.chute == "Armed", "Client chute armed (%s)" % report.chute)
	for id in net._live().map(func(b): return b.get_meta("net_id")):
		await compare(client, id, "Stage 2")
	# --- a dropped stage hits the ground
	var crashed := await until(func(): return net.trace.size() > 0 and not net.bodies.has(2), 45)
	check(crashed, "Booster (id 2) shattered on the host")
	await seconds(.6)
	report = await ask(client, "report")
	check(report.applied.has("shatter") and not 2 in report.bodies and report.debris > 0, "Client got the shatter with debris (%s, debris %d)" % [str(report.applied), report.debris])
	# --- relaunch; the client takes the cockpit and flies
	var old_id: int = f.get_instance_id()
	f.relaunch()
	await until(func(): return pad() != null and pad().get_instance_id() != old_id and pad().net != null, 20)
	f = pad()
	net = f.net
	await until(func(): return net.ready_peers.has(client), 30)
	check(net.ready_peers.has(client), "Relaunch: the client reloaded the pad too")
	net._free(1, net.pilot_uid)
	net._grant(client, net.pilot_uid)
	await seconds(.5)
	report = await ask(client, "report")
	check(report.pilot and not net.local_pilot(), "Client holds the cockpit (%s)" % str(report.seats))
	await ask(client, "fly", [1.0, true])
	await until(func(): return f.launched, 7)
	check(f.launched, "Client pilot's Space ignites on the host")
	await until(func(): return f.ground.agl(f.rocket.position) > 3.5, 20)
	check(f.throttle_command > .9 and f.ground.agl(f.rocket.position) > 3.5, "Client throttle flies the host rocket (%.2f, %.1f m up, %.1f m/s)" % [f.throttle_command, f.ground.agl(f.rocket.position), f.rocket.linear_velocity.length()])
	await ask(client, "fly", [-1.0, false])
	await until(func(): return f.finished, 20)
	check(f.finished and not f.rocket.broken, "Touchdown on the host (%s)" % f.mission.outcome)
	await seconds(.6)
	report = await ask(client, "report")
	check(report.applied.has("finish") and report.outcome == f.mission.outcome and report.outcome.ends_with("LANDING"), "Client gets the mission result (%s)" % report.outcome)
	await ask(client, "fly", [1.0, false])
	await until(func(): return f.ground.agl(f.rocket.position) > 30, 30)
	check(f.ground.agl(f.rocket.position) > 30, "Client pilot takes off again after the touchdown cut the throttle (%.1f m)" % f.ground.agl(f.rocket.position))
	await ask(client, "fly", [-1.0, false])
	await until(func(): return f.rocket.broken, 30)
	check(f.rocket.broken, "Rocket fell back and broke on the host")
	await seconds(.8)
	report = await ask(client, "report")
	check(report.broken and report.outcome == "VEHICLE LOST", "Client sees the vehicle lost (%s, %s)" % [report.broken, report.outcome])
	print("[host] state packet %d bytes" % net.bytes_state)
	# --- back to the hangar
	nav.go(HALL)
	for i in 10:
		await seconds(1.0)
		report = await ask(client, "report")
		if report is Dictionary and report.scene == HALL: break
	check(report is Dictionary and report.scene == HALL, "Client follows the host back to the hangar (%s)" % str(report.get("scene") if report is Dictionary else report))
	session.leave("", false)
	finish()


func client_run() -> void:
	session.nick = "Cliento"
	check(session.join("127.0.0.1:%d" % port) == OK, "Joining 127.0.0.1:%d" % port)
	while session.online() or Time.get_ticks_msec() < 8000:
		await process_frame
	finish()


func client_command(command: String, args: Array):
	var f = pad()
	match command:
		"report":
			var result := {"scene": current_scene.scene_file_path if current_scene else "", "net": f != null and f.net != null}
			if f and f.net:
				result.merge(f.net.report())
				result.chute = f.rocket.recovery.chute_state
			return result
		"where":
			if not f or not f.net:
				return []
			return [f.net.shown, f.net.planet_of(int(args[0]))]
		"seat":
			return [f.boarding.seat, f.boarding.seat_uid, f.boarding.outside, f.net.local_pilot(), f.flight_hud.banner.visible, f.boarding.taken]
		"exit":
			f.boarding.disembark()
			return f.boarding.outside
		"board":
			f.net.request_seat(int(args[0]))
			return true
		"gesture":
			pad().social.request("move",args[0])
			return true
		"key":
			return f.net.key(int(args[0]))
		"crew":
			return f.flight_hud.crew_panel.get("list") if f.flight_hud.crew_panel.get("list") != null else []
		"fly":
			f.net.test_input = {"throttle": float(args[0]), "steering": Vector3.ZERO}
			if args[1]:
				f.net.key(KEY_SPACE)
			return true
	return null


## Host + client with a crew pod: seats, passenger, exit, cockpit change.
func pod_run() -> void:
	session.nick = "Hosty"
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return session.players.size() == 2, 40)
	var client := 0
	for peer in session.players:
		if peer != 1:
			client = peer
	var pod_h: float = workshop.CATALOG.passenger.height
	var cap_h: float = workshop.CATALOG.capsule.height
	workshop.layout = [workshop.item("engine",Vector3(0,.5,0)),workshop.item("tank",Vector3(0,1.9,0)),
		workshop.item("passenger",Vector3(0,2.8+pod_h/2,0)),workshop.item("capsule",Vector3(0,2.8+pod_h+cap_h/2,0))]
	check(workshop.valid(), "Pod layout valid")
	await seconds(.6)
	nav.go(PAD)
	await until(func(): return pad() != null and pad().net != null, 20)
	var f = pad()
	var net = f.net
	await until(func(): return net.ready_peers.has(client), 40)
	var pod := -1
	for seat in net.seat_list:
		if seat.kind == "passenger":
			pod = seat.uid
	check(net.seat_list.size() == 2 and pod >= 0, "Seats: pilot + pod (%s)" % str(net.seat_list))
	check(net.seats.get(pod) == client and net.seats.get(net.pilot_uid) == 1, "Host pilot, client in the pod (%s)" % str(net.seats))
	await seconds(.5)
	var seat = await ask(client, "seat")
	check(seat[0] == "passenger" and seat[1] == pod and not seat[2] and not seat[3] and not seat[4], "Client boarding: passenger, no banner (%s)" % str(seat))
	check(seat[5].has(net.pilot_uid) and not seat[5].has(pod), "Client taken = the host's cockpit (%s)" % str(seat[5]))
	check(f.boarding.taken.has(pod), "Host taken = the client's pod")
	var crew = await ask(client, "crew")
	print("[host] client crew list: %s" % str(crew))
	await ask(client, "key", [KEY_SPACE])
	await seconds(.5)
	check(not f.launched and not f.ignite_wait.running(), "Passenger Space does nothing")
	await ask(client, "gesture", [3])
	await seconds(.3)
	check(f.social.moves.get(client,[0])[0] == 3, "Passenger emote reaches the host (%s)" % str(net.emotions))
	# On the pad (before launch): the client leaves the pod, then wants the cockpit.
	# (Exiting after a hop is avoided here: see the report, a host Chubz placed
	# beside the hull can break the rocket.)
	var out = await ask(client, "exit")
	check(out, "Client passenger leaves the pod after touchdown")
	await until(func(): return f.net.outside_of.get(client, false), 4)
	await seconds(.6)
	check(not net.seats.has(pod), "Host freed the pod (%s)" % str(net.seats))
	check(f.net.outside_of.get(client, false), "Host gets the client's outside pose")
	var shown = f.net.avatars.body(client) if f.net.avatars else null
	check(shown != null and shown.get_parent().visible, "Host shows the client's Chubz outside")
	await ask(client, "board", [net.pilot_uid])
	await seconds(.5)
	seat = await ask(client, "seat")
	check(seat[2] and net.seats.get(net.pilot_uid) == 1, "Cockpit taken: client stays outside (%s)" % str(seat))
	f.boarding.disembark()
	await seconds(.5)
	check(f.boarding.outside and not net.seats.has(net.pilot_uid), "Host leaves the cockpit (%s)" % str(net.seats))
	await ask(client, "board", [net.pilot_uid])
	await seconds(.6)
	seat = await ask(client, "seat")
	check(seat[0] == "pilot" and not seat[2] and seat[3] and net.seats.get(net.pilot_uid) == client, "Client boards the empty cockpit and pilots (%s)" % str(seat))
	await ask(client, "fly", [1.0, true])
	await until(func(): return f.ground.agl(f.rocket.position) > 3, 20)
	check(f.ground.agl(f.rocket.position) > 3 and f.boarding.outside, "Client pilot lifts off while the host watches outside (%.1f m, cmd %.2f, thr %.2f, input %s, fuel %.0f, freeze %s, broken %s)" % [f.ground.agl(f.rocket.position), f.throttle_command, f.rocket.throttle, str(net.pilot_input()), f.rocket.fuel, f.rocket.freeze, f.rocket.broken])
	await ask(client, "fly", [-1.0, false])
	session.leave("", false)
	finish()
