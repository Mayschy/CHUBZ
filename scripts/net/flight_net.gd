extends Node
## Online flight (v0.0.14). Only FlightSession adds this node, and only when
## Session.online(); Solo never runs any of it.
##
## Host: simulates the rocket, every stage and the mission exactly as in Solo,
## and sends 20 Hz state: each RocketBody ([rocket] + detached) in planet
## coordinates (float64, world.gd), with rotation, velocity and what the HUD,
## plumes and canopy need. Stage events (split, shatter, splash, finish) go
## reliably with the host time they happened at.
## Clients: every RocketBody is a frozen copy (FREEZE_MODE_STATIC: no
## _integrate_forces, no gravity, no recovery steps) placed each physics tick
## at host time - DELAY, converted with the client's own floating origin.
## Events are applied when the shown time reaches them, so a stage separates
## or breaks where the client sees it.
## Seats: the host owns {seat uid: peer}. Only the pilot's input flies the
## rocket; a client pilot sends throttle/steering at 30 Hz and one-shots
## reliably. Outside poses are client-authoritative and relayed by the host.

const Packet = preload("res://scripts/net/flight_packet.gd")
const Snapshots = preload("res://scripts/net/snapshots.gd")
const INPUT_HZ := 30.0
const POSE_HZ := 20.0
const IDLE_POSE_HZ := 2.0         # inside a seat: "not outside" twice a second
const INPUT_TIMEOUT := .35        # host: a silent client pilot stops steering
const NO_POD_TEXT := "No passenger module — watching the flight"
const FULL_TEXT := "All seats are taken — watching the flight"
const World := preload("res://scripts/flight/world.gd")

var flight: FlightSession
var clock: float = 0.0            # host: physics seconds since this pad opened
var state_timer: float = 0.0
var input_timer: float = 0.0
var pose_timer: float = 0.0
var bodies: Dictionary = {}       # net id -> RocketBody (both sides)
var next_id: int = 1
var ready_peers: Dictionary = {}  # host: peers whose pad is up and listening
var seats: Dictionary = {}        # seat uid -> peer (host decides, everyone keeps a copy)
var seat_list: Array = []         # [{uid, kind}] pilot first, then passengers
var pilot_uid: int = -1
var have_map: bool = false
var inputs: Dictionary = {}       # host: peer -> {throttle, steering, time}
var emotions: Dictionary = {}     # peer -> last emote 1..4 in a seat
var places: Dictionary = {}       # peer -> planet coordinates of a Chubz on foot
var outside_of: Dictionary = {}   # peer -> walking outside (from poses)
var avatars := preload("res://scripts/net/flight_avatars.gd").new()
var outcome: String = ""          # host: last mission report, for late joiners
var bytes_state: int = 0          # host: size of the last state packet
## Test hook: when not empty a client pilot sends this instead of keys:
## {"throttle": -1..1, "steering": Vector3}
var test_input: Dictionary = {}
## Test hook (host): with trace_on every physics tick appends [clock, {id: planet}].
var trace_on: bool = false
var trace: Array = []
# client
var replay := preload("res://scripts/net/flight_replay.gd").new()
var states_received: int:
	get: return replay.states_received
var applied: Array:               # event kinds applied, for tests
	get: return replay.applied
var shown: float:                 # host time on screen this tick
	get: return replay.shown
var main: Dictionary:             # motion of the rocket on screen
	get: return replay.main
# shared pad lift (v0.0.15, boarding.shared_lift)
var lift_inputs: Dictionary = {}  # host: peer -> {motion, time}
var lift_sent: float = 0.0        # client: last motion sent
var lift_timer: float = 0.0
var lift_states: int = 0          # client: lift heights received, for tests


