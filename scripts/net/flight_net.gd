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

const STATE_HZ := 20.0
const INPUT_HZ := 30.0
const POSE_HZ := 20.0
const IDLE_POSE_HZ := 2.0         # inside a seat: "not outside" twice a second
const DELAY := .1                 # clients show host state this far in the past
const HISTORY := 30
const INPUT_TIMEOUT := .35        # host: a silent client pilot stops steering
const LEGS_PENDING := 1.0         # client: own N press wins over older host state
const SYNC_AFTER := 1.0           # client: unknown bodies this long -> ask for a sync
const CHUTES := ["Packed", "Armed", "Deploying", "Deployed", "Damaged", "Cut", "Drogue"]
const NO_POD_TEXT := "No passenger module — watching the flight"
const FULL_TEXT := "All seats are taken — watching the flight"
const World := preload("res://scripts/flight/world.gd")
const AVATARS := "res://scripts/net/flight_avatars.gd"
# body ints: id, flags, chute, active engines, engine count
const B_INTS := 5
# body floats: quat 4, velocity 3, spin, inflation, thrust, fuel, load_g,
# heat, heat_load, flux, shield_left, wake 3, hot_spot 3,
# charge, generation, draw, solar extension, solar command, drogue inflation
const B_FLOATS := 28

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
var outside_of: Dictionary = {}   # peer -> walking outside (from poses)
var avatars: Node = null          # FlightAvatars (agent C), null if missing
var outcome: String = ""          # host: last mission report, for late joiners
var bytes_state: int = 0          # host: size of the last state packet
## Test hook: when not empty a client pilot sends this instead of keys:
## {"throttle": -1..1, "steering": Vector3}
var test_input: Dictionary = {}
## Test hook (host): with trace_on every physics tick appends [clock, {id: planet}].
var trace_on: bool = false
var trace: Array = []
# client
var history: Dictionary = {}      # net id -> [[t, planet, quat, velocity, data], ...]
var globals: Array = []           # [[t, data], ...] mission values
var events: Array = []            # [[t, kind, args], ...] waiting for their time
var offset: float = INF           # local clock minus host clock
var shown: float = -INF           # host time on screen this tick
var states_received: int = 0
var applied: Array = []           # client: event kinds applied, for tests
var unknown_time: float = 0.0
var sync_asked: bool = false
var legs_pending: Dictionary = {} # net id -> [wanted gear_down, until msec]
var main: Dictionary = {"velocity": Vector3.ZERO, "spin": 0.0, "load_g": 1.0, "active": 0}
# shared pad lift (v0.0.15, boarding.shared_lift)
var lift_inputs: Dictionary = {}  # host: peer -> {motion, time}
var lift_sent: float = 0.0        # client: last motion sent
var lift_timer: float = 0.0
var lift_states: int = 0          # client: lift heights received, for tests


func _ready() -> void:
	name = "FlightNet"
	process_physics_priority = 100    # after launch's origin shift and every RocketBody
	Session.roster_changed.connect(_roster)
	flight.staging.separated.connect(_separated)
	seat_list = _seat_rows(flight.rocket.stack.entries)
	for seat in seat_list:
		if seat.kind == "pilot":
			pilot_uid = seat.uid
			break
	if "net" in flight.boarding:
		flight.boarding.net = self
	if flight.boarding.has_method("share_lift"):
		flight.boarding.share_lift()
	if flight.boarding.has_signal("seat_changed"):
		flight.boarding.seat_changed.connect(_seat_changed)
	if ResourceLoader.exists(AVATARS):
		avatars = load(AVATARS).new()
		avatars.set("flight", flight)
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


## v22 warp: the client's game clock, + the physics step every tick. Host
## times are game seconds too (clock), so with the same warp on both machines
## the two run at the same rate; wall time would run 2-4x slow under warp.
var game_clock: float = 0.0


