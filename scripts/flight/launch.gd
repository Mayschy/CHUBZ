extends Node3D

var rocket: RocketBody
var camera := Camera3D.new()
var telemetry: Label
var crew: Label
var ignition: Button
var flame := MeshInstance3D.new()
var throttle_command := 0.0
var launched := false


func _ready() -> void:
	SetDressing.sky(self, false)
	SetDressing.ground(self, 4000, Color("#647d78"))
	SetDressing.box(self, Vector3(15, 0.03, 15), Vector3(0, -0.01, 0), Color("#364d55"))
	for side in [-1, 1]:
		SetDressing.box(self, Vector3(0.22, 0.02, 14),
			Vector3(side * 3, 0.01, 0), Color("#eaa250"))
	rocket = RocketBody.new()
	rocket.position.y = 0.02
	rocket.freeze = true
	rocket.configure(Workshop.flight_stack())
	add_child(rocket)
	_make_flame()
	add_child(camera)
	var rows := SetDressing.console(self, Vector2(48, 48))
	SetDressing.label(rows, "CHUBZ  /  FLIGHT", 36)
	telemetry = SetDressing.label(rows, "", 25)
	crew = SetDressing.label(rows, "Pip · Harness snug.", 23)
	ignition = SetDressing.button(rows, "Ignite [Space]", _ignite)
	ignition.disabled = rocket.fuel <= 0.0
	if ignition.disabled:
		crew.text = "Pip · Did we pack a tank?"
	SetDressing.label(rows, "W / S  Pitch     A / D  Yaw\nQ / E  Roll      Shift / Ctrl  Throttle\nT  Stability assist", 21)
	SetDressing.button(rows, "Return to workshop [Esc]", _return_to_hangar)
	_follow_camera(1.0)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	match event.physical_keycode:
		KEY_SPACE:
			_ignite()
		KEY_T:
			rocket.stabilization = not rocket.stabilization
		KEY_ESCAPE:
			_return_to_hangar()


func _physics_process(delta: float) -> void:
	if not launched:
		return
	throttle_command = clampf(throttle_command + delta * _axis(KEY_SHIFT, KEY_CTRL), 0.0, 1.0)
	rocket.throttle = throttle_command
	rocket.steering = Vector3(_axis(KEY_W, KEY_S), _axis(KEY_Q, KEY_E), _axis(KEY_A, KEY_D))


func _process(delta: float) -> void:
	_follow_camera(1.0 - exp(-8.0 * delta))
	flame.visible = rocket.delivered_thrust > 0.0
	flame.get_parent().scale.y = maxf(0.01, rocket.delivered_thrust / RocketStack.ENGINE.thrust)
	var altitude := maxf(rocket.position.y, 0)
	var speed := rocket.linear_velocity.length()
	telemetry.text = "Altitude    %7.1f m\nSpeed       %7.1f m/s\nFuel        %7.1f kg\nThrottle    %7.0f %%\nStability   %s" % [
		altitude, speed, rocket.fuel, throttle_command * 100,
		"ON" if rocket.stabilization else "OFF"
	]
	if launched:
		if rocket.fuel <= 0.0:
			crew.text = "Pip · It got very quiet."
		elif rocket.angular_velocity.length() > 0.85:
			crew.text = "Pip · Which way was up?"
		elif rocket.delivered_thrust > rocket.mass * 17:
			crew.text = "Pip · My cheeks are vibrating."
		else:
			crew.text = "Pip · Flight systems nominal. Probably."


func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))


func _ignite() -> void:
	if launched or rocket.fuel <= 0.0:
		return
	launched = true
	throttle_command = 1.0
	rocket.throttle = 1.0
	rocket.freeze = false
	ignition.disabled = true


func _return_to_hangar() -> void:
	get_tree().change_scene_to_file("res://scenes/hangar.tscn")


func _follow_camera(weight: float) -> void:
	var target := rocket.position + Vector3.UP * minf(rocket.stack.height * 0.5, 4.0)
	var view := target + Vector3(9, 3.2, maxf(10.0, rocket.stack.height * 1.2))
	camera.position = camera.position.lerp(view, weight)
	camera.look_at(target - Vector3.RIGHT * 1.8)


func _make_flame() -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.34
	mesh.bottom_radius = 0.0
	mesh.height = 1.5
	flame.mesh = mesh
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("#ffc168")
	flame.material_override = material
	var nozzle := Node3D.new()
	nozzle.position.y = 0.08
	flame.position.y = -0.75
	flame.visible = false
	nozzle.add_child(flame)
	rocket.add_child(nozzle)
