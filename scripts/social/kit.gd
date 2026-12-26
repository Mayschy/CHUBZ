extends RefCounted

const ITEMS := ["Hands","Wrench","Flag","Snowball","Spyglass","Honk","Extinguisher","Skis"]
## What everybody carries; 0 behind the snowball is a free pocket for the bench.
const BAG := [0,1,2,3,0,0,6]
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

static var _paints := {}
static var _forms := []

## One box, ball or rod. Meshes and paints are shared, so a snowball costs no new resources.
static func bit(parent: Node3D, size: Vector3, pos: Vector3, color: Color, roundness := 0) -> MeshInstance3D:
	if _forms.is_empty():
		var ball := SphereMesh.new()
		ball.radius=.5
		ball.height=1
		ball.radial_segments=16
		ball.rings=8
		var rod := CylinderMesh.new()
		rod.height=1
		rod.radial_segments=20
		_forms=[BoxMesh.new(),ball,rod]
	if not _paints.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color=color
		mat.roughness=.38
		if color==STEEL: mat.metallic=.6
		if color==ICE:
			mat.emission_enabled=true
			mat.emission=color
		_paints[color]=mat
	var m := MeshInstance3D.new()
	m.mesh=_forms[roundness]
	m.position=pos
	m.scale=size
	m.material_override=_paints[color]
	parent.add_child(m)
	return m

static var _meshes := {}

## A mesh of fieldkit.glb: Bench, Wrench, Spyglass or Horn (tools/build_fieldkit.py).
static func model(id: String) -> MeshInstance3D:
	if id=="Extinguisher" and not _meshes.has(id):
		var bottle: Node = load("res://assets/models/extinguisher.glb").instantiate()
		_meshes[id] = bottle.find_children("*","MeshInstance3D",true,false)[0].mesh
		bottle.free()
	if not _meshes.has("Wrench"):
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
		6: p.add_child(model("Extinguisher"))
		7: p.add_child(load("res://scripts/social/skis.gd").pair())
	return p

static func length(id: int) -> float:
	return DANCE_TIME if id==DANCE else 2.35


## Wheel sector -> gesture id.
static func move_id(sector: int) -> int:
	return DANCE if sector==11 else sector+1


static func weight(t: float, id := 0) -> float:
	var end := length(id)
	return smoothstep(0,.22,t)*(1.-smoothstep(end-.41,end,t))