## v22 warp: the warp changed here; start following the host's clock again
## (for the short time one machine warps and the other not they drift apart).
func resync_clock() -> void:
	offset = INF


func now() -> float:
	return Time.get_ticks_usec() / 1000000.0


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
	for uid in seats:
		if seats[uid] == Session.me():
			return uid
	return -999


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
	if peer == 0:
		return true
	return flight.boarding.outside if peer == Session.me() else false


## Host: the remote pilot's input, or {} when nobody flies.
func pilot_input() -> Dictionary:
	var peer := pilot_peer()
	if peer == 0 or peer == 1 or not Session.players.has(peer):
		return {}
	var input: Dictionary = inputs.get(peer, {})
	if input.is_empty() or now() - input.time > INPUT_TIMEOUT:
		return {"throttle": 0.0, "steering": Vector3.ZERO}
	return input


## A key in the cockpit view. Returns true when launch.gd should run it locally.
func key(code: int) -> bool:
	match code:
		KEY_C, KEY_F, KEY_H, KEY_V:
			return true
	if not local_pilot():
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


func _seat_rows(entries: Array) -> Array:
	var stacks: GDScript = load("res://scripts/parts/rocket_stack.gd")
	if stacks.get_script_method_list().any(func(m): return m.name == "seat_rows"):
		return stacks.call("seat_rows", entries)
	var result := []
	var pods := []
	for row in entries:
		if row.id == "capsule" and result.is_empty():
			result.append({"uid": int(row.uid), "kind": "pilot"})
		elif row.id == "passenger":
			pods.append(row)
	if result.is_empty() and flight.rocket.stack.parts.has(RocketStack.CAPSULE):
		result.append({"uid": -1, "kind": "pilot"})    # stack without layout rows
	pods.sort_custom(func(a, b): return a.pos.y < b.pos.y)
	for row in pods:
		result.append({"uid": int(row.uid), "kind": "passenger"})
	return result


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
	var peer := _sender()
	if peer and Session.players.has(peer): _eva_request(peer,leave)


func _eva_request(peer: int, leave: bool) -> void:
	var b := flight.boarding
	if leave:
		var uid := my_seat_of(peer)
		var reason := EVA.unsafe(b)
		if uid<0 or EVA.hatch(b,uid).is_empty(): reason = "passenger seat required"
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
	for peer in ready_peers:
		Session.send(rpc_id.bind(peer,"eva_state",eva_crew.duplicate()),32)
	eva_state(eva_crew)


@rpc("authority","reliable")
func eva_state(crew: Dictionary) -> void:
	eva_crew = crew
	var b := flight.boarding
	if crew.has(Session.me()):
		b.eva.start(b,crew[Session.me()])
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
	if _sender():
		_grant(_sender(), uid)


@rpc("any_peer", "reliable")
func leave_seat(uid: int) -> void:
	if _sender():
		_free(_sender(), uid)


## Host: the peer of the RPC being handled, 0 when this node cannot answer
## (not the host, or a pad that is being closed and already left the tree).
func _sender() -> int:
	if not is_inside_tree() or not Session.is_host():
		return 0
	return multiplayer.get_remote_sender_id()


func _grant(peer: int, uid: int) -> void:
	var kind := kind_of(uid)
	var reason := ""
	if kind == "":
		reason = "That seat is gone"
	elif seats.has(uid) and seats[uid] != peer:
		reason = "Cockpit taken" if kind == "pilot" else "Crew pod taken"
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
	for peer in ready_peers:
		Session.send(rpc_id.bind(peer, "seat_map", seats), 8 + 8 * seats.size())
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
	if flight.boarding.has_method("refuse"):
		flight.boarding.refuse(text)


func _enter(uid: int, kind: String) -> void:
	var b := flight.boarding
	if b.has_method("enter_seat"):
		b.enter_seat(uid, kind)
	elif b.outside and kind != "":
		b.board()


