extends RefCounted
## Converts between scene and planet coordinates and provides radial gravity.
## The integer origin preserves local precision as the vehicle moves.

const SPEC = preload("res://data/chubterra.tres")
static var radius: float = SPEC.get_meta("radius")
static var mu: float = SPEC.get_meta("gravity")*radius*radius
static var top: float = SPEC.get_meta("air_top")
# Integer metres, exactly representable across the entire playable sphere.
static var icy := false

static func select_body(kryos: bool) -> void:
	icy = kryos
	radius = 75000.0 if icy else SPEC.get_meta("radius")
	mu = (1.65 if icy else float(SPEC.get_meta("gravity")))*radius*radius
	top = 8500.0 if icy else SPEC.get_meta("air_top")

var origin := Vector3i.ZERO

## Keep absolute coordinates in float64 until the final scene conversion.
func planet(p: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([float(origin.x)+p.x,float(origin.y)+radius+p.y,float(origin.z)+p.z])


func local(c: PackedFloat64Array) -> Vector3:
	return Vector3(c[0]-float(origin.x),c[1]-float(origin.y)-radius,c[2]-float(origin.z))


static func tangent(c: PackedFloat64Array) -> Basis:
	var up := Vector3(c[0],c[1],c[2]).normalized()
	var east := Vector3.RIGHT-up*up.x
	if east.length()<.1:
		east = Vector3.FORWARD-up*up.z
	east = east.normalized()
	return Basis(east,up,east.cross(up))


func up(p: Vector3) -> Vector3:
	return radial(p).normalized()


func radial(p: Vector3) -> Vector3:
	return Vector3(float(origin.x)+p.x,float(origin.y)+radius+p.y,float(origin.z)+p.z)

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
