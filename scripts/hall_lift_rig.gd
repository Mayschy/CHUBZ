extends Node3D
## The visible scissor lift: puts the pieces of tools/build_lift.py together and
## poses them for a deck height. No collisions here (scripts/hall_gantry.gd).
##
## Sixteen stages of crossed arms. When folded they do not lie on top of each
## other but side by side: each stage has its own lane, LANES in turn, so stages
## of the same lane are eight apart and the whole pile is .36 m high.

const STAGES := 16
const ARM := 3.2
const DEPTH := .12                # of an arm
const PIN_LOW := .16              # lowest pins above the floor
const PIN_TOP := .17              # highest pins below the deck surface
const LANES := [0,2,4,6,7,5,3,1]
const LANE_OUT := 1.33
const LANE_STEP := .125
const PLANE := .031               # the two crossed arms run beside each other
const LIFTED := Vector3(0,-1,0)   # pieces are modelled 1 m above their origin
const CYL_FOOT := Vector2(-1.3,.17)
const CYL_AT := .8                # where the rods hold the lowest arm, 0..1 of its length
const CASTORS := [Vector3(-1.25,0,1.72),Vector3(1.25,0,1.72),Vector3(-1.25,0,-1.72),Vector3(1.25,0,-1.72)]
const LEGS := [Vector3(-1.98,.27,1.6),Vector3(1.75,.27,1.6),Vector3(-1.98,.27,-1.6),Vector3(1.75,.27,-1.6)]
const LEG_OUT := .75
const FOLDED := deg_to_rad(-84)

var model: SiteModel
var pieces: Dictionary = {}
var arms: MultiMesh
var tubes: MultiMesh
var rollers: MultiMesh
var top := Node3D.new()
var bridge: Node3D
var gates: Array[Node3D] = []     # front pair, side pair
var step: Node3D
var barrels: Array[Node3D] = []
var rods: Array[Node3D] = []
var forks: Array[Node3D] = []
var wheels: Array[Node3D] = []
var legs: Array[Node3D] = []
var feet: Array[Node3D] = []
var buttons: Array[Node3D] = []
var beacon: StandardMaterial3D
var glow := OmniLight3D.new()
var deck: float = 0.0
var bend := Vector2.ZERO          # how far the deck sways from the chassis, x and z


func _ready() -> void:
	model = SiteModel.new().build("lift",Color("#5b646b"))
	add_child(model)
	model.solid.queue_free()
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		pieces[String(mesh.name)] = mesh
	for name in pieces:
		if name != "Chassis":
			pieces[name].get_parent().remove_child(pieces[name])
	arms = _many("Arm",STAGES*4)
	tubes = _many("Tube",STAGES*3+2)
	rollers = _many("Roller",8)
	add_child(top)
	_put("Deck",top)
	bridge = _put("Bridge",top)
	for i in 4:
		gates.append(_put("Gate",top))
		gates[i].rotation.y = PI/2 if i<2 else 0.0
	step = _put("Step",self)
	for i in 2:
		barrels.append(_put("Barrel",self))
		rods.append(_put("Rod",self))
	for i in 4:
		forks.append(_put("Fork",self))
		forks[i].position = CASTORS[i]
		wheels.append(_put("Wheel",forks[i]))
		wheels[i].position = Vector3(-.07,.17,0)
		legs.append(_put("Outrigger",self))
		legs[i].rotation.y = 0.0 if LEGS[i].z>0 else PI
		feet.append(_put("Foot",legs[i]))
	for i in 2:
		buttons.append(_put(["ButtonUp","ButtonDown"][i],self))
		buttons[i].transform = Transform3D(Basis(Vector3.BACK,deg_to_rad(28)),Vector3(-2.06,1.13,-.98))
	_put("Beacon",self).position = Vector3(-2.02,.55,-1.42)
	_put("Beacon",top).position = Vector3(-1.65,1.13,-1.45)
	for row in model.glows:
		beacon = row[0]
	beacon.emission_energy_multiplier = .1
	glow.light_color = Color("#ff9a3a")
	glow.omni_range = 5.0
	glow.position = Vector3(-1.65,1.5,-1.45)
	glow.visible = false
	top.add_child(glow)
	for piece in pieces.values():
		if not piece.get_parent():
			piece.free()               # drawn by a MultiMesh or by its copies
	pieces.clear()


func _put(piece: String,parent: Node) -> Node3D:
	var holder := Node3D.new()
	var mesh := pieces[piece].duplicate() as MeshInstance3D
	mesh.position = LIFTED
	holder.add_child(mesh)
	parent.add_child(holder)
	return holder


func _many(piece: String,count: int) -> MultiMesh:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = pieces[piece].mesh
	multi.instance_count = count
	var view := MultiMeshInstance3D.new()
	view.name = piece+"s"
	view.multimesh = multi
	view.material_override = pieces[piece].get_surface_override_material(0)
	view.custom_aabb = AABB(Vector3(-2,-1,-2),Vector3(4,39,4))
	add_child(view)
	return multi


## Height one stage gains at a deck height.
static func rise(height: float) -> float:
	return (height-PIN_LOW-PIN_TOP)/STAGES