## Seat map -> boarding. Never boards a Chubz that is outside: only granted()
## does that, so an old map cannot pull a player back in after leaving.
func _apply_seats() -> void:
	var b := flight.boarding
	var others := {}
	for uid in seats:
		if seats[uid] != Session.me():
			others[uid] = seats[uid]
	if "taken" in b:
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
	var hud: Node = flight.flight_hud
	if not hud.has_method("spectator"):
		return
	var watching := have_map and not flight.boarding.outside and my_seat() == -999
	var pods := seat_list.any(func(s): return s.kind != "pilot")
	hud.spectator(watching, FULL_TEXT if pods else NO_POD_TEXT)


func _crew() -> void:
	if not flight.flight_hud.has_method("set_crew"):
		return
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
	for other in ready_peers:
		Session.send(rpc_id.bind(other, "emoted", peer, index), 12)


@rpc("authority", "reliable")
func emoted(peer: int, index: int) -> void:
	_show_emote(peer, index)


func _show_emote(peer: int, index: int) -> void:
	emotions[peer] = index
	if peer != Session.me() and flight.flight_hud.has_method("emote"):
		flight.flight_hud.emote(peer, index)


func _act(kind: String, args := []) -> void:
	Session.to_host(self, "act", [kind, args], 16 + 4 * args.size())


@rpc("any_peer", "reliable")
func act(kind: String, args: Array) -> void:
	var peer := _sender()
	if peer == 0:
		return
	if kind == "emote":
		_emoted_everywhere(peer, clampi(int(args[0]), 1, 4) if args.size() else 1)
		return
	if kind == "legs":
		# The pilot, or anyone outside next to the rocket (trusted in this spike).
		var body: RocketBody = bodies.get(int(args[0]) if args.size() else 1, flight.rocket)
		if is_instance_valid(body) and not body.broken:
			body.toggle_legs()
		return
	if pilot_peer() != peer:
		return
	match kind:
		"recall": recall_eva()
		"stage":
			flight.pilot.mode = ""
			flight._ignite()
		"stability":
			flight.rocket.stabilization = not flight.rocket.stabilization
		"solar": flight.rocket.bus.toggle()
		"chute":
			if not flight.rocket.broken and flight.rocket.has_chute:
				flight.rocket.recovery.toggle_arm()
		"guide":
			if not flight.eva_busy() and flight.guided_design and (not flight.finished or flight.hopper):
				flight.pilot.toggle(flight)
		"cut":
			flight.pilot.mode = ""
			flight.throttle_command = 0


func receive_steering(peer: int, throttle: float, steering: Vector3) -> void:
	if peer == 0:
		return
	inputs[peer] = {"throttle": clampf(throttle, -1, 1), "time": now(),
		"steering": steering.clamp(-Vector3.ONE, Vector3.ONE)}


func _send_input() -> void:
	var throttle: float
	var steering: Vector3
	if not test_input.is_empty():
		throttle = test_input.get("throttle", 0.0)
		steering = test_input.get("steering", Vector3.ZERO)
	else:
		throttle = flight._axis(KEY_SHIFT, KEY_CTRL)
		steering = Vector3(flight._axis(KEY_W, KEY_S), flight._axis(KEY_Q, KEY_E), flight._axis(KEY_A, KEY_D))
	Session.send(Session.rpc_id.bind(1, "pilot_input", throttle, steering), 24)


# ---------------------------------------------------------------- shared pad lift


## Host: Q/E of every client standing at the lift, summed (-1..1 each).
func lift_motion() -> float:
	var total := 0.0
	var t := now()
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
	var peer := _sender()
	if peer == 0:
		return
	lift_inputs[peer] = {"motion": clampf(motion, -1, 1), "time": now()}


@rpc("authority", "unreliable_ordered")
func lift_at(height: float) -> void:
	if not Session.is_client():
		return
	lift_states += 1
	flight.boarding.lift_target = height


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
		if state_timer >= 1.0 / STATE_HZ:
			state_timer = fmod(state_timer, 1.0 / STATE_HZ)
			_send_state()
	else:
		game_clock += delta
		_client_tick(delta)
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
	for peer in ready_peers:
		Session.send(rpc_id.bind(peer, "event", clock, kind, args), 64)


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
	var peer := _sender()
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


