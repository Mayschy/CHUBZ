class_name RocketBody
extends RigidBody3D

signal shattered

@export var crash_speed := 12.0
var world := preload("res://scripts/flight/world.gd").new()
var residual := Vector3.ZERO
var proper_g := 0.0

var gear_down := false

func toggle_legs() -> void:
	gear_down = not gear_down
	for row in stack.entries:
		if row.id=="leg": row.deployed = gear_down

func altitude() -> float:
	return world.altitude(position)

func up() -> Vector3:
	return world.radial(position).normalized()

var broken := false
var incoming := Vector3.ZERO
var incoming_spin := Vector3.ZERO
var impact_speed := 0.0
var impact_point := Vector3.ZERO
var recovery := preload("res://scripts/flight/reentry.gd").new()
var engines := {}
var on_ground := false
var touchdown := 0.0
var controlled := true
var stack: RocketStack
var priority := false
var fuel := 0.0
var throttle := 0.0
var steering := Vector3.ZERO
var stabilization := true
var delivered_thrust := 0.0


func configure(design: RocketStack) -> void:
	gravity_scale = 0
	max_contacts_reported = 8
	stack = design
	gear_down = stack.entries.any(func(row): return row.get("deployed",false))
	priority = stack.entries.any(func(row): return row.get("bottom_first",false))
	fuel = stack.fuel_capacity
	if priority:
		fuel = 0
		for i in stack.entries.size():
			var row: Dictionary = stack.entries[i]
			row.bottom_first = true
			row.remaining = row.get("remaining",stack.parts[i].propellant)
			fuel += row.remaining
	stack.assemble(self, true)
	add_child(recovery)
	for i in stack.parts.size():
		var part := stack.parts[i]
		if part.thrust<=0:
			continue
		var plume := preload("res://scripts/flight/exhaust.gd").new()
		plume.basis = RocketPart.orientation(stack.entries[i])
		plume.position = stack.positions[i] - plume.basis.y*part.height/2
		plume.scale = Vector3.ONE * (1.5 if part.id=="heavy" else 1.0)
		add_child(plume)
		engines[i] = plume
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	_update_mass()
	continuous_cd = true
	can_sleep = false
	linear_damp_mode = DAMP_MODE_REPLACE
	angular_damp_mode = DAMP_MODE_REPLACE


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if broken:
		return
	on_ground = false
	for i in state.get_contact_count():
		var normal := state.get_contact_local_normal(i)
		var point := state.get_contact_local_position(i)
		var velocity := incoming + incoming_spin.cross(point - state.center_of_mass)
		var relative := velocity - state.get_contact_collider_velocity_at_position(i)
		if state.get_contact_collider_object(i) is StaticBody3D:
			on_ground = true
			touchdown = maxf(touchdown,relative.length())
		impact_speed = maxf(impact_speed,-relative.dot(normal))
		if impact_speed >= crash_speed:
			impact_point = point
			broken = true
			throttle = 0
			delivered_thrust = 0
			steering = Vector3.ZERO
			shattered.emit.call_deferred()
			return
	incoming = state.linear_velocity
	incoming_spin = state.angular_velocity
	# Compensated kick before Jolt drifts the local position.
	var dv := world.gravity(state.transform.origin)*state.step+residual
	var initial := state.linear_velocity
	state.linear_velocity = initial+dv
	residual = dv-(state.linear_velocity-initial)
	var height := world.altitude(state.transform.origin)
	recovery.step(self,state)
	if recovery.damaged:
		broken = true
		delivered_thrust = 0
		throttle = 0
		impact_point = state.transform.origin
		shattered.emit.call_deferred()
		return
	var demand := 0.0
	for i in engines:
		var spec := stack.parts[i]
		var row: Dictionary = stack.entries[i]
		row.power = throttle*row.limit/100.0 if row.get("active",false) else 0.0
		demand += spec.thrust*row.power*state.step/(spec.specific_impulse*RocketForces.STANDARD_GRAVITY)
	var supply := minf(1.0,fuel/demand) if demand>0 else 0.0
	if priority:
		var draw := demand
		for row in stack.entries:
			var amount := minf(draw,row.remaining)
			row.remaining -= amount
			draw -= amount
			if draw<=0: break
	fuel = maxf(0,fuel-demand)
	delivered_thrust = 0.0
	var axial_thrust := 0.0
	for i in engines:
		var row: Dictionary = stack.entries[i]
		row.power *= supply
		var force: float = stack.parts[i].thrust*row.power
		delivered_thrust += force
		if row.get("flipped",false): force = -force
		axial_thrust += force
		state.apply_force(state.transform.basis.y*force,state.transform.basis*stack.positions[i])
	var area := .75
	var fins := 0.0
	for part in stack.parts:
		if part.id=="shield" and engines.is_empty():
			area = lerpf(area,PI*part.radius*part.radius,smoothstep(.35,.95,recovery.wake.y))
		if part.id in ["wide","heavy","adapter"]:
			area = 1.65
		if part.id in ["wing","fin"]:
			fins += .34 if part.id=="wing" else .13
	var drag := RocketForces.drag(state.linear_velocity,height,area+fins*.2)
	state.apply_central_force(drag)
	proper_g = (drag+state.transform.basis.y*axial_thrust+recovery.braking).length()/mass/RocketForces.STANDARD_GRAVITY
	if fins>0:
		var axis := state.transform.basis.y
		var airflow := state.linear_velocity.normalized()
		var q := RocketForces.drag(state.linear_velocity,height,fins).length()
		state.apply_torque((axis.cross(airflow)*axis.dot(airflow)-state.angular_velocity*.3)*q)
	state.apply_torque(state.transform.basis * steering * mass * 2.5)
	if controlled and stabilization:
		state.apply_torque(-state.angular_velocity * mass * 1.8)


func _physics_process(_delta: float) -> void:
	if not stack.hardware.legs.is_empty():
		stack.hardware.step(_delta)
		if freeze and not broken:
			position.y = .02-stack.hardware.lowest_y()
	# Set Jolt mass properties outside its integration callback.
	_update_mass()


func _update_mass() -> void:
	mass = stack.dry_mass + fuel
	var moment := Vector3.ZERO
	var fraction := fuel/stack.fuel_capacity if stack.fuel_capacity>0 else 0.0
	for i in stack.parts.size():
		var part := stack.parts[i]
		var propellant: float = stack.entries[i].remaining if priority else part.propellant*fraction
		moment += stack.positions[i]*(part.dry_mass+propellant)
	center_of_mass = moment/mass


func _process(delta: float) -> void:
	for i in engines:
		engines[i].drive(0.0 if broken else stack.entries[i].get("power",0.0),delta)


func active_count() -> int:
	var count := 0
	for i in engines:
		if fuel>0 and stack.entries[i].get("active",false) and stack.entries[i].limit>0:
			count += 1
	return count
