extends RefCounted
## Host: parts in the hands of remote Chubz. Every holder pulls toward their own
## hands and may toss the part (R / T); the local player's grip joins in.

const RemoteGrip := preload("res://scripts/net/remote_grip.gd")

var hall: HallSession
var net: Node                    # HallNet: avatars by peer
var holds: Dictionary = {}       # peer -> {body, contacts, centre, distance, yaw, toss, ...}


## `peer` takes `part` at the global `point` it aimed at.
func grab(peer: int, part: RigidBody3D, point: Vector3) -> void:
	var body: CharacterBody3D = net.avatars[peer]
	release(peer)
	var contacts: Array = hall.grip.surface_contacts(part, point, body.camera)
	holds[peer] = {"body": part, "contacts": contacts, "centre": (contacts[0] + contacts[1]) * .5,
		"distance": clampf(body.camera.global_position.distance_to(point), 1.15, hall.REACH + 3.0),
		"yaw": part.rotation.y - body.rotation.y, "toss": 0.0, "flip": false, "caught": false, "pending": 0}
	part.collision_mask = hall.FLOOR_LAYER | hall.FREE_LAYER | hall.ATTACHED_LAYER | hall.GANTRY_LAYER | hall.RAIL_LAYER | 8
	body.grip.body = part
	body.grip.contacts = holds[peer].contacts


## Everyone holding the same part pulls it toward their own hands. With two
## holders a heavy part behaves as if it weighed half as much.
func step(dt: float) -> void:
	for peer in holds.keys():
		if holds[peer].toss > 0 and is_instance_valid(holds[peer].body):
			_toss_step(peer, dt)
	var groups := {}
	for peer in holds.keys():
		var hold: Dictionary = holds[peer]
		if not is_instance_valid(hold.body) or hold.body.get_parent() != hall.free_parts:
			release(peer)
			continue
		if not groups.has(hold.body):
			groups[hold.body] = []
		groups[hold.body].append(peer)
	for body: RigidBody3D in groups:
		var pullers: Array = []
		for peer in groups[body]:
			var hold: Dictionary = holds[peer]
			var centre: Vector3 = hold.centre if hold.toss > 0 else (hold.contacts[0] + hold.contacts[1]) * .5
			pullers.append([net.avatars[peer].camera, centre, hold.distance])
		if hall.carried == body:
			pullers.append([hall.player.camera, (hall.contacts[0] + hall.contacts[1]) * .5, hall.carry_distance])
		var share := body.mass / pullers.size()
		var effort := clampf(sqrt(share / 1500.0), 0, 1)
		var rate := lerpf(23, 13, effort)
		var part: RocketPart = Workshop.CATALOG[body.get_meta("id")]
		var wish := Vector3.ZERO
		for puller in pullers:
			var camera: Camera3D = puller[0]
			var target: Vector3 = camera.global_position - camera.global_basis.z * puller[2] - camera.global_basis.y * .38
			target -= body.global_basis * puller[1]
			target.y = maxf(target.y, part.height * hall.K / 2 + .12)
			wish += HallSession.pull_velocity(target - body.global_position, share)
		wish /= pullers.size()
		body.gravity_scale = 0.0
		body.linear_velocity = body.linear_velocity.lerp(wish, 1 - exp(-rate * dt))
		if hall.carried != body:
			var first: Dictionary = holds[groups[body][0]]
			var yaw := wrapf(net.avatars[groups[body][0]].rotation.y + first.yaw - body.rotation.y, -PI, PI)
			body.angular_velocity = Vector3.UP * lerpf(body.angular_velocity.y, clampf(yaw * 10, -6, 6), 1 - exp(-rate * dt))


## R/T for a client's part: the same toss as hall_grip.start_toss. One toss per
## part at a time; a second press while in the air queues the next turn.
func start_toss(peer: int, flip: bool) -> void:
	var hold: Dictionary = holds[peer]
	if hold.toss > 0:
		hold.pending = 2 if flip else 1
		return
	if hall.carried == hold.body and hall.toss > 0:
		return
	for other in holds:
		if other != peer and holds[other].body == hold.body and holds[other].toss > 0:
			return
	hold.toss = .0001
	hold.flip = flip
	hold.caught = false
	hold.centre = (hold.contacts[0] + hold.contacts[1]) * .5


func _toss_step(peer: int, dt: float) -> void:
	var hold: Dictionary = holds[peer]
	var part: RigidBody3D = hold.body
	var grip: RemoteGrip = net.avatars[peer].grip
	hold.toss = minf(hold.toss + dt, hall.TOSS_TIME)
	var t: float = hold.toss / hall.TOSS_TIME
	if not hold.caught and t >= .76:
		hold.caught = true
		if hold.flip:
			part.set_meta("flipped", not part.get_meta("flipped"))
		else:
			part.set_meta("turn", fposmod(part.get_meta("turn") + 1., 4.))
			part.rotation.y += PI / 2
			hold.yaw += PI / 2
		# Regrip from this Chubz's side after the turn, so the arms never cross.
		var aim := part.global_position
		aim.y += hold.centre.y
		hold.contacts = hall.grip.surface_contacts(part, aim, net.avatars[peer].camera)
		hold.centre = (hold.contacts[0] + hold.contacts[1]) * .5
	RemoteGrip.animate(part, t, hold.flip, hold.caught)
	grip.contacts = hold.contacts
	grip.toss_t = t
	grip.toss_flip_now = hold.flip
	grip.toss_caught = hold.caught
	if t >= 1.:
		hold.toss = 0.
		grip.toss_t = 0.
		RemoteGrip.animate(part, 0., false, false)
		if hold.pending:
			var again: bool = hold.pending == 2
			hold.pending = 0
			start_toss(peer, again)


## True while somebody other than the local player still holds `body` (host).
func held(body: Node3D) -> bool:
	for peer in holds:
		if holds[peer].body == body:
			return true
	return false


func release(peer: int) -> void:
	if not holds.has(peer):
		return
	var body: RigidBody3D = holds[peer].body
	if is_instance_valid(body) and holds[peer].toss > 0:
		holds[peer].toss = hall.TOSS_TIME * .76 if not holds[peer].caught else hall.TOSS_TIME
		_toss_step(peer, hall.TOSS_TIME)
		RemoteGrip.animate(body, 0., false, false)
	holds.erase(peer)
	if net.avatars.has(peer):
		net.avatars[peer].grip.body = null
	if not is_instance_valid(body) or body.get_parent() != hall.free_parts:
		return
	if held(body) or hall.carried == body:
		return
	body.gravity_scale = 1.0
	var hit := hall.assembly.best_snap(body)
	if not hit.is_empty():
		hall.assembly.attach(body, hit)
