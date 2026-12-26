class_name Garage
extends Node3D
## The working side of a G-12 Vehicle Bay (hardware.gd hangs one on every such part): the door,
## the two arms, and the deck that goes down to the ground on four cables. `t` runs from 0 (shut)
## to 1 (deck on the ground); who moves it is up to puffins.gd in flight and puffin_shop.gd in
## the hall. What stands inside is the row's one cargo cell ("puffin").

const DOOR := .22                     # t at which the door is open
const OUT := .52                      # t at which the deck hangs outside
const REACH := 3.0                    # m the deck comes out
const REST := -.86                    # height of the deck in the part
const LENGTH := 2.5
const WIDTH := 1.44
const SECONDS := 5.0

var row: Dictionary
var t := 0.0
var want := false
var depth := 1.3                      # m from the rest height to the ground
var lean := Basis()                   # of the ground under it
var nodes := {}
var home := {}
var cables: Array = []
var load_model: Node3D
var solid: AnimatableBody3D
var pull := Transform3D()             # where the winch found the Puffin, and how much is left
var left := 0.0


func _ready() -> void:
	name = "Garage"
	add_to_group("chubz_garage")
	var model := get_parent() as Node3D
	for tag in ["Door","Deck","ArmL","ArmR","ArmL2","ArmR2","Hook0","Hook1","Hook2","Hook3"]:
		var node := model.find_child(tag,true,false) as Node3D
		if not node: continue
		nodes[tag] = node
		home[tag] = node.transform
	var steel := preload("res://scripts/props.gd").paint(Color("#2b3033"),.5,.7)
	for i in 4:
		var rope := MeshInstance3D.new()
		var pipe := CylinderMesh.new()
		pipe.top_radius = .012
		pipe.bottom_radius = .012
		pipe.height = 1.0
		pipe.radial_segments = 6
		rope.mesh = pipe
		rope.material_override = steel
		rope.visible = false
		add_child(rope)
		cables.append(rope)
	pose.call_deferred()


func uid() -> int:
	return int(row.get("uid",-1))


func loaded() -> bool:
	return Cargo.contents(row)[0]=="puffin"


func up_to(dt: float) -> bool:
	var before := t
	if left>0.0:
		left = maxf(0.0,left-dt*1.6)
		pose()
		return true
	t = move_toward(t,float(want),dt/SECONDS*(1.0 if t<OUT else 1.0/maxf(1.0,depth/4.0)))
	if t!=before or load_model==null and loaded() or load_model!=null and not loaded(): pose()
	return t!=before


func down() -> bool:
	return t>=1.0


## A Puffin parked beside the middle slides onto it instead of jumping.
func winch(from: Transform3D) -> void:
	pull = from
	left = 1.0


## Middle of the deck's top, in this node's frame.
func deck() -> Transform3D:
	var out := smoothstep(DOOR,OUT,t)
	var low := smoothstep(OUT,1.0,t)
	return Transform3D(Basis().slerp(lean,low),Vector3(0,REST-depth*low,REACH*out))


## Where the deck will stand on the ground.
func landing() -> Vector3:
	return to_global(Vector3(0,REST-depth,REACH))


func pose() -> void:
	var at := deck()
	if nodes.has("Door"): nodes.Door.transform = home.Door*Transform3D(Basis(Vector3.RIGHT,deg_to_rad(-100.0)*smoothstep(0.0,DOOR,t)),Vector3.ZERO)
	var out := smoothstep(DOOR,OUT,t)
	for tag in ["ArmL","ArmR"]:
		if nodes.has(tag): nodes[tag].transform = home[tag].translated(Vector3(0,0,REACH*(.55 if nodes.has(tag+"2") else 1.0)*out))
		if nodes.has(tag+"2"): nodes[tag+"2"].transform = home[tag+"2"].translated(Vector3(0,0,REACH*.45*out)) if nodes[tag+"2"].get_parent()==nodes[tag] else home[tag+"2"].translated(Vector3(0,0,REACH*out))
	if nodes.has("Deck"): nodes.Deck.transform = at
	if loaded() and not load_model:
		load_model = load("res://assets/models/puffin.glb").instantiate()
		var skirt := load_model.find_child("Skirt",true,false) as Node3D
		if skirt: skirt.scale.y = .62
		get_parent().add_child(load_model)
	elif not loaded() and load_model:
		load_model.queue_free()
		load_model = null
	if load_model:
		load_model.transform = at*Transform3D(Basis(Vector3.UP,PI),Vector3(0,.01,0))
		if left>0.0:
			var there: Transform3D = get_parent().global_transform.affine_inverse()*pull
			load_model.transform = load_model.transform.interpolate_with(there.orthonormalized(),smoothstep(0.0,1.0,left))
	for i in 4:
		var hook: Node3D = nodes.get("Hook%d" % i)
		cables[i].visible = hook!=null and t>OUT*.9
		if not cables[i].visible: continue
		var a := to_local(hook.global_position)
		var b := at*Vector3(signf(a.x)*WIDTH*.46,.08,(1.0 if a.z>REACH else -1.0)*LENGTH*.46)
		cables[i].position = (a+b)*.5
		var way := b-a
		cables[i].basis = Basis(Quaternion(Vector3.UP,way.normalized())) if way.length()>.01 else Basis()
		cables[i].scale = Vector3(1,maxf(way.length(),.01),1)
	if solid: solid.transform = at


## Flight: Chubz and Puffins stand on it.
func harden() -> void:
	if solid: return
	solid = AnimatableBody3D.new()
	solid.sync_to_physics = false
	solid.collision_mask = 0
	solid.collision_layer = 0
	var box := BoxShape3D.new()
	box.size = Vector3(WIDTH,.08,LENGTH)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position.y = -.04
	solid.add_child(shape)
	get_parent().add_child(solid)
	solid.transform = deck()
