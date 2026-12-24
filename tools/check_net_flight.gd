extends SceneTree
## v0.0.14 online co-op flight checks with real ENet processes on 127.0.0.1.
## Started by tools/run_net_flight_checks.sh / .ps1, one process per role:
##   godot --headless --path . --script res://tools/check_net_flight.gd -- --role host --port 7850 --players 2
##   ... --role client --name Alfa --port 7850            (and Bravo for --players 3)
## Scenarios (V014_CONTRACT.md, section E):
##   1 crew pod layout: everybody follows to the pad, host pilot, clients passengers, crew panel
##   2 ascent: clients see the rocket where the host has it (planet coordinates, < 1 m)
##   3 passengers have no controls (Space / Ctrl / A), M map is local
##   4 emote 3 from Alfa reaches the host's crew panel
##   5 landing, both walk outside, avatar positions, pilot seat change, client pilot lifts off
##   6 no crew pod: clients are spectators with the banner and still see the rocket
##   7 host leaves mid-flight: clients return to the menu with a message
##   1b (v0.0.15) one shared pad lift: seen while seated, host and Alfa drive it
##      with Q/E, both see the same deck height, riders are carried
## An API that has not landed yet prints "[role] SKIP ..." instead of crashing.
## Never name autoloads or class_names here (compiles game scripts before autoloads exist).

const Probe := preload("net_probe.gd")
const FLIGHT_NET := "res://scripts/net/flight_net.gd"
const MATCH_M := 1.0         # client copy vs host trajectory, metres
const AVATAR_M := .5
const WATCHDOG_S := 280.0

var failures := 0
var passes := 0
var skips := 0
var role := ""
var port := 7850
var players_wanted := 2
var probe: Node
var session: Node
var nav: Node
var workshop: Node
var done := false

# host: rocket history [unix_s, x, y, z (planet, float64), altitude, speed]
var history: Array = []
var recording := false
# client: rocket samples [unix_s, x, y, z, telemetry altitude]
var samples: Array = []
var sampling := false
var last_sample := 0.0
var expecting_exit := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var value := func(flag: String, fallback: String) -> String:
		var i := args.find(flag)
		return args[i+1] if i >= 0 and i+1 < args.size() else fallback
	role = value.call("--role", "host")
	port = int(value.call("--port", "7850"))
	players_wanted = clampi(int(value.call("--players", "2")), 2, 3)
	session = root.get_node("Session")
	nav = root.get_node("Navigation")
	workshop = root.get_node("Workshop")
	probe = Probe.new()
	probe.name = "NetProbe"
	root.add_child(probe)
	var late := LateSampler.new()
	late.name = "NetFlightSampler"
	late.tick = sample_rocket
	root.add_child(late)
	create_timer(WATCHDOG_S, true, false, true).timeout.connect(func():
		if not done:
			check(false, "Watchdog: scenario did not finish in %.0f s" % WATCHDOG_S)
			finish())
	run.call_deferred()


func check(ok: bool, test: String) -> bool:
	print("[%s] %s %s" % [role, "PASS" if ok else "FAIL", test])
	if ok:
		passes += 1
	else:
		failures += 1
	return ok


func skip(test: String, why: String) -> void:
	skips += 1
	print("[%s] SKIP %s (%s)" % [role, test, why])


func finish() -> void:
	if done:
		return
	done = true
	print("[%s] Failures: %d  Passes: %d  Skips: %d" % [role, failures, passes, skips])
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


func now() -> float:
	return Time.get_unix_time_from_system()


func hall() -> Node:
	return current_scene if current_scene and current_scene.scene_file_path == nav.HALL else null


## The launch scene (FlightSession), untyped on purpose.
func flight() -> Node:
	return current_scene if current_scene and current_scene.scene_file_path == nav.PAD else null


func run() -> void:
	match role:
		"host": await host_run()
		"client": await client_run()


# ---------------------------------------------------------------- generic API probes


func has_api(object, member: String) -> bool:
	return object != null and is_instance_valid(object) and (object.has_method(member) or member in object)


func script_is(node: Node, file: String) -> bool:
	var s = node.get_script()
	return s != null and String(s.resource_path).ends_with(file)


func seat_of(f) -> Variant:
	return f.boarding.get("seat") if f and "seat" in f.boarding else null


## Crew list as the HUD knows it: [{"peer","name","seat","emotion",...}] or null if not found.
func crew_entries(f) -> Variant:
	if f == null:
		return null
	var candidates := [f.flight_hud]
	if f.flight_hud.get("crew_panel") is Object:
		candidates.append(f.flight_hud.crew_panel)
	for node in f.find_children("*", "", true, false):
		if script_is(node, "crew_panel.gd"):
			candidates.append(node)
	for node in candidates:
		for property in node.get_property_list():
			if not property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				continue
			var v = node.get(property.name)
			if v is Array and not v.is_empty() and v.all(func(e): return e is Dictionary and e.has("peer")):
				return v
			if v is Dictionary and not v.is_empty() and v.values().all(func(e): return e is Dictionary and (e.has("emotion") or e.has("seat"))):
				var list := []
				for peer in v:
					var e: Dictionary = v[peer].duplicate()
					e.peer = int(e.get("peer", peer))
					list.append(e)
				return list
	return null


## Emotion shown for `peer`: from the crew list, else -1. `joy` true when a
## portrait other than the local one plays the manual JOY (emote 3).
func remote_joy(f) -> bool:
	for node in f.find_children("*", "", true, false):
		if node != f.portrait and script_is(node, "pip_cam.gd") and String(node.get("manual")) == "JOY":
			return true
	return false


## Portraits on screen: crew_panel.faces holds the other players, the local
## player keeps flight.portrait. -1 when no crew panel API is found.
func crew_count(f) -> int:
	if f == null:
		return -1
	var panel = f.flight_hud.get("crew_panel")
	if panel is Object and "faces" in panel:
		return panel.faces.size()+1
	var crew = crew_entries(f)
	return crew.size() if crew is Array else -1


func crew_emotion(f, peer: int) -> int:
	var crew = crew_entries(f)
	if crew is Array:
		for e in crew:
			if int(e.peer) == peer:
				return int(e.get("emotion", -1))
	return -1


## Visible spectator banner text, or "".
func banner_text(f) -> String:
	if f == null:
		return ""
	for node in f.find_children("*", "", true, false):
		if (node is Label or node is RichTextLabel) and node.is_visible_in_tree():
			var t := String(node.text).to_lower()
			if "passenger module" in t or "watching the flight" in t:
				return node.text
	return ""


## Remote Chubz of `peer` drawn by FlightAvatars (scripts/net/flight_avatars.gd), or null.
func avatar_of(f, peer: int) -> Node3D:
	if f == null:
		return null
	for node in f.find_children("*", "", true, false):
		if not script_is(node, "flight_avatars.gd"):
			continue
		for property in node.get_property_list():
			if not property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				continue
			var v = node.get(property.name)
			if v is Dictionary and v.has(peer) and v[peer] is Node3D and is_instance_valid(v[peer]):
				return v[peer]
		if node.has_method("body"):
			return node.body(peer)
	return null


func dist64(a, b) -> float:
	if a == null or b == null or a.size() < 3 or b.size() < 3:
		return INF
	var dx: float = a[0]-b[0]
	var dy: float = a[1]-b[1]
	var dz: float = a[2]-b[2]
	return sqrt(dx*dx+dy*dy+dz*dz)


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func hold_key(code: Key, time: float) -> void:
	key(code, true)
	create_timer(time, true, false, true).timeout.connect(key.bind(code, false))


