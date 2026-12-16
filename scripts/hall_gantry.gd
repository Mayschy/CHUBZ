extends RigidBody3D
## Mobile boarding stair on wheels ("trap"). Chubz can tow it (LMB on it),
## walk up the stair and change the deck height (Q / E while standing on it).
## Local +x points from the stair foot to the deck.

const FOOT := -7.25
const DECK_START := 4.25
const DECK_END := 7.25
const WIDTH := 3.0
const MIN_H := 2.0
const MAX_H := 11.0
const LAYER := 32

var height := 4.0
var ramp := CollisionShape3D.new()
var deck := CollisionShape3D.new()
var front := CollisionShape3D.new()
var front_mesh := MeshInstance3D.new()
var plate := MeshInstance3D.new()
var stringers: Array[MeshInstance3D] = []
var rails: Array[CollisionShape3D] = []
var steps := MultiMeshInstance3D.new()
var rail_meshes: Array[MeshInstance3D] = []
var deck_mesh := MeshInstance3D.new()
var posts: Array[MeshInstance3D] = []
var amber := StandardMaterial3D.new()
var steel := StandardMaterial3D.new()
var navy := StandardMaterial3D.new()
var rubber := StandardMaterial3D.new()


func _ready() -> void:
	set_meta("gantry",true)
	collision_layer = LAYER
	collision_mask = 1 | 2 | 4 | LAYER
	mass = 400.0
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	linear_damp = 3.0
	angular_damp = 8.0
	can_sleep = true
	var grip := PhysicsMaterial.new()
	grip.friction = .35
	physics_material_override = grip
	amber.albedo_color = Color("#ffad38")
	amber.roughness = .45
	amber.metallic = .25
	steel.albedo_color = Color("#3c4d58")
	steel.metallic = .6
	steel.roughness = .4
	navy.albedo_color = Color("#23384a")
	navy.metallic = .35
	navy.roughness = .5
	rubber.albedo_color = Color("#151d24")
	rubber.roughness = .9
	# chassis (only under the deck end, the stair foot rests on the floor)
	var chassis := CollisionShape3D.new()
	var chassis_box := BoxShape3D.new()
	chassis_box.size = Vector3(DECK_END + 3.0,.6,WIDTH)
	chassis.shape = chassis_box
	chassis.position = Vector3((DECK_END - 3.0) / 2,.3,0)
	add_child(chassis)
	add_box(Vector3((DECK_END - 3.0) / 2,.45,0),Vector3(DECK_END + 3.0,.3,WIDTH - .2),navy)
	add_box(Vector3((DECK_END - 3.0) / 2,.62,0),Vector3(DECK_END + 3.1,.05,WIDTH - .1),amber)
	for x in [-2.4,DECK_END - .6]:
		for z in [-1.25,1.25]:
			var wheel := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = .3
			cyl.bottom_radius = .3
			cyl.height = .22
			wheel.mesh = cyl
			wheel.rotation.x = PI / 2
			wheel.position = Vector3(x,.3,z * 1.08)
			wheel.material_override = rubber
			add_child(wheel)
	# tow bar at the foot
	add_box(Vector3(FOOT + .5,.9,WIDTH / 2 + .35),Vector3(1.4,.08,.08),amber)
	add_box(Vector3(FOOT + .5,.6,WIDTH / 2 + .18),Vector3(.08,.6,.4),steel)
	# moving parts
	plate.mesh = BoxMesh.new()
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("#2b353c")
	dark.metallic = .6
	dark.roughness = .5
	plate.material_override = dark
	add_child(plate)
	for i in 2:
		var beam := MeshInstance3D.new()
		beam.mesh = BoxMesh.new()
		beam.material_override = navy
		add_child(beam)
		stringers.append(beam)
	front_mesh.mesh = BoxMesh.new()
	front_mesh.material_override = amber
	add_child(front_mesh)
	for shape in [ramp,deck,front]:
		shape.shape = BoxShape3D.new()
		add_child(shape)
	for i in 4:
		var rail := CollisionShape3D.new()
		rail.shape = BoxShape3D.new()
		add_child(rail)
		rails.append(rail)
		var mesh := MeshInstance3D.new()
		mesh.mesh = BoxMesh.new()
		mesh.material_override = amber
		add_child(mesh)
		rail_meshes.append(mesh)
	var step_mesh := BoxMesh.new()
	step_mesh.size = Vector3(.3,.06,WIDTH - .3)
	step_mesh.material = steel
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = step_mesh
	multi.instance_count = 80
	steps.multimesh = multi
	add_child(steps)
	deck_mesh.mesh = BoxMesh.new()
	deck_mesh.material_override = steel
	add_child(deck_mesh)
	for i in 4:
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = .09
		cyl.bottom_radius = .13
		cyl.height = 1.0
		post.mesh = cyl
		post.material_override = navy
		add_child(post)
		posts.append(post)
	var sign := Label3D.new()
	sign.text = "MOBILE STAIR\nQ / E height"
	sign.font_size = 48
	sign.pixel_size = .01
	sign.position = Vector3(FOOT - .2,1.4,0)
	sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sign.position = Vector3(FOOT + .5,1.6,WIDTH / 2 + .4)
	add_child(sign)
	set_height(height)


