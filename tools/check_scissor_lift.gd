extends SceneTree
## Headless check of the scissor lift in the assembly hall: mechanism, riders,
## safety stops, boarding, towing, pedestal, bridge.

const Rig := preload("res://scripts/hall_lift_rig.gd")
var failures := 0
var hall: Node
var g: RigidBody3D
var player: CharacterBody3D


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool,label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:
		failures += 1


func ticks(n: int) -> void:
	for i in n:
		await physics_frame


func until(done: Callable,limit: int) -> bool:
	for i in limit:
		if done.call():
			return true
		await physics_frame
	return done.call()


func stand(at: Vector3,facing: Vector3) -> void:
	player.global_position = g.to_global(at)
	player.velocity = Vector3.ZERO
	var to := g.to_global(facing)
	player.look_at_from_position(player.global_position,Vector3(to.x,player.global_position.y,to.z))
	player.look_x = 0
	player.head.rotation = Vector3.ZERO
	await ticks(12)


func press(way: float,done: Callable,limit := 1500) -> void:
	hall.gantry_input = way
	await until(done,limit)
	hall.gantry_input = 0.0
	await ticks(40)


func part(id: String) -> RigidBody3D:
	for body in hall.free_parts.get_children():
		if body.get_meta("id") == id:
			return body
	return null


func _run() -> void:
	var workshop := root.get_node("Workshop")
	workshop.layout = []
	workshop.stages = 1
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	hall = current_scene
	hall.tests = true
	g = hall.gantry
	player = hall.player
	await ticks(60)
	await mechanism()
	await boarding()
	await riding()
	await safety()
	await pedestal()
	await towing()
	await bridge()
	print("Failures: ",failures)
	quit(1 if failures else 0)


func mechanism() -> void:
	check(g.get_meta("gantry") and g.collision_layer == hall.GANTRY_LAYER and absf(g.global_position.y) < .1, "The lift stands on its wheels (y %.3f)" % g.global_position.y)
	var worst := 0.0
	var gap := 0.0
	var tilt := []
	for k in 10:
		g.set_height(lerpf(g.MIN_H,g.MAX_H,k/9.0))
		tilt.append(rad_to_deg(asin(Rig.rise(g.height)/Rig.ARM)))
		for i in Rig.STAGES:
			var a: Vector3 = g.rig.joint(i,-1)
			var b: Vector3 = g.rig.joint(i+1,1)
			worst = maxf(worst,absf(a.distance_to(b)-Rig.ARM))
			# the drawn arm: its two eyes sit on the pins
			var pose: Transform3D = g.rig.arm_pose(i,1)
			for q in [-1,1]:
				var eye: Vector3 = pose*Vector3(q*1.6,1,0)
				var pin: Vector3 = b if q>0 else a
				gap = maxf(gap,Vector2(eye.x-pin.x,eye.y-pin.y).length())
		worst = maxf(worst,absf(g.rig.joint(Rig.STAGES,1).y+Rig.PIN_TOP-g.height))
	check(worst < .001, "Arms keep their length and meet the deck at 10 heights (error %.5f m)" % worst)
	check(gap < .001, "Drawn arms sit on their pins (%.5f m)" % gap)
	check(tilt[0] < 1.0 and tilt[9] > 35 and tilt[9] < 75, "Arms fold flat and stand at %.0f deg at %.0f m" % [tilt[9],g.MAX_H])
	var clash := false
	for i in Rig.STAGES:
		for j in range(i+1,Rig.STAGES):
			if absf(Rig.lane(i)-Rig.lane(j)) < .11 and (j-i)*Rig.rise(g.MIN_H) < Rig.DEPTH-.001:
				clash = true
	check(not clash, "Folded stages lie beside or above each other, none inside another")
	g.set_height(g.MAX_H)
	var rod: float = g.rig.barrels[0].position.distance_to(g.rig.rods[0].position)
	g.set_height(g.MIN_H)
	var shut: float = g.rig.barrels[0].position.distance_to(g.rig.rods[0].position)
	check(shut > 1.76 and rod < 1.76+1.5 and rod > shut+.3, "Cylinders push out and never come apart (%.2f .. %.2f m)" % [shut,rod])
	await ticks(60)


