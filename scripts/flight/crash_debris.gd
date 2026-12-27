extends Node
## Breaks hulls into fragments and advances their gravity and buoyancy.
## The fire, smoke, sparks and dust of a crash are in scripts/fx/debris_fx.gd.

signal vehicle_lost
signal splash_requested(point: Vector3, strength: float, size: float)

const DebrisFx = preload("res://scripts/fx/debris_fx.gd")

var flight: FlightSession


func shatter(body: RocketBody) -> void:
	if not is_inside_tree():
		return
	if body==flight.rocket:
		vehicle_lost.emit()
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0
	body.hide()
	var stack := body.stack
	var up := flight.world.up(body.impact_point)
	var wet := flight.world.altitude(body.impact_point)<Terrain.tide()+1.5 and flight.ground.elevation_at(body.impact_point)<Terrain.tide()
	var spilled := 0.0
	var capacity := 0.0
	var pieces: Array[RigidBody3D] = []
	for i in stack.parts.size():
		var part := stack.parts[i]
		var piece := RigidBody3D.new()
		piece.physics_material_override = PhysicsMaterial.new()
		piece.physics_material_override.friction = .12
		piece.physics_material_override.bounce = .13
		piece.gravity_scale = 0
		var propellant: float = stack.entries[i].remaining if body.priority else part.propellant*body.fuel/maxf(1,stack.fuel_capacity)
		piece.mass = maxf(4.,part.dry_mass+propellant)
		spilled += propellant
		capacity += part.propellant
		var model := part.model.instantiate() as Node3D
		model.basis = RocketPart.orientation(stack.entries[i])
		piece.add_child(model)
		SetDressing.lights(model,part.id)
		var shape := CylinderShape3D.new()
		shape.radius = part.radius
		shape.height = part.height
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.basis = model.basis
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
		pieces.append(piece)
		_spill_cargo(body,i,kick)
	if body!=flight.rocket:
		flight.detached.erase(body)
		body.queue_free()
	var fire := clampf(.3+spilled/maxf(1.0,capacity),.3,1.3)
	DebrisFx.impact(flight,body.impact_point,up,fire,body.impact_speed,wet)
	for i in pieces.size():
		DebrisFx.trail(pieces[i],up,fire,i,wet)


## v18 cargo: crates of a broken G-01 bay tumble out with the wreck (debris, not cargo).
func _spill_cargo(body: RocketBody, index: int, kick: float) -> void:
	var cells := Cargo.contents(body.stack.entries[index])
	for slot in cells.size():
		var kind: String = cells[slot]
		if kind == "" or kind == "puffin":      # that one finds its way home
			continue
		var crate := RigidBody3D.new()
		crate.gravity_scale = 0
		crate.mass = Cargo.MASS[kind]
		crate.add_child(Cargo.crate_model(kind))
		var box := BoxShape3D.new()
		box.size = Vector3.ONE*Cargo.SIZE[kind]
		var collision := CollisionShape3D.new()
		collision.shape = box
		crate.add_child(collision)
		var local: Vector3 = body.stack.positions[index]+RocketPart.orientation(body.stack.entries[index])*CargoBay.slot_default(body.stack.entries[index].id,slot)
		crate.transform = body.transform.translated_local(local)
		var out := body.basis*(RocketPart.orientation(body.stack.entries[index])*Vector3.BACK)
		crate.linear_velocity = body.incoming+body.incoming_spin.cross(body.basis*(local-body.center_of_mass))+out*kick*1.3+Vector3(randf_range(-1,1),randf_range(0,1.5),randf_range(-1,1))
		crate.angular_velocity = Vector3(randf_range(-4,4),randf_range(-4,4),randf_range(-4,4))
		crate.continuous_cd = true
		flight.add_child(crate)
		crate.reset_physics_interpolation()
		flight.debris.append(crate)
		get_tree().create_timer(15,false).timeout.connect(crate.queue_free)


## Loose debris sinks slowly through lakes and throws a small splash on entry.
func _sink(piece: RigidBody3D) -> void:
	var height := flight.world.altitude(piece.position)
	var flooded := height<Terrain.tide() and flight.ground.elevation_at(piece.position)<Terrain.tide()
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
