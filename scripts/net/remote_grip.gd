extends "res://scripts/hall_grip.gd"
## Hands of a networked Chubz: what it holds, where both gloves grip and the
## R/T toss, drawn exactly like the local toss in hall_grip.gd.

var body: Node3D
var contacts: Array = [Vector3.ZERO, Vector3.ZERO]
var avatar: Node3D                 # the Chubz these hands belong to
var toss_t: float = 0.0            # 0 = no toss, else 0..1 of TOSS_TIME
var toss_flip_now: bool = false
var toss_caught: bool = false
var toss_release: Array = []


func pulling() -> bool:
	return is_instance_valid(body)


func hand_point(index: int) -> Vector3:
	var point: Vector3 = body.to_global(contacts[index])
	if toss_t <= 0 or avatar == null:
		toss_release = []
		return point
	if toss_release.size() < 2:
		toss_release = [body.to_global(contacts[0]), body.to_global(contacts[1])]
	var spread := sin(PI * toss_t)
	var camera: Camera3D = avatar.camera
	var palm := camera.to_global(Vector3((1 - 2 * index) * (.34 + .31 * spread), -.38 - .23 * spread, -1.03))
	if toss_t < .5:
		return toss_release[index].lerp(palm, smoothstep(.04, .37, toss_t))
	if toss_caught:
		point.y += body.get_child(0).position.y
	return palm.lerp(point, smoothstep(.76, 1., toss_t))


## Same arc as hall_grip.toss_step: spin in the air, regrip, land in the hands.
static func animate(part: Node3D, t: float, flip: bool, caught: bool) -> void:
	var model: Node3D = part.get_child(0)
	var pitch := PI if part.get_meta("flipped", false) else 0.0
	if t <= 0:
		model.rotation = Vector3(pitch, 0, 0)
		model.position = Vector3.ZERO
		return
	if caught:
		model.rotation = Vector3(pitch, 0, 0)
	else:
		var spin := smoothstep(.16, .76, t)
		model.rotation = Vector3(pitch + PI * spin if flip else pitch, 0. if flip else PI * .5 * spin, 0.)
	model.position = Vector3(0, .76 * 4 * t * (1. - t) - .15 * sin(PI * minf(1., t / .22)), 0)
