extends Node
## v18 cargo online (hall and pad/planet). Host-authoritative like hall_net.gd
## and flight_net.gd, on its own node and RPCs, so the older protocol is untouched.
##
## Clients ask (cargo_ask: take / drop / load / unload) and the host's yard
## decides. The host sends reliable state at up to 10 Hz (only when it changed, else a
## 1 s keepalive; a few crates: small packets) to clients whose CargoNet said hello:
## every crate (id, kind, carrier, pose) and every loaded bay row (uid, cells).
## Poses are hall coordinates in the hangar and planet float64 coordinates in
## flight (world.gd), so each machine's floating origin may differ. A crate in
## someone's hands is drawn in front of that Chubz on every machine; beam moves
## (cargo_beam) are reliable one-shots for the animation.

const STATE_HZ := 10.0
const MTU_SAFE := 1100
const FORGET := 1.0                   # client: a crate the beam took is not re-created from an older state
## v19 build: the 10 Hz tick sends only when the state changed, plus this keepalive.
const KEEPALIVE := 1.0

var yard: Node
var ready_peers: Dictionary = {}      # host: clients whose CargoNet exists
var timer: float = 0.0
var states: int = 0                   # client: states received (tests)
var asked: Array = []                 # client: requests sent (tests)
var refusals: Array = []              # client: host refusals (tests)
var beams: int = 0                    # client: beam events applied (tests)
var gone: Dictionary = {}             # client: crate id -> msec it was taken by the beam
var sent_ints := PackedInt32Array()   # host: last state sent (unchanged ticks are skipped)
var sent_coords := PackedFloat64Array()
var sent_at: int = -1000000           # host: msec of the last state
var skipped: int = 0                  # host: unchanged ticks not sent (tests, bench)


func _ready() -> void:
	name = "CargoNet"
	Session.roster_changed.connect(_roster)
	if Session.is_client() and _live():
		Session.to_host(self, "cargo_hello", [], 8)


## The host is in this scene (a client must not send into a closed one).
func _live() -> bool:
	if not Session.online():
		return false
	return Session.host_scene == (Session.HALL if yard.hall else Session.PAD)


func _roster() -> void:
	for peer in ready_peers.keys():
		if not Session.players.has(peer):
			ready_peers.erase(peer)


func _sender() -> int:
	var peer := Session.caller(self)
	return peer if Session.players.has(peer) else 0


# ---------------------------------------------------------------- client -> host


func ask(kind: String, args: Array) -> void:
	if not _live():
		return
	asked.append(kind)
	Session.to_host(self, "cargo_ask", [kind, args], 48)


@rpc("any_peer", "reliable")
func cargo_hello() -> void:
	var peer := _sender()
	if peer == 0:
		return
	ready_peers[peer] = true
	_send_state()


@rpc("any_peer", "reliable")
func cargo_ask(kind: String, args: Array) -> void:
	var peer := _sender()
	if peer == 0 or not _valid(kind, args):
		return
	yard.run(peer, kind, args)


func _valid(kind: String, args: Array) -> bool:
	match kind:
		"take":
			return args.size() == 1 and (args[0] is int or args[0] is float)
		"doors":
			return args.size() == 1 and (args[0] is int or args[0] is float)
		"ice":
			if args.is_empty() or not args[0] is String: return false
			match args[0]:
				"cable", "plug", "kick": return args.size() == 2 and args[1] is int
				"drop", "loose": return args.size() == 1
				"friend", "hands", "lever", "bolt", "decor": return args.size() == 2 and args[1] is int
				"grab": return args.size() == 3 and args[1] is int and args[2] is PackedFloat64Array and args[2].size() == 3
			return false
		"probe":
			if args.is_empty() or not args[0] is String: return false
			match args[0]:
				"open", "take": return args.size() == 2 and args[1] is int
				"back": return args.size() == 1
				"push": return args.size() == 3 and args[1] is PackedFloat64Array and args[2] is Vector3 and args[2].is_finite()
			return false
		"load", "unload":
			return args.size() == 2 and (args[0] is int or args[0] is float) and (args[1] is int or args[1] is float)
		"drop":
			if args.size() != 3 or not args[0] is Array or not args[1] is Vector3:
				return false
			var pose: Array = args[0]
			return pose.size() == 2 and pose[0] is PackedFloat64Array and pose[0].size() == 3 and pose[1] is Quaternion
	return false


