extends RefCounted
## The 20 Hz flight state: the host encodes the mission and every live
## RocketBody, clients decode the samples and put them on their frozen copies.
## Both sides must agree on this layout (see check_net_flight.gd).
## ints: stage, flags, landings, body count, then B_INTS per body;
## floats: throttle, duration, ceiling, peak, then B_FLOATS and the engine
## powers per body; coords: clock, then planet x, y, z per body.

const HZ := 20.0                  # states per second
const CHUTES := ["Packed", "Armed", "Deploying", "Deployed", "Damaged", "Cut", "Drogue"]
# body ints: id, flags, chute, active engines, engine count + R-4 block count << 8,
# then one int per R-4 block (rcs.gd pack)
const B_INTS := 5
# body floats: quat 4, velocity 3, spin, inflation, thrust, fuel, load_g,
# heat, heat_load, flux, shield_left, wake 3, hot_spot 3,
# charge, generation, draw, solar extension, solar command, drogue inflation
const B_FLOATS := 28
const BESIDE := 32               # mission flag: the place of Halfway Station follows the bodies
const ICY := 16                   # mission flag: the host flies in Kryos' frame


## Arguments of FlightNet.state(), from the host's simulation.
static func encode(flight: FlightSession, clock: float, list: Array) -> Array:
	var flags := int(flight.launched) | int(flight.finished) << 1 | int(flight.success) << 2 | int(flight.airborne) << 3 | int(flight.world.icy) << 4
	var beside: bool = flight.orbital.beside()
	flags |= int(beside) << 5
	var ints := PackedInt32Array([flight.stage, flags, flight.landings, list.size()])
	var floats := PackedFloat32Array([flight.throttle_command, flight.duration, flight.ceiling, flight.peak])
	var coords := PackedFloat64Array([clock])
	# v22: + the autopilot's status line (hop: "Refuel first: ..."), for a guest pilot's HUD.
	var texts := PackedStringArray([flight.pilot.mode, flight.rocket.recovery.status, flight.rocket.recovery.warning,
		String(flight.pilot.get("status")) if flight.pilot.get("status") != null else ""])
	for body: RocketBody in list:
		var r := body.recovery
		var bits := int(body.gear_down) | int(body.on_ground) << 1 | int(body.broken) << 2 | int(body.stabilization) << 3
		bits |= int(body.wet > RocketBody.FLOATING_FRACTION) << 4 | int(r.has_shield) << 5
		# Two signed gimbal commands in the unused upper bytes (zero at rest).
		bits |= (roundi(clampf(body.steering.x,-1,1)*127) & 255) << 8
		bits |= (roundi(clampf(body.steering.z,-1,1)*127) & 255) << 16
		var powers := []
		for i in body.engines:
			powers.append(float(body.stack.entries[i].get("power", 0.0)))
		ints.append_array([body.get_meta("net_id"), bits, CHUTES.find(r.chute_state), body.active_count(), powers.size() | body.rcs.rows.size() << 8])
		ints.append_array(body.rcs.pack())
		var q := body.global_basis.get_rotation_quaternion()
		var v := body.linear_velocity
		var load_g := 1.0 if body.freeze or body.on_ground else body.proper_g
		floats.append_array([q.x, q.y, q.z, q.w, v.x, v.y, v.z, body.angular_velocity.length(), r.inflation,
			body.delivered_thrust, body.fuel, load_g, r.heat, r.heat_load, r.flux, r.shield_left,
			r.wake.x, r.wake.y, r.wake.z, r.hot_spot.x, r.hot_spot.y, r.hot_spot.z,
			body.bus.charge,body.bus.generation,body.bus.draw,body.bus.extension,float(body.bus.opened),r.drogue])
		floats.append_array(powers)
		coords.append_array(flight.world.planet(body.global_position))
	if beside: coords.append_array(flight.orbital.coords(flight.orbital.clock))
	return [ints, floats, coords, texts]


## Bytes on the wire, roughly.
static func size(packet: Array) -> int:
	var total: int = packet[0].size() * 4 + packet[1].size() * 4 + packet[2].size() * 8 + packet[3].size() * 8
	for text in packet[3]:
		total += text.length()
	return total


## Mission values of a packet.
static func mission(ints: PackedInt32Array, floats: PackedFloat32Array, texts: PackedStringArray) -> Dictionary:
	return {"stage": ints[0], "flags": ints[1], "landings": ints[2], "throttle": floats[0],
		"duration": floats[1], "ceiling": floats[2], "peak": floats[3], "mode": texts[0],
		"status": texts[1], "warning": texts[2], "pilot_status": texts[3] if texts.size() > 3 else ""}