## Puts the local outside Chubz beside a hatch (torso at hatch height, just
## outside the hull), frozen for a moment, and taps F like a player would.
func board_at(f, kind: String, which := 0) -> String:
	var b = f.boarding
	if not has_api(b, "hatches") or not b.outside or b.player == null:
		return "no hatches() or not outside"
	var list := []
	for h in b.hatches():
		if String(h.kind) == kind:
			list.append(h)
	if list.is_empty():
		return "no %s hatch in %s" % [kind, str(b.hatches())]
	var chosen: Dictionary = list[mini(which, list.size()-1)]
	var hatch: Vector3 = chosen.position
	var player: CharacterBody3D = b.player
	var up: Vector3 = f.world.up(hatch)
	var axis: Vector3 = f.rocket.global_position
	var rel: Vector3 = (hatch-axis).slide(up)
	var dir: Vector3 = rel.normalized() if rel.length() > .1 else f.rocket.global_basis.x.slide(up).normalized()
	var torso: Vector3 = axis + up*(hatch-axis).dot(up) + dir*(maxf(rel.length(), float(chosen.get("radius", .69))) + .45)
	player.set_physics_process(false)
	player.global_position = torso - up*.43
	player.velocity = Vector3.ZERO
	await physics_frame
	await process_frame
	var near = b.near_seat() if has_api(b, "near_seat") else {}
	key(KEY_F, true)
	for i in 3:
		await process_frame
	key(KEY_F, false)
	await physics_frame
	if is_instance_valid(player):
		player.set_physics_process(true)
	return "near_seat %s" % ("{}" if near is Dictionary and near.is_empty() else str(near.get("kind", near)) if near is Dictionary else str(near))


# ---------------------------------------------------------------- host


func ask(peer: int, command: String, args := [], limit := 10.0):
	var key_name := "%d:%s" % [peer, command]
	probe.replies.erase(key_name)
	probe.rpc_id(peer, "run", command, args)
	await until(func(): return probe.replies.has(key_name), limit)
	return probe.replies.get(key_name)


func ask_all(peers: Array, command: String, args := []) -> Dictionary:
	var result := {}
	for peer in peers:
		result[peer] = await ask(peer, command, args)
	return result


func peer_named(text: String) -> int:
	for peer in session.players:
		if session.players[peer].name == text:
			return peer
	return 0


func passenger_part() -> bool:
	return workshop.CATALOG.has("passenger")


## engine / tank / `pods` crew pods / capsule, stacked like the default design.
func design(pods: int) -> void:
	var rows := []
	var y := 0.0
	var ids := ["engine", "tank"]
	for i in pods:
		ids.append("passenger")
	ids.append("capsule")
	for id in ids:
		var h: float = workshop.CATALOG[id].height
		rows.append(workshop.item(id, Vector3.UP*(y+h/2)))
		y += h
	workshop.layout = rows
	workshop.stages = 1


func _physics_process(_delta: float) -> bool:
	if recording:
		var f = flight()
		if f and is_instance_valid(f.rocket):
			var p: PackedFloat64Array = f.world.planet(f.rocket.global_position)
			history.append([now(), p[0], p[1], p[2], f.rocket.altitude(), f.rocket.linear_velocity.length()])
	return false


## Host rocket position (planet) at unix time t, linear between physics samples.
func host_at(t: float) -> Array:
	if history.is_empty() or t < history[0][0] or t > history[-1][0]:
		return []
	var lo := 0
	var hi := history.size()-1
	while hi-lo > 1:
		var mid := (lo+hi) >> 1
		if history[mid][0] <= t:
			lo = mid
		else:
			hi = mid
	var a: Array = history[lo]
	var b: Array = history[hi]
	var w: float = 0.0 if b[0] == a[0] else (t-a[0])/(b[0]-a[0])
	var out := []
	for i in range(1, 6):
		out.append(lerpf(a[i], b[i], w))
	return out


## Best constant delay (0..400 ms) between the host's history and the client's
## samples. Errors are the 95th percentile over the samples (one late frame on a
## busy test machine must not decide); max is printed too. Returns {delay_ms,
## error, max, error_100, alt_error (telemetry, own best delay), speed, count}.
func fit(client: Array, min_speed: float) -> Dictionary:
	var used := []
	var speed := 0.0
	for s in client:
		var h := host_at(s[0]-.1)
		if not h.is_empty() and h[4] >= min_speed:
			used.append(s)
			speed = maxf(speed, h[4])
	var best := {"delay_ms": -1, "error": INF, "max": INF, "error_100": INF, "alt_error": INF, "speed": speed, "count": used.size()}
	if used.size() < 10:
		return best
	for d in range(0, 405, 5):
		var errors := []
		var alts := []
		for s in used:
			var h := host_at(s[0]-d/1000.0)
			if h.is_empty():
				continue        # before the host's recorded history: skip this sample only
			errors.append(dist64([s[1], s[2], s[3]], h))
			alts.append(absf(s[4]-h[3]))
		if errors.size() < maxi(10, int(used.size() * .8)):
			continue
		var worst := p95(errors)
		if d == 100:
			best.error_100 = worst
		if worst < best.error:
			best.error = worst
			best.max = errors.max()
			best.delay_ms = d
		best.alt_error = minf(best.alt_error, p95(alts))
	return best


