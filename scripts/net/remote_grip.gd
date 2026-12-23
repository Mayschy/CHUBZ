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
