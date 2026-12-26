extends Node
## Online hangar (v0.0.13 spike). The host simulates all physics and every
## Chubz; clients send input and show host state with interpolation. Only
## HallSession adds this node, and only when Session.online().

const Props = preload("res://scripts/props.gd")
const Snapshots = preload("res://scripts/net/snapshots.gd")
const Avatar := preload("res://scripts/hall_player.gd")
const RemoteGrip := preload("res://scripts/net/remote_grip.gd")
const STATE_HZ := 20.0
const INPUT_HZ := 30.0
const INPUT_TIMEOUT := .35
const DELAY := .1                 # client shows host state this far in the past
const FULL_EVERY := 1.0           # full part list (spawn / free / turn / flip)
const LAYOUT_EVERY := .25
const GRAB_SLACK := 4.0           # client grabs may lag the host avatar a little
const HISTORY := 24
const P_INTS := 4                 # peer, emotion, held part, toss flags (1 flip, 2 caught)
const P_FLOATS := 12              # pos, yaw, look, contact a, contact b, toss 0..1
const ROCKET_FLOATS := 8
const STAGE_FLOATS := 8            # hook, lift position, yaw, deck height, bridge, front gate
const LIFT_ID := -2               # in place of a held part: pulls the lift

var hall: HallSession
var avatars: Dictionary = {}      # peer -> HallPlayer (host: remote peers; client: everyone else)
var tags: Dictionary = {}         # peer -> Label3D
var inputs: Dictionary = {}       # host: peer -> {dir, run, jump, yaw, look, lift}
var carry := preload("res://scripts/net/hall_carry.gd").new()   # host: parts in remote hands
var holds: Dictionary:            # host: peer -> hold (hall_carry.gd)
	get: return carry.holds
var parts: Dictionary = {}        # net id -> RigidBody3D
var kinds: Array = []
var next_id: int = 1
var state_timer: float = 0.0
var input_timer: float = 0.0
var full_timer: float = 0.0
var layout_timer: float = 0.0
var layout_text: String = ""
var last_count: int = -1
var tows: Dictionary = {}         # host: peer pulling the lift -> {offset, contacts}
var clock: float = 0.0            # host: seconds since this hangar opened
# client side
var history: Dictionary = {}      # key -> [[t, values...], ...]
var offset: float = INF           # local clock minus host clock
var shown: float = -INF           # host physics time being drawn
var have_layout: bool = false
var my_grip: RemoteGrip
var holding: int = -1
var states_received: int = 0
var tossed: Dictionary = {}
var ready_peers: Dictionary = {}  # host: clients whose HallNet exists (else RPCs hit "Node not found")
const MTU_SAFE := 1100            # bigger state packets go reliable (ENet fragments them)       # client: parts animated by a toss last frame
var ghosting: bool = false        # client: this net node drives hall.ghost for the held part
var snap: Dictionary = {}         # client: best_snap of the held part this frame
var orders_sent: int = 0          # client: orders sent to the host (tests)
var order_reply: String = ""      # client: last answer from the host ("" = accepted)


func _ready() -> void:
	name = "HallNet"
	# Snapshot players after they have all moved, including late joiners.
	process_physics_priority = 100
	kinds = Workshop.CATALOG.keys()
	carry.hall = hall
	carry.net = self
	Session.roster_changed.connect(_roster)
	if Session.is_client():
		for body in hall.free_parts.get_children():
			hall.free_parts.remove_child(body)
			body.queue_free()
		hall.rocket.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		hall.rocket.freeze = true
		hall.gantry.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		hall.gantry.freeze = true
		hall.player.puppet = true
		my_grip = RemoteGrip.new()
		my_grip.avatar = hall.player
		add_child(my_grip)
		hall.player.grip = my_grip
		hall.show_notice("Connected to %s's hangar" % Session.player_name(1), SetDressing.READY)
		Session.to_host(self, "hall_ready")
	_roster()


# ---------------------------------------------------------------- roster and avatars


func _roster() -> void:
	if not is_inside_tree():
		return
	for peer in avatars.keys():
		if not Session.players.has(peer):
			_drop_avatar(peer)
	if Session.is_host():
		for peer in Session.players:
			if peer != 1 and not avatars.has(peer):
				_make_avatar(peer)
		for peer in ready_peers.keys():
			if not Session.players.has(peer):
				ready_peers.erase(peer)
		layout_text = ""            # everybody gets the current design again
	for peer in tags:
		tags[peer].text = Session.player_name(peer)