func _ready() -> void:
	name = "FlightNet"
	replay.flight = flight
	replay.net = self
	process_physics_priority = 100    # after launch's origin shift and every RocketBody
	Session.roster_changed.connect(_roster)
	flight.staging.separated.connect(_separated)
	seat_list = RocketStack.seat_rows(flight.rocket.stack.entries)+RocketStack.chair_rows(flight.rocket.stack.entries)
	for seat in seat_list:
		if seat.kind == "pilot":
			pilot_uid = seat.uid
			break
	flight.boarding.net = self
	flight.boarding.share_lift()
	flight.boarding.seat_changed.connect(_seat_changed)
	avatars.flight = flight
	flight.add_child(avatars)
	_bind(flight.rocket, 1)
	if Session.is_host():
		seats[pilot_uid] = 1
		var pods := seat_list.filter(func(s): return s.kind != "pilot")
		var peers := Session.players.keys()
		peers.sort()
		for peer in peers:
			if peer != 1 and not pods.is_empty():
				seats[pods.pop_front().uid] = peer
		have_map = true
		_apply_seats()
	else:
		# Nobody flies from here until the host hands out seats.
		_enter(-1, "")
		for button in flight.find_children("*", "Button", true, false):
			if button.text in ["Return to Workshop", "Relaunch from Pad"]:
				button.hide()
		Session.to_host(self, "hello_flight", [], 8)
	_crew()


## The warp changed: see flight_replay.gd.
func resync_clock() -> void:
	replay.resync_clock()


# ---------------------------------------------------------------- answers for launch.gd


## True where the physics runs (host). Clients only show the host's flight.
## v19: somebody (any machine) walks outside the rocket. Drives the shared pad
## lift (boarding.lift_wanted): hidden and without collisions while all sit.
func anyone_outside() -> bool:
	for peer in outside_of:
		if outside_of[peer] and (peer == Session.me() or Session.players.has(peer)):
			return true
	return false


func authority() -> bool:
	return Session.is_host()


func my_seat() -> int:
	return my_seat_of(Session.me())


func kind_of(uid: int) -> String:
	for seat in seat_list:
		if seat.uid == uid:
			return seat.kind
	return ""


func pilot_peer() -> int:
	return seats.get(pilot_uid, 0)


## This machine's player holds the cockpit and sits in it.
func local_pilot() -> bool:
	return pilot_peer() == Session.me() and not flight.boarding.outside


## staging.ignite(): nobody can stage from an empty cockpit.
func pilot_away() -> bool:
	var peer := pilot_peer()
	if peer == 0 or eva_crew.has(peer):
		return true
	return flight.boarding.outside if peer == Session.me() else false


## Host: the remote pilot's input, or {} when nobody flies.
func pilot_input() -> Dictionary:
	var peer := pilot_peer()
	if peer == 0 or peer == 1 or not Session.players.has(peer):
		return {}
	var input: Dictionary = inputs.get(peer, {})
	if input.is_empty() or Snapshots.now() - input.time > INPUT_TIMEOUT:
		return {"throttle": 0.0, "steering": Vector3.ZERO}
	return input


## A key in the cockpit view. Returns true when launch.gd should run it locally.
func key(code: int) -> bool:
	match code:
		KEY_C, KEY_F, KEY_H, KEY_V:
			return true
	if not local_pilot() and not (code in [KEY_P, KEY_N] and my_seat() != -999):
		return false
	if Session.is_host():
		return true
	match code:
		KEY_SPACE: _act("stage")
		KEY_N: _act("legs", [flight.rocket.get_meta("net_id", 1)])
		KEY_T: _act("stability")
		KEY_O: _act("solar")
		KEY_P: _act("chute")
		KEY_G: _act("guide")
		KEY_X: _act("cut")
		KEY_L: return true
	return false


## Stage button / Space. True when launch.gd should stage here (host pilot).
func stage_pressed() -> bool:
	if not local_pilot():
		return false
	if Session.is_host():
		return true
	_act("stage")
	return false


## After flight_hud.refresh(): only the pilot gets the ignition button.
func refreshed() -> void:
	if not local_pilot():
		flight.ignition.disabled = true


## Client: the HUD shows the host's motion, not the frozen copy's.
func telemetry(t) -> void:
	if Session.is_host():
		return
	t.velocity = main.velocity
	t.speed = main.velocity.length()
	t.spin = main.spin
	t.load_g = main.load_g
	t.active_engines = main.active


func splashed(point: Vector3, strength: float, size: float) -> void:
	if Session.is_host():
		_event("splash", [flight.world.planet(point), strength, size])


