extends RigidBody3D
## Mobile boarding stair on wheels ("trap"). Chubz can tow it (LMB on it),
## walk up the stair and change the deck height (Q / E while standing on it).
## Local +x points from the stair foot to the deck.
## v19: the deck rises to 18 m. Above ~11 m the lower flight slides out
## (telescopes) so the stair never gets steeper than ~44 degrees and Chubz
## (floor_max_angle 52) keeps walking up; the tow bar stays at FOOT.

const Props = preload("res://scripts/props.gd")
const FOOT := -7.25               # chassis front and tow bar; the stair foot up to ~11 m
const DECK_START := 4.25
const DECK_END := 7.25
const WIDTH := 3.0
const MIN_H := 2.0
const MAX_H := 18.0
const MAX_RISE := .96             # tan(44 deg): steepest stair, rise per metre of run
const LAYER := 32

var site: Node
var height: float = 4.0
## Local x of the stair foot on the floor for the current height (<= FOOT).
var foot_x: float = FOOT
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
var foot_plate: MeshInstance3D
var outriggers: Array[MeshInstance3D] = []
var uprights: Array = []
var midrails: Array = []
var amber := Props.paint(Color("#ffad38"),.45,.25)
var steel := Props.paint(Color("#3c4d58"),.4,.6)
var navy := Props.paint(Color("#23384a"),.5,.35)
var rubber := Props.paint(Color("#151d24"),.9)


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
	for paint in [steel,amber,navy]:
		site.finish_surface(paint)
		paint.uv1_world_triplanar = false
		paint.uv1_scale = Vector3.ONE*.72
	for side in [-1,1]:
		for k in 10:
			uprights.append(Props.box(self,Vector3(.059,1.1,.059),Vector3.ZERO,amber))
		for k in 2:
			midrails.append(Props.box(self,Vector3.ONE,Vector3.ZERO,amber))
		for k in 7:
			Props.box(self,Vector3(.42,.095,.03),Vector3(-2.2+k*1.44,.45,side*1.41),amber)
	# chassis (only under the deck end, the stair foot rests on the floor)
	Props.collider(self,Vector3(DECK_END + 3.0,.6,WIDTH),Vector3((DECK_END - 3.0) / 2,.3,0))
	Props.box(self,Vector3(DECK_END + 3.0,.3,WIDTH - .2),Vector3((DECK_END - 3.0) / 2,.45,0),navy)
	Props.box(self,Vector3(DECK_END + 3.1,.05,WIDTH - .1),Vector3((DECK_END - 3.0) / 2,.62,0),amber)
	for x in [-2.4,DECK_END - .6]:
		for z in [-1.25,1.25]:
			var wheel := Props.drum(self,.3,.22,Vector3(x,.3,z * 1.08),rubber)
			wheel.rotation.x = PI / 2
			for r in [.206,.119,.054]:
				Props.drum(wheel,r,.38-r*.64,Vector3.ZERO,amber if r==.119 else steel)
	# tow bar at the foot
	var bar := Vector3(FOOT+.5,.9,WIDTH/2+.35)
	Props.collider(self,Vector3(1.43,.16,.16),bar)
	for side in [-1,1]:
		Props.box(self,Vector3(.086,.38,.42),bar+Vector3(side*.53,-.154,-.198),steel)
		for j in 6:
			Props.drum(self,.074 if j in [1,4] else .066,.12,bar+Vector3(side*(.06+j*.12),0,0),
				rubber if j in [2,3] else amber if j in [1,4] else steel).rotation.z = PI/2
	# moving parts
	plate.mesh = BoxMesh.new()
	plate.material_override = Props.paint(Color("#2b353c"),.5,.6)
	add_child(plate)
	for i in 2:
		stringers.append(Props.mesh(self,BoxMesh.new(),Vector3.ZERO,navy))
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
		rail_meshes.append(Props.mesh(self,BoxMesh.new(),Vector3.ZERO,amber))
	var step_mesh := BoxMesh.new()
	step_mesh.size = Vector3(.3,.06,WIDTH - .3)
	var tread := steel.duplicate() as StandardMaterial3D
	var relief := Image.create_empty(128,128,false,Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var u := x%32-16
			var v := y%32-16
			var side := 1 if (x/32+y/32)%2 else -1
			var ridge := smoothstep(0,3,1.0*(12-abs(u+side*v)))*smoothstep(0,3,1.0*(5-abs(u-side*v)))
			relief.set_pixel(x,y,Color(ridge,ridge,ridge))
	relief.bump_map_to_normal_map(1.7)
	relief.generate_mipmaps()
	tread.normal_enabled = true
	tread.normal_texture = ImageTexture.create_from_image(relief)
	tread.uv1_scale = Vector3.ONE*2
	tread.albedo_color = Color("#86969e")
	step_mesh.material = tread
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = step_mesh
	multi.instance_count = 120
	steps.multimesh = multi
	add_child(steps)
	deck_mesh.mesh = BoxMesh.new()
	deck_mesh.material_override = tread
	add_child(deck_mesh)
	for i in 4:
		posts.append(Props.mesh(self,Props.tube(.13,.09,1.0),Vector3.ZERO,navy))
	Props.tag(self,"MOBILE STAIR\nQ / E height",Vector3(FOOT + .5,1.6,WIDTH / 2 + .4),48,.0038,12,
		BaseMaterial3D.BILLBOARD_FIXED_Y).visibility_range_end = 12
	# v19 telescoping lower flight: a foot plate on the floor and two struts from
	# the chassis front up to the stair, shown only while the foot is slid out.
	foot_plate = Props.box(self,Vector3(.7,.14,WIDTH + .2),Vector3.ZERO,navy)
	for side in [-1,1]:
		var strut := Props.box(self,Vector3(.12,1.0,.12),Vector3.ZERO,steel)
		strut.set_meta("side",side)
		outriggers.append(strut)
	set_height(height)


## Places a box whose top face runs from a to b (both at the box centre line).
static func slab(shape: CollisionShape3D,a: Vector3,b: Vector3,width: float,thick: float) -> void:
	var dir := (b - a).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < .999 else Vector3.RIGHT
	var side := dir.cross(up).normalized()
	up = side.cross(dir).normalized()
	(shape.shape as BoxShape3D).size = Vector3((b - a).length(),thick,width)
	shape.transform = Transform3D(Basis(dir,up,side),(a + b) / 2 - up * thick / 2)


## Local x of the stair foot for a deck height: FOOT, or further out when the
## stair would get steeper than MAX_RISE.
static func foot_for(deck: float) -> float:
	return minf(FOOT,DECK_START - (deck - .07) / MAX_RISE)


## Steepness of the stair (degrees) at the current height.
func slope_deg() -> float:
	return rad_to_deg(atan2(height - .07,DECK_START - foot_x))


func set_height(value: float) -> void:
	var before := height
	height = clampf(value,MIN_H,MAX_H)
	foot_x = foot_for(height)
	if height != before and is_inside_tree():
		wake_riders()
	var foot := Vector3(foot_x,.07,0)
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
			var mid: MeshInstance3D = midrails[index]
			mid.mesh.size = Vector3(mesh.mesh.size.x,.052,.052)
			mid.transform = mesh.transform.translated(Vector3.DOWN*.51)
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
	for k in uprights.size():
		var j := k%10
		var x := lerpf(foot_x,DECK_START,j/7.0) if j<=7 else DECK_START+(j-7)*1.4
		var y := lerpf(.07,height,minf(1,j/7.0))
		uprights[k].position = Vector3(x,y+.55,-1.5 if k<10 else 1.5)
	var count := maxi(30,ceili(height/.2))
	steps.multimesh.mesh.size.x = run.x/count+.012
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
	var slid := foot_x < FOOT - .05
	foot_plate.visible = slid
	foot_plate.position = Vector3(foot_x + .35,.07,0)
	for strut in outriggers:
		# From the chassis front up to the underside of the stair at that x.
		var x := FOOT + .3
		var top_y := .07 + (x - foot_x) * (height - .07) / (DECK_START - foot_x) - .2
		strut.visible = slid and top_y > .7
		strut.scale = Vector3(1,maxf(top_y - .6,.05),1)
		strut.position = Vector3(x,.6 + (top_y - .6) / 2,float(strut.get_meta("side")) * (WIDTH / 2 - .15))


## v19: crates and parts asleep on the stair would hover when the deck goes
## down (moving a body's shapes does not wake what rests on them).
func wake_riders() -> void:
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(DECK_END - foot_x + .6,height + 2.5,WIDTH + .6)
	query.shape = box
	query.transform = global_transform * Transform3D(Basis(),Vector3((foot_x + DECK_END) / 2,(height + 2.5) / 2,0))
	query.collision_mask = 4 | 256       # free parts (hall FREE_LAYER) and crates (Cargo.CRATE_LAYER)
	query.exclude = [get_rid()]
	for hit in space.intersect_shape(query,32):
		var body = hit.collider
		if body is RigidBody3D and not body.freeze:
			body.sleeping = false


## Height of the walking surface (stair or deck) above local x.
func surface_y(x: float) -> float:
	if x >= DECK_START:
		return height
	return lerpf(.07,height,clampf((x - foot_x) / (DECK_START - foot_x),0.0,1.0))


## True when a point (global) is above the deck footprint.
func over_deck(point: Vector3) -> bool:
	var local := to_local(point)
	return local.x > DECK_START - .3 and local.x < DECK_END + .3 and absf(local.z) < WIDTH / 2 + .3 and local.y > height - .6


func carries(point: Vector3) -> bool:
	var local := to_local(point)
	# v19: on the treads, not underneath the slid-out stair.
	return local.x > foot_x - .5 and local.x < DECK_END + .3 and absf(local.z) < WIDTH / 2 + .4 and local.y > .02 \
		and local.y > surface_y(local.x) - .6