func _make_avatar(peer: int) -> CharacterBody3D:
	var body := Avatar.new()
	body.hall_mode = true
	body.active = false
	if Session.is_host():
		body.remote = true
	else:
		body.puppet = true
	var grip := RemoteGrip.new()
	grip.avatar = body
	add_child(grip)
	body.grip = grip
	body.name = "Chubz_%d" % peer
	hall.add_child(body)
	if body.puppet:
		body.collision_layer = 0
	body.camera.current = false
	hall.player.camera.current = true
	for mesh in body.suit.find_children("*","MeshInstance3D",true,false):
		mesh.layers = 1
	body.respawn()
	# Guests stand left of the host. On the right (x > 0) the hangar mirror
	# (hall_mirror.gd, x = 6) is in view from the spawn heading and renders
	# the whole hangar a second time every frame (~4x draw calls, v0.0.15 bench).
	body.position.x -= 2.0 * (avatars.size() + 1)
	var tag := Props.tag(body, Session.player_name(peer), Vector3(0, 2.25, 0), 56, .0045, 12, BaseMaterial3D.BILLBOARD_ENABLED)
	tag.modulate = Session.player_color(peer)
	avatars[peer] = body
	tags[peer] = tag
	inputs[peer] = {"dir": Vector2.ZERO, "run": false, "jump": false, "yaw": 0.0, "look": 0.0, "lift": 0.0}
	return body


func _drop_avatar(peer: int) -> void:
	carry.release(peer)
	tows.erase(peer)
	if avatars.has(peer):
		var body: Node = avatars[peer]
		body.grip.queue_free()
		body.queue_free()
	avatars.erase(peer)
	history.erase("p%d" % peer)
	tags.erase(peer)
	inputs.erase(peer)


# ---------------------------------------------------------------- frame loop


func _physics_process(delta: float) -> void:
	if Session.is_host():
		_host_step(delta)
		# Timestamp physics poses by tick. Render frames can skip ticks or
		# include several; frame timestamps made even a straight walk lurch.
		clock += delta
		state_timer += delta
		full_timer += delta
		if state_timer >= 1.0 / STATE_HZ:
			state_timer = fmod(state_timer, 1.0 / STATE_HZ)
			_send_state()


func _process(delta: float) -> void:
	if not Session.online():
		return
	if Session.is_host():
		layout_timer += delta
		if layout_timer >= LAYOUT_EVERY:
			layout_timer = 0
			var text := Workshop.encode()
			if text != layout_text:
				layout_text = text
				Session.to_peers(self, ready_peers, "layout", [text], text.length())
	else:
		input_timer += delta
		if input_timer >= 1.0 / INPUT_HZ:
			input_timer = fmod(input_timer, 1.0 / INPUT_HZ)
			_send_input()
		_client_frame(delta)


func waiting() -> bool:
	return hall.get_node_or_null("FlightWait") != null


# ---------------------------------------------------------------- host


func _host_step(delta: float) -> void:
	for peer in avatars:
		var body: CharacterBody3D = avatars[peer]
		var input: Dictionary = inputs[peer]
		if clock - input.get("time", 0.0) > INPUT_TIMEOUT:
			input.dir = Vector2.ZERO
			input.jump = false
			input.run = false
			input.lift = 0.0
		body.forced_move = input.dir
		body.forced_run = input.run
		body.forced_jump = input.jump
		body.rotation.y = input.yaw
		body.look_x = input.look
		body.head.rotation.x = input.look
	# Crane panel and lift: a client's Q/E counts where its Chubz stands.
	var crane := 0.0
	var deck := 0.0
	for peer in avatars:
		var lift: float = inputs[peer].lift
		var at: Vector3 = avatars[peer].position
		if Vector2(at.x - hall.PANEL.x, at.z - hall.PANEL.z).length() < 3.5:
			crane += lift
		elif hall.gantry.controls(at + Vector3(0,.05,0)) and not tows.has(peer):
			deck += lift
	hall.crane_input = clampf(crane, -1, 1)
	hall.gantry_input = clampf(deck, -1, 1)
	for peer in avatars:
		avatars[peer].tow_slow = 1.0
		if not tows.has(peer):
			continue
		if avatars[peer].global_position.distance_to(hall.gantry.global_position) > 16.0:
			release_lift(peer)
		else:
			hall.grip.pull(avatars[peer], tows[peer].offset)
	carry.step(delta)