func my_seat_of(peer: int) -> int:
	for uid in seats:
		if seats[uid] == peer:
			return uid
	return -999


@rpc("any_peer", "reliable")
func need_sync() -> void:
	if ready_peers.has(_sender()):
		_sync(_sender())


func _sync(peer: int) -> void:
	var list := []
	for body in _live():
		list.append(_describe(body))
	Session.send(rpc_id.bind(peer, "sync", clock, list, outcome, flight.success), 64 + 64 * list.size())


func _send_state() -> void:
	var list := _live()
	var flags := int(flight.launched) | int(flight.finished) << 1 | int(flight.success) << 2 | int(flight.airborne) << 3 | int(flight.world.icy) << 4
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
		ints.append_array([body.get_meta("net_id"), bits, CHUTES.find(r.chute_state), body.active_count(), powers.size()])
		var q := body.global_basis.get_rotation_quaternion()
		var v := body.linear_velocity
		var load_g := 1.0 if body.freeze or body.on_ground else body.proper_g
		floats.append_array([q.x, q.y, q.z, q.w, v.x, v.y, v.z, body.angular_velocity.length(), r.inflation,
			body.delivered_thrust, body.fuel, load_g, r.heat, r.heat_load, r.flux, r.shield_left,
			r.wake.x, r.wake.y, r.wake.z, r.hot_spot.x, r.hot_spot.y, r.hot_spot.z,
			body.bus.charge,body.bus.generation,body.bus.draw,body.bus.extension,float(body.bus.opened),r.drogue])
		floats.append_array(powers)
		coords.append_array(flight.world.planet(body.global_position))
	bytes_state = ints.size() * 4 + floats.size() * 4 + coords.size() * 8 + texts.size() * 8
	for text in texts:
		bytes_state += text.length()
	for peer in ready_peers:
		Session.send(rpc_id.bind(peer, "state", ints, floats, coords, texts), bytes_state)
	if flight.boarding.get("shared_lift") and flight.boarding.rig:
		for peer in ready_peers:
			Session.send(rpc_id.bind(peer, "lift_at", flight.boarding.deck_height), 8)


# ---------------------------------------------------------------- client: state and events


@rpc("authority", "unreliable_ordered")
func state(ints: PackedInt32Array, floats: PackedFloat32Array, coords: PackedFloat64Array, texts: PackedStringArray) -> void:
	if not Session.is_client():
		return
	states_received += 1
	if flight.world.icy != bool(ints[1] & 16):
		history.clear()
		globals.clear()
		flight.switch_frame(bool(ints[1] & 16))
	var t := coords[0]
	var local := game_clock
	offset = minf(offset, local - t) if offset != INF else local - t
	_push(globals, [t, {"stage": ints[0], "flags": ints[1], "landings": ints[2], "throttle": floats[0],
		"duration": floats[1], "ceiling": floats[2], "peak": floats[3], "mode": texts[0],
		"status": texts[1], "warning": texts[2], "pilot_status": texts[3] if texts.size() > 3 else ""}])
	var i := 4
	var f := 4
	var c := 1
	for n in ints[3]:
		var id := ints[i]
		var count := ints[i + 4]
		var data := {"flags": ints[i + 1], "chute": ints[i + 2], "active": ints[i + 3],
			"spin": floats[f + 7], "inflation": floats[f + 8], "thrust": floats[f + 9], "fuel": floats[f + 10],
			"load_g": floats[f + 11], "heat": floats[f + 12], "heat_load": floats[f + 13], "flux": floats[f + 14],
			"shield_left": floats[f + 15], "wake": Vector3(floats[f + 16], floats[f + 17], floats[f + 18]),
			"hot_spot": Vector3(floats[f + 19], floats[f + 20], floats[f + 21]),
			"electric": floats.slice(f+22,f+28),
			"powers": floats.slice(f + B_FLOATS, f + B_FLOATS + count)}
		var quat := Quaternion(floats[f], floats[f + 1], floats[f + 2], floats[f + 3]).normalized()
		var velocity := Vector3(floats[f + 4], floats[f + 5], floats[f + 6])
		if not history.has(id):
			history[id] = []
		_push(history[id], [t, coords.slice(c, c + 3), quat, velocity, data])
		i += B_INTS
		f += B_FLOATS + count
		c += 3