func p95(values: Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[mini(sorted.size()-1, int(sorted.size()*.95))]


# Accelerate the two test processes, keeping 20 physics steps/game second.
func trial_speed(speed: int) -> void:
	Engine.time_scale = speed
	Engine.physics_ticks_per_second = 60 if speed==1 else 20*speed
	Engine.max_physics_steps_per_frame = maxi(8,speed*3)


func host_run() -> void:
	session.nick = "Hosty"
	var pods := players_wanted-1 if passenger_part() else 0
	if "--drogue" in OS.get_cmdline_user_args():
		workshop.example()
		for row in workshop.layout.duplicate():
			if row.id=="capsule":
				workshop.layout.append(workshop.item("drogue",row.pos+Vector3.RIGHT*.85))
		check(workshop.valid(),"Side drogue on capsule")
	elif "--side-chute" in OS.get_cmdline_user_args():
		workshop.example()
		for row in workshop.layout.duplicate():
			if row.id=="capsule":
				for t in [0.,2.]: workshop.layout.append(workshop.item("side_chute",row.pos+Vector3.RIGHT.rotated(Vector3.UP,t*PI/2)*.93,t))
		check(workshop.valid(),"Two side parachutes and one on the nose")
	elif "--kryos" in OS.get_cmdline_user_args():
		check(workshop.decode(FileAccess.get_file_as_string("res://data/kryos_express.json")) and workshop.valid(),"Kryos Express valid")
	elif players_wanted==3 and "--eva" in OS.get_cmdline_user_args():
		check(workshop.decode(FileAccess.get_file_as_string("res://data/polar.json")) and workshop.valid(),"Polar Express with a shared lounge")
	elif passenger_part():
		if "--eva-guest" in OS.get_cmdline_user_args(): pods += 1      # a pod for the host, who does not fly
		design(pods)
		check(workshop.valid(), "Layout engine/tank/%d crew pod(s)/capsule is valid" % pods)
	else:
		skip("Crew pod layout", "Workshop.CATALOG has no \"passenger\" yet")
	check(session.host(port) == OK, "Host opens UDP %d" % port)
	session.start()
	await until(func(): return hall() != null and hall().net != null, 20)
	check(hall() != null, "Host is in the hangar")
	var joined := await until(func(): return session.players.size() == players_wanted, 60)
	check(joined, "%d client(s) joined (players %d)" % [players_wanted-1, session.players.size()])
	var clients := []
	for name in ["Alfa", "Bravo"].slice(0, players_wanted-1):
		var peer := peer_named(name)
		if peer:
			clients.append(peer)
	if clients.size() != players_wanted-1:
		check(false, "Client names arrive: %s" % str(session.players.values().map(func(p): return p.name)))
		return finish()
	var a: int = clients[0]
	var layout: String = workshop.encode()
	var synced := false
	var end := Time.get_ticks_msec()+10000
	while Time.get_ticks_msec() < end and not synced:
		synced = true
		for peer in clients:
			var r = await ask(peer, "layout")
			synced = synced and r == layout
		if not synced:
			await seconds(.5)
	check(synced, "Clients have the host's design before launch")

	if "--social" in OS.get_cmdline_user_args():
		var s=hall().social
		await seconds(1.)
		s.request("slot",1)
		await ask(a,"social",["slot",1])
		await seconds(.6)
		check(s.body(a).equipped==1 and s.body(a).prop.visible,"Host sees guest wrench")
		check(await ask(a,"gear",[1])==1,"Guest sees host wrench")
		await ask(a,"social",["move",5])
		await seconds(.4)
		check(s.body(a).action==5,"Host sees wave")
		var guest=s.body(a)
		guest.global_position=s.TABLE+Vector3(-.7,.1,1.)
		await seconds(.6)
		await ask(a,"social",["take",0])
		await seconds(.5)
		check(guest.equipped==4 and not s.props[0].visible,"Guest takes telescope")
		guest.global_position=s.TABLE+Vector3(.7,.1,1.)
		await seconds(.6)
		await ask(a,"social",["take",0])
		await seconds(.5)
		check(guest.equipped==5 and not s.props[3].visible,"Guest takes horn")
		hall().player.position=Vector3(0,0,17)
		guest.global_position=Vector3(0,.1,15.48)
		await seconds(.4)
		s.request("move",11)
		await seconds(.3)
		check(guest.action==11 and hall().player.action==11,"High five pair")
		await seconds(.45)
		s.request("move",10)
		await seconds(.4)
		check(guest.position.z<15.2,"Host pushes guest")
	if not ResourceLoader.exists(FLIGHT_NET):
		skip("Scenarios 1-6 (online flight)", "%s not present yet" % FLIGHT_NET)
		await host_leaves(clients, "hangar, flight net missing")
		return finish()

	# ---- 1. to the pad together
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 10)
	var f = flight()
	if not check(f != null, "Host is on the launch pad"):
		return finish()
	var followed := false
	var states := {}
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec()-t0 < 20000:
		states = await ask_all(clients, "fstate")
		if states.values().all(func(s): return s is Dictionary and s.get("flight", false)):
			break
		await seconds(.5)
	followed = states.values().all(func(s): return s is Dictionary and s.get("flight", false))
	check(followed, "Clients follow into the launch scene (%s)" % str(states.values().map(func(s): return s.get("scene") if s is Dictionary else s)))
	if not followed:
		await host_leaves(clients, "clients not in flight")
		return finish()
	check(f.get("net") != null, "Host flight has FlightSession.net")
	if "--side-chute" in OS.get_cmdline_user_args():
		f.launched=true
		f.rocket.position.y=900
		f.rocket.freeze=false
		f.rocket.linear_velocity=Vector3.DOWN*60
		f.rocket.recovery.arm()
		await seconds(4.5)
		var seen=await ask(a,"power")
		check(seen[5]>.9 and seen[6]==3 and seen[7]>3.,"Guest sees three canopies over their packs "+str(seen))
		f.rocket.recovery.cut()
		await seconds(3.5)
		seen=await ask(a,"power")
		check(seen[5]==0 and seen[6]==0,"Guest sees them cut "+str(seen))
		await host_leaves(clients,"side chute")
		return finish()
	if "--drogue" in OS.get_cmdline_user_args():
		f.launched=true
		f.rocket.position.y=8200
		f.rocket.freeze=false
		f.rocket.linear_velocity=Vector3.DOWN*300
		f.rocket.recovery.arm()
		await seconds(2.4)
		var reading=await ask(a,"power")
		check(reading[3]>.8 and reading[4]==1,"Guest sees P-3 "+str(reading))
		await seconds(7.)
		reading=await ask(a,"power")
		check(reading[3]==0 and reading[5]>.9,"Guest sees handoff to P-7 "+str(reading))
		await host_leaves(clients,"drogue")
		return finish()
	if "--social" in OS.get_cmdline_user_args():
		await seconds(1.)
		check(f.social.held(a)==5,"Carry horn into Horizon")
		await ask(a,"social",["move",6])
		await seconds(.5)
		check(f.flight_hud.crew_panel.portrait(a).action==6,"Guest salutes in seat")
		if clients.size()==2:
			var second:int=clients[1]
			await ask(second,"tap",[KEY_I])
			await seconds(.8)
			check(await ask(second,"seatmate_item")==5,"Opposite passenger sees horn")
			await ask(a,"social",["move",11])
			await seconds(.45)
			check(f.flight_hud.crew_panel.portrait(a).action==11 and f.flight_hud.crew_panel.portrait(second).action==11,"High five in Horizon")
			await ask(second,"social",["move",10])
			await seconds(.35)
			check(f.flight_hud.crew_panel.portrait(second).action!=10,"No push in seats")
			await host_leaves(clients,"social")
			return finish()
	if "--roundtrip" in OS.get_cmdline_user_args():
		f.rocket.bus.toggle()
		await seconds(3.1)
		var reading=await ask(a,"power")
		check(reading[0]>400 and reading[1]>.99 and reading[2]==2,"Guest sees both solar wings "+str(reading))
		f.rocket.bus.toggle()
		await ask(a,"tap",[KEY_I])
		await seconds(.8)
		var loaded = await ask(a,"cabin_test")
		check(loaded[0],"Horizon enabled before launch "+str(loaded))
		await ask(a,"trial_speed",[32])
		trial_speed(32)
		f.pilot.toggle(f)
		var visited := false
		var previous := ""
		while f.duration<8000 and not f.rocket.broken:
			await physics_frame
			if previous!=f.pilot.mode:
				previous = f.pilot.mode
				print("MET ",f.duration," ",previous," h ",f.rocket.altitude()," fuel ",f.rocket.fuel)
				if previous=="Kryos transfer" and "--walk" in OS.get_cmdline_user_args():
					trial_speed(1)
					await ask(a,"trial_speed",[1])
					await ask(a,"tap",[KEY_U])
					await seconds(.6)
					check(f.cabin.walkers.has(a) and f.warp.blocker(2)!="","Guest unstraps and blocks warp")
					if f.cabin.walkers.has(a):
						var start_pos:Vector3=f.cabin.walkers[a].body.position
						await ask(a,"walk_input",[true])
						await seconds(.76)
						await ask(a,"walk_input",[false])
						var moved:float=start_pos.distance_to(f.cabin.walkers[a].body.position)
						check(moved>.18 and await ask(a,"walking"),"Guest walks in local frame "+str(moved))
						await ask(a,"tap",[KEY_U])
						await seconds(.5)
						check(f.cabin.walkers.is_empty() and not await ask(a,"walking"),"Guest straps in")
					await ask(a,"trial_speed",[32])
					trial_speed(32)
				if previous=="Kryos orbit":
					await seconds(.45)
					var ref = await ask(a,"reference")
					var bus=await ask(a,"power")
					check(absf(bus[0]-f.rocket.bus.charge)<3. and bus[1]>.99,"Guest receives charge after separation "+str(bus))
					check(ref[0] and ref[1]==2 and ref[5]=="Kryos orbit","Guest in Kryos orbit after separation "+str(ref))
					visited = true
			if f.finished:
				trial_speed(1)
				await ask(a,"trial_speed",[1])
				await seconds(2.)
				var ref = await ask(a,"reference")
				check(f.success and ref[3] and ref[0]==f.world.icy and ref[2]==f.landings,"Shared landing "+str(ref))
				if not f.world.icy or not f.success: break
				check(f.boarding.can_exit(),"Crew may disembark on Kryos")
				var exit_result = await ask(a,"ice_exit")
				check(exit_result[0],"Guest leaves cabin "+str(exit_result))
				await seconds(1.3)
				if "--social" in OS.get_cmdline_user_args():
					await ask(a,"social",["slot",2])
					await ask(a,"social",["use",0])
					await seconds(.6)
					check(f.social.markers.size()>0,"Guest plants flag on Kryos")
					await ask(a,"social",["slot",3])
					await ask(a,"social",["use",0])
					await seconds(.65)
					check(f.social.held(a)==3,"Guest packs snow")
					await ask(a,"social",["use",0])
					await seconds(.38)
					check(f.social.held(a)==0,"Guest throws snow")
				var outside = await ask(a,"ice_walk")
				check(f.net.anyone_outside() and outside,"Passenger standing on Kryos")
				await seconds(5.)
				var boarded = await ask(a,"ice_seat")
				check(boarded and not f.net.anyone_outside(),"Passenger back inside Horizon")
				if not boarded or f.net.anyone_outside(): break
				if exit_result[0]:
					await ask(a,"tap",[KEY_I])
					await seconds(.6)
				f.pilot.toggle(f)
				await ask(a,"trial_speed",[32])
				trial_speed(32)
		trial_speed(1)
		check(visited and f.success and f.landings==2 and f.can_return_home(),"Round trip to the spaceport")
		var passenger = await ask(a,"cabin_test")
		check(passenger[0] and passenger[1]<.005,"Cabin stays aligned during transfer "+str(passenger))
		await host_leaves(clients,"Kryos")
		return finish()
	# v0.0.25: optional suborbital EVA (two processes): out on the way up,
	# reentry clock on both machines, winch at 30 s, seated at 10 s.
	if "--eva-sub" in OS.get_cmdline_user_args():
		var r = f.rocket
		var eva = f.boarding.eva
		f.launched = true
		r.position = Vector3.UP*80000
		r.on_ground = false
		r.freeze = false
		r.linear_velocity = Vector3.UP*300
		r.reset_physics_interpolation()
		await seconds(1.)
		var left: float = eva.reentry_time(f.boarding)
		check(left>60 and left<INF,"Suborbital, reentry in %.0f s" % left)
		var seat: int = f.net.my_seat_of(a)
		# The guest's copy must show the climb before the hold counts.
		var ready := false
		for i in 40:
			var st = await ask(a,"eva_status")
			ready = st is Array and st.size()>6 and st[6][0]=="ok"
			if ready: break
			await seconds(.25)
		check(ready,"Guest may leave the pod on the way up")
		probe.rpc_id(a,"run","hold",[KEY_F,.88])
		await seconds(2.)
		var out = await ask(a,"eva_status")
		check(out[0] and f.net.eva_crew.has(a),"Guest out on a suborbital hop "+str(out))
		check("REENTRY IN" in str(out[4]),"Guest HUD: "+str(out[4]).get_slice("\n",0))
		check("CREW OUTSIDE   REENTRY IN" in f.boarding.label.text and f.boarding.label.visible,"Seated host HUD: "+f.boarding.label.text)
		await ask(a,"tap",[KEY_E])
		await seconds(.25)
		await ask(a,"hold",[KEY_S,1.0])
		await seconds(1.5)
		out = await ask(a,"eva_status")
		check(out[0] and not out[1],"Guest drifting off the rail")
		var winch := await until(func(): return eva.reentry_time(f.boarding)<eva.WINCH_AT-1.0, 120)
		out = await ask(a,"eva_status")
		check(winch and out[0] and (out[5] or out[1]),"Winch pulls the guest in under 30 s (%.0f s): %s" % [eva.reentry_time(f.boarding), str(out)])
		var down := await until(func(): return not f.net.eva_crew.has(a), 30)
		await seconds(1.)
		out = await ask(a,"eva_status")
		var t_left: float = eva.reentry_time(f.boarding)
		check(down and t_left>3.0 and t_left<=eva.BOARD_AT+1.0,"Host ends the EVA before reentry (%.1f s left)" % t_left)
		check(not out[0] and out[3]==seat,"Guest back in the original seat "+str(out))
		check(not f.eva_busy(),"Controls back for the pilot")
		await host_leaves(clients,"suborbital EVA")
		return finish()
	if "--eva-all" in OS.get_cmdline_user_args():
		await everybody_out(f,clients)
		await host_leaves(clients,"everybody out")
		return finish()
	if "--eva-guest" in OS.get_cmdline_user_args():
		await guest_pilot_out(f,a)
		if clients.size()>1: await host_leaves(clients.slice(1),"guest pilot")
		else: session.leave("",false)
		return finish()
	# Optional two- or three-process orbital EVA scenario.
	if "--eva" in OS.get_cmdline_user_args():
		var r = f.rocket
		f.launched = true
		r.position = Vector3.UP*100000
		r.on_ground = false
		r.freeze = false
		r.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+100000))
		r.reset_physics_interpolation()
		await seconds(2.)
		check(f.boarding.can_exit(),"The pilot may go too: "+str(f.boarding.exit_state()))
		await ask(a,"tap",[KEY_I])
		await seconds(1.)
		var cabin = await ask(a,"cabin_test")
		check(cabin[0] and cabin[1]<.005,"Guest interior aligned at orbital speed "+str(cabin))
		await ask(a,"tap",[KEY_I])
		await seconds(.45)
		var reserved := {}
		for peer in clients:
			reserved[peer] = f.net.my_seat_of(peer)
		if clients.size()==2:
			check((reserved[a] ^ reserved[clients[1]])==(1<<32),"Opposite seats of one lounge")
		# Dispatch both holds in one frame, without waiting for either reply.
		for peer in clients:
			probe.rpc_id(peer,"run","hold",[KEY_F,.88])
		await seconds(2.)
		check(f.eva_busy() and f.net.eva_crew==reserved,"Both seats reserved during EVA")
		var before: int = f.stage
		f._ignite()
		check(f.stage==before,"Stage inhibited")
		for peer in clients:
			var outside = await ask(peer,"eva_status")
			check(outside[0] and outside[1] and outside[2]==clients.size()-1 and outside[7]<4,"Guest gripping, other tethers visible "+str(outside))
		await ask_all(clients,"tap",[KEY_E])
		await seconds(.25)
		await ask_all(clients,"hold",[KEY_S,1.0])
		await seconds(2.)
		var normals := []
		for peer in clients:
			var avatar = f.net.avatars.avatars.get(peer,{})
			if check(avatar.has("rail"),"Guest tether on host"):
				normals.append(avatar.rail.basis.z)
				var gap: float = avatar.cable.length
				check(gap>1.0 and gap<=45.0,"Guest drifts in rocket frame %.2f m" % gap)
		if normals.size()==2:
			check(normals[0].dot(normals[1])<-.999,"Independent tethers on opposite sides")
		key(KEY_R,true)
		key(KEY_R,false)
		await seconds(3.)
		for peer in clients:
			var back = await ask(peer,"eva_status")
			check(back[0] and back[1],"Pilot winch recovers guest")
		var remaining := clients.size()
		for peer in clients:
			await ask(peer,"tap",[KEY_F])
			await seconds(1.)
			remaining -= 1
			var seated = await ask(peer,"eva_status")
			check(not seated[0] and seated[3]==reserved[peer],"Returned to original seat")
			check(f.eva_busy()==(remaining>0) and f.net.eva_crew.size()==remaining,"Interlock with %d outside" % remaining)
			if remaining:
				var other = await ask(clients[1],"eva_status")
				check(other[0] and other[1] and other[2]==0,"Second guest remains on rail alone")
		await host_leaves(clients,"EVA")
		return finish()

	await seconds(1.0)
	states = await ask_all(clients, "fstate")
	var sa: Dictionary = states[a]
	if seat_of(f) == null:
		skip("Seats: host pilot, clients passengers", "boarding.seat missing")
	else:
		check(seat_of(f) == "pilot", "Host sits in the pilot seat (seat %s)" % str(seat_of(f)))
		if pods > 0:
			var uids := {}
			for peer in clients:
				uids[states[peer].get("seat_uid")] = true
			check(clients.all(func(p): return states[p].get("seat") == "passenger") and uids.size() == clients.size() and not uids.has(null),
				"Clients sit in crew pods (seats %s, uids %s)" % [str(clients.map(func(p): return states[p].get("seat"))), str(uids.keys())])
		else:
			skip("Clients in passenger seats", "no crew pod part")
	if crew_count(f) < 0 and not has_api(f.flight_hud, "set_crew"):
		skip("Crew panel lists everybody", "flight_hud.set_crew missing")
	else:
		await until(func(): return crew_count(f) == players_wanted, 5)
		check(crew_count(f) == players_wanted, "Host crew panel shows %d portraits (%d)" % [players_wanted, crew_count(f)])
		sa = await ask(a, "fstate")
		check(sa.get("crew_count") == players_wanted, "Alfa crew panel shows %d portraits (%s)" % [players_wanted, str(sa.get("crew_count"))])

	# ---- 1b. shared pad lift (v0.0.15)
	if not has_api(f.boarding, "shared_lift"):
		skip("Shared pad lift", "boarding.shared_lift missing")
	else:
		await lift_checks(f, a)
		sa = await ask(a, "fstate")

	# ---- 3a. passenger Space must not ignite
	var passenger: bool = sa.get("seat") == "passenger"
	if passenger:
		await ask(a, "tap", [KEY_SPACE])
		await seconds(1.0)
		sa = await ask(a, "fstate")
		check(not f.launched and not f.ignite_wait.running() and not sa.get("launched", true), "Alfa's Space as passenger does not ignite (host %s, Alfa %s)" % [f.launched, sa.get("launched")])
	else:
		skip("Passenger Space does nothing", "Alfa is not a passenger")

	# ---- 2. ascent: clients see the rocket where the host has it
	var pad: PackedFloat64Array = f.world.planet(f.rocket.global_position)
	history.clear()
	recording = true
	await ask_all(clients, "track_start")
	f._ignite()
	await until(func(): return f.launched, 2)
	check(f.launched, "Host ignites")
	var steady := true
	var ignored := true
	var t_ign := Time.get_ticks_msec()
	await until(func(): return Time.get_ticks_msec()-t_ign > 4000, 5)
	# ---- 3b. passenger Ctrl / A during the climb
	if passenger:
		await ask(a, "hold", [KEY_CTRL, 1.5])
		await ask(a, "hold", [KEY_A, 1.5])
		var t_hold := Time.get_ticks_msec()
		while Time.get_ticks_msec()-t_hold < 1600:
			ignored = ignored and f.throttle_command > .99 and f.rocket.steering.is_zero_approx()
			await physics_frame
		check(ignored, "Alfa's Ctrl / A as passenger do not change the host's throttle or steering")
	# Heavier 3-player stacks (two crew pods) need ~12 s to pass 50 m/s.
	await until(func(): return Time.get_ticks_msec()-t_ign > 10500 and f.rocket.linear_velocity.length() > 55, 16)
	var top_speed: float = f.rocket.linear_velocity.length()
	var tracks := await ask_all(clients, "track_end")
	recording = false
	for peer in clients:
		var who: String = session.players[peer].name
		var track = tracks[peer]
		if not track is Array or track.size() < 10:
			check(false, "%s sampled the rocket during the climb (%s)" % [who, str(track).left(80)])
			continue
		var r := fit(track, 50.0)
		if r.count < 10:
			r = fit(track, 0.0)
			print("  %s: host never passed 50 m/s (top %.1f m/s), compared the whole climb" % [who, top_speed])
		print("  %s rocket fit: best delay %d ms, p95 error %.3f m (max %.3f, at 100 ms %.3f m), telemetry alt %.3f m, speed %.0f m/s, %d samples" %
			[who, r.delay_ms, r.error, r.max, r.error_100, r.alt_error, r.speed, r.count])
		check(r.error < MATCH_M and r.delay_ms <= 250, "%s sees the rocket on the host's path (< %.0f m, delay %d ms, %.2f m)" % [who, MATCH_M, r.delay_ms, r.error])
		check(r.alt_error < MATCH_M, "%s telemetry altitude matches the host (%.2f m)" % [who, r.alt_error])

	# ---- 3c. M map is local
	if passenger:
		await ask(a, "tap", [KEY_M])
		await seconds(.6)
		sa = await ask(a, "fstate")
		check(sa.get("chart") == true and not f.chart.visible, "Alfa's M opens the map only on Alfa")
		await ask(a, "tap", [KEY_M])
		await seconds(.4)
		sa = await ask(a, "fstate")
		check(sa.get("chart") == false, "Alfa's M closes the map again")
	else:
		skip("Passenger map", "Alfa is not a passenger")

	# ---- 4. emote 3 from Alfa
	await ask(a,"social",["move",3])
	var seen := await until(func(): return crew_emotion(f, a) == 3 or remote_joy(f), 3)
	if not seen and crew_entries(f) == null and not has_api(f.flight_hud, "emote"):
		skip("Alfa's emote on the host crew panel", "flight_hud.emote / crew list missing")
	else:
		check(seen, "Alfa's emote 3 shows on the host's crew panel (emotion %d, joy portrait %s)" % [crew_emotion(f, a), remote_joy(f)])

	# ---- 5. landing near the pad, everybody walks
	await land(f, pad)
	var landed := await until(func(): return f.rocket.on_ground and f.boarding.can_exit(), 20)
	check(landed, "Rocket lands and settles on the host (on_ground %s)" % f.rocket.on_ground)
	await seconds(1.0)
	f.boarding.disembark()
	check(f.boarding.outside, "Host leaves the capsule")
	await ask(a, "hold", [KEY_F, 1.2])
	await seconds(1.6)
	sa = await ask(a, "fstate")
	check(sa.get("outside", false), "Alfa leaves the crew pod with hold F (exit state on Alfa: %s)" % str(sa.get("exit")))
	if not sa.get("outside", false):
		await ask(a, "disembark")
		await seconds(.5)
		sa = await ask(a, "fstate")
		print("  Alfa: hold F did not exit, test calls boarding.disembark() directly -> outside %s" % sa.get("outside"))
	if sa.get("outside", false):
		await ask(a, "walk", [Vector2(0, -1), 1.5])
		await seconds(2.8)
		sa = await ask(a, "fstate")
		var body := avatar_of(f, a)
		if body == null and not ResourceLoader.exists("res://scripts/net/flight_avatars.gd"):
			skip("Host sees Alfa walking", "flight_avatars.gd missing")
		else:
			var off := dist64(f.world.planet(body.global_position), sa.get("player")) if body else INF
			check(off < AVATAR_M, "Host sees Alfa's Chubz where Alfa stands (%.2f m off, walked from the hatch)" % off)
			# v18 jetpack: Alfa holds Space, the host sees the flame on Alfa's Chubz.
			var pack: Node = body.get("jetpack") if body else null
			if pack == null:
				skip("Host sees Alfa's jetpack flame", "no jetpack on the avatar")
			else:
				await ask(a, "hold", [KEY_SPACE, 1.2])
				var lit := await until(func(): return pack.remote_flags & 1 and pack.cones[0].visible, 2.0)
				check(lit, "Host sees Alfa's jetpack flame (flags %d)" % pack.remote_flags)
				var out := await until(func(): return pack.remote_flags & 1 == 0, 3.0)
				check(out, "Alfa's jetpack flame goes out after Space is released")
				await seconds(1.5)

	# ---- 5b. pilot seat change
	if not has_api(f.boarding, "hatches") or not has_api(f.boarding, "enter_seat"):
		skip("Pilot seat change", "boarding.hatches / enter_seat missing")
	elif not sa.get("outside", false):
		skip("Pilot seat change", "Alfa is not outside")
	else:
		await ask(a, "board", ["pilot"])
		await seconds(2.0)
		sa = await ask(a, "fstate")
		check(sa.get("seat") == "pilot" and not sa.get("outside", true), "Alfa boards the empty capsule as pilot (seat %s, %s)" % [sa.get("seat"), sa.get("board_note")])
		var note := ""
		if sa.get("seat") == "pilot":
			note = await board_at(f, "pilot")
			await seconds(1.0)
			check(f.boarding.outside and seat_of(f) != "pilot", "Host is refused at the occupied capsule (%s, seat %s)" % [note, seat_of(f)])
		else:
			skip("Host is refused at the occupied capsule", "Alfa did not become pilot")
		if pods > 0:
			for i in pods:
				note = await board_at(f, "passenger", i)
				if await until(func(): return seat_of(f) == "passenger", 1.5):
					break
			check(seat_of(f) == "passenger" and not f.boarding.outside, "Host boards a crew pod (%s, seat %s)" % [note, seat_of(f)])
		else:
			skip("Host boards a crew pod", "no crew pod")
		if sa.get("seat") == "pilot":
			f.rocket.fuel = maxf(f.rocket.fuel, f.rocket.stack.fuel_capacity*.5)
			var base: float = f.rocket.altitude()
			await ask(a, "hold", [KEY_SHIFT, 4.0])
			var lifted := await until(func(): return f.rocket.altitude() > base+3, 9)
			check(lifted, "Alfa as pilot throttles up and the rocket lifts on the host (+%.1f m, throttle %.2f)" % [f.rocket.altitude()-base, f.rocket.throttle])
		else:
			skip("Client pilot lift-off", "Alfa did not become pilot")

	# ---- 6. no crew pod: spectators
	nav.open(nav.HALL)   # v0.0.31: go() refuses a ride home in flight
	await until(func(): return hall() != null and hall().net != null, 10)
	design(0)
	if hall():
		hall().rebuild(true)
	layout = workshop.encode()
	await seconds(2.0)
	var r_layout = await ask(a, "layout")
	check(r_layout == layout, "Back in the hangar, Alfa gets the design without crew pod")
	nav.go(nav.PAD)
	await until(func(): return flight() != null, 10)
	f = flight()
	if not check(f != null, "Host is on the pad again"):
		return finish()
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec()-t0 < 20000:
		states = await ask_all(clients, "fstate")
		if states.values().all(func(s): return s is Dictionary and s.get("flight", false)):
			break
		await seconds(.5)
	await seconds(1.5)
	states = await ask_all(clients, "fstate")
	for peer in clients:
		var s = states[peer]
		var who: String = session.players[peer].name
		if not s is Dictionary or not s.get("flight", false):
			check(false, "%s follows to the pad again" % who)
			continue
		if s.get("seat") == null:
			skip("%s is a spectator" % who, "boarding.seat missing")
		else:
			check(s.get("seat") == "", "%s is a spectator without a crew pod (seat \"%s\")" % [who, s.get("seat")])
		if s.get("banner", "") == "" and not has_api(f.flight_hud, "spectator"):
			skip("%s sees the spectator banner" % who, "flight_hud.spectator missing")
		else:
			check(s.get("banner", "") != "", "%s sees the spectator banner (%s)" % [who, s.get("banner")])
	history.clear()
	recording = true
	await ask_all(clients, "track_start")
	f._ignite()
	await seconds(5.0)
	tracks = await ask_all(clients, "track_end")
	recording = false
	for peer in clients:
		var track = tracks[peer]
		var who: String = session.players[peer].name
		var r := fit(track if track is Array else [], 0.0)
		print("  %s spectator fit: delay %d ms, p95 error %.3f m (max %.3f), %d samples" % [who, r.delay_ms, r.error, r.max, r.count])
		check(r.error < MATCH_M, "%s as spectator still sees the rocket follow (%.2f m)" % [who, r.error])

	# ---- 7. host leaves mid-flight
	await host_leaves(clients, "mid-flight")
	finish()