## A guest takes the lift by hand, like hall_grip.begin_tow.
func grab_lift(peer: int, point: Vector3) -> void:
	var body: CharacterBody3D = avatars[peer]
	if hall.gantry.carries(body.global_position + Vector3(0,.05,0)):
		tell(peer, "Step off the lift to pull it", SetDressing.WARNING)
		return
	carry.release(peer)
	var grip: Vector3 = hall.gantry.to_local(point)
	var second: Vector3 = grip - hall.gantry.global_basis.inverse() * body.camera.global_basis.x * .32
	tows[peer] = {"offset": body.global_transform.affine_inverse() * hall.gantry.global_transform, "contacts": [grip, second]}
	body.grip.body = hall.gantry
	body.grip.contacts = tows[peer].contacts


func release_lift(peer: int) -> void:
	if tows.erase(peer) and avatars.has(peer):
		avatars[peer].grip.body = null


## Why the deck stopped, for the guests who are at its buttons.
func tell_riders(text: String) -> void:
	for peer in avatars:
		if inputs[peer].lift != 0.0 and hall.gantry.controls(avatars[peer].global_position + Vector3(0,.05,0)):
			tell(peer, text, SetDressing.WARNING)


func _net_id(body: Node) -> int:
	if not body.has_meta("net"):
		body.set_meta("net", next_id)
		next_id += 1
	parts[body.get_meta("net")] = body
	return body.get_meta("net")


func _send_state() -> void:
	var count := hall.free_parts.get_child_count()
	var full := full_timer >= FULL_EVERY or count != last_count
	if full:
		full_timer = 0
		last_count = count
	var ints := PackedInt32Array()
	var floats := PackedFloat32Array([clock])
	# players: the host itself, then remote peers
	var everyone := [[1, hall.player, hall.gantry if hall.towing else hall.carried, hall.contacts,
		hall.toss / hall.TOSS_TIME if hall.carried else 0.0, int(hall.grip.toss_flip) + 2 * int(hall.caught)]]
	for peer in avatars:
		var hold: Dictionary = holds.get(peer, {})
		if tows.has(peer):
			hold = {"body": hall.gantry, "contacts": tows[peer].contacts}
		everyone.append([peer, avatars[peer], hold.get("body"), hold.get("contacts", [Vector3.ZERO, Vector3.ZERO]),
			hold.get("toss", 0.0) / hall.TOSS_TIME, int(hold.get("flip", false)) + 2 * int(hold.get("caught", false))])
	ints.append(everyone.size())
	for item in everyone:
		var body: CharacterBody3D = item[1]
		var held_body: Node = item[2]
		ints.append_array([item[0], body.emotion, LIFT_ID if held_body == hall.gantry else _net_id(held_body) if is_instance_valid(held_body) and held_body.get_parent() == hall.free_parts else -1, item[5]])
		var p := body.global_position
		var c: Array = item[3]
		floats.append_array([p.x, p.y, p.z, body.rotation.y, body.look_x, c[0].x, c[0].y, c[0].z, c[1].x, c[1].y, c[1].z, item[4]])
	var r := hall.rocket.global_position
	var q := hall.rocket.global_basis.get_rotation_quaternion()
	floats.append_array([1.0 if hall.rocket.visible else 0.0, r.x, r.y, r.z, q.x, q.y, q.z, q.w])
	var g := hall.gantry.global_position
	floats.append_array([hall.hook_y, g.x, g.y, g.z, hall.gantry.rotation.y, hall.gantry.height,
		hall.gantry.bridge, float(hall.gantry.front_open)])
	var listed := []
	for body: RigidBody3D in hall.free_parts.get_children():
		if full or not body.sleeping or carry.held(body) or body == hall.carried:
			listed.append(body)
	ints.append_array([listed.size(), 1 if full else 0])
	for body: RigidBody3D in listed:
		ints.append_array([_net_id(body), RemoteGrip.tilt_of(body) + 4 * int(body.get_meta("turn")) + 16 * int(body.get_meta("roll", 0))])
		if full:
			ints.append(kinds.find(String(body.get_meta("id"))))
		var bp := body.global_position
		var bq := body.global_basis.get_rotation_quaternion()
		floats.append_array([bp.x, bp.y, bp.z, bq.x, bq.y, bq.z, bq.w])
	var size := (ints.size() + floats.size()) * 4
	Session.to_peers(self, ready_peers, "state_big" if size > MTU_SAFE else "state", [ints, floats], size)


