extends RefCounted
## K-9: a telescoping strut on a hip bearing, braced by two side struts that
## unfold and lock straight. Same interface as landing_leg.gd. Positions are in
## rocket metres; the folded numbers match tools/build_gear.py.
const HIP := Vector3(-.04,1.05,0)
const FOOT := 1.91              # ankle, down the strut when folded
const KNEE := 1.745             # collar of the side struts
const FIRST := 1.68
const BRACKET := Vector3(-.20,-.75,.50)
const LUG := .20
const SWEEP := .48869           # 28 degrees
const STROKE := 3.164
const SOLE := .32
const PAD := .44

const SECONDS := 1.5
const ABSORB := .62             # share of a contact speed that reaches the hull
const BEAMS := [Vector2(.34,.34),Vector2(.24,.24)]
const PLATE := Vector3(.72,.10,.72)

static var _strut := 0.0


static func joints(t: float) -> Array:
	var sweep := SWEEP*smoothstep(0,.62,t)
	var stroke := STROKE*smoothstep(.22,1.,t)
	var axis := Vector3.DOWN.rotated(Vector3.BACK,sweep)
	return [sweep,sweep,HIP+axis*(KNEE+stroke*2/3),HIP+axis*(FOOT+stroke),PI/2*(1.-smoothstep(.30,.86,t))]


static func sole(t: float) -> Vector3:
	var j := joints(t)
	return j[3]+Vector3.DOWN.rotated(Vector3.BACK,j[4])*SOLE


## Lowest point of the pad: its rim while it is still turning.
static func low(t: float) -> Vector3:
	return sole(t)+Vector3.DOWN*PAD*sin(joints(t)[4])


static func pose(model: Node3D,t: float) -> void:
	var j := joints(t)
	var turn := Basis(Vector3.BACK,j[0])
	var axis := -turn.y
	var ankle: Vector3 = j[3]
	var out := HIP.distance_to(ankle)-FOOT
	for item in [["Barrel",HIP],["First",HIP+axis*(FIRST+out/3)],["Second",j[2]],["Ram",ankle]]:
		model.get_node(item[0]).transform = Transform3D(turn,item[1])
	model.get_node("Pad").transform = Transform3D(Basis(Vector3.BACK,j[4]),ankle)
	if _strut==0:
		_strut = _brace(joints(1.)[2],1.)[0].distance_to(_brace(joints(1.)[2],1.)[1])*.5*1.004
	for side in [-1.,1.]:
		var ends := _brace(j[2],side)
		var a: Vector3 = ends[0]
		var b: Vector3 = ends[1]
		var d := b-a
		var pole := Vector3.UP
		pole = (pole-d*pole.dot(d)/d.length_squared()).normalized()
		var elbow := (a+b)*.5+pole*sqrt(maxf(0,_strut*_strut-d.length_squared()*.25))
		var hinge := pole.cross(d).normalized()
		var id := "StrutR" if side>0 else "StrutL"
		_link(model.get_node(id+"A"),a,elbow,hinge)
		_link(model.get_node(id+"B"),b,elbow,hinge)


static func _brace(knee: Vector3,side: float) -> Array:
	return [Vector3(BRACKET.x,BRACKET.y,BRACKET.z*side),knee+Vector3.BACK*LUG*side]


static func _link(piece: Node3D,at: Vector3,to: Vector3,hinge: Vector3) -> void:
	var up := (at-to).normalized()
	piece.transform = Transform3D(Basis(up.cross(hinge),up,hinge),at)