## Half the distance between the two pins of a level.
static func spread(height: float) -> float:
	var up := rise(height)
	return sqrt(ARM*ARM-up*up)/2


static func lane(stage: int) -> float:
	return LANE_OUT-LANES[stage%LANES.size()]*LANE_STEP


## Pin of a level (0 at the chassis .. STAGES under the deck), end -1 or +1.
func joint(level: int,end: int) -> Vector3:
	var t := float(level)/STAGES
	var lean := bend*t*t*(3.0-t)*.5       # a mast bends least at its foot
	return Vector3(end*spread(deck)+lean.x,PIN_LOW+rise(deck)*level,lean.y)


static func along(a: Vector3,b: Vector3) -> Basis:
	var x := (b-a).normalized()
	var y := Vector3.BACK.cross(x).normalized()
	return Basis(x,y,x.cross(y))


func pose(height: float,sway: Vector2) -> void:
	deck = height
	bend = sway
	top.position = Vector3(bend.x,deck,bend.y)
	var n := 0
	for i in STAGES:
		for way in [1,-1]:
			var arm := arm_pose(i,way)
			for side in [-1,1]:
				arms.set_instance_transform(n,arm.translated(Vector3(0,0,side*(lane(i)-way*PLANE))))
				n += 1
	n = 0
	for level in STAGES+1:
		var wide := maxf(lane(mini(level,STAGES-1)),lane(maxi(level-1,0)))+PLANE
		for end in [-1,1]:
			_tube(n,joint(level,end),wide)
			n += 1
		if level<STAGES:
			_tube(n,(joint(level,-1)+joint(level+1,1))/2,lane(level)+PLANE)
			n += 1
	for i in 8:
		var level := STAGES if i>=4 else 0
		var at := joint(level,1 if i%2 else -1)
		at.z += (lane(STAGES-1 if level else 0)+.105)*(1 if i%4>=2 else -1)
		rollers.set_instance_transform(i,Transform3D(Basis(),at+LIFTED))
	var grab := joint(0,-1).lerp(joint(1,1),CYL_AT)
	for i in 2:
		var z := .5*i-.25
		var foot := Vector3(CYL_FOOT.x,CYL_FOOT.y,z)
		var head := Vector3(grab.x,grab.y,z)
		barrels[i].transform = Transform3D(along(foot,head),foot)
		rods[i].transform = Transform3D(along(foot,head),head)


## The arm of a stage that climbs towards +x (way 1) or -x (way -1), as drawn, before it moves to its lane.
func arm_pose(stage: int,way: int) -> Transform3D:
	var a := joint(stage,-way)
	var b := joint(stage+1,way)
	var turn := along(a,b)
	return Transform3D(turn,(a+b)/2+turn*LIFTED)


func _tube(n: int,at: Vector3,half: float) -> void:
	tubes.set_instance_transform(n,Transform3D(Basis.from_scale(Vector3(1,1,half*2)),at+LIFTED))


## Bridge metres out, gates 0 shut .. 1 open, step 0 out .. 1 folded up.
func fittings(out: float,front: float,side: float,fold: float) -> void:
	bridge.position = Vector3(1.64+out,-.07,0)
	for i in 4:
		var q := i%2*2-1
		if i<2:
			gates[i].position = Vector3(1.585,0,q*(.37+.74*front))
		else:
			gates[i].position = Vector3(q*(.37+.80*side),0,1.385)
	var hinge := Vector3(0,.33,1.56)
	step.transform = Transform3D(Basis(Vector3.RIGHT,FOLDED*fold),hinge)*Transform3D(Basis(),Vector3(0,-hinge.y,0))


## 0 tucked in .. 1 standing on the pads.
func outriggers(t: float) -> void:
	var slide := smoothstep(0.0,.6,t)
	var down := smoothstep(.6,1.0,t)
	for i in 4:
		var side := signf(LEGS[i].z)
		legs[i].position = LEGS[i]+Vector3(0,0,side*slide*LEG_OUT)
		feet[i].position = Vector3(0,lerpf(-.10,-LEGS[i].y,down),.09)


## Castors swing behind the way they roll; `flow` is the floor speed at each one.
func roll(flow: Array,dt: float) -> void:
	for i in 4:
		var v: Vector3 = flow[i]
		var speed := Vector2(v.x,v.z).length()
		if speed<.04:
			continue
		forks[i].rotation.y = lerp_angle(forks[i].rotation.y,atan2(-v.z,v.x),1-exp(-minf(speed,3.0)*4*dt))
		wheels[i].rotation.z -= speed*dt/.17


func press(way: int,dt: float) -> void:
	for i in 2:
		var goal := .045 if way==1-2*i else .056
		var at: Vector3 = buttons[i].basis.inverse()*(buttons[i].position-Vector3(-2.06,1.13,-.98))
		at = Vector3(-.03,move_toward(at.y,goal,dt*.1),-.09+.18*i)
		buttons[i].position = Vector3(-2.06,1.13,-.98)+buttons[i].basis*at


func flash(power: float) -> void:
	beacon.emission_energy_multiplier = .1+power*4.5
	glow.visible = power>.02
	glow.light_energy = power*2.2
