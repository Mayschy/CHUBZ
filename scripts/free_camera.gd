extends Camera3D
## Navigates the construction editor independently of part selection.

var speed: float = 5.0
var velocity: Vector3 = Vector3.ZERO
var looking: bool = false
var angles: Vector3 = Vector3.ZERO
var destination: Vector3 = Vector3.ZERO
var focusing: bool = false
var cursor: Vector2 = Vector2.ZERO


func focus(center: Vector3, radius: float) -> void:
	angles = Vector3(-.14, .26, 0)
	destination = center + Basis.from_euler(angles).z * maxf(2.4, radius * 2.45)
	focusing = true


func release_mouse() -> void:
	if looking:
		looking = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		Input.warp_mouse(cursor)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE:
		release_mouse()


func handle(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				cursor = event.position
				looking = true
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else:
				release_mouse()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			speed = clampf(speed * (1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else .8), .4, 40)
	if looking and event is InputEventMouseMotion:
		focusing = false
		angles.y -= event.screen_relative.x * .003
		angles.x = clampf(angles.x - event.screen_relative.y * .003, -1.54, 1.54)


func axis(a: Key, b: Key) -> float:
	return float(Input.is_physical_key_pressed(a)) - float(Input.is_physical_key_pressed(b))


func _process(delta: float) -> void:
	var weight := 1.0 - exp(-15 * delta)
	rotation = rotation.lerp(angles, weight)
	var motion := basis * Vector3(axis(KEY_D, KEY_A), 0, axis(KEY_S, KEY_W))
	motion.y += axis(KEY_E, KEY_Q)
	if motion.length_squared() > 0:
		focusing = false
	var boost := 3 if Input.is_physical_key_pressed(KEY_SHIFT) else 1
	velocity = velocity.lerp(motion.normalized() * speed * boost, weight)
	if focusing:
		position = position.lerp(destination, weight)
	else:
		position += velocity * delta
	position.y = maxf(.18, position.y)
