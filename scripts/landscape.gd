extends Node3D
## The wood around the spaceport: dense at the fence, broken into groves farther out and
## as thin as the rest of the plains by EDGE, where flora_scatter.gd is alone.
## Buildings and roads keep it off through `taken` in data/sites/port.json.

const Scatter = preload("res://scripts/flight/flora_scatter.gd")
const EDGE := 620.0            # metres from the pad
const BUSHES := 260.0
const SPACE := 75.0            # square metres per tree in the thick of it
const CHUNK := 160.0
const NEAR := 230.0            # beyond this a tree is a cone on a stick
const GONE := [820.0,1040.0]   # and here it shrinks into the ground
## Kind and share of the trees.
const TREES := [["spruce",.5],["fir",.8],["broadleaf",.94],["birch",1.0]]
const SHRUBS := [["bush",.7],["bush_berry",.85],["hummock",1.0]]

static var _groves: FastNoiseLite
static var _taken := {}
var spots: Array[Vector3] = []   # every tree, for tools/check_flora.gd


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 15298
	var groups := {}
	for i in int(PI*EDGE*EDGE/SPACE):
		var at := _anywhere(rng,EDGE)
		if rng.randf()>thickness(at.x,at.z) or not room(at.x,at.z):
			continue
		spots.append(at)
		var kind := _pick(TREES,rng.randf())
		var size := rng.randf_range(.66,1.3)*(.84 if kind in ["spruce","fir"] else .98)
		var b := Basis(Vector3.UP,rng.randf()*TAU)*Scatter.lean(rng,.05)*Basis.from_scale(Vector3(1,rng.randf_range(.92,1.1),1)*size)
		_add(groups,kind,CHUNK,Transform3D(b,at-Vector3.UP*.1),Scatter.shade(rng.randf_range(.92,1.08),rng,.07))
	for i in int(PI*BUSHES*BUSHES/SPACE*1.8):
		var at := _anywhere(rng,BUSHES)
		if rng.randf()>thickness(at.x,at.z)*(1.0-smoothstep(130.0,BUSHES,at.length())) or not room(at.x,at.z):
			continue
		var kind := _pick(SHRUBS,rng.randf())
		var size := rng.randf_range(.62,1.39)
		var b := Basis(Vector3.UP,rng.randf()*TAU)*Basis.from_scale((Vector3.ONE*1.2 if kind=="hummock" else Vector3(1,.9,.8))*size)
		_add(groups,kind,CHUNK*.5,Transform3D(b,at-Vector3.UP*.05),Scatter.shade(rng.randf_range(.92,1.08),rng,.06))
	for i in 3600:
		var at := Vector3(rng.randf_range(-39,39),0,rng.randf_range(-15,36))
		if at.length()<13 or not room(at.x,at.z,1):
			continue
		var b := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*rng.randf_range(.45,1.28))
		_add(groups,"tuft_flower" if rng.randf()<.08 else "tuft",CHUNK,Transform3D(b,at),Scatter.shade(rng.randf_range(.92,1.08),rng,.05))
	var paint: ShaderMaterial = Flora.material("spruce").duplicate()
	paint.set_shader_parameter("fade_near",GONE[0])
	paint.set_shader_parameter("fade_far",GONE[1])
	for key: Array in groups:
		var kind: String = key[0]
		if kind in Flora.TREES:
			_scatter(kind,Flora.mesh(kind),groups[key],0,NEAR,paint)
			_scatter(kind,Flora.distant(kind),groups[key],NEAR,2200,paint)
		else:
			_scatter(kind,Flora.mesh(kind),groups[key],0,70.0 if kind.begins_with("tuft") else 170.0,null)


static func _anywhere(rng: RandomNumberGenerator, reach: float) -> Vector3:
	var r := reach*sqrt(rng.randf())
	var a := rng.randf()*TAU
	return Vector3(r*cos(a),-r*r/(2.0*Terrain.RADIUS),r*sin(a))


static func _pick(table: Array, roll: float) -> String:
	for row in table:
		if roll<=row[1]: return row[0]
	return table[-1][0]


## Share of the thickest wood growing at (x, z), metres from the pad.
static func thickness(x: float, z: float) -> float:
	if _groves==null:
		_groves = FastNoiseLite.new()
		_groves.seed = 2609
		_groves.frequency = 1.0/150.0
		_groves.fractal_octaves = 2
	var r := Vector2(x,z).length()
	var far := smoothstep(120.0,EDGE,r)
	var grove := smoothstep(-.22,.30,_groves.get_noise_2d(x,z))
	return pow(1.0-far,1.5)*lerpf(1.0,grove,smoothstep(70.0,210.0,r))+.03


## Room for a plant: no paving, no building within `gap` cells of 2 m, and the view from
## the pad to the buildings stays open.
static func room(x: float, z: float, gap := 2) -> bool:
	if gap>1 and (Vector2(x,z).length()<24 or absf(x)<6 or (z< -8 and z> -90 and absf(x)<84)):
		return false
	if Terrain.port_paving(x,z):
		return false
	if _taken.is_empty():
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sites/port.json"))
		for cell in data.taken: _taken[Vector2i(cell[0],cell[1])] = true
	var c := Vector2i(floori(x*.5),floori(z*.5))
	for j in range(-gap,gap+1):
		for i in range(-gap,gap+1):
			if _taken.has(c+Vector2i(i,j)): return false
	return true


static func _add(groups: Dictionary, kind: String, chunk: float, t: Transform3D, tint: Color) -> void:
	var key := [kind,floori(t.origin.x/chunk),floori(t.origin.z/chunk)]
	if not groups.has(key):
		groups[key] = [[],[]]
	groups[key][0].append(t)
	groups[key][1].append(tint)


func _scatter(kind: String, mesh: Mesh, group: Array, from: float, to: float, paint: Material) -> void:
	var list: Array = group[0]
	# The node sits in the middle of its plants: visibility ranges are measured from there.
	var mid := Vector3.ZERO
	for t: Transform3D in list: mid += t.origin/list.size()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	batch.instance_count = list.size()
	for i in list.size():
		batch.set_instance_transform(i,(list[i] as Transform3D).translated(-mid))
		batch.set_instance_color(i,group[1][i])
	var plants := MultiMeshInstance3D.new()
	plants.name = "Flora_%s%s" % [kind,"_far" if from>0 else ""]
	plants.position = mid
	plants.multimesh = batch
	plants.material_override = paint
	plants.visibility_range_begin = from
	plants.visibility_range_end = to
	if from>0 or not kind in Flora.TREES:
		plants.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plants)
	plants.add_to_group("foliage")