## Shared pad lift on this machine: exists, deck height, the local Chubz's
## height above the deck (rider) and its local y, lift states received.
func lift_info(f) -> Dictionary:
	var b = f.boarding
	var d := {"exists": b.rig != null and is_instance_valid(b.rig), "shared": b.shared_lift, "deck": b.deck_height,
		"shown": b.rig != null and is_instance_valid(b.rig) and b.rig.visible and b.lift.collision_layer != 0,
		"outside": b.outside, "rider": INF, "player_y": 0.0, "seat": b.seat,
		"states": f.net.lift_states if f.get("net") != null else 0}
	if d.exists and b.outside and b.player and not b.remote:
		d.rider = b.rig.to_local(b.player.position).y-b.deck_height
		d.player_y = b.player.position.y
	return d


func lift_checks(f, a: int) -> void:
	var la = await ask(a, "lift")
	# v22: the deck heights ride on the 20 Hz state; right after the pad loads
	# Alfa may not have one yet (the old "0 lift states" flake). Wait up to 3 s.
	var t0 := Time.get_ticks_msec()
	while la is Dictionary and la.states == 0 and Time.get_ticks_msec() - t0 < 3000:
		await seconds(.2)
		la = await ask(a, "lift")
	var lh := lift_info(f)
	if not la is Dictionary:
		check(false, "Alfa answers lift info (%s)" % str(la))
		return
	check(lh.shared and la.shared and lh.exists and la.exists and not lh.outside and not la.outside,
		"One pad lift exists on host and Alfa while both are still seated (host %s, Alfa %s)" % [lh.exists, la.exists])
	check(not lh.shown and not la.shown, "v19: with everybody seated the lift is hidden and has no collisions (host %s, Alfa %s)" % [lh.shown, la.shown])
	check(absf(lh.deck-la.deck) < .05 and la.states > 0, "Alfa's deck follows the host (%.2f / %.2f m, %d lift states)" % [lh.deck, la.deck, la.states])
	var seat_a: String = la.seat
	f.boarding.disembark()
	await ask(a, "disembark")
	await seconds(1.2)
	la = await ask(a, "lift")
	lh = lift_info(f)
	check(lh.shown and la.shown, "v19: the lift is back once somebody steps out (host %s, Alfa %s)" % [lh.shown, la.shown])
	check(lh.outside and la.outside and absf(lh.rider) < .1 and absf(la.rider) < .1,
		"Host and Alfa step out onto the shared deck (riders %.3f / %.3f m)" % [lh.rider, la.rider])
	# Host drives it down with Q; Alfa, riding, is carried on Alfa's machine.
	var start: float = lh.deck
	var alfa_y: float = la.player_y
	hold_key(KEY_Q, .8)
	await seconds(1.8)
	la = await ask(a, "lift")
	lh = lift_info(f)
	print("  lift after host Q: host deck %.2f, Alfa deck %.2f (from %.2f), Alfa rider %.3f moved %.2f, host rider %.3f" % [
		lh.deck, la.deck, start, la.rider, la.player_y-alfa_y, lh.rider])
	check(lh.deck < start-1.0, "Host lowers the shared lift with Q (%.2f -> %.2f m)" % [start, lh.deck])
	check(absf(lh.deck-la.deck) < .05, "Alfa sees the host's deck height (%.2f / %.2f m)" % [lh.deck, la.deck])
	check(absf(la.rider) < .1 and absf((la.player_y-alfa_y)-(lh.deck-start)) < .15,
		"Alfa riding the deck is carried down (moved %.2f m with the deck %.2f m)" % [la.player_y-alfa_y, lh.deck-start])
	check(absf(lh.rider) < .1, "Host riding the deck is carried too (%.3f m)" % lh.rider)
	# Alfa drives it up with E: the host moves it and both see the same height.
	start = lh.deck
	var host_y: float = lh.player_y
	await ask(a, "hold", [KEY_E, .7])
	await seconds(1.8)
	la = await ask(a, "lift")
	lh = lift_info(f)
	print("  lift after Alfa E: host deck %.2f, Alfa deck %.2f (from %.2f), host rider %.3f moved %.2f" % [
		lh.deck, la.deck, start, lh.rider, lh.player_y-host_y])
	check(lh.deck > start+1.0, "Alfa raises the shared lift with E on the host (%.2f -> %.2f m)" % [start, lh.deck])
	check(absf(lh.deck-la.deck) < .05, "Host and Alfa see the same deck height (%.2f / %.2f m)" % [lh.deck, la.deck])
	check(absf(lh.rider) < .1 and absf((lh.player_y-host_y)-(lh.deck-start)) < .15,
		"Host riding the deck is lifted (moved %.2f m with the deck %.2f m)" % [lh.player_y-host_y, lh.deck-start])
	# Back to the seats for the flight scenarios.
	f.boarding.net.request_seat(f.boarding.exit_uid)
	await ask(a, "reseat")
	var back := await until(func(): return not f.boarding.outside and seat_of(f) == "pilot", 3)
	await seconds(.8)
	la = await ask(a, "lift")
	check(back and not la.outside and la.seat == seat_a and la.exists,
		"Both board again, the lift stays for the seated (host %s, Alfa %s)" % [seat_of(f), la.seat])
	lh = lift_info(f)
	check(not lh.shown and not la.shown, "v19: both seated again, the lift is hidden (host %s, Alfa %s)" % [lh.shown, la.shown])
	# Only Alfa steps out: the host (seated) sees the lift come back for Alfa.
	await ask(a, "disembark")
	var seen := await until(func(): return lift_info(f).shown, 3)
	check(seen, "v19: the seated host sees the lift when only Alfa steps out")
	await ask(a, "reseat")
	var gone := await until(func(): return not lift_info(f).shown, 4)
	check(gone, "v19: Alfa back in the seat, the lift hides again on the host")