func boarding() -> void:
	await stand(Vector3(0,.05,4.5),Vector3(0,0,0))
	check(player.global_position.y < .1 and not hall.on_gantry(), "Chubz stands on the floor beside the step")
	player.forced_move = Vector2(0,-1)
	await until(func(): return g.to_local(player.global_position).z < .3,150)
	player.forced_move = Vector2.ZERO
	await ticks(40)
	check(hall.on_gantry() and absf(player.global_position.y-g.height) < .06, "and walks onto the deck without a jump (y %.2f, deck %.2f)" % [player.global_position.y,g.height])
	player.forced_move = Vector2(0,-1)
	await ticks(60)
	player.forced_move = Vector2.ZERO
	await ticks(20)
	check(hall.on_gantry(), "The far railing holds a walking Chubz")
	player.rotate_y(PI)
	player.forced_move = Vector2(0,-1)
	await ticks(100)
	player.forced_move = Vector2.ZERO
	await ticks(30)
	check(player.global_position.y < .1 and not hall.on_gantry(), "Chubz walks down again (y %.2f)" % player.global_position.y)


func riding() -> void:
	await stand(Vector3(-.5,g.MIN_H+.02,.3),Vector3(3,0,.3))
	var load := part("chute")
	load.global_position = g.to_global(Vector3(.8,g.height+.9,-.5))
	load.linear_velocity = Vector3.ZERO
	await ticks(60)
	var rest: float = load.global_position.y-g.height
	var foot: Vector3 = g.to_local(player.global_position)
	var spot: Vector3 = g.to_local(load.global_position)
	hall.gantry_input = 1.0
	await ticks(30)
	var early: float = g.speed
	var slip := 0.0
	var loose := 0.0
	var fastest := 0.0
	while g.height < 20.0:
		await physics_frame
		slip = maxf(slip,absf(player.global_position.y-g.height))
		loose = maxf(loose,absf(load.global_position.y-g.height-rest))
		fastest = maxf(fastest,g.speed)
	check(early > .2 and early < 1.2 and fastest > 3.8 and fastest <= 4.01, "Starts gently, then runs (%.2f m/s after half a second, %.2f at most)" % [early,fastest])
	check(slip < .08, "Chubz rides up without slipping off the deck (%.3f m)" % slip)
	check(loose < .1, "So does a loose part (%.3f m)" % loose)
	await until(func(): return g.height >= g.MAX_H-.001,900)
	hall.gantry_input = 0.0
	await ticks(60)
	check(is_equal_approx(g.height,g.MAX_H) and absf(player.global_position.y-g.MAX_H) < .06, "The deck reaches %.0f m with Chubz on it (y %.2f)" % [g.MAX_H,player.global_position.y])
	check(g.side_gate.disabled == false, "The boarding gate is shut up there")
	player.rotation.y = g.rotation.y+PI
	player.forced_move = Vector2(0,-1)
	await ticks(90)
	player.forced_move = Vector2.ZERO
	await ticks(30)
	check(hall.on_gantry(), "and Chubz cannot walk off")
	foot = g.to_local(player.global_position)
	slip = 0
	loose = 0
	hall.gantry_input = -1.0
	while g.height > g.MIN_H+.001:
		await physics_frame
		slip = maxf(slip,absf(player.global_position.y-g.height))
		loose = maxf(loose,absf(load.global_position.y-g.height-rest))
	hall.gantry_input = 0.0
	await ticks(60)
	var drift: Vector3 = g.to_local(player.global_position)-foot
	var slid: Vector3 = g.to_local(load.global_position)-spot
	check(slip < .08 and loose < .1, "Down again, both stay on the deck (%.3f and %.3f m)" % [slip,loose])
	check(Vector2(drift.x,drift.z).length() < .1 and Vector2(slid.x,slid.z).length() < .3, "and where they stood (%.2f, %.2f m)" % [Vector2(drift.x,drift.z).length(),Vector2(slid.x,slid.z).length()])
	load.global_position = Vector3(20,1,20)