func finished(ok: bool, text: String) -> void:
	if Session.is_host():
		outcome = text
		_event("finish", [ok, text, flight.landings])


# ---------------------------------------------------------------- seats (boarding.net hook)


# Reliable reservations gate the host's flight controls. The normal pose
# stream carries rail-local positions while the passenger keeps their seat.
const EVA = preload("res://scripts/flight/eva.gd")
var eva_crew := {}
var eva_recalled := false   # v0.0.25: the reentry winch already ran


func request_eva(leave: bool) -> void:
	if Session.is_host(): _eva_request(1,leave)
	else: Session.to_host(self,"ask_eva",[leave],8)


@rpc("any_peer","reliable")
func ask_eva(leave: bool) -> void:
	var peer := Session.caller(self)
	if peer and Session.players.has(peer): _eva_request(peer,leave)


func _eva_request(peer: int, leave: bool) -> void:
	var b := flight.boarding
	if leave:
		var uid := my_seat_of(peer)
		var reason := EVA.shut(b,uid) if uid>=0 else "no seat"
		if reason=="": reason = EVA.unsafe(b)
		if reason:
			if peer==1: eva_denied(reason)
			else: Session.send(rpc_id.bind(peer,"eva_denied",reason),40)
			return
		eva_crew[peer] = uid
	else:
		eva_crew.erase(peer)
	_sync_eva()


@rpc("authority","reliable")
func eva_denied(reason: String) -> void:
	flight.boarding.eva.pending = false
	flight.boarding.refuse("EVA   "+reason)


func _sync_eva() -> void:
	Session.to_peers(self,ready_peers,"eva_state",[eva_crew.duplicate()],32)
	eva_state(eva_crew)


@rpc("authority","reliable")
func eva_state(crew: Dictionary) -> void:
	eva_crew = crew
	var b := flight.boarding
	if crew.has(Session.me()):
		b.eva.start(b,crew[Session.me()])
		# No way out on this machine after all: never keep everybody's engines locked for it.
		if not b.eva.active: request_eva(false)
	elif b.eva.active:
		b.eva.finish(b)
	if avatars:
		for peer in avatars.avatars:
			if not crew.has(peer): avatars.clear_eva(peer)


func recall_eva() -> void:
	if not Session.is_host():
		_act("recall")
		return
	for peer in eva_crew:
		if peer==1: pull_eva()
		else: Session.send(rpc_id.bind(peer,"pull_eva"),8)


@rpc("authority","reliable")
func pull_eva() -> void:
	var eva = flight.boarding.eva
	if eva.active and not eva.held: eva.reel()


## boarding: the local Chubz pressed F at the hatch of `uid`.
func request_seat(uid: int) -> void:
	if Session.is_host():
		_grant(1, uid)
	else:
		Session.to_host(self, "ask_seat", [uid], 8)


## boarding: the local Chubz left seat `uid`.
func seat_left(uid: int) -> void:
	if Session.is_host():
		_free(1, uid)
	else:
		Session.to_host(self, "leave_seat", [uid], 8)


@rpc("any_peer", "reliable")
func ask_seat(uid: int) -> void:
	if Session.caller(self):
		_grant(Session.caller(self), uid)


@rpc("any_peer", "reliable")
func leave_seat(uid: int) -> void:
	if Session.caller(self):
		_free(Session.caller(self), uid)


func _grant(peer: int, uid: int) -> void:
	var kind := kind_of(uid)
	var reason := ""
	if kind == "":
		reason = "That seat is gone"
	elif flight.jobs.seat_uid == uid:
		reason = flight.jobs.seat_note()
	elif flight.chairs.keeps(uid, peer):
		reason = "Cockpit taken"
	elif seats.has(uid) and seats[uid] != peer:
		reason = "Cockpit taken" if kind == "pilot" else "Jump seat taken" if kind == "chair" else "Crew pod taken"
	if reason != "":
		if peer == 1:
			_refuse(reason)
		else:
			Session.send(rpc_id.bind(peer, "refused", reason), 32)
		return
	for other in seats.keys():
		if seats[other] == peer:
			seats.erase(other)
	seats[uid] = peer
	if peer == 1:
		_enter(uid, kind)
	else:
		Session.send(rpc_id.bind(peer, "granted", uid), 8)
	_send_seats()