## Cut the engine, put the rocket 20 m above flat ground 65 m east (the big dish stands at 44) of the pad,
## falling slowly, hold 4 m/s to 0.3 m (check_landing.gd teleport + descend).
## Not on the pad itself: before 1ce1766 stepping out there shattered the rocket
## (Chubz against the hull counted as a 66.9 m/s impact); the pad itself is not under test here.
func land(f, pad: PackedFloat64Array) -> void:
	f.throttle_command = 0
	f.rocket.throttle = 0
	var b = f.rocket
	var up := Vector3(pad[0], pad[1], pad[2]).normalized()
	var east := Vector3.RIGHT.slide(up).normalized()*65.0
	var target := PackedFloat64Array([pad[0]+up.x*20+east.x, pad[1]+up.y*20+east.y, pad[2]+up.z*20+east.z])
	b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), f.world.local(target))
	b.linear_velocity = -up*4.0
	b.angular_velocity = Vector3.ZERO
	for property in ["incoming", "incoming_spin", "residual"]:
		if property in b:
			b.set(property, Vector3.ZERO if property != "incoming" else b.linear_velocity)
	b.reset_physics_interpolation()
	for i in 1200:
		if b.altitude()-f.ground.elevation_at(b.position) <= .3 or b.broken:
			return
		b.linear_velocity = -b.up()*4.0
		b.angular_velocity = Vector3.ZERO
		await physics_frame


