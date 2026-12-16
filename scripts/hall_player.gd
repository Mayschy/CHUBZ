extends CharacterBody3D
## First-person Chubz. Movement is deliberately a little loose (smoothed
## acceleration, slow turning of momentum) but bounded and stable.

const PIP = preload("res://assets/models/pip.glb")
const WALK := 6.0
const RUN := 10.5
const JUMP := 6.0
const GRAVITY := 22.0
const EYE := 1.45
const BODY_LAYER := 1 << 19

var head := Node3D.new()
var camera := Camera3D.new()
var active := true
var look_x := 0.0
var forced_move := Vector2.ZERO   # test hook: replaces keyboard input when non-zero
var forced_jump := false


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1 | 2 | 16 | 32
	floor_max_angle = deg_to_rad(52)
	floor_constant_speed = true
	floor_block_on_wall = false
	floor_snap_length = .4
	var shape := CapsuleShape3D.new()
	shape.radius = .42
	shape.height = 1.75
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = .875
	add_child(collider)
	head.position.y = EYE
	add_child(head)
	camera.fov = 78
	camera.near = .05
	camera.far = 400
	camera.cull_mask = 0xFFFFF & ~BODY_LAYER
	head.add_child(camera)
	camera.current = true
	# The Chubz body exists for other players (and shadows) but is hidden from our own camera.
	var body := PIP.instantiate() as Node3D
	body.rotation.y = PI
	add_child(body)
	for mesh in body.find_children("*","MeshInstance3D",true,false):
		(mesh as MeshInstance3D).layers = BODY_LAYER


func _unhandled_input(event: InputEvent) -> void:
	if not active or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		turn(event.relative)


func turn(relative: Vector2) -> void:
	var nav := get_node_or_null("/root/Navigation")
	var sens: float = nav.options.sensitivity if nav else 1.0
	var flip: float = -1.0 if nav and nav.options.invert else 1.0
	rotation.y -= relative.x * .0026 * sens
	look_x = clampf(look_x - relative.y * .0026 * sens * flip,-1.45,1.45)
	head.rotation.x = look_x


func direction() -> Vector2:
	if forced_move != Vector2.ZERO:
		return forced_move
	var d := Vector2.ZERO
	if active:
		d.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		d.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	return d.limit_length(1.0)


func _physics_process(delta: float) -> void:
	var d := direction()
	var run := active and Input.is_physical_key_pressed(KEY_SHIFT)
	var wish := (transform.basis * Vector3(d.x,0,d.y)) * (RUN if run else WALK)
	var flat := Vector2(velocity.x,velocity.z)
	var goal := Vector2(wish.x,wish.z)
	# Loose feel: lazy acceleration, a bit more slide when stopping than when starting.
	var rate := 9.0 if d != Vector2.ZERO else 5.0
	flat = flat.lerp(goal,1.0 - exp(-rate * delta))
	velocity.x = flat.x
	velocity.z = flat.y
	if is_on_floor():
		velocity.y = 0.0
		if active and (Input.is_physical_key_pressed(KEY_SPACE) or forced_jump):
			velocity.y = JUMP
	else:
		velocity.y = maxf(velocity.y - GRAVITY * delta,-45.0)
	move_and_slide()
	# Never leave the building: if something goes wrong, go back to the spawn point.
	if position.y < -3.0:
		respawn()


func respawn() -> void:
	position = Vector3(0,.2,17)
	velocity = Vector3.ZERO
	rotation = Vector3.ZERO
	look_x = 0.0
	head.rotation = Vector3.ZERO


func ray(mask: int,distance: float) -> Dictionary:
	var from := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from,from - camera.global_basis.z * distance,mask)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)