func safety() -> void:
	# a part under the deck
	g.set_height(8.0)
	player.respawn()
	var box := part("tank")
	box.global_position = g.to_global(Vector3(0,3.2,0))
	box.linear_velocity = Vector3.ZERO
	await ticks(90)
	var top: float = box.global_position.y+root.get_node("Workshop").CATALOG["tank"].height*hall.K/2
	await press(-1.0,func(): return g.stopped_by != "")
	check(g.height > 1.5 and g.height-top < .6, "The deck stops above a part (deck %.2f, part up to %.2f)" % [g.height,top])
	check(hall.notice.text.contains("under the deck"), "and says why (%s)" % hall.notice.text)
	var held: float = g.height
	await press(-1.0,func(): return false,60)
	check(absf(g.height-held) < .1 and box.global_position.y > top-1.5*hall.K, "It does not press on (%.3f m)" % (g.height-held))
	box.global_position = Vector3(20,2,14)
	# somebody under the deck
	g.set_height(6.0)
	player.set_physics_process(false)
	player.global_position = g.to_global(Vector3(1.2,.44,0))
	await ticks(5)
	hall.gantry_input = -1.0
	await ticks(400)
	player.set_physics_process(true)
	check(g.stopped_by.begins_with("Somebody") and g.height > .44+1.75+g.PLATE, "The deck stops above a Chubz who insists (deck %.2f, helmet 2.19)" % g.height)
	hall.gantry_input = 0.0
	g.set_height(30.0)
	await stand(Vector3(1.25,.45,0),Vector3(3,0,0))
	await press(-1.0,func(): return g.height <= g.MIN_H or g.stopped_by != "")
	var where: Vector3 = g.to_local(player.global_position)
	check(where.y > -.05 and (where.x > g.DECK.x+.2 or g.height > where.y+1.75), "One who does not is pushed aside by the arms (x %.2f, y %.2f, deck %.2f)" % [where.x,where.y,g.height])
	player.respawn()
	# the hanging rocket above
	root.get_node("Workshop").example()
	hall.rebuild(true)
	hall.hook_goal = 32.0
	await until(func(): return absf(hall.hook_y-32.0) < .01,900)
	await ticks(60)
	g.global_position = Vector3(0,.02,0)
	g.set_height(3.0)
	await ticks(20)
	var low: float = hall.rocket.global_position.y+hall.crane.stack_low()
	var swung: Vector3 = hall.rocket.global_position
	await press(1.0,func(): return g.stopped_by != "")
	check(g.height > low-1.5 and g.height < low+.02, "Going up, it stops under the hanging rocket (deck %.2f, nozzle %.2f)" % [g.height,low])
	check(hall.rocket.global_position.distance_to(swung) < .3, "without lifting it (%.2f m)" % hall.rocket.global_position.distance_to(swung))
	g.set_height(g.MIN_H)
	g.global_position = hall.LIFT
	await ticks(60)


func pedestal() -> void:
	await stand(g.PEDESTAL+Vector3(-1.1,.05,0),g.PEDESTAL)
	check(hall.crane.at_lift() and not hall.on_gantry(), "Standing at the pedestal, on the floor")
	await process_frame
	check(hall.hint.text.begins_with("LIFT"), "The hint names the keys (%s)" % hall.hint.text)
	Input.action_press("ui_accept")
	Input.action_release("ui_accept")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.keycode = KEY_E
	key.pressed = true
	Input.parse_input_event(key)
	await ticks(90)
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	await ticks(40)
	check(g.height > g.MIN_H+.8 and player.global_position.y < .1, "E lifts the deck from there (%.2f m)" % g.height)
	await stand(Vector3(0,.05,5),Vector3.ZERO)
	check(not hall.crane.at_lift(), "Out of reach of the pedestal nothing happens")