# ---------------------------------------------------------------- host -> clients


func tell(peer: int, text: String) -> void:
	if Session.is_host() and ready_peers.has(peer):
		Session.send(rpc_id.bind(peer, "cargo_notice", text), text.length() + 8)


func beam(uid: int, slot: int, inward: bool, from: Vector3, id: int) -> void:
	if not Session.is_host():
		return
	var point: PackedFloat64Array = yard.pack_point(from)
	Session.to_peers(self, ready_peers, "cargo_beam", [uid, slot, inward, point, id], 48)
	# The new state right away, so the hand-over and the cells change together.
	_send_state()


## v19: host, a door changed: send the state now.
func push() -> void:
	if Session.is_host() and not ready_peers.is_empty():
		_send_state()


func _process(delta: float) -> void:
	if not Session.is_host() or ready_peers.is_empty():
		return
	timer += delta
	if timer >= 1.0 / STATE_HZ:
		timer = fmod(timer, 1.0 / STATE_HZ)
		_send_state(false)


## Rows that may hold crates: the hangar design, or every stage in flight.
func _rows() -> Array:
	if yard.hall:
		return Workshop.layout
	var list := []
	for body in [yard.flight.rocket] + yard.flight.detached:
		if is_instance_valid(body) and body.stack:
			list.append_array(body.stack.entries)
	return list


## `always` false (the 10 Hz tick): skip a state equal to the last one sent,
## unless KEEPALIVE passed. Hello, beams and doors always send.
func _send_state(always := true) -> void:
	var ints := PackedInt32Array([yard.crates.size()])
	var coords := PackedFloat64Array()
	for id in yard.crates:
		var crate: CargoCrate = yard.crates[id]
		ints.append_array([id, Cargo.code(crate.kind) | ceili(crate.cond * 20.0) << 8, crate.carrier])
		var pose: Array = yard._pack(crate.global_transform)
		var q: Quaternion = pose[1]
		coords.append_array(pose[0])
		coords.append_array([q.x, q.y, q.z, q.w])
	var loaded := []
	for row in _rows():
		if Cargo.BAYS.has(String(row.get("id", ""))) and not Cargo.empty(row):
			loaded.append(row)
	ints.append(loaded.size())
	for row in loaded:
		var cells := Cargo.contents(row)
		var state := Cargo.conditions(row)
		ints.append_array([int(row.uid), cells.size()])
		for slot in cells.size():
			ints.append(Cargo.code(cells[slot]) | ceili(state[slot] * 20.0) << 8)
	# v19: bays with open doors (R), after the cells.
	ints.append(yard.door_open.size())
	for uid in yard.door_open:
		ints.append(int(uid))
	var now := Time.get_ticks_msec()
	if not always and ints == sent_ints and coords == sent_coords and now - sent_at < KEEPALIVE * 1000:
		skipped += 1
		return
	sent_ints = ints
	sent_coords = coords
	sent_at = now
	var size := (ints.size() * 4 + coords.size() * 8)
	var method := "cargo_state_big" if size > MTU_SAFE else "cargo_state"
	Session.to_peers(self, ready_peers, method, [ints, coords], size)


@rpc("authority", "reliable")
func cargo_state_big(ints: PackedInt32Array, coords: PackedFloat64Array) -> void:
	cargo_state(ints, coords)