func host_leaves(clients: Array, where: String) -> void:
	for peer in clients:
		await ask(peer, "expect_host_exit", [where])
	await seconds(.3)
	session.leave("", false)
	await seconds(1.5)


# ---------------------------------------------------------------- everybody may go outside


## Handrails on the rocket, one for each Chubz outside.
func rails(f) -> int:
	return f.rocket.get_children().filter(func(n): return n.has_node("EVA Tether") and not n.is_queued_for_deletion()).size()


func in_orbit(f) -> void:
	var r = f.rocket
	f.launched = true
	r.position = Vector3.UP*100000
	r.on_ground = false
	r.freeze = false
	r.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+100000))
	r.reset_physics_interpolation()
	await seconds(2.)


func leave_hatch(peer := 0) -> void:
	if peer: probe.rpc_id(peer,"run","hold",[KEY_F,.95])
	else: hold_key(KEY_F,.95)


func let_go(peer: int) -> void:
	await ask(peer,"tap",[KEY_E])
	await seconds(.25)
	await ask(peer,"hold",[KEY_S,1.])
	await seconds(1.6)


func host_lets_go(f) -> void:
	key(KEY_E,true)
	key(KEY_E,false)
	await seconds(.1)
	hold_key(KEY_S,1.)
	await seconds(1.6)
	check(f.boarding.eva.active and not f.boarding.eva.held,"Host drifts off the bar")


