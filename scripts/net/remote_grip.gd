extends "res://scripts/hall_grip.gd"
## Hands of a networked Chubz: what it holds and where both gloves grip.

var body: Node3D
var contacts: Array = [Vector3.ZERO, Vector3.ZERO]


func pulling() -> bool:
	return is_instance_valid(body)


func hand_point(index: int) -> Vector3:
	return body.to_global(contacts[index])