func _push(list: Array, sample: Array) -> void:
	if not list.is_empty() and list.back()[0] >= sample[0]:
		return
	list.append(sample)
	if list.size() > HISTORY:
		list.pop_front()


## [a, b, weight] around host time t; a == b outside the samples.
static func _around(list: Array, t: float) -> Array:
	if t <= list[0][0]:
		return [list[0], list[0], 0.0]
	for k in range(list.size() - 1, -1, -1):
		if list[k][0] <= t:
			if k == list.size() - 1:
				return [list[k], list[k], 0.0]
			var a: Array = list[k]
			var b: Array = list[k + 1]
			return [a, b, (t - a[0]) / maxf(b[0] - a[0], .0001)]
	return [list[0], list[0], 0.0]


static func mix(a: PackedFloat64Array, b: PackedFloat64Array, w: float) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] + (b[0] - a[0]) * w, a[1] + (b[1] - a[1]) * w, a[2] + (b[2] - a[2]) * w])


@rpc("authority", "reliable")
func event(t: float, kind: String, args: Array) -> void:
	if Session.is_client():
		events.append([t, kind, args])


@rpc("authority", "reliable")
func sync(t: float, list: Array, text: String, ok: bool) -> void:
	if not Session.is_client():
		return
	sync_asked = false
	unknown_time = 0.0
	events.clear()
	var same := list.size() == _live().size()
	for item in list:
		var body: RocketBody = bodies.get(item[0])
		if not is_instance_valid(body) or _uids(body) != item[1]:
			same = false
	if not same and list.size() == 1 and _live().size() == 1 and _uids(flight.rocket) == list[0][1]:
		same = true                   # fresh pad: same rocket, only the id to bind
	if same:
		for item in list:
			if bodies.has(item[0]):
				continue
			_bind(flight.rocket, item[0])
	else:
		_rebuild(list)
	for item in list:
		if not history.has(item[0]):
			history[item[0]] = []
		_push(history[item[0]], [t, item[2], item[3], item[4], {}])
	if text != "":
		flight.success = ok
		flight.mission.report(text)
	applied.append("sync")


func _uids(body: RocketBody) -> PackedInt32Array:
	var uids := PackedInt32Array()
	for row in body.stack.entries:
		uids.append(int(row.uid))
	return uids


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
	bodies.clear()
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
		_bind(body, item[0])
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


func _client_tick(delta: float) -> void:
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
		_apply_globals(_around(globals, shown)[0][1])
	var unknown := false
	for id in history.keys():
		var list: Array = history[id]
		if list.is_empty():
			continue
		var body: RocketBody = bodies.get(id)
		if not is_instance_valid(body):
			if list.back()[0] > shown - 1.0 and events.is_empty():
				unknown = true
			if list.back()[0] < shown - 5.0:
				history.erase(id)
			continue
		var pair := _around(list, shown)
		var a: Array = pair[0]
		var b: Array = pair[1]
		var w: float = pair[2]
		var pos := flight.world.local(mix(a[1], b[1], w))
		# A brief network gap used to hold the guest's window still, then
		# jump the whole missing distance. Coast only a couple of packets,
		# never through touchdown, a wreck or a new body's initial sync.
		if shown > b[0] and not b[4].is_empty() and (b[4].flags & 6) == 0:
			pos += b[3] * minf(shown - b[0], 2.0 / STATE_HZ)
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
		Session.to_host(self, "need_sync", [], 8)
	_watch_legs()