## The host flies and goes out first, then the whole crew; the winch brings everybody home.
func everybody_out(f, clients: Array) -> void:
	var a: int = clients[0]
	var b = f.boarding
	var own := {1: f.net.my_seat_of(1)}
	for peer in clients: own[peer] = f.net.my_seat_of(peer)
	await in_orbit(f)
	leave_hatch()
	await seconds(1.6)
	check(b.eva.active and f.net.eva_crew=={1: f.net.pilot_uid} and b.eva.held,"Pilot out through the capsule")
	var stage: int = f.stage
	f._ignite()
	f.pilot.toggle(f)
	await seconds(.3)
	check(f.stage==stage and f.pilot.mode=="" and f.rocket.delivered_thrust==0. and f.warp.blocker(2)!="" and f.rocket.stabilization,"Staging, autopilot and warp stay locked")
	var seen = await ask(a,"eva_status")
	check(seen[2]==1 and "R   Recall crew" in seen[4] and seen[6][0]=="ok","Guest inside sees the pilot, may recall or follow "+str(seen))
	await ask(a,"ask_seat",[f.net.pilot_uid])
	await seconds(.6)
	check(f.net.seats[f.net.pilot_uid]==1 and f.net.my_seat_of(a)==own[a],"The cockpit stays the pilot's")
	await host_lets_go(f)
	await ask(a,"tap",[KEY_R])
	await seconds(3.)
	check(b.eva.active and b.eva.held,"A guest's R winches the pilot in")
	for peer in clients: leave_hatch(peer)
	await seconds(2.)
	check(f.net.eva_crew==own,"Everybody is out: %s" % str(f.net.eva_crew))
	check(rails(f)==clients.size()+1 and await ask(a,"eva_rails")==clients.size()+1,"One bar for each on both machines")
	for peer in clients:
		seen = await ask(peer,"eva_status")
		check(seen[0] and seen[1] and seen[2]==clients.size(),"Guest sees all the others outside "+str(seen))
		await let_go(peer)
	await host_lets_go(f)
	# 40 s above the air, on the way down.
	var r = f.rocket
	var up: Vector3 = r.up()
	r.linear_velocity = up*-150
	r.position += up*(f.world.top+15000.-r.altitude())
	var left: float = b.eva.reentry_time(b)
	while left>42. and left<INF:
		r.position -= up*400.
		left = b.eva.reentry_time(b)
	r.reset_physics_interpolation()
	check(left>31.,"Falling, %.0f s to the air" % left)
	await until(func(): return b.eva.reentry_time(b)<b.eva.WINCH_AT-1.5,20)
	var pulled: bool = b.eva.winding or b.eva.held
	for peer in clients:
		seen = await ask(peer,"eva_status")
		pulled = pulled and seen[0] and (seen[5] or seen[1])
	check(pulled and f.net.eva_crew.size()==own.size(),"Nobody inside: the winch starts by itself for all")
	var down := await until(func(): return not f.eva_busy(),30)
	left = b.eva.reentry_time(b)
	await seconds(.8)
	check(down and left>3. and left<=b.eva.BOARD_AT+1. and not b.outside and b.seat=="pilot" and b.seat_uid==own[1],"Pilot in the cockpit again, %.1f s before the air" % left)
	for peer in clients:
		seen = await ask(peer,"eva_status")
		check(not seen[0] and seen[3]==own[peer] and f.net.my_seat_of(peer)==own[peer],"Guest back in the own seat")
	check(f.net.local_pilot() and rails(f)==0,"Controls back, no bar left behind")


## A guest flies, the host rides in a pod. The guest goes out, comes back, goes out and is gone.
func guest_pilot_out(f, a: int) -> void:
	var b = f.boarding
	var free := -1
	for seat in f.net.seat_list:
		if seat.kind!="pilot" and not f.net.seats.has(seat.uid): free = seat.uid
	f.net._grant(1,free)
	f.net._grant(a,f.net.pilot_uid)
	await seconds(.6)
	check(b.seat=="passenger" and f.net.pilot_peer()==a,"The guest flies, the host is a passenger")
	await in_orbit(f)
	leave_hatch(a)
	await seconds(2.)
	var seen = await ask(a,"eva_status")
	check(seen[0] and seen[1] and f.net.eva_crew=={a: f.net.pilot_uid},"Guest pilot out through the capsule "+str(seen))
	check("R   Recall crew" in b.label.text and b.can_exit(),"Host inside: %s / %s" % [b.label.text,b.exit_state()[1]])
	var stage: int = f.stage
	f._ignite()
	f.net.request_seat(f.net.pilot_uid)
	await seconds(.4)
	check(f.stage==stage and f.net.pilot_peer()==a and b.seat=="passenger","Engines locked, the cockpit is taken")
	await let_go(a)
	key(KEY_R,true)
	key(KEY_R,false)
	await seconds(3.)
	seen = await ask(a,"eva_status")
	check(seen[0] and seen[1],"The host's R winches the guest pilot in")
	await ask(a,"tap",[KEY_F])
	await seconds(1.)
	seen = await ask(a,"fstate")
	check(seen.seat=="pilot" and not f.eva_busy() and f.net.pilot_peer()==a,"Guest pilot back in the cockpit")
	await ask(a,"tap",[KEY_T])
	await seconds(.5)
	check(not f.rocket.stabilization,"and flying again (T reaches the rocket)")
	leave_hatch(a)
	await seconds(1.5)
	leave_hatch()
	await seconds(1.6)
	check(f.net.eva_crew.size()==2 and b.eva.active and f.rocket.stabilization,"Both outside, the rocket holds its attitude")
	await let_go(a)
	await ask(a,"vanish")
	var gone := await until(func(): return not session.players.has(a),30)
	await seconds(.6)
	check(gone and f.net.eva_crew=={1: free} and f.net.pilot_peer()==0 and rails(f)==1,"The guest is gone: no cable, no seat left behind (crew %s, pilot %d, bars %d)" % [f.net.eva_crew,f.net.pilot_peer(),rails(f)])
	key(KEY_F,true)
	key(KEY_F,false)
	await seconds(.8)
	check(not b.outside and b.seat_uid==free and not f.eva_busy(),"Host back in the pod, nothing locked")
	f.net.request_seat(f.net.pilot_uid)
	await seconds(.4)
	stage = f.stage
	f._ignite()
	check(b.seat=="pilot" and f.stage==stage+1,"Host takes the empty cockpit and stages")


