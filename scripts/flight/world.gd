extends RefCounted

const SPEC = preload("res://data/chubterra.tres")
static var radius: float = SPEC.get_meta("radius")
static var mu: float = SPEC.get_meta("gravity")*radius*radius
static var top: float = SPEC.get_meta("air_top")
# Integer metres, exactly representable across the entire playable sphere.
var origin := Vector3i.ZERO

func radial(p: Vector3) -> Vector3:
	return Vector3(origin)+Vector3.UP*radius+p

func altitude(p: Vector3) -> float:
	var x := float(origin.x)+p.x
	var y := float(origin.y)+radius+p.y
	var z := float(origin.z)+p.z
	return sqrt(x*x+y*y+z*z)-radius

func gravity(p: Vector3) -> Vector3:
	var r := radial(p)
	return -r.normalized()*(mu/maxf(1,r.length_squared()))

func shift(p: Vector3) -> Vector3:
	if p.length_squared()<512*512: return Vector3.ZERO
	var step := Vector3i(p.round())
	origin += step
	return Vector3(step)
