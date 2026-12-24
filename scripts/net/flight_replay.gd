extends RefCounted
## A client's view of the host's flight: buffers the 20 Hz states and the reliable
## events, runs a smooth copy of the host's clock DELAY behind and puts bodies,
## mission values and stage events on screen at their time. FlightNet owns it
## and receives the packets.

const Packet = preload("res://scripts/net/flight_packet.gd")
const Snapshots = preload("res://scripts/net/snapshots.gd")
const DELAY := .1                 # clients show host state this far in the past
const HISTORY := 30
const LEGS_PENDING := 1.0         # own N press wins over older host state
const SYNC_AFTER := 1.0           # unknown bodies this long -> ask for a sync

var flight: FlightSession
var net: Node                     # FlightNet: bodies by net id
var history: Dictionary = {}      # net id -> [[t, planet, quat, velocity, data], ...]
var beside: Array = []            # [[t, planet], ...] Halfway Station while the ship is near it
var globals: Array = []           # [[t, data], ...] mission values
var events: Array = []            # [[t, kind, args], ...] waiting for their time
var offset: float = INF           # local clock minus host clock
var shown: float = -INF           # host time on screen this tick
var late: float = INF             # least delay beyond `offset` of the last packets
var heard: int = 0
var states_received: int = 0
var applied: Array = []           # client: event kinds applied, for tests
var unknown_time: float = 0.0
var sync_asked: bool = false
var legs_pending: Dictionary = {} # net id -> [wanted gear_down, until msec]
var main: Dictionary = {"velocity": Vector3.ZERO, "spin": 0.0, "load_g": 1.0, "active": 0}
## v22 warp: the client's game clock, + the physics step every tick. Host
## times are game seconds too (clock), so with the same warp on both machines
## the two run at the same rate; wall time would run 2-4x slow under warp.
var game_clock: float = 0.0


## v22 warp: the warp changed here; start following the host's clock again
## (for the short time one machine warps and the other not they drift apart).
func resync_clock() -> void:
	offset = INF
	late = INF
	heard = 0


func receive_state(ints: PackedInt32Array, floats: PackedFloat32Array, coords: PackedFloat64Array, texts: PackedStringArray) -> void:
	states_received += 1
	if flight.world.icy != bool(ints[1] & Packet.ICY):
		history.clear()
		globals.clear()
		flight.switch_frame(bool(ints[1] & Packet.ICY))
	var t := coords[0]
	var local := game_clock
	offset = minf(offset, local - t) if offset != INF else local - t
	# A host that stuttered (somebody climbing out is enough) has lost that time for good. The
	# slow creep needed half a minute to notice and the ship stood still between packets until
	# then. So: the least delay of a whole second of packets is the delay.
	late = minf(late, local - t - offset)
	heard += 1
	if heard >= int(Packet.HZ):
		if late > .05 * maxf(1.0, Engine.time_scale): offset += late      # less is only jitter
		heard = 0
		late = INF
	Snapshots.push(globals, [t, Packet.mission(ints, floats, texts)], HISTORY)
	if ints[1] & Packet.BESIDE: Snapshots.push(beside, [t, coords.slice(coords.size() - 3)], HISTORY)
	else: beside.clear()
	var samples := Packet.samples(ints, floats, coords)
	for id in samples:
		if not history.has(id):
			history[id] = []
		Snapshots.push(history[id], samples[id], HISTORY)


func receive_sync(t: float, list: Array, text: String, ok: bool) -> void:
	sync_asked = false
	unknown_time = 0.0
	events.clear()
	var same: bool = list.size() == net._live().size()
	for item in list:
		var body: RocketBody = net.bodies.get(item[0])
		if not is_instance_valid(body) or net._uids(body) != item[1]:
			same = false
	if not same and list.size() == 1 and net._live().size() == 1 and net._uids(flight.rocket) == list[0][1]:
		same = true                   # fresh pad: same rocket, only the id to bind
	if same:
		for item in list:
			if net.bodies.has(item[0]):
				continue
			net._bind(flight.rocket, item[0])
	else:
		_rebuild(list)
	for item in list:
		if not history.has(item[0]):
			history[item[0]] = []
		Snapshots.push(history[item[0]], [t, item[2], item[3], item[4], {}], HISTORY)
	if text != "":
		flight.success = ok
		flight.mission.report(text)
	applied.append("sync")