@rpc("authority", "reliable")
func cargo_state(ints: PackedInt32Array, coords: PackedFloat64Array) -> void:
	if not is_inside_tree() or not Session.is_client() or ints.is_empty():
		return
	states += 1
	var now := Time.get_ticks_msec()
	for id in gone.keys():
		if now - gone[id] > FORGET * 1000:
			gone.erase(id)
	var n := ints[0]
	var i := 1
	var present := {}
	for c in n:
		var id := ints[i]
		var kind: String = Cargo.KINDS[clampi(ints[i + 1] & 255, 1, Cargo.KINDS.size()-1)]
		var cond := (ints[i + 1] >> 8) / 20.0
		var carrier := ints[i + 2]
		i += 3
		var base := c * 7
		var pose := [PackedFloat64Array([coords[base], coords[base + 1], coords[base + 2]]),
			Quaternion(coords[base + 3], coords[base + 4], coords[base + 5], coords[base + 6])]
		var at: Transform3D = yard._unpack(pose)
		present[id] = true
		if gone.has(id):
			continue
		var crate: CargoCrate = yard.crates.get(id)
		if crate == null:
			crate = yard.spawn(kind, at, id)
			crate.goal = at
			crate.has_goal = true
		crate.cond = cond
		if crate.carrier != carrier:
			if carrier == 0:
				crate.release(at)
			else:
				crate.hold(carrier)
				if yard.pending_arrivals.has(id):
					var info: Array = yard.pending_arrivals[id]
					yard.pending_arrivals.erase(id)
					crate.arrive = CargoBay.TRANSFER
					crate.arrive_from = info[0]
					var bay: CargoBay = yard.bay_by_uid(info[1])
					if bay:
						bay.push_out(info[2], crate)
		crate.goal = at
		crate.goal_pose = pose if yard.flight else []
		crate.has_goal = true
	for id in yard.crates.keys():
		if not present.has(id):
			yard.remove(yard.crates[id])
	var m := ints[i]
	i += 1
	var cells := {}
	var states_of := {}
	for c in m:
		var uid := ints[i]
		var size := ints[i + 1]
		i += 2
		cells[uid] = []
		states_of[uid] = []
		for slot in size:
			cells[uid].append(Cargo.KINDS[clampi(ints[i + slot] & 255, 0, Cargo.KINDS.size()-1)])
			states_of[uid].append((ints[i + slot] >> 8) / 20.0)
		i += size
	if i < ints.size():
		var opened := {}
		for c in ints[i]:
			if i + 1 + c < ints.size():
				opened[ints[i + 1 + c]] = true
		yard.door_open = opened
	for row in _rows():
		if not Cargo.BAYS.has(String(row.get("id", ""))):
			continue
		var blank := []
		blank.resize(Cargo.slots(row))
		blank.fill("")
		var want: Array = cells.get(int(row.uid), blank)
		if want.size() != blank.size():
			continue          # another design on its way
		if Cargo.contents(row) == want:
			if want != blank:
				row.cargo_state = states_of[int(row.uid)]
			continue
		var bay: CargoBay = yard.bay_by_uid(int(row.uid))
		if bay and bay.any_busy():
			continue          # a beam animation is running: the next state settles it
		for slot in want.size():
			Cargo.set_slot(row, slot, want[slot], states_of[int(row.uid)][slot] if states_of.has(int(row.uid)) else 1.0)
		if bay and yard.flight:
			var body := yard.vehicle_of(bay) as RocketBody
			if body:
				body.stack.refresh_cargo()


@rpc("authority", "reliable")
func cargo_beam(uid: int, slot: int, inward: bool, from: PackedFloat64Array, id: int) -> void:
	if not is_inside_tree() or not Session.is_client() or from.size() != 3:
		return
	beams += 1
	if inward:
		for crate_id in yard.crates.keys():
			var crate: CargoCrate = yard.crates[crate_id]
			if crate.carrier != 0 and crate.global_position.distance_to(yard.unpack_point(from)) < 3.0 * yard.k:
				gone[crate_id] = Time.get_ticks_msec()
				break
	yard.show_beam(uid, clampi(slot, 0, 5), inward, yard.unpack_point(from), id)


@rpc("authority", "reliable")
func cargo_notice(text: String) -> void:
	if not is_inside_tree() or not Session.is_client():
		return
	refusals.append(text)
	yard.say(text)