func _free(peer: int, uid: int) -> void:
	if seats.get(uid, 0) == peer:
		seats.erase(uid)
		_send_seats()


func _send_seats() -> void:
	Session.to_peers(self, ready_peers, "seat_map", [seats], 8 + 8 * seats.size())
	_apply_seats()


@rpc("authority", "reliable")
func seat_map(map: Dictionary) -> void:
	seats = map
	have_map = true
	_apply_seats()


@rpc("authority", "reliable")
func granted(uid: int) -> void:
	seats[uid] = Session.me()
	_enter(uid, kind_of(uid))
	_apply_seats()


@rpc("authority", "reliable")
func refused(text: String) -> void:
	_refuse(text)


func _refuse(text: String) -> void:
	flight.boarding.refuse(text)


func _enter(uid: int, kind: String) -> void:
	flight.boarding.enter_seat(uid, kind)


## Seat map -> boarding. Never boards a Chubz that is outside: only granted()
## does that, so an old map cannot pull a player back in after leaving.
func _apply_seats() -> void:
	var b := flight.boarding
	var others := {}
	for uid in seats:
		if seats[uid] != Session.me():
			others[uid] = seats[uid]
	b.taken = others
	if have_map and not b.outside:
		var mine := my_seat()
		var kind := kind_of(mine) if mine != -999 else ""
		if b.get("seat") != null and (b.get("seat") != kind or (kind != "" and b.get("seat_uid") != mine)):
			_enter(mine if kind != "" else -1, kind)
	_banner()
	_crew()


func _seat_changed() -> void:
	outside_of[Session.me()] = flight.boarding.outside
	# v19 coop: tell the others at once (a seated pose otherwise waits up to
	# 1 / IDLE_POSE_HZ = .5 s, and the shared lift stayed up that long for them).
	pose_timer = 1000.0
	_banner()
	_crew()


func _banner() -> void:
	var watching := have_map and not flight.boarding.outside and my_seat() == -999
	var pods := seat_list.any(func(s): return s.kind != "pilot")
	flight.flight_hud.spectator(watching, FULL_TEXT if pods else NO_POD_TEXT)


func _crew() -> void:
	var list := []
	var peers := Session.players.keys()
	peers.sort()
	peers.erase(Session.me())
	peers.push_front(Session.me())
	for peer in peers:
		var kind := "outside" if outside_of.get(peer, false) else "watching"
		for uid in seats:
			if seats[uid] == peer and not outside_of.get(peer, false):
				kind = kind_of(uid)
		list.append({"peer": peer, "name": Session.player_name(peer) if Session.players.has(peer) else Session.nick,
			"color": Session.player_color(peer), "seat": kind, "emotion": emotions.get(peer, 0)})
	flight.flight_hud.set_crew(list)


func _roster() -> void:
	if not is_inside_tree() or not Session.online():
		return
	var changed := false
	for uid in seats.keys():
		if not Session.players.has(seats[uid]):
			seats.erase(uid)
			changed = true
	for peer in ready_peers.keys():
		if not Session.players.has(peer):
			ready_peers.erase(peer)
			inputs.erase(peer)
	if avatars:
		for peer in avatars.get("avatars").keys():
			if not Session.players.has(peer):
				avatars.remove(peer)
	if Session.is_host():
		for peer in eva_crew.keys():
			if not Session.players.has(peer):
				eva_crew.erase(peer)
				_sync_eva()
	if changed and Session.is_host():
		_send_seats()
	_crew()


# ---------------------------------------------------------------- emotes and acts


func _emote(index: int) -> void:
	if Session.is_host():
		_emoted_everywhere(1, index)
	else:
		_act("emote", [index])


func _emoted_everywhere(peer: int, index: int) -> void:
	_show_emote(peer, index)
	Session.to_peers(self, ready_peers, "emoted", [peer, index], 12)


@rpc("authority", "reliable")
func emoted(peer: int, index: int) -> void:
	_show_emote(peer, index)