## Client: rebuild every body from the host's list (late join, missed split).
func _rebuild(list: Array) -> void:
	var rows: Array = Workshop.flight_stack().entries
	for body in [flight.rocket] + flight.detached:
		if is_instance_valid(body):
			body.collision_layer = 0
			body.collision_mask = 0
			body.hide()
			body.queue_free()
	flight.detached.clear()
	net.bodies.clear()
	var cockpit: RocketBody = null
	for item in list:
		var picked := []
		for uid in item[1]:
			for row in rows:
				if int(row.uid) == uid:
					picked.append(row)
		if picked.is_empty():
			continue
		var stack := RocketStack.from_rows(picked, Workshop.CATALOG)
		var body := RocketBody.new()
		body.world = flight.world
		body.configure(stack)
		body.controlled = stack.parts.has(RocketStack.CAPSULE)
		body.freeze = true
		body.shattered.connect(flight._crash.bind(body))
		flight.add_child(body)
		body.global_position = flight.world.local(item[2])
		body.quaternion = item[3]
		body.reset_physics_interpolation()
		net._bind(body, item[0])
		if item[5]:
			body.broken = true
			body.hide()
		if body.controlled and cockpit == null:
			cockpit = body
		else:
			flight.detached.append(body)
	if cockpit:
		flight.rocket = cockpit
	applied.append("rebuild")


## Every physics tick.
func tick(delta: float) -> void:
	game_clock += delta
	if offset == INF and not is_finite(shown):
		for item in events:
			_apply_event(item[1], item[2], item[0])
		events.clear()
		return
	offset += delta * .01            # creep back if one early packet set it too low
	# v22: advance the shown host time by the tick, not by the wall clock. Ticks
	# run in bursts at the start of a frame, so now() at a tick wanders by up to
	# a frame; the copy then moved by uneven steps that the engine interpolated
	# as even ones (the guest's cabin view shook). Drift toward the wall clock
	# is corrected gently; a big gap (hitch, first packet) snaps.
	# v22 warp: DELAY is real time; packets come no closer in real time under
	# warp, so in game seconds the cushion grows with the warp (0.4 s at x4).
	# A warp change moves this target by up to 0.3 s: glide there, snap only
	# after a real hitch.
	# After a warp vote the offset is temporarily unknown. Keep playing the
	# buffered ticks instead of freezing the cabin until the next datagram.
	var wall := game_clock - offset - DELAY * maxf(1.0, Engine.time_scale) if offset != INF else shown + delta
	if not is_finite(shown) or absf(wall - shown) > 1.0:
		shown = wall
	else:
		shown += delta
		shown += clampf((wall - shown) * .02, -delta * .25, delta * .25)
	while not events.is_empty() and events[0][0] <= shown:
		var item: Array = events.pop_front()
		_apply_event(item[1], item[2], item[0])
	if not globals.is_empty():
		Packet.apply_mission(flight, Snapshots.around(globals, shown)[0][1])
	# Whatever comes late holds everybody at the last news: the station must wait with the ship.
	var ship: Array = history.get(flight.rocket.get_meta("net_id", -1), [])
	flight.orbital.follow(_beside(), minf(shown, ship.back()[0] + 2.0 / Packet.HZ) if ship else shown)
	var unknown := false
	for id in history.keys():
		var list: Array = history[id]
		if list.is_empty():
			continue
		var body: RocketBody = net.bodies.get(id)
		if not is_instance_valid(body):
			if list.back()[0] > shown - 1.0 and events.is_empty():
				unknown = true
			if list.back()[0] < shown - 5.0:
				history.erase(id)
			continue
		var pair := Snapshots.around(list, shown)
		var a: Array = pair[0]
		var b: Array = pair[1]
		var w: float = pair[2]
		var pos := flight.world.local(Snapshots.mix(a[1], b[1], w))
		# A brief network gap used to hold the guest's window still, then
		# jump the whole missing distance. Coast only a couple of packets,
		# never through touchdown, a wreck or a new body's initial sync.
		if shown > b[0] and not b[4].is_empty() and (b[4].flags & 6) == 0:
			var gone := minf(shown - b[0], 2.0 / Packet.HZ)
			# Beside the station both go on along their last chord: the velocity is that of the
			# centre of mass, and a ship that leans over moves its foot by another one.
			var step: Vector3 = b[3] * gone
			if body == flight.rocket and beside.size() > 1 and list.size() > 1 and list[-2][0] == beside[-2][0]:
				var chord := flight.world.local(Snapshots.mix(list[-2][1], b[1], 1.0 + gone / maxf(.0001, b[0] - list[-2][0]))) - pos
				if chord.distance_to(step) < (5.0 + 2.0 * (b[0] - list[-2][0])) * gone: step = chord
			pos += step
		body.global_transform = Transform3D(Basis(a[2].slerp(b[2], w)), pos)
		var data: Dictionary = (a if w < .5 else b)[4]
		if data.is_empty():
			data = a[4] if not a[4].is_empty() else b[4]
		if not data.is_empty():
			_apply_body(id, body, data)
		if body == flight.rocket:
			main.velocity = a[3].lerp(b[3], w)
			if not data.is_empty():
				main.spin = data.spin
				main.load_g = data.load_g
				main.active = data.active
	unknown_time = unknown_time + delta if unknown else 0.0
	if unknown_time > SYNC_AFTER and not sync_asked:
		sync_asked = true
		Session.to_host(net, "need_sync", [], 8)
	_watch_legs()