@rpc("any_peer", "reliable")
func hall_ready() -> void:
	var peer := Session.caller(self)
	if peer == 0:
		return
	ready_peers[peer] = true
	layout_text = ""
	Session.send(rpc_id.bind(peer, "supply", hall.orders.packed()), 64)


@rpc("authority", "reliable")
func state_big(ints: PackedInt32Array, floats: PackedFloat32Array) -> void:
	state(ints, floats)


func receive_input(peer: int, dir: Vector2, run: bool, jump: bool, yaw: float, look: float, lift: float) -> void:
	if not Session.is_host() or not inputs.has(peer):
		return
	inputs[peer] = {"time": clock, "dir": dir.limit_length(1.0), "run": run, "jump": jump, "yaw": yaw,
		"look": clampf(look, -1.45, 1.45), "lift": clampf(lift, -1, 1)}


@rpc("any_peer", "reliable")
func act(kind: String, args: Array) -> void:
	var peer := Session.caller(self)
	if not avatars.has(peer):
		return
	var body: CharacterBody3D = avatars[peer]
	match kind:
		"grab":
			var part: RigidBody3D = parts.get(int(args[0]))
			if not is_instance_valid(part) or part.get_parent() != hall.free_parts or part.freeze:
				return                    # frozen: still on its way down the delivery tube
			var point: Vector3 = part.to_global(args[1])
			if body.camera.global_position.distance_to(point) > hall.REACH + 2.0 + GRAB_SLACK:
				return
			release_lift(peer)
			carry.grab(peer, part, point)
		"tow":
			var point: Vector3 = hall.gantry.to_global(args[0])
			if body.camera.global_position.distance_to(point) <= hall.REACH + 2.0 + GRAB_SLACK:
				grab_lift(peer, point)
		"release":
			release_lift(peer)
			carry.release(peer)
		"wheel":
			if holds.has(peer):
				holds[peer].distance = clampf(holds[peer].distance + .8 * signf(args[0]), 1.15, hall.REACH + 3.0)
		"turn", "flip":
			if holds.has(peer):
				carry.start_toss(peer, kind == "flip")
		"detach":
			var uid := int(args[0])
			var index := hall.assembly.index_of(uid)
			if index >= 0 and hall.assembly.is_leaf(uid):
				hall.assembly.detach(uid)
		"puffin":
			if hall.puffin.nearby(body.global_position): hall.puffin.swap(body.global_position)
		"emote":
			body.emote(clampi(int(args[0]), 1, 4))
		"order":
			# Parts terminal: same checks and dispatch as the host's own menu.
			var id := String(args[0])
			var refusal := "Unknown part."
			if body.global_position.distance_to(hall.orders.DESK) > 3.8 + GRAB_SLACK:
				refusal = "Walk up to the parts counter first."
			elif id in Workshop.CATALOG:
				refusal = hall.orders.request(id, peer)
			Session.send(rpc_id.bind(peer, "order_result", refusal == "", refusal), 64)


## Host never forwards; a client asks the host to detach (RMB hold finished).
func forward_detach(uid: int) -> bool:
	if not Session.is_client():
		return false
	Session.to_host(self, "act", ["detach", [uid]])
	return true


## A client asks the host for a part from the parts terminal.
func forward_order(id: String) -> bool:
	if not Session.is_client():
		return false
	orders_sent += 1
	order_reply = "..."
	send_act("order", [id])
	return true


## Host: a short notice on one client's screen.
func tell(peer: int, text: String, tint: Color) -> void:
	if Session.is_host() and Session.players.has(peer):
		Session.send(rpc_id.bind(peer, "notice", text, tint), text.length() + 16)