func add_box(pos: Vector3,size: Vector3,mat: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = pos
	mesh.material_override = mat
	add_child(mesh)
	return mesh


## Places a box whose top face runs from a to b (both at the box centre line).
static func slab(shape: CollisionShape3D,a: Vector3,b: Vector3,width: float,thick: float) -> void:
	var dir := (b - a).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < .999 else Vector3.RIGHT
	var side := dir.cross(up).normalized()
	up = side.cross(dir).normalized()
	(shape.shape as BoxShape3D).size = Vector3((b - a).length(),thick,width)
	shape.transform = Transform3D(Basis(dir,up,side),(a + b) / 2 - up * thick / 2)


func set_height(value: float) -> void:
	height = clampf(value,MIN_H,MAX_H)
	var foot := Vector3(FOOT,.07,0)
	var top := Vector3(DECK_START,height,0)
	slab(ramp,foot,top,WIDTH,.06)
	slab(deck,top,Vector3(DECK_END,height,0),WIDTH,.3)
	var lift := Vector3(0,1.1,0)
	var index := 0
	for z in [-WIDTH / 2,WIDTH / 2]:
		var offset := Vector3(0,0,z)
		for pair in [[foot,top],[top,Vector3(DECK_END - .2,height,0)]]:
			slab(rails[index],pair[0] + offset + lift,pair[1] + offset + lift,.08,1.1)
			var mesh := rail_meshes[index]
			(mesh.mesh as BoxMesh).size = Vector3((pair[1] - pair[0]).length(),.08,.08)
			mesh.transform = Transform3D(rails[index].transform.basis,rails[index].transform.origin + rails[index].transform.basis.y * .55)
			index += 1
	slab(front,Vector3(DECK_END - .05,height + 1.1,-WIDTH / 2),Vector3(DECK_END - .05,height + 1.1,WIDTH / 2),.08,1.1)
	(front_mesh.mesh as BoxMesh).size = Vector3(.08,.08,WIDTH)
	front_mesh.position = Vector3(DECK_END - .05,height + 1.1,0)
	(plate.mesh as BoxMesh).size = Vector3((top - foot).length(),.05,WIDTH - .2)
	plate.transform = Transform3D(ramp.transform.basis,ramp.transform.origin)
	for k in 2:
		var z: float = (k * 2 - 1) * (WIDTH / 2 - .05)
		(stringers[k].mesh as BoxMesh).size = Vector3((top - foot).length(),.36,.1)
		stringers[k].transform = Transform3D(ramp.transform.basis,ramp.transform.origin + ramp.transform.basis.z * z + ramp.transform.basis.y * .02)
	# steps
	var run := top - foot
	var count := mini(int(height / .2),80)
	steps.multimesh.visible_instance_count = count
	for i in count:
		var t := (i + .5) / count
		steps.multimesh.set_instance_transform(i,Transform3D(Basis(),foot + run * t + Vector3(0,.04,0)))
	(deck_mesh.mesh as BoxMesh).size = Vector3(DECK_END - DECK_START,.3,WIDTH)
	deck_mesh.position = Vector3((DECK_START + DECK_END) / 2,height - .15,0)
	var i := 0
	for x in [DECK_START + .4,DECK_END - .4]:
		for z in [-1.1,1.1]:
			var post := posts[i]
			(post.mesh as CylinderMesh).height = maxf(height - .9,.1)
			post.position = Vector3(x,.65 + (height - .9) / 2,z)
			i += 1


func deck_top() -> float:
	return height


## True when a point (global) is above the deck footprint.
func over_deck(point: Vector3) -> bool:
	var local := to_local(point)
	return local.x > DECK_START - .3 and local.x < DECK_END + .3 and absf(local.z) < WIDTH / 2 + .3 and local.y > height - .6


func carries(point: Vector3) -> bool:
	var local := to_local(point)
	return local.x > FOOT - .5 and local.x < DECK_END + .3 and absf(local.z) < WIDTH / 2 + .4 and local.y > .02
