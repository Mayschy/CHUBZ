extends Node3D

var rocket: RocketBody
var camera := Camera3D.new()
var telemetry: Label
var crew: Label
var ignition: Button
var exhaust := preload("res://scripts/flight/exhaust.gd").new()
var portrait := preload("res://scenes/pip_cam.tscn").instantiate()
var debris := []
var framing := Vector3.ZERO
var camera_target := Vector3.ZERO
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
	rocket.reset_physics_interpolation()
	rocket.shattered.connect(_crash)
	rocket.add_child(exhaust)
	exhaust.reset_physics_interpolation()
	camera.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	_setup_portrait()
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
	if not launched or rocket.broken:
		return
	throttle_command = clampf(throttle_command + delta * _axis(KEY_SHIFT, KEY_CTRL), 0.0, 1.0)
	rocket.throttle = throttle_command
	rocket.steering = Vector3(_axis(KEY_W, KEY_S), _axis(KEY_Q, KEY_E), _axis(KEY_A, KEY_D))


func _process(delta: float) -> void:
	_follow_camera(1.0 - exp(-10.0 * delta))
	exhaust.drive(rocket.delivered_thrust / RocketStack.ENGINE.thrust, delta)
	portrait.react(rocket,launched,delta)
	if rocket.broken:
		telemetry.text = "Vehicle lost   /   %.1f m/s impact" % rocket.impact_speed
		crew.text = "Pip - I found the ground."
		return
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
	if rocket.broken or launched or rocket.fuel <= 0.0:
		return
	launched = true
	throttle_command = 1.0
	rocket.throttle = 1.0
	rocket.freeze = false
	ignition.disabled = true


func _return_to_hangar() -> void:
	get_tree().change_scene_to_file("res://scenes/hangar.tscn")


func _follow_camera(weight: float) -> void:
	var pose := rocket.get_global_transform_interpolated()
	var center := pose * (Vector3.UP * rocket.stack.height * .5)
	if not rocket.broken:
		# Interpolate translation once. Filter only the bounded framing offset.
		var offset := -pose.basis.y * exhaust.power * .85
		framing = framing.lerp(offset,weight)
		camera_target = center + framing
	var distance := maxf(7.5, rocket.stack.height * 1.26)
	camera.position = camera_target + Vector3(.56,.24,1) * distance
	camera.look_at(camera_target - Vector3.RIGHT * .75)


func _setup_portrait() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var frame := PanelContainer.new()
	layer.add_child(frame)
	frame.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	frame.offset_left = -352
	frame.offset_top = -352
	frame.offset_right = -32
	frame.offset_bottom = -32
	var border := StyleBoxFlat.new()
	border.border_color = Color("#58bcba")
	border.set_border_width_all(3)
	frame.add_theme_stylebox_override("panel",border)
	var view := SubViewportContainer.new()
	frame.add_child(view)
	view.stretch = true
	view.add_child(portrait)
	portrait.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	var label := Label.new()
	layer.add_child(label)
	label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	label.position = Vector2(1570,693)
	label.text = "PIP CAM"
	label.add_theme_font_size_override("font_size",22)


func _crash() -> void:
	ignition.disabled = true
	rocket.freeze = true
	rocket.collision_layer = 0
	rocket.collision_mask = 0
	rocket.hide()
	throttle_command = 0
	var stack := rocket.stack
	for i in stack.parts.size():
		var part := stack.parts[i]
		var piece := RigidBody3D.new()
		piece.physics_material_override = PhysicsMaterial.new()
		piece.physics_material_override.friction = .12
		piece.physics_material_override.bounce = .13
		piece.mass = part.dry_mass + part.propellant * rocket.fuel / stack.fuel_capacity
		var model := part.model.instantiate() as Node3D
		model.rotation.y = stack.turns[i] * PI/2
		piece.add_child(model)
		var shape := CylinderShape3D.new()
		shape.radius = part.radius
		shape.height = part.height
		var collision := CollisionShape3D.new()
		collision.shape = shape
		piece.add_child(collision)
		var arm := rocket.basis.y * (stack.centers[i] - rocket.center_of_mass.y)
		piece.transform = rocket.transform.translated_local(Vector3.UP * stack.centers[i])
		piece.linear_velocity = rocket.incoming + rocket.incoming_spin.cross(arm)
		piece.angular_velocity = rocket.incoming_spin
		piece.continuous_cd = true
		add_child(piece)
		piece.reset_physics_interpolation()
		var kick := clampf(rocket.impact_speed * .22,2.0,6.0)
		var direction := rocket.basis.x * (1 if i%2 else -1)
		piece.linear_velocity += direction * kick
		piece.angular_velocity += direction.cross(Vector3.UP) * kick * .55
		debris.append(piece)
		get_tree().create_timer(15).timeout.connect(piece.queue_free)
	var burst := exhaust.particles(true)
	burst.reparent(self)
	burst.global_position = rocket.impact_point
	burst.one_shot = true
	burst.explosiveness = .94
	burst.finished.connect(burst.queue_free)
	burst.emitting = true
	var flash := OmniLight3D.new()
	add_child(flash)
	flash.position = rocket.impact_point + Vector3.UP
	flash.light_color = Color("#ffb566")
	flash.light_energy = 12
	var fade := create_tween()
	fade.tween_property(flash,"light_energy",0,.28)
	fade.tween_callback(flash.queue_free)