## net id -> sample [t, planet, quat, velocity, data] for snapshots.gd.
static func samples(ints: PackedInt32Array, floats: PackedFloat32Array, coords: PackedFloat64Array) -> Dictionary:
	var result := {}
	var i := 4
	var f := 4
	var c := 1
	for n in ints[3]:
		var id := ints[i]
		var count := ints[i + 4] & 255
		var blocks := ints[i + 4] >> 8
		var data := {"flags": ints[i + 1], "chute": ints[i + 2], "active": ints[i + 3],
			"spin": floats[f + 7], "inflation": floats[f + 8], "thrust": floats[f + 9], "fuel": floats[f + 10],
			"load_g": floats[f + 11], "heat": floats[f + 12], "heat_load": floats[f + 13], "flux": floats[f + 14],
			"shield_left": floats[f + 15], "wake": Vector3(floats[f + 16], floats[f + 17], floats[f + 18]),
			"hot_spot": Vector3(floats[f + 19], floats[f + 20], floats[f + 21]),
			"electric": floats.slice(f+22,f+28), "rcs": ints.slice(i + B_INTS, i + B_INTS + blocks),
			"powers": floats.slice(f + B_FLOATS, f + B_FLOATS + count)}
		var quat := Quaternion(floats[f], floats[f + 1], floats[f + 2], floats[f + 3]).normalized()
		var velocity := Vector3(floats[f + 4], floats[f + 5], floats[f + 6])
		result[id] = [coords[0], coords.slice(c, c + 3), quat, velocity, data]
		i += B_INTS + blocks
		f += B_FLOATS + count
		c += 3
	return result


static func apply_mission(flight: FlightSession, data: Dictionary) -> void:
	flight.stage = data.stage
	var flags: int = data.flags
	if flags & 1 and not flight.launched:
		flight.launched = true
	var air := flags & 8 != 0
	if air and not flight.airborne:
		flight.portrait.landed = false
	flight.airborne = air
	flight.finished = flags & 2 != 0
	flight.success = flags & 4 != 0
	flight.landings = data.landings
	flight.throttle_command = data.throttle
	flight.duration = data.duration
	flight.ceiling = data.ceiling
	flight.peak = data.peak
	flight.pilot.mode = data.mode
	if flight.pilot.get("status") != null:
		flight.pilot.set("status", data.pilot_status)
	flight.rocket.recovery.status = data.status
	flight.rocket.recovery.warning = data.warning


## Everything but the legs, which FlightNet reconciles with the pilot's own key.
static func apply_body(body: RocketBody, data: Dictionary) -> void:
	var flags: int = data.flags
	body.on_ground = flags & 2 != 0
	body.stabilization = flags & 8 != 0
	body.steering.x = wrapi(flags >> 8,-128,128)/127.0
	body.steering.z = wrapi(flags >> 16,-128,128)/127.0
	body.wet = 1.0 if flags & 16 else 0.0
	body.delivered_thrust = data.thrust
	body.fuel = data.fuel
	var r := body.recovery
	r.has_shield = flags & 32 != 0
	r.heat = data.heat
	r.heat_load = data.heat_load
	r.flux = data.flux
	r.shield_left = data.shield_left
	r.wake = data.wake
	r.hot_spot = data.hot_spot
	body.bus.charge=data.electric[0]
	body.bus.generation=data.electric[1]
	body.bus.draw=data.electric[2]
	body.bus.extension=data.electric[3]
	body.bus.opened=data.electric[4]>0
	r.drogue=data.electric[5]
	body.rcs.unpack(data.rcs)
	var chute: String = CHUTES[data.chute] if data.chute >= 0 and data.chute < CHUTES.size() else r.chute_state
	if chute == "Cut" and r.chute_state != "Cut":
		if r.chute_state in ["Drogue","Deploying", "Deployed", "Damaged"]:
			r.cut()
		else:
			r.chute_state = "Cut"
	elif chute != "Cut":
		r.chute_state = chute
		r.inflation = data.inflation
	if r.outlet == Vector3.ZERO:
		for k in body.stack.parts.size():
			if body.stack.parts[k].id == &"chute":
				r.outlet = body.stack.positions[k] + body.stack.top_way(k) * body.stack.parts[k].height * .5
	var keys: Array = body.engines.keys()
	var powers: PackedFloat32Array = data.powers
	for k in mini(keys.size(), powers.size()):
		body.stack.entries[keys[k]].power = powers[k]
