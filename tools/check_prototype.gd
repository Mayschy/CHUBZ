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
	hangar.add_tank.pressed.emit()
	check(root.get_node("Workshop").tank_count == 2, "Hangar button adds a tank")
	hangar.remove_tank.pressed.emit()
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
