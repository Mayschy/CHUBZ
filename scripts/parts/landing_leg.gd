extends RefCounted
## Each mesh rotates at its own bearing. Positions are in rocket metres.
const HIP := Vector3(-.14,.35,0)
const THIGH := .68
const SHIN := .54
const TRAVEL := 1.31

const SECONDS := 1.35
const ABSORB := 1.0
const BEAMS := [Vector2(.112,.132),Vector2(.112,.132)]   # collision section of both links
const PLATE := Vector3(.32,.08,.36)

static func joints(t: float) -> Array:
	var sweep := smoothstep(0,.66,t)
	var unfold := smoothstep(.16,.88,t)
	var reach := smoothstep(.62,1.,t)
	var thigh := lerpf(.10,.82,sweep)
	var shin := lerpf(2.75,.35,unfold)
	var knee := HIP+Vector3.DOWN.rotated(Vector3.BACK,thigh)*THIGH
	var axis := Vector3.DOWN.rotated(Vector3.BACK,shin)
	var ankle := knee+axis*(SHIN+TRAVEL*reach)
	return [thigh,shin,knee,ankle,lerpf(PI/2,0.,smoothstep(.47,.95,t))]

static func sole(t: float) -> Vector3:
	var j := joints(t)
	return j[3]+Vector3.DOWN.rotated(Vector3.BACK,j[4])*.10

static func low(t: float) -> Vector3:
	return sole(t)

static func pose(model: Node3D,t: float) -> void:
	var j := joints(t)
	var base: Vector3 = j[2]+Vector3.DOWN.rotated(Vector3.BACK,j[1])*SHIN
	for spec in [["Thigh",HIP,j[0]],["Shin",j[2],j[1]],
			["SlideA",base.lerp(j[3],.25),j[1]],["SlideB",base.lerp(j[3],.5),j[1]],
			["SlideC",base.lerp(j[3],.75),j[1]],["Ram",j[3],j[1]],["Pad",j[3],j[4]]]:
		var piece: Node3D = model.get_node(spec[0])
		piece.transform = Transform3D(Basis(Vector3.BACK,spec[2]),spec[1])