# ---------------------------------------------------------------- client


func client_run() -> void:
	check(session.join("127.0.0.1:%d" % port) == OK, "Joining 127.0.0.1:%d" % port)
	var inside := await until(func(): return hall() != null and hall().net != null, 40)
	check(inside, "%s follows the host into the hangar" % session.nick)
	while session.online():
		await process_frame
	if vanished: pass
	elif expecting_exit:
		check(session.last_message == "The host left the game.", "Host leaving (%s) returns %s to the menu with a message (%s)" % [exit_where, session.nick, session.last_message])
		await until(func(): return current_scene and current_scene.scene_file_path == nav.MENU, 5)
		check(current_scene and current_scene.scene_file_path == nav.MENU, "%s is back in the main menu" % session.nick)
	else:
		check(false, "%s lost the session unexpectedly (%s)" % [session.nick, session.last_message])
	finish()


var exit_where := ""
var vanished := false
var board_note := ""


## Runs after every other node's _process (SceneTree._process runs first and
## would read the position the client set one frame earlier).
class LateSampler extends Node:
	var tick: Callable
	func _ready() -> void:
		process_priority = 1 << 20
		process_mode = Node.PROCESS_MODE_ALWAYS
	func _process(_delta: float) -> void:
		tick.call()


var cabin_error := 0.0
var cabin_frames := 0
var was_inside := false

func sample_rocket() -> void:
	var scene = flight()
	if scene and scene.cockpit.active != was_inside:
		was_inside = scene.cockpit.active
		print("Cabin ",was_inside," MET ",scene.duration," seat ",scene.boarding.seat_uid," stage ",scene.stage)
	if scene and scene.cockpit.active and is_instance_valid(scene.cockpit.body):
		var cam = scene.cockpit
		var expected: Transform3D = cam.body.get_global_transform_interpolated()*cam.exterior.transform
		var error: float = cam.interior.global_position.distance_to(expected.origin)
		if error>.005 and error>cabin_error: print("Cabin delta ",error," stage ",scene.stage," MET ",scene.duration," puppet ",cam.body.puppet)
		cabin_error = maxf(cabin_error,error)
		cabin_frames += 1
		if "--cabin-shots" in OS.get_cmdline_user_args() and cabin_frames in [6,14,24]:
			var frame = root.get_texture().get_image()
			frame.resize(960,540)
			frame.save_png("res://.godot/vista%d.png"%cabin_frames)
	if sampling:
		var f = flight()
		var t := now()
		if f and is_instance_valid(f.rocket) and t-last_sample >= .008:
			last_sample = t
			var p: PackedFloat64Array = f.world.planet(f.rocket.global_position)
			samples.append([t, p[0], p[1], p[2], f.telemetry.altitude_asl])


func fstate() -> Dictionary:
	var f = flight()
	var d := {"scene": current_scene.scene_file_path if current_scene else "", "flight": f != null}
	if f == null:
		return d
	var b = f.boarding
	d.seat = b.get("seat") if "seat" in b else null
	d.seat_uid = b.get("seat_uid") if "seat_uid" in b else null
	d.outside = b.outside
	d.launched = f.launched
	d.chart = f.chart.visible
	d.banner = banner_text(f)
	d.crew_count = crew_count(f)
	d.has_net = f.get("net") != null
	d.planet = f.world.planet(f.rocket.global_position)
	d.alt = f.telemetry.altitude_asl
	d.player = f.world.planet(b.player.global_position) if b.outside and b.player else null
	d.stage = f.stage
	d.exit = b.exit_state() if b.has_method("exit_state") else null
	d.board_note = board_note
	return d


func client_command(command: String, args: Array):
	var f = flight()
	match command:
		"walk_input":
			key(KEY_D,args[0])
			return true
		"walking":
			return f.cabin.walking() and f.cockpit.kind=="horizon"
		"seatmate_item":
			return f.cockpit.seat_item if f.cockpit.opposite and f.cockpit.opposite.visible else -1
		"social":
			current_scene.social.request(args[0],args[1])
			return true
		"gear":
			return current_scene.social.body(args[0]).equipped
		"layout":
			return workshop.encode()
		"cabin_test":
			var cam = f.cockpit
			if not cam.active: return [false,INF,cabin_frames]
			return [cam.active and cabin_frames>5,cabin_error,cabin_frames]
		"ice_exit":
			var state_before = f.boarding.exit_state()
			f.boarding.disembark()
			return [f.boarding.outside,state_before,f.rocket.linear_velocity.length(),f.net.main.velocity.length()]
		"ice_walk":
			if not f.boarding.outside: return false
			ice_board(f.boarding)
			return f.boarding.player.is_on_floor()
		"ice_seat":
			return not f.boarding.outside and f.boarding.seat=="passenger"
		"trial_speed":
			trial_speed(args[0])
			return true
		"power":
			return [f.rocket.bus.charge,f.rocket.bus.extension,f.rocket.wings.size(),f.rocket.recovery.drogue,f.rocket.recovery.pilots.size(),f.rocket.recovery.inflation,
				f.rocket.recovery.sails.size(),f.rocket.recovery.outlet.y]
		"reference":
			return [f.world.icy,f.stage,f.landings,f.success,f.rocket.altitude(),f.pilot.mode]
		"eva_status":
			var lines := 0
			for avatar in f.net.avatars.avatars.values():
				if avatar.has("rail") and avatar.frame.visible and avatar.cable.visible: lines += 1
			return [f.boarding.eva.active,f.boarding.eva.held,lines,f.boarding.seat_uid,f.boarding.label.text,f.boarding.eva.winding,f.boarding.eva.status(f.boarding),f.boarding.player.arms[0].basis.y.length() if f.boarding.eva.active else 0.0]
		"ask_seat":
			f.net.request_seat(args[0])
		"eva_rails":
			return rails(f)
		"warp_note":
			return f.warp.blocker(2)
		"vanish":
			vanished = true
			session.leave.call_deferred("",false)
			return true
		"fstate":
			return fstate()
		"tap":
			key(args[0], true)
			create_timer(.12, true, false, true).timeout.connect(key.bind(args[0], false))
		"hold":
			hold_key(args[0], args[1])
		"track_start":
			samples = []
			last_sample = 0.0
			sampling = true
		"track_end":
			sampling = false
			return samples
		"disembark":
			if f:
				f.boarding.disembark()
				return f.boarding.outside
		"walk":
			if f and f.boarding.outside and f.boarding.player:
				var player = f.boarding.player
				player.forced_move = args[0]
				create_timer(args[1], true, false, true).timeout.connect(func():
					if is_instance_valid(player): player.forced_move = Vector2.ZERO)
		"lift":
			if f:
				return lift_info(f)
		"reseat":
			if f and f.boarding.outside:
				f.boarding.net.request_seat(f.boarding.exit_uid)
		"board":
			board_note = "pending"
			if f:
				_board_async(f, args[0])
		"expect_host_exit":
			expecting_exit = true
			exit_where = args[0] if args.size() > 0 else ""
	return true


func _board_async(f, kind: String) -> void:
	board_note = await board_at(f, kind)


func ice_board(b) -> void:
	var p = b.player
	p.forced_jump = true
	for i in 245:
		await physics_frame
		if not b.outside: return
		if p.position.y>5: p.forced_move = Vector2.UP
		if b.near_hatch():
			b.board()
			return
