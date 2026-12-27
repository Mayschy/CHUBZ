class_name KryosRocks
extends RefCounted
## Boulders, spikes, arches and bergs that stand about on Kryos (v0.0.44.5), made once per kind and
## variant, with a collision shape each. The paint is the broken rock of the cave.

const KINDS := ["boulder","spike","arch","berg"]
const VARIANTS := 3
static var _meshes := {}
static var _shapes := {}
static var _paints := {}
static var _grain: NoiseTexture2D
static var _lock := Mutex.new()
static var _arrays := {}


## Everything heavy of the moon, made beside the game as soon as somebody arrives.
static func warm() -> void:
	for path in ["cave","dig","outpost","hut"]: ResourceLoader.load_threaded_request("res://assets/models/sites/kryos_%s.glb" % path)
	WorkerThreadPool.add_task(func():
		# Only numbers here: the renderer and the main thread must never wait for each other.
		for kind in KINDS:
			for v in VARIANTS: _made(kind,v),false,"Kryos rocks")


## The surface of one of them, from whichever thread is first.
static func _made(kind: String, variant: int) -> Array:
	var key := kind+str(variant)
	_lock.lock()
	var ready: Array = _arrays.get(key,[])
	_lock.unlock()
	if ready.is_empty():
		ready = _build(kind,variant)
		_lock.lock()
		_arrays[key] = ready
		_lock.unlock()
	return ready


static func paint(tint := Color.WHITE, cover := 1.0, ice := 0.0, white := 0.0) -> ShaderMaterial:
	var key := [tint,cover,ice,white]
	if not _paints.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://scripts/flight/kryos_rock.gdshader")
		for which in ["color","normal","orm"]: m.set_shader_parameter("rock_"+which,load("res://assets/textures/parts/kryos_rock_%s.webp" % which))
		m.set_shader_parameter("grain",grain())
		m.set_shader_parameter("tint",tint)
		m.set_shader_parameter("cover",cover)
		m.set_shader_parameter("ice",ice)
		m.set_shader_parameter("white",white)
		_paints[key] = m
	return _paints[key]


static func grain() -> NoiseTexture2D:
	if not _grain:
		_grain = NoiseTexture2D.new()
		_grain.seamless = true
		_grain.width = 256
		_grain.height = 256
		var n := FastNoiseLite.new()
		n.frequency = .022
		n.fractal_octaves = 5
		n.seed = 61
		_grain.noise = n
	return _grain


## About one metre across (an arch: six wide), foot at the origin.
static func mesh(kind: String, variant := 0) -> ArrayMesh:
	var key := kind+str(variant)
	if not _meshes.has(key):
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,_made(kind,variant))
		_meshes[key] = m
	return _meshes[key]


static func shape(kind: String, variant := 0) -> Shape3D:
	var key := kind+str(variant)
	if not _shapes.has(key):
		var m := mesh(kind,variant)
		_shapes[key] = m.create_trimesh_shape() if kind=="arch" else m.create_convex_shape(true,false)
	return _shapes[key]


static func _build(kind: String, variant: int) -> Array:
	var noise := FastNoiseLite.new()
	noise.seed = hash(kind)%1000+variant*37
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	noise.frequency = .9 if kind!="arch" else .55
	var soft := FastNoiseLite.new()
	soft.seed = noise.seed+5
	soft.frequency = .8 if kind!="arch" else .35
	soft.fractal_octaves = 3
	var nu := 30 if kind!="arch" else 14
	var nv := 18 if kind!="arch" else 34
	var points := PackedVector3Array()
	for j in nv+1:
		for i in nu+1:
			points.append(_point(kind,variant,float(i%nu)/nu,float(j)/nv,noise,soft))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var low := INF
	var high := -INF
	for p in points:
		low = minf(low,p.y)
		high = maxf(high,p.y)
	# Clockwise from outside, whichever way the grid was wound.
	var volume := 0.0
	for j in nv:
		for i in nu:
			var a := j*(nu+1)+i
			volume += points[a].dot(points[a+nu+1].cross(points[a+1]))+points[a+1].dot(points[a+nu+1].cross(points[a+nu+2]))
	for j in nv:
		for i in nu:
			var a := j*(nu+1)+i
			for k in ([a,a+nu+1,a+1,a+1,a+nu+1,a+nu+2] if volume<0.0 else [a,a+1,a+nu+1,a+1,a+nu+2,a+nu+1]):
				var p := points[k]
				st.set_smooth_group(0)
				# Darker towards the foot, damp in broad patches.
				st.set_color(Color(clampf(.35+(p.y+.1)*1.6/maxf(.4,high),.3,1.0),0,clampf(soft.get_noise_3dv(p*1.7)*1.5+.2,0,1)))
				st.add_vertex(p)
	st.index()
	st.generate_normals()
	return st.commit_to_arrays()


static func _point(kind: String, variant: int, u: float, v: float, noise: FastNoiseLite, soft: FastNoiseLite) -> Vector3:
	if kind=="arch":
		# Half a ring with thick feet, never the same on both sides.
		var t := PI*v
		var mid := Vector3(cos(t)*3.0,sin(t)*(3.1+.5*variant)-.6,.5*sin(t*1.7+variant))
		var thick := .62+.55*pow(absf(cos(t)),1.6)+.18*sin(t*2.0+variant*2.0)
		var out := Vector3(cos(t),sin(t),0)
		var ring := TAU*u
		var way := out*cos(ring)+Vector3.BACK*sin(ring)*1.15
		var p := mid+way*thick
		return p+way*(noise.get_noise_3dv(p)*.55+soft.get_noise_3dv(p*1.3)*.75)
	var a := TAU*u
	var b := PI*(v-.5)
	var d := Vector3(cos(a)*cos(b),sin(b),sin(a)*cos(b))
	d = Vector3(signf(d.x)*pow(absf(d.x),.75),signf(d.y)*pow(absf(d.y),.75),signf(d.z)*pow(absf(d.z),.75))
	var size := Vector3(.62,.42,.52)
	var lift := .22
	match kind:
		"spike":
			size = Vector3(.34,1.0,.30)
			lift = .75
			var k := clampf(1.0-maxf(0.0,d.y)*.86,.1,1.0)
			d.x = d.x*k+d.y*.22*sin(variant*2.1)
			d.z = d.z*k+d.y*.16*cos(variant*1.7)
		"berg":
			size = Vector3(.72,.50,.56)
			lift = .12
			# A tilted flat top.
			d.y = minf(d.y,.62+.25*d.x)
	var p := d*size
	return p*(1.0+noise.get_noise_3dv(p*2.1+Vector3.ONE*variant*3.0)*.34+soft.get_noise_3dv(p*2.0)*.42)+Vector3.UP*lift


## One of them, standing: `size` in metres (height of a spike, width of the others).
static func stand(kind: String, variant: int, size: float, material: Material, solid := true) -> Node3D:
	var node: Node3D = StaticBody3D.new() if solid else MeshInstance3D.new()
	var look: MeshInstance3D = MeshInstance3D.new() if solid else node
	look.mesh = mesh(kind,variant)
	look.material_override = material
	look.visibility_range_end = clampf(size*320.0,500.0,5000.0)
	var k := size/({"arch":6.5,"spike":1.75,"berg":1.3}.get(kind,1.2) as float)
	if solid:
		node.add_child(look)
		node.collision_layer = 1
		node.collision_mask = 0
		var hold := CollisionShape3D.new()
		hold.shape = shape(kind,variant)
		hold.scale = Vector3.ONE*k
		node.add_child(hold)
	look.scale = Vector3.ONE*k
	return node