func _show_emote(peer: int, index: int) -> void:
	emotions[peer] = index
	if peer != Session.me():
		flight.flight_hud.emote(peer, index)


func _act(kind: String, args := []) -> void:
	Session.to_host(self, "act", [kind, args], 16 + 4 * args.size())


@rpc("any_peer", "reliable")
func act(kind: String, args: Array) -> void:
	var peer := Session.caller(self)
	if peer == 0:
		return
	if kind == "emote":
		_emoted_everywhere(peer, clampi(int(args[0]), 1, 4) if args.size() else 1)
		return
	if kind == "chute":              # v0.0.40: P and N are everybody's
		flight.jobs.key(peer, "chute")
		return
	if kind == "legs":
		var body: RocketBody = bodies.get(int(args[0]) if args.size() else 1, flight.rocket)
		if body == flight.rocket and is_instance_valid(body) and not body.broken:
			flight.jobs.key(peer, "legs")
		elif is_instance_valid(body) and not body.broken:
			body.toggle_legs()
		return
	if kind == "recall":
		# Anyone who sits inside may call the others in.
		if my_seat_of(peer) != -999 and not eva_crew.has(peer): recall_eva()
		return
	if pilot_peer() != peer or eva_crew.has(peer):
		return
	match kind:
		"stage":
			flight.pilot.mode = ""
			flight.launch_or_stage()
		"stability":
			flight.rocket.stabilization = not flight.rocket.stabilization
		"solar": flight.rocket.bus.toggle()
		"guide": flight.guide()
		"cut":
			flight.ignite_wait.cancel()
			flight.pilot.mode = ""
			flight.throttle_command = 0


func receive_steering(peer: int, throttle: float, steering: Vector3, slide: bool) -> void:
	if peer == 0:
		return
	inputs[peer] = {"throttle": clampf(throttle, -1, 1), "time": Snapshots.now(),
		"steering": steering.clamp(-Vector3.ONE, Vector3.ONE), "slide": slide}


func _send_input() -> void:
	var throttle: float
	var steering: Vector3
	var slide: bool = test_input.get("slide", false)
	if not test_input.is_empty():
		throttle = test_input.get("throttle", 0.0)
		steering = test_input.get("steering", Vector3.ZERO)
	else:
		throttle = flight._axis(KEY_SHIFT, KEY_CTRL)
		steering = Vector3(flight._axis(KEY_W, KEY_S), flight._axis(KEY_Q, KEY_E), flight._axis(KEY_A, KEY_D))
		slide = flight.sliding()
	Session.send(Session.rpc_id.bind(1, "pilot_input", throttle, steering, slide), 28)


# ---------------------------------------------------------------- shared pad lift


## Host: Q/E of every client standing at the lift, summed (-1..1 each).
func lift_motion() -> float:
	var total := 0.0
	var t := Snapshots.now()
	for peer in lift_inputs.keys():
		var input: Dictionary = lift_inputs[peer]
		if t - input.time > INPUT_TIMEOUT or not Session.players.has(peer):
			lift_inputs.erase(peer)
			continue
		total += input.motion
	return total


## Client: this player's lift input, sent at INPUT_HZ while held and once on release.
func lift_input(motion: float) -> void:
	lift_timer += get_physics_process_delta_time()
	if motion == lift_sent and (motion == 0.0 or lift_timer < 1.0 / INPUT_HZ):
		return
	lift_timer = 0.0
	lift_sent = motion
	Session.to_host(self, "lift_drive", [motion], 8, false)


@rpc("any_peer", "unreliable_ordered")
func lift_drive(motion: float) -> void:
	var peer := Session.caller(self)
	if peer == 0:
		return
	lift_inputs[peer] = {"motion": clampf(motion, -1, 1), "time": Snapshots.now()}


@rpc("authority", "unreliable_ordered")
func lift_at(height: float, speed: float) -> void:
	if not Session.is_client():
		return
	lift_states += 1
	flight.boarding.lift_target = height
	flight.boarding.lift_rate = speed
	flight.boarding.lift_age = 0.0


# ---------------------------------------------------------------- frame loop


