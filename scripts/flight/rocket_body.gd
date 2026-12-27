class_name RocketBody
extends RigidBody3D
## Integrates forces, mass changes and contacts for one rigid rocket assembly.
## Publishes the physical part of the display snapshot without advancing the simulation.

signal shattered

const WATER_CRASH := 30.0     # vertical m/s that shatters the hull on entry
const BUOYANCY := 1.75        # weight a fully flooded hull displaces (arcade water)
const Telemetry = preload("res://scripts/flight/telemetry.gd")
const FLOATING_FRACTION := .02

## Normal contact speed that shatters the hull. A safe touchdown is at most
## FlightSession.SAFE_TOUCHDOWN_SPEED (9 m/s); 9..12 is a hard but survivable landing.
@export var crash_speed := 12.0
## Share of the spin (lever-arm) part of a contact speed that counts as impact.
## A hull toppling onto its side after touchdown swings its nose into the ground
## far faster than its centre of mass falls; that is a tip-over, not a crash.
const SPIN_IMPACT_SHARE := .5
## Settling assist on the ground: while nearly upright and slow, the base digs in
## and the hull is held up like a gyro instead of rolling off a gentle slope.
const SETTLE_TILT := deg_to_rad(18.0)
const SETTLE_RATE := 3.2
var world := preload("res://scripts/flight/world.gd").new()
var previous_half_step := 0.0
var residual: Vector3 = Vector3.ZERO
var specific_force:=Vector3.ZERO
var proper_g: float = 0.0

var gear_down: bool = false

var broken: bool = false
var incoming: Vector3 = Vector3.ZERO
var incoming_spin: Vector3 = Vector3.ZERO
var impact_speed: float = 0.0
var impact_point: Vector3 = Vector3.ZERO
## Strongest normal contact speed of the latest physics tick (diagnostics, tests).
var contact_speed: float = 0.0
var recovery := preload("res://scripts/flight/reentry.gd").new()
var engines: Dictionary = {}
var on_ground: bool = false
var touchdown: float = 0.0
var controlled: bool = true
var stack: RocketStack
var has_chute := false
const Aerodynamics = preload("res://scripts/flight/aerodynamics.gd")
var aero: Aerodynamics
var priority: bool = false
var wings:Array[Node3D]=[]
var bus := preload("res://scripts/flight/power_bus.gd").new()
var fuel: float = 0.0
var throttle: float = 0.0
var steering: Vector3 = Vector3.ZERO
var stabilization: bool = true
var rcs := preload("res://scripts/flight/rcs.gd").new()
var push: Vector3 = Vector3.ZERO    # sideways command for the R-4 blocks, rocket space
var delivered_thrust: float = 0.0
var wet: float = 0.0                # submerged volume fraction
var splash: float = 0.0             # entry speed of the latest splash, consumed by the flight scene
var shaper := Terrain.main()
## v22: an online client's copy, placed every tick by FlightNet from the host's
## state. Never snapped to the pad height (see _physics_process).
var puppet: bool = false


var tow := Callable()          # Halfway Station holds the ship (orbital.gd): sets both velocities
var gear_stuck := false        # career: a jammed leg (faults.gd)


func toggle_legs() -> void:
	if gear_stuck: return
	gear_down = not gear_down
	for row in stack.entries:
		if RocketPart.leg(row.id): row.deployed = gear_down


func altitude() -> float:
	return world.altitude(position)


func up() -> Vector3:
	return world.up(position)


