extends Node
## Runs stage actions and transfers rigid-body state across separations.

const CONTACT_DELAY := .45

## After a separation: the cut uids, the new bodies (in creation order) and the
## old body (freed at the end of the frame). Only the online flight listens.
signal separated(cuts: Array, bodies: Array, old: RocketBody)

var flight: FlightSession
var _listed: String
var _listed_rocket: RocketBody
var _listed_stage := -1


## Actions still ahead, for the HUD. The rows never change in flight, only the
## stage counter and, after a separation, the rocket.
func remaining() -> String:
	if _listed_rocket!=flight.rocket or _listed_stage!=flight.stage:
		_listed_rocket = flight.rocket
		_listed_stage = flight.stage
		_listed = _pending()
	return _listed


func _pending() -> String:
	var pending := []
	for row in flight.rocket.stack.entries:
		var action := Workshop.part(row).action()
		if action and row.stage>=flight.stage:
			pending.append("%d %s" % [row.stage+1,action])
		if row.stop>=flight.stage:
			pending.append("%d Stop" % (row.stop+1))
	pending.sort_custom(func(a,b): return a.naturalnocasecmp_to(b)<0)
	if pending.is_empty():
		return "No actions left"
	return "%d left   %s" % [pending.size()," · ".join(pending.slice(0,3))]


func ready() -> bool:
	# Online the cockpit may belong to another player: ask the net layer.
	var away: bool = flight.net.pilot_away() if flight.net else flight.boarding.outside
	return not (flight.eva_busy() or away or flight.rocket.broken or flight.stage>=Workshop.stages)


func ignite() -> void:
	if not ready():
		return
	if not flight.launched:
		flight.launched = true
		flight.throttle_command = 1.0
		flight.rocket.throttle = 1.0
		flight.rocket.freeze = false
	var cuts := []
	for row in flight.rocket.stack.entries:
		if row.stop==flight.stage:
			row.active = false
		if row.stage!=flight.stage:
			continue
		match Workshop.part(row).action():
			"Start": row.active = true
			"Split": cuts.append(row.uid)
	flight.stage += 1
	if cuts:
		separate(cuts)


func separate(cuts: Array) -> void:
	var old := flight.rocket
	old.bus.store_energy()
	var groups := Workshop.groups(old.stack.entries,cuts)
	if groups.size()<2:
		return
	var fraction := old.fuel/old.stack.fuel_capacity if old.stack.fuel_capacity>0 else 0.0
	var bodies := []
	var former_neighbors := old.get_collision_exceptions()
	var previous_center := old.transform*old.center_of_mass
	var old_frame := old.get_global_transform_interpolated()*(Vector3.UP*old.stack.height*.5)+flight.framing
	old.collision_layer = 0
	old.collision_mask = 0
	old.hide()
	for rows in groups:
		if old.priority:
			rows.sort_custom(func(a,b): return a.pos.y<b.pos.y)
		var body := RocketBody.new()
		var stack := RocketStack.from_rows(rows,Workshop.CATALOG)
		body.world = flight.world
		body.configure(stack)
		body.bus.opened=old.bus.opened
		body.bus.extension=old.bus.extension
		if not body.priority: body.fuel = stack.fuel_capacity*fraction
		body._update_mass()
		body.transform = old.transform.translated_local(stack.origin-old.stack.origin)
		body.controlled = stack.parts.has(RocketStack.CAPSULE)
		body.stabilization = old.stabilization
		body.throttle = old.throttle
		body.angular_velocity = old.angular_velocity
		var arm := body.transform*body.center_of_mass-previous_center
		body.linear_velocity = old.linear_velocity+old.angular_velocity.cross(arm)
		body.incoming = body.linear_velocity
		body.incoming_spin = body.angular_velocity
		body.shattered.connect(flight._crash.bind(body))
		flight.add_child(body)
		body.reset_physics_interpolation()
		bodies.append(body)
		for neighbor in former_neighbors:
			if is_instance_valid(neighbor):
				body.add_collision_exception_with(neighbor)
				neighbor.add_collision_exception_with(body)
				get_tree().create_timer(CONTACT_DELAY,false).timeout.connect(restore_contact.bind(body,neighbor))
		if body.controlled:
			flight.rocket = body
			flight.framing = old_frame-body.transform*(Vector3.UP*stack.height*.5)
			body.recovery.chute_state = old.recovery.chute_state
			body.recovery.inflation = old.recovery.inflation
			body.recovery.drogue = old.recovery.drogue
			body.recovery.drogue_failed = old.recovery.drogue_failed
		else:
			flight.detached.append(body)
	for i in bodies.size():
		var body: RocketBody = bodies[i]
		for j in i:
			var other: RocketBody = bodies[j]
			body.add_collision_exception_with(other)
			other.add_collision_exception_with(body)
			get_tree().create_timer(CONTACT_DELAY,false).timeout.connect(restore_contact.bind(body,other))
		if body==flight.rocket:
			continue
		var delta_pos := body.stack.origin-flight.rocket.stack.origin
		var radial := Vector3(delta_pos.x,0,delta_pos.z)
		var axis := radial.normalized() if radial.length()>.1 else Vector3.DOWN
		var impulse := old.basis*axis*flight.separation_impulse
		body.apply_central_impulse(impulse)
		flight.rocket.apply_central_impulse(-impulse)
	old.queue_free()
	flight.portrait.separation = 1.5
	separated.emit(cuts,bodies,old)


## Either body can be freed before the timer fires. Validate before casting.
func restore_contact(a: Variant, b: Variant) -> void:
	if is_instance_valid(a) and is_instance_valid(b):
		a.remove_collision_exception_with(b)
		b.remove_collision_exception_with(a)