func _physics_process(delta: float) -> void:
	if not Session.online() or Session.host_scene != Session.PAD:
		return
	if Session.is_host():
		if eva_crew and EVA.unsafe(flight.boarding,false):
			eva_crew.clear()
			_sync_eva()
		# v0.0.25 suborbital EVA: the winch pulls everybody in before reentry.
		if eva_crew and not eva_recalled and EVA.reentry_time(flight.boarding)<EVA.WINCH_AT:
			eva_recalled = true
			recall_eva()
		elif not eva_crew:
			eva_recalled = false
		clock += delta
		if trace_on:
			var where := {}
			for body in _live():
				where[body.get_meta("net_id")] = flight.world.planet(body.global_position)
			trace.append([clock, where])
			if trace.size() > 4000:
				trace.pop_front()
		state_timer += delta / maxf(1.0, Engine.time_scale)
		if state_timer >= 1.0 / Packet.HZ:
			state_timer = fmod(state_timer, 1.0 / Packet.HZ)
			_send_state()
	else:
		replay.tick(delta)
		input_timer += delta / maxf(1.0, Engine.time_scale)
		if input_timer >= 1.0 / INPUT_HZ:
			input_timer = fmod(input_timer, 1.0 / INPUT_HZ)
			if local_pilot():
				_send_input()
	_pose_tick(delta)


# ---------------------------------------------------------------- host


func _bind(body: RocketBody, id: int) -> void:
	body.set_meta("net_id", id)
	body.puppet = Session.is_client()   # v22: see RocketBody.puppet
	bodies[id] = body
	next_id = maxi(next_id, id + 1)
	if Session.is_host() and not body.shattered.is_connected(_shattered):
		body.shattered.connect(_shattered.bind(body))


func _live() -> Array:
	var list := []
	for body in [flight.rocket] + flight.detached:
		if is_instance_valid(body) and not body.is_queued_for_deletion() and body.has_meta("net_id"):
			list.append(body)
	return list


func _event(kind: String, args: Array) -> void:
	Session.to_peers(self, ready_peers, "event", [clock, kind, args], 64)


func _separated(cuts: Array, made: Array, old: RocketBody) -> void:
	if not Session.is_host():
		return
	var list := []
	for body: RocketBody in made:
		_bind(body, next_id)
		list.append(_describe(body))
	_event("split", [old.get_meta("net_id", -1), cuts, list])
	bodies.erase(old.get_meta("net_id", -1))


## [id, uids in stack order, planet, quaternion, velocity, broken]
func _describe(body: RocketBody) -> Array:
	var uids := PackedInt32Array()
	for row in body.stack.entries:
		uids.append(int(row.uid))
	return [body.get_meta("net_id"), uids, flight.world.planet(body.global_position),
		body.global_basis.get_rotation_quaternion(), body.linear_velocity, body.broken]


func _shattered(body: RocketBody) -> void:
	if not body.has_meta("net_id"):
		return
	_event("shatter", [body.get_meta("net_id"), flight.world.planet(body.impact_point),
		body.incoming, body.incoming_spin, body.impact_speed])
	if body != flight.rocket:
		bodies.erase(body.get_meta("net_id"))


@rpc("any_peer", "reliable")
func hello_flight() -> void:
	var peer := Session.caller(self)
	if not Session.players.has(peer):
		return
	ready_peers[peer] = true
	if my_seat_of(peer) == -999 and not flight.launched:
		for seat in seat_list:
			if seat.kind != "pilot" and not seats.has(seat.uid):
				seats[seat.uid] = peer
				break
	_sync(peer)
	if eva_crew: Session.send(rpc_id.bind(peer,"eva_state",eva_crew.duplicate()),32)
	_send_seats()
	for other in emotions:
		Session.send(rpc_id.bind(peer, "emoted", other, emotions[other]), 12)


## The body that carries seat `uid` now.
func seat_body(uid: int) -> RocketBody:
	var where: Dictionary = preload("res://scripts/flight/seats.gd").locate([flight.rocket] + flight.detached, uid)
	return where.body if not where.is_empty() else null


func my_seat_of(peer: int) -> int:
	for uid in seats:
		if seats[uid] == peer:
			return uid
	return -999