## Host: the delivery tube or its queue changed; guests play the same sequence.
func share_supply() -> void:
	Session.to_peers(self, ready_peers, "supply", [hall.orders.packed()], 64)


# ---------------------------------------------------------------- client


@rpc("authority", "reliable")
func supply(state: Array) -> void:
	if is_inside_tree() and Session.is_client():
		hall.orders.mirror(state, DELAY)


@rpc("authority", "reliable")
func order_result(ok: bool, text: String) -> void:
	if not is_inside_tree() or not Session.is_client():
		return
	order_reply = "" if ok else text
	if ok:
		hall.show_notice("Order accepted   /   watch the tube", SetDressing.READY)
		if hall.orders.ui.visible:
			hall.orders.accepted()
	elif hall.orders.ui.visible:
		hall.orders.status.text = text
	else:
		hall.show_notice(text, SetDressing.WARNING)


@rpc("authority", "reliable")
func notice(text: String, tint: Color) -> void:
	if is_inside_tree() and Session.is_client():
		hall.show_notice(text, tint)


@rpc("authority", "reliable")
func layout(text: String) -> void:
	if not is_inside_tree():
		return
	if not Workshop.decode(text):
		return
	hall.selected = -1
	hall.assembly.rebuild(false)
	hall.rocket.freeze = true
	for body in hall.free_parts.get_children():
		if not body.has_meta("net"):
			hall.free_parts.remove_child(body)
			body.queue_free()
	have_layout = true


@rpc("authority", "unreliable_ordered")
func state(ints: PackedInt32Array, floats: PackedFloat32Array) -> void:
	if not is_inside_tree():
		return
	if not Session.is_client():
		return
	states_received += 1
	var t := floats[0]
	var local := Snapshots.now()
	offset = minf(offset, local - t) if offset != INF else local - t
	var i := 0
	var f := 1
	var players: int = ints[i]
	i += 1
	var seen := {}
	for n in players:
		var peer: int = ints[i]
		var emotion: int = ints[i + 1]
		var held_id: int = ints[i + 2]
		var toss_flags: int = ints[i + 3]
		i += P_INTS
		var values := floats.slice(f, f + P_FLOATS)
		f += P_FLOATS
		seen[peer] = true
		var body: CharacterBody3D = hall.player if peer == Session.me() else avatars.get(peer)
		if body == null:
			body = _make_avatar(peer)
		if peer != Session.me():
			body.emotion = emotion
			body.mood_time = 1.0 if emotion else 0.0
		var grip: RemoteGrip = body.grip
		grip.body = parts.get(held_id) if held_id >= 0 else hall.gantry if held_id == LIFT_ID else null
		grip.contacts = [Vector3(values[5], values[6], values[7]), Vector3(values[8], values[9], values[10])]
		if peer == Session.me():
			holding = held_id
			hall.towing = held_id == LIFT_ID
		_push("p%d" % peer, [t, Vector3(values[0], values[1], values[2]), values[3], values[4], values[11], toss_flags])
	for peer in avatars.keys():
		if not seen.has(peer):
			_drop_avatar(peer)
	var rocket := floats.slice(f, f + ROCKET_FLOATS)
	f += ROCKET_FLOATS
	hall.rocket.visible = rocket[0] > .5 and hall.hanging
	_push("rocket", [t, Vector3(rocket[1], rocket[2], rocket[3]), Quaternion(rocket[4], rocket[5], rocket[6], rocket[7]).normalized()])
	var stage := floats.slice(f, f + STAGE_FLOATS)
	f += STAGE_FLOATS
	_push("stage", [t, stage[0], Vector3(stage[1], stage[2], stage[3]), stage[4], stage[5], stage[6], stage[7]])
	var listed: int = ints[i]
	var full: bool = ints[i + 1] == 1
	i += 2
	var present := {}
	for n in listed:
		var id: int = ints[i]
		var flags: int = ints[i + 1]
		i += 2
		var kind := -1
		if full:
			kind = ints[i]
			i += 1
		present[id] = true
		var body: RigidBody3D = parts.get(id)
		if body == null and full and kind >= 0 and kind < kinds.size():
			body = hall.assembly.spawn_part(String(kinds[kind]), Vector3.ZERO)
			body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
			body.freeze = true
			body.set_meta("net", id)
			parts[id] = body
		if body == null:
			f += 7
			continue
		_push("f%d" % id, [t, Vector3(floats[f], floats[f + 1], floats[f + 2]), Quaternion(floats[f + 3], floats[f + 4], floats[f + 5], floats[f + 6]).normalized(), flags])
		f += 7
	if full:
		for id in parts.keys():
			if not present.has(id):
				var body: Node = parts[id]
				parts.erase(id)
				history.erase("f%d" % id)
				if is_instance_valid(body):
					body.queue_free()