func towing() -> void:
	for deck in [g.MIN_H,20.0]:
		g.set_height(deck)
		g.global_position = hall.LIFT+Vector3(0,.02,0)
		g.rotation.y = 0
		await stand(Vector3(-3.6,.05,.1),g.HANDLE)
		await ticks(150)
		if deck > 5:
			check(g.stance > .99 and g.rig.feet[0].global_position.y < .02, "Outriggers stand on the floor under a high deck (%.3f)" % g.rig.feet[0].global_position.y)
		player.head.look_at(g.to_global(g.HANDLE))
		var from: Vector3 = g.global_position
		hall.click()
		check(hall.towing, "The tow bar can be grabbed, deck at %.1f m" % deck)
		player.forced_move = Vector2(0,1)
		var top := 0.0
		var wave := 0.0
		for i in 80:
			await physics_frame
			top = maxf(top,g.linear_velocity.length())
			wave = maxf(wave,g.sway.length())
		player.forced_move = Vector2.ZERO
		await ticks(20)
		var far: float = g.global_position.distance_to(from)
		hall.end_tow()
		await ticks(30)
		if deck < 1:
			check(far > 2.0 and absf(g.global_position.y) < .1, "It rolls after the Chubz (%.1f m)" % far)
		else:
			check(g.stance < .5 and far > .8 and top < 2.6, "With the deck up it rolls slowly, outriggers off the floor (%.1f m, %.1f m/s)" % [far,top])
			check(wave > .01 and wave < .25, "and the deck sways a little (%.3f m)" % wave)
			await ticks(600)
			check(g.sway.length() < .01, "and calms down")


func bridge() -> void:
	g.linear_velocity = Vector3.ZERO
	var low: float = hall.rocket.global_position.y+hall.crane.stack_low()
	var tank: Vector3 = hall.rocket.global_position
	g.set_height(g.MIN_H)
	await ticks(5)
	g.rotation.y = 0
	var ray := PhysicsRayQueryParameters3D.create(Vector3(-20,low+2.3,tank.z),Vector3(5,low+2.3,tank.z),hall.ATTACHED_LAYER)
	var skin: float = hall.get_world_3d().direct_space_state.intersect_ray(ray).position.x
	g.global_position = Vector3(skin-g.DECK.x-1.0,.02,tank.z)
	g.set_height(low+2.4)
	await stand(Vector3(0,g.height+.02,0),Vector3(5,0,0))
	await ticks(140)
	check(g.bridge > .8 and g.bridge <= g.BRIDGE and g.front_gate.disabled, "Next to the rocket the bridge slides out (%.2f m) and the front gate opens" % g.bridge)
	check(hall.rocket.global_position.distance_to(tank) < .2, "without pushing the rocket (%.2f m)" % hall.rocket.global_position.distance_to(tank))
	player.forced_move = Vector2(0,-1)
	await ticks(50)
	player.forced_move = Vector2.ZERO
	await ticks(20)
	var at: Vector3 = g.to_local(player.global_position)
	check(at.x > g.DECK.x and absf(player.global_position.y-g.height) < .12 and hall.on_gantry(), "Chubz stands on the bridge (x %.2f)" % at.x)
	var out: float = g.bridge
	g.global_position.x -= 2.5
	player.global_position.x -= 2.5
	await ticks(120)
	check(g.bridge >= out-.01 and player.global_position.y > g.height-.2, "It never slides away under somebody")
	await stand(Vector3(-.6,g.height+.02,0),Vector3(5,0,0))
	await ticks(120)
	check(g.bridge < .01 and not g.front_gate.disabled, "Away from the rocket it goes in and the gate shuts (%.2f m)" % g.bridge)
