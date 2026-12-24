extends SceneTree

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "Jolt selected")
	var stack := RocketStack.new(1)
	check(is_equal_approx(stack.dry_mass, 760.0), "Dry mass")
	check(is_equal_approx(stack.fuel_capacity, 560.0), "Fuel capacity")
	check(stack.center_y(560.0) < stack.center_y(0.0), "Center of mass moves as fuel burns")
	check(RocketForces.fuel_burn(26000.0, 255.0, 0.1, 1.0) == 0.1, "Fuel clamps at depletion")
	var low_drag := RocketForces.drag(Vector3.UP * 30, 0, 1)
	var high_drag := RocketForces.drag(Vector3.UP * 30, 8500, 1)
	check(low_drag.y < 0 and high_drag.length() < low_drag.length(), "Drag opposes flight and thins")

	change_scene_to_file("res://scenes/hangar.tscn")
	await scene_changed
	var hangar := current_scene
	var workshop := root.get_node("Workshop")
	await physics_frame
	await physics_frame
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = hangar.camera.unproject_position(workshop.layout[1].pos)
	hangar._unhandled_input(mouse)
	check(hangar.selected == 1 and hangar.dragging, "Ray picks tank")
	var motion := InputEventMouseMotion.new()
	motion.position = mouse.position + Vector2(300,0)
	hangar._input(motion)
	check(not workshop.valid(), "Moving tank breaks connection")
	motion.position = mouse.position + Vector2(12,0)
	hangar._input(motion)
	hangar.finish_drag(false)
	check(workshop.valid(), "Drag snaps back to axial socket")
	check(hangar.markers.visible, "Markers shown for selection")
	check(hangar.markers.get_child(1).position.is_equal_approx(Vector3.UP), "Engine socket at attachment")
	hangar.select_part(-1)
	check(not hangar.markers.visible, "Markers hidden without selection")
	hangar.add_part("tank")
	check(hangar.launch.disabled, "Loose tank blocks launch")
	hangar.undo()
	hangar.redo()
	check(workshop.layout.size() == 4, "Redo add")
	hangar.undo()
	hangar.select_part(1)
	hangar.rotate_part()
	var saved: String = workshop.encode()
	var test_path := "user://test-%d.json" % Time.get_ticks_usec()
	hangar.save_design(test_path)
	hangar.save_design(test_path)
	check(hangar.status.text == "Design saved", "Save and replace JSON")
	hangar.remove_part()
	hangar.load_design(test_path)
	check(workshop.encode() == saved, "Load design from disk")
	DirAccess.remove_absolute(test_path)
	hangar.select_part(1)
	hangar.remove_part()
	check(not workshop.valid(), "Gap rejected")
	hangar.undo()
	check(workshop.decode(saved) and workshop.valid(), "JSON round trip")
	check(not workshop.decode("{}") and workshop.valid(), "Invalid JSON preserves design")
	check(workshop.flight_stack().turns[1] == 1, "Flight retains rotation")
	hangar._launch()
	await scene_changed
	var flight := current_scene
	var body: RocketBody = flight.rocket
	check(body.freeze and body.fuel == 560.0, "Launch begins on pad with full tank")
	flight.ignition.pressed.emit()
	check(flight.ignite_wait.running() and not flight.launched and body.freeze, "The clamps hold while the engines spool up")
	for frame in 240:
		if flight.launched: break
		await physics_frame
	for frame in 120:
		await physics_frame
	var altitude := body.position.y
	var fuel := body.fuel
	var speed := body.linear_velocity.y
	check(altitude > 10.0 and speed > 12.0, "Rocket lifts under Jolt")
	check(absf(fuel - (560.0 - 2.0 * 26000.0 / (255.0 * RocketForces.STANDARD_GRAVITY))) < 0.6,
		"Two-second fuel consumption matches impulse model")
	check(absf(body.mass - stack.dry_mass - fuel) < 0.18, "Body mass follows fuel within one physics tick")
	check(flight.portrait.mood == "EXCITED", "Liftoff expression")
	check(flight.exhaust.power > .99, "Full thrust plume")
	body.fuel = 0.01
	for frame in 4:
		await physics_frame
	check(body.fuel == 0.0 and body.delivered_thrust == 0.0, "Thrust stops when fuel is gone")
	check(is_equal_approx(body.mass, stack.dry_mass), "Dry body mass after depletion")
	check(flight.exhaust.power < 1, "Cutoff fades exhaust")
	for frame in 47:
		await physics_frame
	check(flight.portrait.mood == "NO_FUEL" and flight.exhaust.power == 0, "Dry tank reaction")
	for frame in 283:
		await physics_frame
		if body.broken:
			break
	await process_frame
	await process_frame
	print("Impact ",body.impact_speed," pieces ",flight.debris.size())
	check(body.broken and flight.debris.size() == 3, "Hard landing splits modules once")
	check(body.throttle == 0 and body.freeze, "Crash disables control")
	check(flight.portrait.mood == "CRASH", "Pip responds to crash")
	for frame in 48:
		await physics_frame
	check(flight.debris.size() == 3 and absf(flight.debris[1].position.x - flight.debris[2].position.x) > .5,
		"Debris separates on ground without duplicate spawning")
	# v0.0.31: no free ride home from a wreck, so leave as the pause menu does.
	flight._return_to_hangar()
	check(current_scene==flight,"Wreck stays at the pad")
	root.get_node("Navigation").open("res://scenes/hall.tscn")
	await scene_changed
	check(current_scene.name == &"Hall", "Return to hall")
	for frame in 90: await physics_frame
	current_scene._launch()
	await scene_changed
	flight = current_scene
	body = flight.rocket
	body.freeze = false
	body.linear_velocity = Vector3.DOWN * 2
	for frame in 45:
		await physics_frame
	check(not body.broken and body.impact_speed > 0 and body.position.y > -.1,"Soft touchdown")
	print("Soft impact ",body.impact_speed)
	var portrait = flight.portrait
	body.freeze = true
	body.position.y = 25
	body.linear_velocity = Vector3.ZERO
	for sample in [["IDLE",0,0,false],["ZERO_G",0,0,true],["NERVOUS",.8,0,true],
			["SCARED",2,0,true],["HIGH_G",0,3,true]]:
		body.angular_velocity = Vector3.UP * sample[1]
		body.delivered_thrust = body.mass * 9.80665 * sample[2]
		body.write_telemetry(flight.telemetry,sample[3])
		for tick in 90:
			portrait.react(flight.telemetry,1.0/60)
		check(portrait.mood == sample[0],"Reaction " + sample[0])
	print("After 120 frames: %.2f m, %.2f m/s, %.2f kg fuel. Failures: %d" % [
		altitude, speed, fuel, failures
	])
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