func _push(key: String, sample: Array) -> void:
	if not history.has(key):
		history[key] = []
	Snapshots.push(history[key], sample, HISTORY)


func _client_frame(delta: float) -> void:
	if offset == INF:
		return
	offset += delta * .01           # creep back if one early packet set it too low
	# Don't move the eye by a packet's arrival-time error in a single frame.
	# Keep normal playback monotonic and catch up slowly after clock drift.
	var target := Snapshots.now() - offset - DELAY
	shown += delta
	if absf(target - shown) > .5:
		shown = target
	else:
		shown += clampf((target - shown) * (1.0 - exp(-3.0 * delta)), -delta * .1, delta * .1)
	for key in history.keys():
		var pair := Snapshots.around(history[key], shown)
		var a: Array = pair[0]
		var b: Array = pair[1]
		var w: float = pair[2]
		if key.begins_with("p"):
			var peer := int(key.substr(1))
			var body: CharacterBody3D = hall.player if peer == Session.me() else avatars.get(peer)
			if body == null:
				continue
			var grip: RemoteGrip = body.grip
			var near: Array = a if w < .5 else b
			grip.toss_t = lerpf(a[4], b[4], w) if a[4] > 0 and b[4] >= a[4] else near[4]
			grip.toss_flip_now = near[5] & 1 == 1
			grip.toss_caught = grip.toss_t >= .76
			var pos: Vector3 = a[1].lerp(b[1], w)
			body.velocity = (pos - body.position) / maxf(delta, .001)
			body.position = pos
			if peer != Session.me():
				body.rotation.y = lerp_angle(a[2], b[2], w)
				body.look_x = lerpf(a[3], b[3], w)
				body.head.rotation.x = body.look_x
		elif key == "rocket":
			hall.rocket.global_transform = Transform3D(Basis(a[2].slerp(b[2], w)), a[1].lerp(b[1], w))
		elif key == "stage":
			hall.hook_y = lerpf(a[1], b[1], w)
			hall.hook_goal = hall.hook_y
			hall.hook.position = Vector3(0, hall.hook_y, 0)
			hall.gantry.global_position = a[2].lerp(b[2], w)
			hall.gantry.rotation.y = lerp_angle(a[3], b[3], w)
			var height: float = lerpf(a[4], b[4], w)
			if absf(height - hall.gantry.height) > .001:
				hall.gantry.set_height(height)
			hall.gantry.mirror_bridge(lerpf(a[5], b[5], w), b[6] > .5)
		else:
			var body: RigidBody3D = parts.get(int(key.substr(1)))
			if body:
				body.global_transform = Transform3D(Basis(a[2].slerp(b[2], w)), a[1].lerp(b[1], w))
				var flags: int = (a if w < .5 else b)[3]
				if RemoteGrip.tilt_of(body) + 4 * int(body.get_meta("turn")) + 16 * int(body.get_meta("roll", 0)) != flags:
					body.set_meta("flipped", flags & 3 == 2)
					body.set_meta("tilt", flags & 3 if flags & 1 else 0)
					body.set_meta("turn", float(flags >> 2 & 3))
					body.set_meta("roll", flags >> 4)
					RemoteGrip.animate(body, 0., false, false)
	# Tossed parts follow their holder's toss; a finished toss lands the model.
	var now_tossed := {}
	for grip in _all_grips():
		if grip.pulling() and grip.toss_t > 0:
			RemoteGrip.animate(grip.body, grip.toss_t, grip.toss_flip_now, grip.toss_caught)
			now_tossed[grip.body] = true
	for part in tossed:
		if is_instance_valid(part) and not now_tossed.has(part):
			RemoteGrip.animate(part, 0., false, false)
	tossed = now_tossed
	_ghost_step()


