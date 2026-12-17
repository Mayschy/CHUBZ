extends Node3D
## Visible relief around the camera: nested square rings (a geometry clipmap),
## a water disc and deterministic low-poly scatter (trees, shrubs, rocks).
## Everything is generated on a worker thread from `Terrain` and swapped in one
## step, so the main thread only uploads finished arrays. Vertices are stored
## relative to a tangent anchor on the datum sphere; the anchor is placed in the
## scene in double precision every frame, so floating-origin shifts need no rebuild.

const N := 32                 # cells per level side, must be divisible by 4
const LEVELS := 11
const BASE := 6.0             # metres per cell on the finest level
const R := Terrain.RADIUS
const REANCHOR := 24000.0
const HIDE_ABOVE := 70000.0
const CELL := 96.0            # scatter cell size
const SPAN := 5               # scatter cells on each side of the camera
const SCATTER_AGL := 850.0
const KINDS := ["trunk","cone","crown","shrub","rock"]

var world   # flight world.gd instance: origin and datum
var shaper := Terrain.new()   # owned by the worker thread
var levels: Array[MeshInstance3D] = []
var water := MeshInstance3D.new()
var scatter := {}
var anchor := PackedFloat64Array([0.0,R,0.0])
var frame := Basis()          # columns: e1, up, e2 of the shown anchor
var centers := {}             # level -> Vector2i of the shown geometry
var water_center := Vector2(INF,INF)
var scatter_cell := Vector2i(1<<30,1<<30)
var scatter_on := false
var task := -1
var job := {}
var builds := 0               # completed swaps, for tests
var lowest := 0               # finest level drawn; finer ones add nothing from high up


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	var ground := StandardMaterial3D.new()
	ground.vertex_color_use_as_albedo = true
	ground.vertex_color_is_srgb = true
	ground.roughness = .94
	ground.metallic = 0
	ground.metallic_specular = .28
	var site = get_parent().get("site")
	if site and site.has_method("finish_surface"):
		site.finish_surface(ground)
		ground.metallic = 0
		ground.uv1_scale = Vector3.ONE*.11
	for k in LEVELS:
		var mesh := MeshInstance3D.new()
		mesh.material_override = ground
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.extra_cull_margin = 1200
		add_child(mesh)
		levels.append(mesh)
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://scripts/flight/water.gdshader")
	water.material_override = surface
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.extra_cull_margin = 1200
	add_child(water)
	for kind in KINDS:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = _decor_mesh(kind)
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.visibility_range_end = 650.0 if kind in ["shrub","rock"] else 900.0
		node.visibility_range_end_margin = 60
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind in ["cone","crown"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = 400
		add_child(node)
		scatter[kind] = node


func _exit_tree() -> void:
	if task>=0:
		WorkerThreadPool.wait_for_task_completion(task)
		task = -1


## Planet-centred position of a scene point, in double precision.
func planet(p: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([float(world.origin.x)+p.x,float(world.origin.y)+R+p.y,float(world.origin.z)+p.z])


func _place() -> void:
	position = Vector3(anchor[0]-float(world.origin.x),anchor[1]-float(world.origin.y)-R,anchor[2]-float(world.origin.z))


## Call once per frame with the active camera position (scene coordinates).
func follow(eye: Vector3) -> void:
	if world == null:
		return
	if task>=0 and WorkerThreadPool.is_task_completed(task):
		WorkerThreadPool.wait_for_task_completion(task)
		task = -1
		_apply(job)
	_place()
	var p := planet(eye)
	var height := sqrt(p[0]*p[0]+p[1]*p[1]+p[2]*p[2])-R
	visible = height<HIDE_ABOVE
	if not visible or task>=0:
		return
	var a := anchor
	var f := frame
	var uv := _project(p,a,f)
	var full := centers.is_empty()
	if uv.length()>REANCHOR:
		# Re-anchor on the sphere directly below the camera.
		var k := R/sqrt(p[0]*p[0]+p[1]*p[1]+p[2]*p[2])
		a = PackedFloat64Array([p[0]*k,p[1]*k,p[2]*k])
		f = _tangent(a)
		uv = Vector2.ZERO
		full = true
	var agl := height-shaper_main().elevation(p[0],p[1],p[2])
	# Drop rings far smaller than the view; the band between the two tests
	# keeps a hovering camera from flipping back and forth.
	var finest := lowest
	while finest<LEVELS-3 and BASE*pow(2.0,finest)*N<agl*.7:
		finest += 1
	while finest>0 and BASE*pow(2.0,finest-1)*N>agl:
		finest -= 1
	if finest!=lowest:
		full = true
	var wanted := {}
	var changed := []
	for level in range(finest,LEVELS):
		var size := BASE*pow(2.0,level)
		var c := Vector2i(roundi(uv.x/(2*size))*2,roundi(uv.y/(2*size))*2)
		wanted[level] = c
		if full or centers.get(level,Vector2i(1<<30,0))!=c:
			changed.append(level)
	for level in changed.duplicate():
		if level+1<LEVELS and not changed.has(level+1):
			changed.append(level+1)
	var want_scatter := agl<SCATTER_AGL
	var cell := Vector2i(floori(uv.x/CELL),floori(uv.y/CELL))
	var redo_scatter := want_scatter and (full or cell!=scatter_cell or not scatter_on)
	var redo_water := full or uv.distance_to(water_center)>maxf(120.0,agl*.08)
	if not want_scatter and scatter_on:
		scatter_on = false
		for kind in KINDS:
			scatter[kind].multimesh.instance_count = 0
	if changed.is_empty() and not redo_scatter and not redo_water:
		return
	job = {"anchor":a,"frame":f,"full":full,"levels":changed,"centers":wanted,"lowest":finest,
		"water":uv if redo_water else null,"scatter":cell if redo_scatter else null,
		"origin_shift":world.origin}
	task = WorkerThreadPool.add_task(_build.bind(job),false,"Chubterra relief")


func shaper_main() -> Terrain:
	return Terrain.main()


## Blocks until the current geometry is up to date. Used by tests and on load.
func settle(eye: Vector3) -> void:
	for i in 4:
		follow(eye)
		if task>=0:
			WorkerThreadPool.wait_for_task_completion(task)
			task = -1
			_apply(job)
	_place()


func _project(p: PackedFloat64Array, a: PackedFloat64Array, f: Basis) -> Vector2:
	var d := Vector3(p[0]-a[0],p[1]-a[1],p[2]-a[2])
	return Vector2(d.dot(f.x),d.dot(f.z))


static func _tangent(a: PackedFloat64Array) -> Basis:
	var up := Vector3(a[0],a[1],a[2]).normalized()
	var east := Vector3.RIGHT-up*up.x
	if east.length()<.1:
		east = Vector3.FORWARD-up*up.z
	east = east.normalized()
	# e1 x e2 points down, so (p00, p10, p01) is clockwise seen from above.
	return Basis(east,up,east.cross(up))


# --- worker thread -------------------------------------------------------------

func _surface_point(a: PackedFloat64Array, f: Basis, u: float, v: float, lift: float) -> PackedFloat64Array:
	var x := a[0]+f.x.x*u+f.z.x*v
	var y := a[1]+f.x.y*u+f.z.y*v
	var z := a[2]+f.x.z*u+f.z.z*v
	var e := shaper.elevation(x,y,z)
	if lift==0.0 and e==0.0:
		e = -.035   # visual only: let pad aprons and decals win the depth test
	var k := (R+e+lift)/sqrt(x*x+y*y+z*z)
	return PackedFloat64Array([x*k,y*k,z*k,e])


func _build(order: Dictionary) -> void:
	var a: PackedFloat64Array = order.anchor
	var f: Basis = order.frame
	var out := {}
	for level in order.levels:
		out[level] = _level(a,f,level,order.centers,order.lowest)
	if order.water != null:
		out["water"] = _water(a,f,order.water)
	if order.scatter != null:
		out["scatter"] = _scatter(a,f,order.scatter)
	order["result"] = out


func _level(a: PackedFloat64Array, f: Basis, level: int, wanted: Dictionary, finest: int) -> Array:
	var size := BASE*pow(2.0,level)
	var c: Vector2i = wanted[level]
	var lo := c-Vector2i(N/2,N/2)
	var side := N+3
	var raw := PackedVector3Array()
	var elev := PackedFloat32Array()
	raw.resize(side*side)
	elev.resize(side*side)
	for j in side:
		for i in side:
			var s := _surface_point(a,f,(lo.x+i-1)*size,(lo.y+j-1)*size,0.0)
			raw[j*side+i] = Vector3(s[0]-a[0],s[1]-a[1],s[2]-a[2])
			elev[j*side+i] = s[3]
	var count := (N+1)*(N+1)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(count)
	normals.resize(count)
	colors.resize(count)
	var radial := Vector3(a[0],a[1],a[2])/R
	for j in N+1:
		for i in N+1:
			var at := (j+1)*side+i+1
			var p := raw[at]
			var n := (raw[at+1]-raw[at-1]).cross(raw[at-side]-raw[at+side])
			var up := (radial+p/R).normalized()
			if n.dot(up)<0: n = -n
			n = n.normalized()
			var steep := clampf(1.0-n.dot(up),0,1)*3.0
			var w := a[0]+p.x
			colors[j*(N+1)+i] = shaper.shade(elev[at],steep,w,a[1]+p.y,a[2]+p.z)
			normals[j*(N+1)+i] = n
			verts[j*(N+1)+i] = p
	# Stitch: odd vertices on the outer border sit on the parent's straight edge.
	if level<LEVELS-1:
		for t in range(1,N,2):
			for edge in [[t,0,1,0],[t,N,1,0],[0,t,0,1],[N,t,0,1]]:
				var i: int = edge[0]
				var j: int = edge[1]
				var di: int = edge[2]
				var dj: int = edge[3]
				var mid := j*(N+1)+i
				verts[mid] = (verts[(j-dj)*(N+1)+i-di]+verts[(j+dj)*(N+1)+i+di])*.5
	var hole := Rect2i()
	if level>finest:
		var inner: Vector2i = wanted[level-1]
		hole = Rect2i(inner/2-Vector2i(N/4,N/4)-lo,Vector2i(N/2,N/2))
	var indices := PackedInt32Array()
	for j in N:
		for i in N:
			if level>finest and hole.has_point(Vector2i(i,j)):
				continue
			var p00 := j*(N+1)+i
			var p10 := p00+1
			var p01 := p00+N+1
			var p11 := p01+1
			indices.append_array([p00,p10,p01,p10,p11,p01])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


func _water(a: PackedFloat64Array, f: Basis, uv: Vector2) -> Array:
	var rings := 30
	var segments := 48
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var radial := Vector3(a[0],a[1],a[2])/R
	for r in rings+1:
		var dist := 0.0 if r==0 else 12.0*pow(1.39,r-1)
		for s in (1 if r==0 else segments):
			var angle := TAU*s/segments
			var u := uv.x+cos(angle)*dist
			var v := uv.y+sin(angle)*dist
			var x := a[0]+f.x.x*u+f.z.x*v
			var y := a[1]+f.x.y*u+f.z.y*v
			var z := a[2]+f.x.z*u+f.z.z*v
			var k := (R+Terrain.SEA)/sqrt(x*x+y*y+z*z)
			var p := Vector3(x*k-a[0],y*k-a[1],z*k-a[2])
			verts.append(p)
			normals.append((radial+p/R).normalized())
			uvs.append(Vector2(u,v))
	var indices := PackedInt32Array()
	for s in segments:
		indices.append_array([0,1+s,1+(s+1)%segments])
	for r in range(1,rings):
		var inner := 1+(r-1)*segments
		var outer := inner+segments
		for s in segments:
			var n := (s+1)%segments
			indices.append_array([inner+s,outer+s,inner+n,inner+n,outer+s,outer+n])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	return [arrays,uv]


func _scatter(a: PackedFloat64Array, f: Basis, center: Vector2i) -> Dictionary:
	var buffers := {}
	for kind in KINDS:
		buffers[kind] = PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	for cj in range(center.y-SPAN,center.y+SPAN+1):
		for ci in range(center.x-SPAN,center.x+SPAN+1):
			rng.seed = hash(Vector3i(ci,cj,int(a[0])^int(a[2])))
			for n in 13:
				var u := (ci+rng.randf())*CELL
				var v := (cj+rng.randf())*CELL
				var s := _surface_point(a,f,u,v,0.0)
				var e := s[3]
				if e<Terrain.SEA+.8 or Terrain.pad_distance(s[0],s[1],s[2])<260.0:
					continue
				var east := _surface_point(a,f,u+3.0,v,0.0)
				var north := _surface_point(a,f,u,v+3.0,0.0)
				var steep := clampf((absf(east[3]-e)+absf(north[3]-e))/4.2,0,1)
				var pick := rng.randf()
				var up := Vector3(s[0],s[1],s[2]).normalized()
				var spin := Basis(Quaternion(Vector3.UP,up))*Basis(Vector3.UP,rng.randf()*TAU)
				var at := Vector3(s[0]-a[0],s[1]-a[1],s[2]-a[2])
				var size := rng.randf_range(.7,1.35)
				var tone := rng.randf_range(-.06,.06)
				if steep>.42 or e>800 or (e>520 and pick<.45) or pick<.07:
					var rock := spin.scaled(Vector3(rng.randf_range(.8,2.2),rng.randf_range(.5,1.4),rng.randf_range(.8,2.0))*size)
					_push(buffers.rock,rock,at+up*.15*size,Color(.48+tone,.46+tone,.44+tone))
				elif e<Terrain.SEA+5.0 or pick<.42:
					var bush := spin.scaled(Vector3(1,.62,.85)*size)
					_push(buffers.shrub,bush,at+up*.38*size,Color(.33+tone,.45+tone,.22+tone))
				else:
					var conifer := e>230 or pick>.78
					var tall := size*(1.25 if conifer else 1.0)
					var trunk := spin.scaled(Vector3.ONE*tall)
					_push(buffers.trunk,trunk,at+up*1.0*tall,Color(.36+tone,.28+tone,.21+tone))
					if conifer:
						_push(buffers.cone,trunk,at+up*3.9*tall,Color(.16+tone,.29+tone,.2+tone))
					else:
						_push(buffers.crown,trunk,at+up*3.4*tall,Color(.2+tone,.36+tone,.18+tone))
	return {"buffers":buffers,"cell":center}


static func _push(buffer: PackedFloat32Array, b: Basis, o: Vector3, c: Color) -> void:
	buffer.append_array([b.x.x,b.y.x,b.z.x,o.x,b.x.y,b.y.y,b.z.y,o.y,b.x.z,b.y.z,b.z.z,o.z,c.r,c.g,c.b,1.0])


# --- main thread ---------------------------------------------------------------

func _apply(order: Dictionary) -> void:
	if not order.has("result"):
		return
	var out: Dictionary = order.result
	anchor = order.anchor
	frame = order.frame
	if order.full:
		centers.clear()
		lowest = order.lowest
		for level in LEVELS:
			levels[level].visible = level>=lowest
	for level in order.levels:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,out[level])
		levels[level].mesh = mesh
		centers[level] = order.centers[level]
	if out.has("water"):
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,out.water[0])
		water.mesh = mesh
		water_center = out.water[1]
	if out.has("scatter"):
		var data: Dictionary = out.scatter
		for kind in KINDS:
			var buffer: PackedFloat32Array = data.buffers[kind]
			var batch: MultiMesh = scatter[kind].multimesh
			batch.instance_count = buffer.size()/16
			if buffer.size()>0:
				batch.buffer = buffer
		scatter_cell = data.cell
		scatter_on = true
	builds += 1
	_place()


static func _decor_mesh(kind: String) -> Mesh:
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = .9
	var mesh: PrimitiveMesh
	match kind:
		"trunk":
			mesh = CylinderMesh.new()
			mesh.top_radius = .1
			mesh.bottom_radius = .2
			mesh.height = 2.0
			mesh.radial_segments = 6
			mesh.rings = 0
		"cone":
			mesh = CylinderMesh.new()
			mesh.top_radius = .03
			mesh.bottom_radius = 1.45
			mesh.height = 5.2
			mesh.radial_segments = 7
			mesh.rings = 1
		"crown":
			mesh = SphereMesh.new()
			mesh.radius = 1.7
			mesh.height = 2.9
			mesh.radial_segments = 8
			mesh.rings = 4
		"shrub":
			mesh = SphereMesh.new()
			mesh.radius = .62
			mesh.height = 1.0
			mesh.radial_segments = 7
			mesh.rings = 3
		"rock":
			mesh = SphereMesh.new()
			mesh.radius = .55
			mesh.height = .8
			mesh.radial_segments = 6
			mesh.rings = 3
			paint.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mesh.material = paint
	return mesh
