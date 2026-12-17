extends Node
## Breaks hulls into fragments and advances their gravity and buoyancy.

var flight: FlightSession


signal splash_requested(point: Vector3, strength: float, size: float)


func shatter(body: RocketBody) -> void:
	if not is_inside_tree():
		return
	if body==flight.rocket:
		flight.finished = true
		flight.success = false
		flight.portrait.landed = false
		flight.chart.hide()
		flight.ignition.disabled = true
		flight.throttle_command = 0
		flight._sample_mission()
		flight.mission.report("VEHICLE LOST")
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0
	body.hide()
	var stack := body.stack
	for i in stack.parts.size():
		var part := stack.parts[i]
		var piece := RigidBody3D.new()
		piece.physics_material_override = PhysicsMaterial.new()
		piece.physics_material_override.friction = .12
		piece.physics_material_override.bounce = .13
		piece.gravity_scale = 0
		var propellant: float = stack.entries[i].remaining if body.priority else part.propellant*body.fuel/maxf(1,stack.fuel_capacity)
		piece.mass = part.dry_mass+propellant
		var model := part.model.instantiate() as Node3D
		model.basis = RocketPart.orientation(stack.entries[i])
		piece.add_child(model)
		SetDressing.lights(model,part.id)
		var shape := CylinderShape3D.new()
		shape.radius = part.radius
		shape.height = part.height
		var collision := CollisionShape3D.new()
		collision.shape = shape
		piece.add_child(collision)
		var arm := body.basis * (stack.positions[i]-body.center_of_mass)
		piece.transform = body.transform.translated_local(stack.positions[i])
		piece.linear_velocity = body.incoming + body.incoming_spin.cross(arm)
		piece.angular_velocity = body.incoming_spin
		piece.continuous_cd = true
		flight.add_child(piece)
		piece.reset_physics_interpolation()
		var kick := clampf(body.impact_speed * .22,2.0,6.0)
		var direction := body.basis.x * (1 if i%2 else -1)
		piece.linear_velocity += direction * kick
		piece.angular_velocity += direction.cross(Vector3.UP) * kick * .55
		flight.debris.append(piece)
		get_tree().create_timer(15,false).timeout.connect(piece.queue_free)
	var source := preload("res://scripts/flight/exhaust.gd").new()
	flight.add_child(source)
	var burst := source.particles(true)
	burst.reparent(flight)
	source.queue_free()
	if body!=flight.rocket:
		flight.detached.erase(body)
		body.queue_free()
	burst.global_position = body.impact_point
	burst.one_shot = true
	burst.explosiveness = .94
	burst.finished.connect(burst.queue_free)
	burst.emitting = true
	var flash := OmniLight3D.new()
	flight.add_child(flash)
	flash.position = body.impact_point + Vector3.UP
	flash.light_color = Color("#ffb566")
	flash.light_energy = 12
	var fade := create_tween()
	fade.tween_property(flash,"light_energy",0,.28)
	fade.tween_callback(flash.queue_free)


## Loose debris sinks slowly through lakes and throws a small splash on entry.
func _sink(piece: RigidBody3D) -> void:
	var height := flight.world.altitude(piece.position)
	var flooded := height<Terrain.SEA and flight.ground.elevation_at(piece.position)<Terrain.SEA
	var was: bool = piece.get_meta("wet",false)
	if flooded:
		var up := flight.world.up(piece.position)
		if not was and -piece.linear_velocity.dot(up)>3:
			splash_requested.emit(piece.global_position,-piece.linear_velocity.dot(up)*.6,1.2)
		piece.apply_central_force(up*piece.mass*flight.world.gravity(piece.position).length()*.72-piece.linear_velocity*piece.mass*1.6)
	piece.set_meta("wet",flooded)



func track(bodies: Array) -> void:
	for piece in flight.debris:
		if is_instance_valid(piece):
			bodies.append(piece)
			piece.apply_central_force(flight.world.gravity(piece.position)*piece.mass)
			_sink(piece)
