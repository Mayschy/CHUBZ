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
	for frame in 120:
		await physics_frame
	var altitude := body.position.y
	var fuel := body.fuel
	var speed := body.linear_velocity.y
	check(altitude > 10.0 and speed > 12.0, "Rocket lifts under Jolt")
	check(absf(fuel - (560.0 - 2.0 * 26000.0 / (255.0 * RocketForces.STANDARD_GRAVITY))) < 0.6,
		"Two-second fuel consumption matches impulse model")
	check(absf(body.mass - stack.dry_mass - fuel) < 0.18, "Body mass follows fuel within one physics tick")
	body.fuel = 0.01
	for frame in 4:
		await physics_frame
	check(body.fuel == 0.0 and body.delivered_thrust == 0.0, "Thrust stops when fuel is gone")
	check(is_equal_approx(body.mass, stack.dry_mass), "Dry body mass after depletion")
	flight._return_to_hangar()
	await scene_changed
	check(current_scene.name == &"Hangar", "Return to hangar")
	print("After 120 frames: %.2f m, %.2f m/s, %.2f kg fuel. Failures: %d" % [
		altitude, speed, fuel, failures
	])
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