@rpc("any_peer", "reliable")
func need_sync() -> void:
	if ready_peers.has(Session.caller(self)):
		_sync(Session.caller(self))


func _sync(peer: int) -> void:
	var list := []
	for body in _live():
		list.append(_describe(body))
	Session.send(rpc_id.bind(peer, "sync", clock, list, outcome, flight.success), 64 + 64 * list.size())


func _send_state() -> void:
	var packet := Packet.encode(flight, clock, _live())
	bytes_state = Packet.size(packet)
	Session.to_peers(self, ready_peers, "state", packet, bytes_state)
	if flight.boarding.get("shared_lift") and flight.boarding.rig:
		Session.to_peers(self, ready_peers, "lift_at", [flight.boarding.deck_height, flight.boarding.drive.speed], 12)


# ---------------------------------------------------------------- client: state and events


@rpc("authority", "unreliable_ordered")
func state(ints: PackedInt32Array, floats: PackedFloat32Array, coords: PackedFloat64Array, texts: PackedStringArray) -> void:
	if Session.is_client():
		replay.receive_state(ints, floats, coords, texts)


@rpc("authority", "reliable")
func event(t: float, kind: String, args: Array) -> void:
	if Session.is_client():
		replay.events.append([t, kind, args])


@rpc("authority", "reliable")
func sync(t: float, list: Array, text: String, ok: bool) -> void:
	if Session.is_client():
		replay.receive_sync(t, list, text, ok)


func _uids(body: RocketBody) -> PackedInt32Array:
	var uids := PackedInt32Array()
	for row in body.stack.entries:
		uids.append(int(row.uid))
	return uids


# ---------------------------------------------------------------- outside poses

var repacking: Dictionary = {}


## A client can request work only through successive nearby outside poses.
## The host measures time independently and broadcasts the normal chute state.
func _repack_pose(peer: int, feet: Vector3, elapsed: float, id: int) -> void:
	if elapsed <= 0 or not is_finite(elapsed) or my_seat_of(peer) != -999:
		repacking.erase(peer)
		return
	var body := flight.boarding.nearby_chute(feet)
	if not body or body.get_meta("net_id") != id:
		repacking.erase(peer)
		return
	var previous: Dictionary = repacking.get(peer, {})
	if previous.is_empty() or previous.id != id or clock - previous.last > 0.4 or elapsed < previous.elapsed:
		previous = {"id": id, "start": clock}
	previous.last = clock
	previous.elapsed = elapsed
	repacking[peer] = previous
	if minf(elapsed, clock - previous.start) >= flight.boarding.REPACK_SECONDS:
		body.recovery.repack()
		repacking.erase(peer)


func _pose_tick(delta: float) -> void:
	var b := flight.boarding
	var out: bool = b.outside and is_instance_valid(b.player)
	pose_timer += delta
	if pose_timer < 1.0 / (POSE_HZ if out else IDLE_POSE_HZ):
		return
	pose_timer = 0.0
	var planet: PackedFloat64Array
	var yaw := 0.0
	var look := 0.0
	var emotion := 0
	if out:
		# Same form as FlightAvatars.pose_of: yaw around the local up of World.tangent.
		var player: Node3D = b.player
		planet = flight.world.planet(player.global_position)
		var forward: Vector3 = World.tangent(planet).transposed() * player.global_basis.z
		yaw = atan2(forward.x, forward.z)
		look = player.get("look_x") if player.get("look_x") != null else 0.0
		emotion = player.get("emotion") if player.get("emotion") != null else 0
		var pack: Node = player.get("jetpack")   # v18 jetpack: flags ride above the emotion bits
		if pack: emotion |= pack.net_flags() << 8
		if b.eva.active:
			planet = PackedFloat64Array([player.position.x,player.position.y,player.position.z])
			yaw = player.rotation.y
			emotion |= EVA.FLAG
			if b.eva.held: emotion |= EVA.GRIP
			if b.eva.winding: emotion |= EVA.WIND
	else:
		planet = flight.world.planet(flight.rocket.global_position)
	var stamp := Snapshots.now()
	if Session.is_host():
		_relay(1, stamp, planet, yaw, look, emotion, out)
	else:
		var target := b.repack_target
		var id: int = target.get_meta("net_id") if is_instance_valid(target) else -1
		Session.send(Session.rpc_id.bind(1, "crew_pose", stamp, planet, yaw, look, emotion, out, b.repack_time, id), 68)


