extends AnimatableBody3D
## What somebody on foot bumps into: carriage, boom and seat of one jump seat. It lies on a layer
## that only a walking Chubz looks at, so the rocket never feels its own chair. The solver moves
## whoever stands in the way aside with the arm, without giving him any speed.

const LAYER := 32
const BOWS := 6
const SEAT := .52                 # radius of the shell, a little less than it looks
const TALL := 1.08

var bows: Array[CollisionShape3D] = []
var strut: CollisionShape3D
var seat: CollisionShape3D
var angle := INF
var reach := 0.0


func _init() -> void:
	name = "ChairWall"
	top_level = true
	sync_to_physics = false
	collision_layer = 0
	collision_mask = 0
	_box(Vector3(.36,.9,.26)).position = Vector3(.18,-.05,0)
	for i in BOWS: bows.append(_box(Vector3.ONE*.1))
	strut = _box(Vector3.ONE*.1)
	seat = CollisionShape3D.new()
	var drum := CylinderShape3D.new()
	drum.radius = SEAT
	drum.height = TALL
	seat.shape = drum
	add_child(seat)


func _box(size: Vector3) -> CollisionShape3D:
	var node := CollisionShape3D.new()
	node.shape = BoxShape3D.new()
	node.shape.size = size
	add_child(node)
	return node


## `frame`: the track at the carriage, in the scene.
func follow(frame: Transform3D, hull: float, to: float, out: float, on: bool) -> void:
	collision_layer = LAYER if on else 0
	if not on: return
	global_transform = frame.orthonormalized()
	if absf(to-angle)<.0005 and absf(out-reach)<.0005: return
	angle = to
	reach = out
	var pivot := Vector3(-(hull+CrewChair.OFFSET),0,0)
	var r := hull+CrewChair.OFFSET+CrewChair.BOOM
	var step := to/BOWS
	for i in BOWS:
		var turn := Basis(Vector3.UP,step*(i+.5))
		bows[i].shape.size = Vector3(.13,.2,2.*r*absf(sin(step*.5))+.04)
		bows[i].transform = Transform3D(turn,pivot+turn*Vector3(r,CrewChair.BOOM_Y,0))
	var arm := Basis(Vector3.UP,to)
	strut.shape.size = Vector3(maxf(.05,out-r),.1,.1)
	strut.transform = Transform3D(arm,pivot+arm*Vector3((out+r)*.5,CrewChair.BOOM_Y,0))
	seat.transform = Transform3D(arm,pivot+arm*Vector3(out,CrewChair.SOLE_Y+CrewChair.CENTRE,0))
