class_name RocketBody
extends RigidBody3D

var stack: RocketStack
var fuel := 0.0
var throttle := 0.0
var steering := Vector3.ZERO
var stabilization := true
var delivered_thrust := 0.0


func configure(design: RocketStack) -> void:
	stack = design
	fuel = stack.fuel_capacity
	stack.assemble(self, true)
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	_update_mass()
	continuous_cd = true
	can_sleep = false
	linear_damp_mode = DAMP_MODE_REPLACE
	angular_damp_mode = DAMP_MODE_REPLACE


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var engine := stack.parts[0]
	var burn := RocketForces.fuel_burn(
		engine.thrust * throttle, engine.specific_impulse, fuel, state.step
	)
	fuel -= burn
	delivered_thrust = burn * engine.specific_impulse * RocketForces.STANDARD_GRAVITY / state.step
	# All nozzles and tank masses in this stack lie on the thrust axis.
	state.apply_central_force(state.transform.basis.y * delivered_thrust)
	state.apply_central_force(RocketForces.drag(state.linear_velocity, state.transform.origin.y, 0.75))
	state.apply_torque(state.transform.basis * steering * mass * 2.5)
	if stabilization:
		state.apply_torque(-state.angular_velocity * mass * 1.8)


func _physics_process(_delta: float) -> void:
	# Set Jolt mass properties outside its integration callback.
	_update_mass()


func _update_mass() -> void:
	mass = stack.dry_mass + fuel
	center_of_mass = Vector3.UP * stack.center_y(fuel)