func receive_pose(peer: int, stamp: float, planet: PackedFloat64Array, yaw: float, look: float,
		emotion: int, out: bool, elapsed: float, target_id: int) -> void:
	if emotion & EVA.FLAG:
		if not eva_crew.has(peer) or not out: return
		var point := Vector3(planet[0],planet[1],planet[2])
		if not point.is_finite() or (point+EVA.BELT-EVA.EXIT).length()>EVA.REACH+4.: return
	else:
		_repack_pose(peer, flight.world.local(planet), elapsed if out else 0.0, target_id)
	_relay(peer, stamp, planet, yaw, look, emotion, out)


func _relay(peer: int, stamp: float, planet: PackedFloat64Array, yaw: float, look: float, emotion: int, out: bool) -> void:
	_show_pose(peer, stamp, planet, yaw, look, emotion, out)
	Session.to_peers(self, ready_peers, "pose_of", [peer, stamp, planet, yaw, look, emotion, out], 60, peer)


@rpc("authority", "unreliable_ordered")
func pose_of(peer: int, stamp: float, planet: PackedFloat64Array, yaw: float, look: float, emotion: int, out: bool) -> void:
	if Session.is_client():
		_show_pose(peer, stamp, planet, yaw, look, emotion, out)


func _show_pose(peer: int, stamp: float, planet: PackedFloat64Array, yaw: float, look: float, emotion: int, out: bool) -> void:
	var eva := bool(emotion & EVA.FLAG)
	if eva and not eva_crew.has(peer): return
	var grip := bool(emotion & EVA.GRIP)
	var wind := bool(emotion & EVA.WIND)
	var jet := (emotion >> 8) & 255   # v18 jetpack: see _pose_tick
	emotion &= 0xFF
	if out and not eva: places[peer] = planet
	if outside_of.get(peer, false) != out:
		outside_of[peer] = out
		_crew()
	if peer == Session.me() or not avatars or not Session.players.has(peer):
		return
	avatars.update(peer, planet, yaw, look, emotion, out, stamp)
	if eva: avatars.eva_pose(peer,eva_crew[peer],planet,grip,wind)
	var chubz: Node = avatars.body(peer)   # v18 jetpack
	if chubz and chubz.get("jetpack"):
		chubz.jetpack.show_flags(jet if out else 0)


# ---------------------------------------------------------------- test hooks


## Planet coordinates of body `id` as shown here (host: simulated).
func planet_of(id: int) -> PackedFloat64Array:
	var body: RocketBody = bodies.get(id)
	return flight.world.planet(body.global_position) if is_instance_valid(body) else PackedFloat64Array()


## Host: where body `id` was at host time `t` (from trace), or [] if unknown.
func traced(id: int, t: float) -> PackedFloat64Array:
	for k in range(trace.size() - 1, 0, -1):
		var a: Array = trace[k - 1]
		var b: Array = trace[k]
		if a[0] <= t and t <= b[0] and a[1].has(id) and b[1].has(id):
			return Snapshots.mix(a[1][id], b[1][id], (t - a[0]) / maxf(b[0] - a[0], .000001))
	return PackedFloat64Array()


func report() -> Dictionary:
	var ids := []
	for body in _live():
		ids.append(body.get_meta("net_id"))
	return {"states": states_received, "bodies": ids, "rocket": flight.rocket.get_meta("net_id", -1),
		"planet": planet_of(flight.rocket.get_meta("net_id", -1)), "shown": shown, "clock": clock,
		"applied": applied.duplicate(), "seats": seats.duplicate(), "my_seat": my_seat(),
		"pilot": local_pilot(), "launched": flight.launched, "stage": flight.stage,
		"broken": flight.rocket.broken, "outcome": flight.mission.outcome, "speed": flight.telemetry.speed,
		"debris": flight.debris.size(), "bytes": bytes_state}
