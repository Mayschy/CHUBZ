extends RefCounted

const ITEMS := ["Hands","Wrench","Flag","Snowball","Spyglass","Honk"]
const MOVES := ["Laugh","Sad","Joy","Angry","Wave","Salute","Thumbs up","Thumbs down","Facepalm","Push","High five","Buddy Bop"]
const FACE := [0,1,2,3,4,3,0,3,2,2,4,3]
## Gesture id of the dance. 12 and 13 are the tool swing and the throw.
const DANCE := 14
const DANCE_TIME := 15.24   # two loops of moves.gd
const STEEL := Color("9bb9cb")
const INK := Color("20374b")
const GOLD := Color("ff993b")
const ICE := Color("72f4f1")
const WHITE := Color("eefaff")

static func bit(parent: Node3D, size: Vector3, pos: Vector3, color: Color, roundness := 0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	if roundness==1:
		var s := SphereMesh.new()
		s.radius=.5
		s.height=1
		s.radial_segments=16
		s.rings=8
		m.mesh=s
	elif roundness==2:
		var c := CylinderMesh.new()
		c.height=1
		c.radial_segments=20
		m.mesh=c
	else:
		m.mesh=BoxMesh.new()
	m.position=pos
	m.scale=size
	var mat := StandardMaterial3D.new()
	mat.albedo_color=color
	mat.roughness=.38
	if color==STEEL: mat.metallic=.6
	if color==ICE:
		mat.emission_enabled=true
		mat.emission=color
	m.material_override=mat
	parent.add_child(m)
	return m

static var _meshes := {}

## A mesh of fieldkit.glb: Bench, Wrench, Spyglass or Horn (tools/build_fieldkit.py).
static func model(id: String) -> MeshInstance3D:
	if _meshes.is_empty():
		var scene: Node = load("res://assets/models/fieldkit.glb").instantiate()
		for m in scene.get_children(): _meshes[String(m.name)] = m.mesh
		scene.free()
	var node := MeshInstance3D.new()
	node.name = id
	node.mesh = _meshes[id]
	return node

static func prop(id: int, tint := GOLD) -> Node3D:
	var p := Node3D.new()
	match id:
		1: p.add_child(model("Wrench"))
		2:
			bit(p,Vector3(.04,1.6,.04),Vector3(0,.32,0),STEEL,2)
			bit(p,Vector3(.078,.078,.078),Vector3(0,1.13,0),GOLD,1)
			for i in 12:
				var panel := Node3D.new()
				panel.position=Vector3(.034+.067*i,.84,.06*sin(i*.64))
				p.add_child(panel)
				bit(panel,Vector3(.07,.46,.026),Vector3.ZERO,tint)
				bit(panel,Vector3(.07,.043,.031),Vector3(0,-.17,0),WHITE)
				if i in [3,4,7,8]: bit(panel,Vector3(.07,.105,.041),Vector3(0,.047,0),INK)
		3:
			bit(p,Vector3.ONE*.32,Vector3.ZERO,WHITE,1)
			for i in 7:
				bit(p,Vector3.ONE*.094,Vector3(.112*cos(i*2),.12*sin(i*2),.06),WHITE,1)
		4: p.add_child(model("Spyglass"))
		5: p.add_child(model("Horn"))
	return p

static func length(id: int) -> float:
	return DANCE_TIME if id==DANCE else 2.35


## Wheel sector -> gesture id.
static func move_id(sector: int) -> int:
	return DANCE if sector==11 else sector+1


static func weight(t: float, id := 0) -> float:
	var end := length(id)
	return smoothstep(0,.22,t)*(1.-smoothstep(end-.41,end,t))