func configure(design: RocketStack) -> void:
	gravity_scale = 0
	max_contacts_reported = 8
	stack = design
	bus.configure(stack.entries)
	rcs.configure(stack)
	has_chute = stack.entries.any(func(row): return row.id in ["chute","side_chute","drogue"])
	aero = Aerodynamics.new(stack)
	gear_down = stack.entries.any(func(row): return row.get("deployed",false))
	priority = stack.entries.any(func(row): return row.get("bottom_first",false) or row.id in ["booster","big_booster"])
	fuel = stack.fuel_capacity
	if priority:
		fuel = 0
		for i in stack.entries.size():
			var row: Dictionary = stack.entries[i]
			row.bottom_first = true
			row.remaining = row.get("remaining",stack.parts[i].propellant)
			fuel += row.remaining
	stack.assemble(self, true)
	recovery.configure(stack)
	add_child(recovery)
	if rcs.fitted():
		var jets := preload("res://scripts/fx/rcs_jets.gd").new()
		jets.rcs = rcs
		add_child(jets)
	for node in get_children():
		for panel in bus.panels:
			if node.get_meta("part_uid",-1)==panel.uid:
				var wing=preload("res://scripts/flight/solar_wing.gd").new()
				wing.large=panel.id=="sunbook"
				node.add_child(wing)
				wings.append(wing)
	for i in stack.parts.size():
		var part := stack.parts[i]
		if part.thrust<=0:
			continue
		var plume := preload("res://scripts/flight/exhaust.gd").new()
		for node in get_children():
			if node.get_meta("part_uid",-1) == stack.entries[i].uid:
				if part.id=="quad":
					for x in [-.57,.57]:
						for z in [-.57,.57]:
							var jet := plume
							if x>0 or z>0:
								jet = preload("res://scripts/flight/exhaust.gd").new()
								plume.companions.append(jet)
								add_child(jet)
							jet.mount(node,part,Vector3(x,0,z))
				else:
					plume.mount(node,part)
				break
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
	contact_speed = 0.0
	for i in state.get_contact_count():
		# A Chubz is a kinematic body that may be placed right against the hull
		# (exit, crew pod hatch): its teleport is not an impact on the rocket.
		if state.get_contact_collider_object(i) is CharacterBody3D:
			continue
		var normal := state.get_contact_local_normal(i)
		var point := state.get_contact_local_position(i)
		# Contact positions are global; measure the lever arm from the global centre
		# of mass, or any spin multiplies the distance to the floating origin.
		var swing := incoming_spin.cross(point - state.transform.origin - state.center_of_mass)
		var relative := incoming + swing - state.get_contact_collider_velocity_at_position(i)
		# A K-9 foot swallows part of the blow, for the hull and for the landing report.
		var share: float = stack.hardware.absorb(self,state.get_contact_local_shape(i)) if stack.hardware.cushioned else 1.0
		if state.get_contact_collider_object(i) is StaticBody3D and not state.get_contact_collider_object(i).has_meta("orbital"):
			on_ground = true
			touchdown = maxf(touchdown,relative.length()*share)
		var spin_part := -swing.dot(normal)
		var hit := -relative.dot(normal)
		if spin_part>0:
			hit -= spin_part*(1.0-SPIN_IMPACT_SHARE)
		hit *= share
		contact_speed = maxf(contact_speed,hit)
		impact_speed = maxf(impact_speed,hit)
		if impact_speed >= crash_speed:
			_break_up(point)
			return
	incoming = state.linear_velocity
	incoming_spin = state.angular_velocity
	if _water(state):
		return
	# Compensated kick before Jolt drifts the local position.
	# Jolt reports the previous step at a warp transition. Centre the
	# gravity kick by advancing half a long step on entry and undoing it
	# on exit. The two corrections cancel at constant warp.
	var half_step := state.step*.5 if state.step > .1 and altitude() > 70000.0 else 0.0
	var dv := world.gravity(state.transform.origin)*(state.step+half_step-previous_half_step)+residual
	previous_half_step = half_step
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
	_burn(state.step)
	if tow.is_valid():
		# Held by the station. No force may stay in the queue: over the long steps of x100 the
		# damping alone threw the ship round its axis at every tick.
		delivered_thrust = 0.0
		specific_force = Vector3.ZERO
		proper_g = 0.0
		tow.call(state)
		return
	var push_sum := Vector3.ZERO
	delivered_thrust = 0.0
	for i in engines:
		var row: Dictionary = stack.entries[i]
		var force: float = stack.parts[i].thrust*row.power
		delivered_thrust += force
		var kick := RocketPart.orientation(row).y*force          # a lying engine pushes sideways
		push_sum += kick
		state.apply_force(state.transform.basis*kick,state.transform.basis*stack.positions[i])
	var axes := state.transform.basis
	var drag := axes*aero.solve(axes.transposed()*state.linear_velocity,
		axes.transposed()*state.angular_velocity,center_of_mass,RocketForces.air(height),mass)
	state.apply_central_force(drag)
	state.apply_torque(axes*aero.torque)
	specific_force=(drag+axes*push_sum+recovery.braking)/mass
	proper_g=specific_force.length()/RocketForces.STANDARD_GRAVITY
	state.apply_torque(state.transform.basis * steering * mass * 2.5)
	if controlled and stabilization:
		state.apply_torque(-state.angular_velocity * mass * 1.8)
	if controlled and rcs.fitted():
		rcs.step(steering,push,axes.transposed()*state.angular_velocity,center_of_mass,mass,
			RocketForces.air(height),stabilization and not on_ground,state.step)
		state.apply_torque(axes*rcs.torque)
		state.apply_central_force(axes*rcs.force)
		specific_force += axes*rcs.force/mass
		proper_g = specific_force.length()/RocketForces.STANDARD_GRAVITY
	if on_ground and wet<=0:
		_settle(state)


func _break_up(point: Vector3) -> void:
	impact_point = point
	broken = true
	throttle = 0
	delivered_thrust = 0
	steering = Vector3.ZERO
	push = Vector3.ZERO
	shattered.emit.call_deferred()


