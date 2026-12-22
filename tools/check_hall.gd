extends SceneTree
## Headless check of the walkable hall: crane, hanging physics, assembly, detach, stair, console, launch.

var failures := 0
var workshop: Node


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool,label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:
		failures += 1


func settle(n := 4) -> void:
	for i in n:
		await physics_frame


func part_of(hall: Node,id: String) -> RigidBody3D:
	for body in hall.free_parts.get_children():
		if body.get_meta("id") == id and body != hall.carried and not body.is_queued_for_deletion():
			return body
	return null


## Carry a free part next to a data position of the hanging rocket and release it.
func put(hall: Node,id: String,data: Vector3) -> void:
	var body := part_of(hall,id)
	hall.begin_carry(body)
	if hall.hanging:
		body.global_position = hall.rocket.to_global((data - hall.capsule().pos) * hall.K)
	else:
		body.global_position = hall.hook_slot() + data
	body.linear_velocity = Vector3.ZERO
	hall.end_carry()
	await settle(2)


func raise(hall: Node,height: float) -> void:
	hall.hook_goal = height
	for i in 400:
		await physics_frame
		if absf(hall.hook_y - height) < .01:
			break
	await settle(90)


func _run() -> void:
	workshop = root.get_node("Workshop")
	workshop.layout = []
	workshop.stages = 1
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall := current_scene
	hall.tests = true
	await settle(6)
	check(hall.name == &"Hall", "Hall scene loads")
	check(hall.free_count() == 38, "38 free parts (2 of each of 19, G-01 in the cargo corner)")
	var counts := {}
	for body in hall.free_parts.get_children():
		counts[body.get_meta("id")] = counts.get(body.get_meta("id"),0) + 1
	check(counts.size() == 19 and counts.values().all(func(c): return c == 2), "Every catalog part twice")
	check(not hall.hanging and not hall.rocket.visible, "Empty crane: nothing hangs")
	await settle(60)
	var resting := 0
	for body in hall.free_parts.get_children():
		resting += int(body.global_position.y > 0.0 and body.global_position.y < 6.0)
	check(resting == 38, "All parts rest on the pallets (%d)" % resting)

	# --- walking
	var start: Vector3 = hall.player.position
	hall.player.forced_move = Vector2(0,-1)
	await settle(60)
	check(start.distance_to(hall.player.position) > 3.0 and hall.player.position.y < 1.0, "Chubz walks forward")
	hall.player.forced_move = Vector2.ZERO
	hall.player.forced_jump = true
	await settle(8)
	hall.player.forced_jump = false
	check(hall.player.position.y > .2, "Chubz jumps")
	await settle(60)
	check(hall.player.is_on_floor(), "Chubz lands")
	hall.player.turn(Vector2(0,100000))
	check(absf(hall.player.look_x) <= 1.451, "Pitch is clamped")
	hall.player.respawn()
	# walls keep Chubz inside
	hall.player.position = Vector3(0,.1,30)
	hall.player.rotation = Vector3(0,PI,0)
	hall.player.forced_move = Vector2(0,-1)
	await settle(150)
	check(hall.player.position.z < 35.3, "Wall stops Chubz (z %.1f)" % hall.player.position.z)
	hall.player.forced_move = Vector2.ZERO
	hall.player.respawn()

	# --- crane: hook the capsule, raise and lower
	var tank := part_of(hall,"tank")
	hall.begin_carry(tank)
	tank.global_position = hall.hook_slot()
	check(hall.best_snap(tank).is_empty() and hall.snap_blocked != "", "Only a capsule can be hooked")
	hall.end_carry()
	await settle(2)
	check(workshop.layout.is_empty(), "Tank was not hooked")
	await put(hall,"capsule",Vector3(.6,.4,.3))
	check(workshop.layout.size() == 1 and hall.hanging, "Capsule hooked on the crane")
	await settle(60)
	var below: float = hall.hook.global_position.y - hall.rocket.global_position.y
	check(absf(below - hall.SLING) < .35, "Capsule hangs on the slings (%.2f m)" % below)
	var low: float = hall.rocket.global_position.y
	hall.crane_input = 1.0
	await settle(60)
	hall.crane_input = 0.0
	await settle(60)
	check(hall.rocket.global_position.y > low + 2.0, "Crane raises the capsule (%.1f -> %.1f)" % [low,hall.rocket.global_position.y])
	hall.crane_input = -1.0
	await settle(30)
	hall.crane_input = 0.0
	await settle(30)
	check(hall.hook_y >= hall.HOOK_MIN and hall.hook_y < 12.0 + 3.0, "Crane lowers")
	hall.move_crane(100.0)
	await settle(2)
	check(hall.hook_goal <= hall.HOOK_MAX, "Hook height is limited")

	# --- assembly under the capsule (top-down)
	await raise(hall,14.0)
	var cap: Dictionary = hall.capsule()
	await put(hall,"tank",cap.pos + Vector3(.2,-1.6,.1))
	check(workshop.layout.size() == 2, "Tank attaches under the capsule")
	await raise(hall,16.0)
	await put(hall,"engine",cap.pos + Vector3(0,-3.0,0))
	check(workshop.layout.size() == 3, "Engine attaches under the tank")
	check(workshop.valid(), "Hanging rocket is valid")
	# too low: no room under the rocket
	await raise(hall,9.0)
	var ring := part_of(hall,"ring")
	hall.begin_carry(ring)
	var bottom: Dictionary = workshop.layout[2]
	ring.global_position = hall.rocket.to_global((bottom.pos - cap.pos + Vector3(0,-.6,0)) * hall.K)
	check(hall.best_snap(ring).is_empty(), "Nothing attaches into the floor")
	hall.end_carry()
	await settle(2)
	check(workshop.layout.size() == 3, "Ring stayed loose")
	await raise(hall,16.0)
	# wrong size on the capsule top
	var wide := part_of(hall,"wide")
	hall.begin_carry(wide)
	wide.global_position = hall.rocket.to_global(Vector3(0,(.62 + 1.2) * hall.K,0))
	var hit: Dictionary = hall.best_snap(wide)
	check(hit.is_empty(), "Large tank does not snap on the small capsule top")
	hall.end_carry()
	await settle(2)
	# radial fin on the tank
	var tank_row: Dictionary = workshop.layout[1]
	await put(hall,"fin",tank_row.pos + Vector3(.69 + .32 + .15,0,.1))
	check(workshop.layout.size() == 4 and workshop.layout[3].id == "fin", "Fin snaps to a tank mount")
	check(workshop.decode(workshop.encode()) and workshop.layout.size() == 4, "JSON round-trips after crane assembly")
	hall.rebuild()
	await settle(30)

	# --- physics: the rocket is free to swing, the joint holds it
	hall.rocket.apply_central_impulse(Vector3(1,0,0) * hall.rocket.mass * 3.0)
	await settle(20)
	var swing: float = Vector2(hall.rocket.global_position.x,hall.rocket.global_position.z).length()
	check(swing > .15, "Rocket swings when pushed (%.2f m)" % swing)
	await settle(600)
	var rest: float = Vector2(hall.rocket.global_position.x,hall.rocket.global_position.z).length()
	check(rest < swing, "Swing calms down (%.2f m)" % rest)
	check(absf(hall.hook.global_position.distance_to(hall.rocket.global_position) - hall.SLING) < .5, "Joint keeps the sling length")
	var tilt: float = rad_to_deg(hall.rocket.global_basis.y.angle_to(Vector3.UP))
	check(tilt < 12.0, "Rocket hangs nearly upright (%.1f deg)" % tilt)
	# a heavy free part thrown into it moves it
	var before: Vector3 = hall.rocket.global_position
	var heavy := part_of(hall,"heavy")
	heavy.global_position = hall.rocket.global_position + Vector3(-6,-1,0)
	heavy.linear_velocity = Vector3(18,0,0)
	await settle(40)
	check(hall.rocket.global_position.distance_to(before) > .05, "Free parts can bump the hanging rocket")
	await settle(300)

	# --- detaching
	var engine_uid: int = workshop.layout[2].uid
	check(not hall.is_leaf(hall.capsule().uid), "Capsule with parts is not detachable")
	check(not hall.detach(workshop.layout[1].uid), "Tank holding engine and fin cannot be detached")
	var fin_uid: int = workshop.layout[3].uid
	var fin_world: Vector3 = hall.rocket.to_global(hall.local_of(workshop.layout[3]))
	hall.player.global_position = Vector3(fin_world.x + 6,0,fin_world.z)
	hall.player.look_at_from_position(hall.player.global_position,Vector3(fin_world.x,0,fin_world.z))
	hall.player.head.look_at(fin_world)
	await settle(2)
	hall.start_hold()
	check(hall.hold_uid == fin_uid, "RMB hold targets the fin through the rocket body")
	for i in 12:
		hall.hold_step(.016)
	check(hall.ring.progress > .2 and hall.ring.progress < 1.0, "Indicator fills while holding")
	for i in 60:
		hall.hold_step(.016)
	await settle(2)
	check(workshop.layout.size() == 3 and hall.index_of(fin_uid) < 0, "Held RMB detaches the fin")
	check(hall.detach(engine_uid) and workshop.layout.size() == 2, "Engine (bottom leaf) detaches")
	await settle(30)
	check(not workshop.valid(), "No engine: launch not possible")

	# --- mobile stair
	var g = hall.gantry
	var g0: Vector3 = g.global_position
	hall.player.respawn()
	hall.player.global_position = g.global_position + Vector3(-9.5,0,0)
	hall.player.rotation = Vector3(0,-PI / 2,0)
	hall.player.look_x = 0
	hall.player.head.rotation = Vector3.ZERO
	await settle(4)
	hall.begin_tow()
	check(hall.towing, "Stair can be grabbed for towing")
	hall.player.forced_move = Vector2(0,1)
	await settle(90)
	hall.player.forced_move = Vector2.ZERO
	hall.end_tow()
	await settle(30)
	check(g.global_position.distance_to(g0) > 2.0 and absf(g.global_position.y) < .3, "Stair rolls when pulled (%.1f m)" % g.global_position.distance_to(g0))
	# climb the stair
	g.set_height(6.0)
	await settle(10)
	var foot: Vector3 = g.to_global(Vector3(g.FOOT - 1.2,0,0))
	hall.player.global_position = foot + Vector3(0,.1,0)
	hall.player.velocity = Vector3.ZERO
	hall.player.look_at_from_position(hall.player.global_position,g.to_global(Vector3(g.DECK_END,0,0)) * Vector3(1,0,1) + Vector3(0,hall.player.global_position.y,0))
	hall.player.forced_move = Vector2(0,-1)
	await settle(320)
	hall.player.forced_move = Vector2.ZERO
	await settle(10)
	check(hall.player.global_position.y > 5.0, "Chubz walks up the stair to the deck (y %.1f)" % hall.player.global_position.y)
	check(hall.on_gantry(), "Chubz is on the stair")
	var y0: float = hall.player.global_position.y
	hall.gantry_input = 1.0
	await settle(60)
	hall.gantry_input = 0.0
	await settle(10)
	check(g.height > 6.9 and hall.player.global_position.y > y0 + .8, "Deck raises with Chubz on it (%.1f m)" % g.height)
	hall.gantry_input = -1.0
	await settle(400)
	hall.gantry_input = 0.0
	check(absf(g.height - g.MIN_H) < .01, "Deck lowers to its minimum")
	await settle(30)
	check(hall.player.global_position.y > 1.0 and hall.player.global_position.y < 3.5, "Chubz rides down with the deck (y %.1f)" % hall.player.global_position.y)
	hall.player.respawn()

	# --- Orbiter: loads onto the crane, hangs, valid
	workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json"))
	hall.rebuild()
	await settle(120)
	check(hall.hanging and workshop.layout.size() == 14, "Orbiter hangs on the crane")
	var lowest := INF
	for child in hall.rocket.get_children():
		if child is CollisionShape3D:
			lowest = minf(lowest,hall.rocket.to_global(child.position).y)
	check(lowest > 0.0, "Crane lifted the Orbiter clear of the floor (lowest centre %.1f)" % lowest)
	check(workshop.valid(), "Orbiter valid in hall")

	# --- console
	hall.player.position = hall.CONSOLE + Vector3(-3,0,0)
	check(hall.near_console(), "Near console detected")
	hall.open_console()
	check(hall.console_open and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Console opens, mouse released")
	check(not hall.launch.disabled, "Launch enabled for valid rocket")
	var old_stages: int = workshop.stages
	hall.staging.add_stage()
	check(workshop.stages == old_stages + 1, "Staging can be edited through the console")
	var goal: float = hall.hook_goal
	hall.move_crane(-2.0)
	check(hall.hook_goal < goal, "Console moves the crane")
	hall.staging.demo()
	await settle(30)
	check(hall.hanging and workshop.layout.size() == 10, "Recovery demo hangs on the crane")
	hall.close_console()
	check(not hall.console_open and hall.player.active, "Console closes")
	hall.dismantle_all()
	await settle(30)
	check(not hall.hanging and workshop.layout.is_empty() and hall.free_count() >= 38, "Dismantle puts everything on the floor")
	hall.refresh()
	check(hall.launch.disabled, "Launch disabled without a rocket")
	hall._launch()
	await process_frame
	check(current_scene == hall, "Invalid rocket does not leave the hall")
	# split ring gets its own stage when attached
	await put(hall,"capsule",Vector3.ZERO)
	await raise(hall,14.0)
	cap = hall.capsule()
	await put(hall,"ring",cap.pos + Vector3(0,-.75,0))
	check(workshop.layout.size() == 2 and workshop.layout[1].stage >= 1, "Split ring gets its own stage")

	# --- go to launch through the console
	workshop.layout = []
	workshop.stages = 1
	workshop.example()
	hall.rebuild()
	await settle(20)
	hall.refresh()
	hall._launch()
	await scene_changed
	check(current_scene.scene_file_path == root.get_node("Navigation").PAD, "Launch pad loads from the hall")
	await settle(10)

	# --- menu flow and pause
	var nav := root.get_node("Navigation")
	change_scene_to_file("res://scenes/menu.tscn")
	await scene_changed
	await settle(3)
	nav.has_session = false
	current_scene.play()
	await scene_changed
	check(current_scene.name == &"Hall", "Menu Play opens the hall")
	await settle(30)
	var h2 := current_scene
	h2.tests = true
	check(workshop.layout.size() == 3 and h2.hanging and h2.free_count() == 38, "Starter rocket hangs, parts on the floor")
	var start_angle: float = h2.player.rotation.y
	var sensitivity: int = nav.options.sensitivity
	nav.options.sensitivity = 0
	h2.player.turn(Vector2(30,0))
	check(h2.player.rotation.y!=start_angle,"Slow mouse setting")
	nav.options.sensitivity = sensitivity
	for index in range(1,5):
		h2.player.emote(index)
		await settle(2)
		check(h2.player.emotion==index,"Emotion "+str(index))
	check(h2.pull_velocity(Vector3.RIGHT,2).x>h2.pull_velocity(Vector3.RIGHT,55).x,"Heavy parts follow more slowly")
	var sample := part_of(h2,"capsule")
	h2.player.respawn()
	h2.social.desk.collision_layer = 0   # the Field Kit table stands in the turning circle
	sample.global_position = Vector3(.35,1.8,11)
	await settle(5)
	h2.click()
	check(h2.carried==sample and h2.contacts[0].distance_to(h2.contacts[1])>.18,"Click resolves two surface contacts")
	if h2.carried:
		var old: Array = h2.contacts.duplicate()
		var ray: Vector3 = -h2.player.camera.global_basis.z
		var point: Vector3 = h2.player.camera.global_position
		check(minf(ray.cross(h2.hand_point(0)-point).length(),ray.cross(h2.hand_point(1)-point).length())<.005,"One glove on click ray")
		await settle(68)
		h2.player.turn(Vector2(185,0))
		await settle(4)
		check(absf(sample.rotation.y-h2.player.rotation.y)>.05,"Grip lags a turn")
		await settle(90)
		check(absf(sample.rotation.y-h2.player.rotation.y)<.04 and old==h2.contacts,"Grip settles without drifting")
		for i in 2:
			var glove: Node3D = h2.player.gloves[i]
			check(glove.to_global(Vector3.DOWN*.205).distance_to(h2.hand_point(i))<.025 and h2.player.elbows[i].visible,"Fingertip follows body "+str(i))
		h2.end_carry()
		check(sample.gravity_scale>0,"Release restores gravity")
	h2.crane_input = -1
	await settle(8)
	check(h2.switches[0].position.z<h2.switches[1].position.z,"Hoist button responds")
	h2.crane_input = 0
	nav.pause_game()
	check(nav.page == "pause" and not h2.player.active, "Pause releases Chubz in the hall")
	nav.resume()
	h2.capture()
	check(nav.page == "" and h2.player.active, "Resume gives control back")
	print("Failures: ",failures)
	quit(1 if failures else 0)