func _apply_globals(data: Dictionary) -> void:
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


func _apply_body(id: int, body: RocketBody, data: Dictionary) -> void:
	var flags: int = data.flags
	var gear := flags & 1 != 0
	if gear != body.gear_down:
		var pending: Array = legs_pending.get(id, [])
		if pending.is_empty() or Time.get_ticks_msec() > pending[1]:
			legs_pending.erase(id)
			body.toggle_legs()
	elif legs_pending.has(id) and legs_pending[id][0] == gear:
		legs_pending.erase(id)
	body.set_meta("net_gear", body.gear_down)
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
				r.outlet = body.stack.positions[k] + Vector3.UP * body.stack.parts[k].height * .5
	var keys: Array = body.engines.keys()
	var powers: PackedFloat32Array = data.powers
	for k in mini(keys.size(), powers.size()):
		body.stack.entries[keys[k]].power = powers[k]


## Client: N outside toggles the local copy (boarding.gd). Tell the host and
## keep the new legs until its state agrees.
func _watch_legs() -> void:
	for id in bodies:
		var body: RocketBody = bodies[id]
		if not is_instance_valid(body) or not body.has_meta("net_gear"):
			continue
		if body.gear_down != body.get_meta("net_gear"):
			legs_pending[id] = [body.gear_down, Time.get_ticks_msec() + int(LEGS_PENDING * 1000)]
			body.set_meta("net_gear", body.gear_down)
			_act("legs", [id])


func _apply_event(kind: String, args: Array, t: float) -> void:
	applied.append(kind)
	match kind:
		"split": _apply_split(args[0], args[1], args[2], t)
		"shatter":
			var body: RocketBody = bodies.get(args[0])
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
				bodies.erase(args[0])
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
	var old: RocketBody = bodies.get(old_id)
	if not is_instance_valid(old) or old != flight.rocket:
		Session.to_host(self, "need_sync", [], 8)
		sync_asked = true
		return
	var before := [flight.rocket] + flight.detached
	flight.staging.separate(cuts)
	var fresh := []
	for body in [flight.rocket] + flight.detached:
		if is_instance_valid(body) and not body in before:
			fresh.append(body)
	bodies.erase(old_id)
	history.erase(old_id)
	for item in made:
		for body: RocketBody in fresh:
			if _uids(body) == item[1]:
				body.freeze = true
				_bind(body, item[0])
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
	var stamp := now()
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
		if not point.is_finite() or (point+EVA.BELT-EVA.EXIT).length()>EVA.LIMIT+1.: return
	else:
		_repack_pose(peer, flight.world.local(planet), elapsed if out else 0.0, target_id)
	_relay(peer, stamp, planet, yaw, look, emotion, out)


func _relay(peer: int, stamp: float, planet: PackedFloat64Array, yaw: float, look: float, emotion: int, out: bool) -> void:
	_show_pose(peer, stamp, planet, yaw, look, emotion, out)
	for other in ready_peers:
		if other != peer:
			Session.send(rpc_id.bind(other, "pose_of", peer, stamp, planet, yaw, look, emotion, out), 60)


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
	if outside_of.get(peer, false) != out:
		outside_of[peer] = out
		_crew()
	if peer == Session.me() or not avatars or not Session.players.has(peer):
		return
	if avatars.get_method_argument_count("update") >= 7:
		avatars.update(peer, planet, yaw, look, emotion, out, stamp)
	else:
		avatars.update(peer, planet, yaw, look, emotion, out)
	if eva: avatars.eva_pose(peer,eva_crew[peer],planet,grip,wind)
	var chubz: Node = avatars.body(peer) if avatars.has_method("body") else null   # v18 jetpack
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
			return mix(a[1][id], b[1][id], (t - a[0]) / maxf(b[0] - a[0], .000001))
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