## Holds a slow, nearly upright hull on its base (critically damped about the
## local vertical, scaled by the inertia so tall and short stacks behave alike).
func _settle(state: PhysicsDirectBodyState3D) -> void:
	var axis := state.transform.basis.y
	var vertical := world.up(state.transform.origin)
	var tilt := acos(clampf(axis.dot(vertical),-1,1))
	if tilt>SETTLE_TILT or state.linear_velocity.length()>4.0 or throttle>0:
		return
	var lean := axis.cross(vertical)
	if lean.length_squared()>1e-8:
		lean = lean.normalized()*tilt
	var alpha := lean*SETTLE_RATE*SETTLE_RATE-state.angular_velocity*2.0*SETTLE_RATE
	state.apply_torque(state.inverse_inertia_tensor.inverse()*alpha)


## Arcade buoyancy: every part pushes up in proportion to its flooded share,
## applied at the part so a floating hull rights itself or lolls comically.
## Returns true when the entry was violent enough to break the vehicle.
func _water(state: PhysicsDirectBodyState3D) -> bool:
	var origin := state.transform.origin
	var height := world.altitude(origin)
	var reach := stack.height+4.0
	if height>Terrain.tide()+reach or shaper.elevation_v(world.radial(origin))>=Terrain.tide():
		wet = 0.0
		return false
	var up := world.up(origin)
	var total := 0.0
	var flooded := 0.0
	var forces := []
	for i in stack.parts.size():
		var part := stack.parts[i]
		var axis := (state.transform.basis*RocketPart.orientation(stack.entries[i]).y).normalized()
		var lean := absf(axis.dot(up))
		var half := lean*part.height*.5+sqrt(maxf(0,1-lean*lean))*part.radius
		var at := state.transform.basis*stack.positions[i]
		var depth := Terrain.tide()-(height+at.dot(up))
		var share := clampf((depth+half)/maxf(.05,2*half),0,1)
		var volume := PI*part.radius*part.radius*part.height
		total += volume
		flooded += share*volume
		if share>0:
			forces.append([share*volume,at])
	if total<=0:
		return false
	var fraction := flooded/total
	if fraction>0 and wet<=0:
		var entry := maxf(0,-state.linear_velocity.dot(up))
		splash = maxf(1.0,entry)
		touchdown = maxf(touchdown,entry)
		if entry>WATER_CRASH:
			# Only a breaking entry counts as impact: impact_speed persists and any
			# later contact compares it against crash_speed (12 m/s < WATER_CRASH).
			impact_speed = maxf(impact_speed,entry)
			_break_up(origin)
			wet = fraction
			return true
	wet = fraction
	if fraction<=0:
		return false
	on_ground = on_ground or fraction>FLOATING_FRACTION
	var weight := mass*world.gravity(origin).length()
	for f in forces:
		state.apply_force(up*weight*BUOYANCY*f[0]/total,f[1])
	state.apply_central_force(-state.linear_velocity*mass*1.4*fraction)
	state.apply_torque(-state.angular_velocity*mass*2.2*fraction)
	return false


func _physics_process(_delta: float) -> void:
	if not puppet and not broken: bus.advance(self,_delta)
	if not stack.hardware.legs.is_empty():
		stack.hardware.step(_delta)
		# A rocket frozen on the pad keeps its feet on the deck while the legs move.
		# v22: never a client's copy: far from the pad scene +Y is not "up" and
		# this moved it up to the floating-origin radius (512 m) during every
		# physics tick until FlightNet put it back. A guest stepping out (F runs
		# in a physics tick) left from the displaced hatch, metres to 100+ m
		# away, and its ladders were out of reach (owner's bugs, v0.0.21).
		if freeze and not broken and not puppet:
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
		moment += stack.positions[i]*(part.dry_mass+stack.load_of(i)+propellant)
	var centre := moment/mass
	if centre!=center_of_mass: center_of_mass = centre


func _process(delta: float) -> void:
	for wing in wings: wing.fold(bus.extension)
	for i in engines:
		engines[i].drive(0.0 if broken else stack.entries[i].get("power",0.0),delta)