## The station at the moment the ship is shown, carried on over a gap just like the ship.
func _beside() -> PackedFloat64Array:
	# Before its first sample the place follows from the orbit itself.
	if beside.size() < 2 or shown < beside[0][0]: return PackedFloat64Array()
	var pair := Snapshots.around(beside, shown)
	var place := Snapshots.mix(pair[0][1], pair[1][1], pair[2])
	var late: float = clampf(shown - pair[1][0], 0.0, 2.0 / Packet.HZ) if pair[0] == pair[1] else 0.0
	if late > 0.0:
		var before: Array = beside[beside.size() - 2]
		var step: float = late / maxf(.0001, pair[1][0] - before[0])
		place = Snapshots.mix(before[1], pair[1][1], 1.0 + step)
	return place


func _apply_body(id: int, body: RocketBody, data: Dictionary) -> void:
	var gear: bool = data.flags & 1 != 0
	if gear != body.gear_down:
		var pending: Array = legs_pending.get(id, [])
		if pending.is_empty() or Time.get_ticks_msec() > pending[1]:
			legs_pending.erase(id)
			body.toggle_legs()
	elif legs_pending.has(id) and legs_pending[id][0] == gear:
		legs_pending.erase(id)
	body.set_meta("net_gear", body.gear_down)
	Packet.apply_body(body, data)


## Client: N outside toggles the local copy (boarding.gd). Tell the host and
## keep the new legs until its state agrees.
func _watch_legs() -> void:
	for id in net.bodies:
		var body: RocketBody = net.bodies[id]
		if not is_instance_valid(body) or not body.has_meta("net_gear"):
			continue
		if body.gear_down != body.get_meta("net_gear"):
			legs_pending[id] = [body.gear_down, Time.get_ticks_msec() + int(LEGS_PENDING * 1000)]
			body.set_meta("net_gear", body.gear_down)
			net._act("legs", [id])


func _apply_event(kind: String, args: Array, t: float) -> void:
	applied.append(kind)
	match kind:
		"split": _apply_split(args[0], args[1], args[2], t)
		"shatter":
			var body: RocketBody = net.bodies.get(args[0])
			if not is_instance_valid(body) or body.broken and not body.visible:
				return
			body.broken = true
			body.incoming = args[2]
			body.incoming_spin = args[3]
			body.impact_speed = args[4]
			body.impact_point = flight.world.local(args[1])
			body.throttle = 0
			body.delivered_thrust = 0
			body.steering = Vector3.ZERO
			flight.crash_fx.shatter(body)
			if body != flight.rocket:
				net.bodies.erase(args[0])
				history.erase(args[0])
		"splash":
			flight.splash(flight.world.local(args[0]), args[1], args[2])
		"finish":
			flight.chart.hide()
			flight.landings = args[2]
			flight.success = args[0]
			flight.finished = true
			flight.portrait.landed = args[0]
			flight.pilot.mode = ""
			if args[0] and flight.rocket.wet <= 0:
				flight.dust()
			flight._sample_mission()
			flight.mission.report(args[1])


func _apply_split(old_id: int, cuts: Array, made: Array, t: float) -> void:
	var old: RocketBody = net.bodies.get(old_id)
	if not is_instance_valid(old) or old != flight.rocket:
		Session.to_host(net, "need_sync", [], 8)
		sync_asked = true
		return
	var before := [flight.rocket] + flight.detached
	flight.staging.separate(cuts)
	var fresh := []
	for body in [flight.rocket] + flight.detached:
		if is_instance_valid(body) and not body in before:
			fresh.append(body)
	net.bodies.erase(old_id)
	history.erase(old_id)
	for item in made:
		for body: RocketBody in fresh:
			if net._uids(body) == item[1]:
				body.freeze = true
				net._bind(body, item[0])
				body.global_position = flight.world.local(item[2])
				body.quaternion = item[3]
				body.reset_physics_interpolation()
				if not history.has(item[0]):
					history[item[0]] = []
				var list: Array = history[item[0]]
				if list.is_empty() or list[0][0] > t:
					list.push_front([t, item[2], item[3], item[4], {}])
				break
	for body: RocketBody in fresh:
		if not body.has_meta("net_id"):
			body.freeze = true            # never simulate a copy, even an unmatched one
			body.puppet = true