## The held part's snap preview, computed on the mirrored rocket and layout
## exactly like hall_grip.carry_step does in Solo. The host still decides on release.
func _ghost_step() -> void:
	var body: Node3D = parts.get(holding) if holding >= 0 else null
	if not is_instance_valid(body) or hall.console_open:
		snap = {}
		if ghosting:
			ghosting = false
			hall.ghost.visible = false
		return
	ghosting = true
	var what: String = Workshop.CATALOG[body.get_meta("id")].title
	var helpers := 0
	for peer in avatars:
		if avatars[peer].grip.body == body:
			helpers += 1
	var together := "   carrying together" if helpers else ""
	hall.ghost.visible = false
	if my_grip.toss_t > 0:
		snap = {}
		hall.target_label.text = "Catch!" if my_grip.toss_caught else "Heads up!"
		return
	snap = hall.assembly.best_snap(body)
	var text := ""
	if not snap.is_empty():
		hall.assembly.show_ghost(String(body.get_meta("id")), snap)
		text = "%s   release to %s" % [what, "hook it" if snap.has("hook") else "attach"]
		if snap.has("offset"):
			text = "%s   %03d°    %+.2f m from tank centre    Release to attach" % [what, roundi(snap.turn * 90), snap.offset]
	elif hall.snap_blocked != "":
		text = "%s   %s" % [what, hall.snap_blocked]
	elif not hall.hanging:
		text = "%s   %s" % [what, "bring it under the crane hook" if body.get_meta("id") in RocketStack.COCKPITS else "hook a capsule first"]
	else:
		text = "%s   bring it close to a free socket   R turn / T lay over / wheel distance" % what
	hall.target_label.text = text + together


func _all_grips() -> Array:
	var list := [my_grip]
	for peer in avatars:
		list.append(avatars[peer].grip)
	return list


func _send_input() -> void:
	var player := hall.player
	var free := player.active and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not waiting()
	var dir := player.direction() if free or player.forced_move != Vector2.ZERO else Vector2.ZERO
	var run := free and Input.is_physical_key_pressed(KEY_SHIFT)
	var jump := free and Input.is_physical_key_pressed(KEY_SPACE)
	var lift := 0.0
	if free:
		lift = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	Session.send(Session.rpc_id.bind(1, "hall_input", dir, run, jump, player.rotation.y, player.look_x, lift), 40)


## Client input that the host must decide. Returns true when consumed.
func client_event(event: InputEvent) -> bool:
	if not Session.is_client():
		return false
	if waiting():
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_E:
				if hall.console_open:
					return false
				if hall.orders.nearby() or hall.contracts.nearby():
					# Parts terminal works for guests: the menu is local, orders go to the host.
					if holding >= 0:
						send_act("release", [])
					return false
				if hall.console_panel.near_console():
					hall.show_notice("Only %s can use the assembly console in online play" % Session.player_name(1), SetDressing.WARNING)
					return true
				return false
			KEY_N:
				hall.show_notice("Only %s can change the rocket's legs" % Session.player_name(1), SetDressing.WARNING)
				return true
			KEY_R, KEY_T:
				if holding >= 0:
					send_act("flip" if event.keycode == KEY_T else "turn", [])
				return true
	if event is InputEventMouseButton and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					grab_aimed()
				else:
					if holding >= 0 and snap.is_empty() and hall.snap_blocked != "":
						hall.show_notice(hall.snap_blocked, SetDressing.WARNING)
					send_act("release", [])
				return true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed and holding >= 0:
					send_act("wheel", [1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1])
				return true
	return false


func grab_aimed() -> bool:
	var hit: Dictionary = hall.player.ray(hall.FREE_LAYER | hall.GANTRY_LAYER, hall.REACH + 2.0)
	if not hit.is_empty() and hit.collider == hall.gantry:
		send_act("tow", [hall.gantry.to_local(hit.position)])
		return true
	if hit.is_empty() or not hit.collider.has_meta("net"):
		return false
	var body: Node3D = hit.collider
	send_act("grab", [body.get_meta("net"), body.to_local(hit.position)])
	return true


func send_act(kind: String, args: Array) -> void:
	Session.to_host(self, "act", [kind, args], 32)