# Solid grains burn independently, including after stage separation.
func _burn(dt: float) -> void:
	var demand := 0.0
	var reserved := 0.0
	var requested:=0.0
	if bus.plasma:
		for i in engines:
			var engine:Dictionary=stack.entries[i]
			if engine.id=="aurora" and engine.get("active",false) and not engine.get("fault",false):
				requested+=throttle*engine.limit/100.*RocketForces.aurora_limit(altitude())
	# Share the last fractional tick fairly across parallel plasma engines.
	var electric_limit:=minf(1.,bus.charge/(requested*dt)) if requested>0 else 0.
	for i in engines:
		var spec := stack.parts[i]
		var row: Dictionary = stack.entries[i]
		var full := spec.thrust*dt/(spec.specific_impulse*RocketForces.STANDARD_GRAVITY)
		if spec.solid:
			var used := minf(full,row.remaining) if row.get("active",false) else 0.0
			row.power = used/full
			row.remaining -= used
			reserved += row.remaining
		else:
			row.power = maxf(throttle,row.get("valve",0.))*row.limit/100.0 if row.get("active",false) and not row.get("fault",false) else 0.0
			if row.get("fire",false): row.power *= .6
			if spec.id=="aurora":
				row.power *= RocketForces.aurora_limit(altitude())
				row.power*=electric_limit
			demand += full*row.power
	var draw := minf(demand,fuel)
	if priority:
		draw = demand
		var liquid := 0.0
		for row in stack.entries:
			if row.id in ["booster","big_booster"]: continue
			var amount := minf(draw,row.remaining)
			row.remaining -= amount
			draw -= amount
			liquid += row.remaining
		fuel = reserved+liquid
		draw = demand-draw
	else:
		fuel -= draw
	if draw<demand:
		for i in engines:
			if not stack.parts[i].solid:
				stack.entries[i].power *= draw/demand
	if requested>0:
		bus.supply(requested*electric_limit*(draw/demand if demand>0 else 0.),dt)


# --- v20 station: refuelling ------------------------------------------------------

## Liquid propellant the tanks can hold. Solid grains (S-04) are not refillable.
func liquid_capacity() -> float:
	var total := 0.0
	for i in stack.parts.size():
		if not stack.parts[i].solid:
			total += stack.parts[i].propellant
	return total


## Liquid propellant on board now.
func liquid_fuel() -> float:
	if not priority:
		return fuel
	var total := 0.0
	for i in stack.parts.size():
		if not stack.parts[i].solid:
			total += float(stack.entries[i].get("remaining",0.0))
	return total


## Pumps up to `kg` of liquid propellant into the tanks; returns what went in.
## Per-part tanks (priority stacks) fill bottom first, the order they drain in;
## solid boosters keep whatever grain they have left.
func refuel(kg: float) -> float:
	if kg<=0.0 or broken:
		return 0.0
	var added := 0.0
	if not priority:
		added = clampf(stack.fuel_capacity-fuel,0.0,kg)
		fuel += added
	else:
		for i in stack.parts.size():
			var part := stack.parts[i]
			if part.solid or part.propellant<=0.0:
				continue
			var row: Dictionary = stack.entries[i]
			var have := float(row.get("remaining",0.0))
			var take := clampf(part.propellant-have,0.0,kg-added)
			row.remaining = have+take
			added += take
			if added>=kg:
				break
		fuel += added
	_update_mass()
	return added


## Fills every liquid tank to the brim. Returns the kilograms pumped.
func refuel_full() -> float:
	return refuel(liquid_capacity())


func active_count() -> int:
	var liquid := fuel
	for i in engines:
		if stack.parts[i].solid: liquid -= stack.entries[i].remaining
	var count := 0
	for i in engines:
		if stack.entries[i].get("active",false) and stack.entries[i].limit>0 and (
				stack.entries[i].remaining>0 if stack.parts[i].solid else liquid>0):
			count += 1
	return count


func write_telemetry(t: Telemetry, flying: bool) -> void:
	t.velocity = linear_velocity
	t.speed = linear_velocity.length()
	t.radial = world.radial(position+basis*center_of_mass)
	t.up = up()
	t.pose = get_global_transform_interpolated().basis
	t.basis = basis
	t.spin = angular_velocity.length()
	t.altitude_asl = altitude()
	t.air_top = world.top
	t.electric=bus
	t.nitrogen = rcs.supply()
	t.fuel = fuel
	t.capacity = stack.fuel_capacity
	t.mass = mass
	t.thrust = delivered_thrust
	t.load_g = 1 if freeze or on_ground else proper_g
	t.stabilization = stabilization
	t.launched = flying
	t.broken = broken
	t.active_engines = active_count()
	t.has_shield = recovery.has_shield
	t.shield_left = recovery.shield_left
	t.warning = recovery.warning
	t.on_ground = on_ground
	t.afloat = wet>FLOATING_FRACTION
	t.chute_state = recovery.chute_state if has_chute else ""
	t.status = recovery.status
	t.heat = recovery.heat
	t.heat_load = recovery.heat_load
	t.flux = recovery.flux
	t.inflation = recovery.inflation
	var isp := 0.0
	for i in engines:
		var row: Dictionary = stack.entries[i]
		if row.get("active",false) or not flying:
			isp = maxf(isp,stack.parts[i].specific_impulse)
	t.delta_v = isp*RocketForces.STANDARD_GRAVITY*log(1+fuel/stack.dry_mass)
