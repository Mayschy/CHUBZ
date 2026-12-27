extends Node3D
## Displays terrain rings, water and local vegetation around the active camera.
## Worker-built geometry uses a tangent anchor so origin shifts do not require a rebuild.

var N := 32                   # cells per level side, must be divisible by 4; Kryos has cliffs and cheap heights: 64
const LEVELS := 11
const BASE := 6.0             # metres per cell on the finest level
var R := Terrain.RADIUS
const REANCHOR := 24000.0
const HIDE_ABOVE := 24000.0
const SCATTER_AGL := 850.0
const GRASS_AGL := 140.0

const Scatter = preload("res://scripts/flight/flora_scatter.gd")
const World = preload("res://scripts/flight/world.gd")
var site: Node
var world: World   # flight world.gd instance: origin and datum
var patch := preload("res://scripts/flight/patch_ground.gd").new()
var flora := Scatter.new(patch)
var shaper: Terrain = patch.shaper   # owned by the worker thread
var levels: Array[MeshInstance3D] = []
var ground := ShaderMaterial.new()
var water: MeshInstance3D
var scatter: Dictionary = {}
var anchor: PackedFloat64Array = PackedFloat64Array([0.0,Terrain.RADIUS,0.0])
var frame: Basis = Basis()          # columns: e1, up, e2 of the shown anchor
var centers: Dictionary = {}             # level -> Vector2i of the shown geometry
var water_center: Vector2 = Vector2(INF,INF)
var scatter_cell: Vector2i = Vector2i(1<<30,1<<30)
var scatter_on: bool = false
var grass_cell: Vector2i = Vector2i(1<<30,1<<30)
var grass_on: bool = false
var grass_paint: ShaderMaterial
var task: int = -1
var job: Dictionary = {}
var builds: int = 0               # completed swaps, for tests
var faces: Dictionary = {}        # worker only: index lists by hole, the same few every time
var shown_biome := Vector3(-1,0,0)
var grass_level := -1.0
var lowest: int = 0               # finest level drawn; finer ones add nothing from high up


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	ground.shader = preload("res://scripts/flight/soil.gdshader")
	var grit := NoiseTexture2D.new()
	grit.seamless = true
	var noise := FastNoiseLite.new()
	noise.frequency = .054
	noise.fractal_octaves = 5
	noise.seed = 275
	grit.noise = noise
	ground.set_shader_parameter("grit",grit)
	ground.set_shader_parameter("land_up",KryosLands.UP.normalized())
	ground.set_shader_parameter("land_x",KryosLands.X)
	ground.set_shader_parameter("land_y",KryosLands.Y)
	ground.set_shader_parameter("vents",PackedVector2Array(KryosLands.VENTS.map(func(v): return v[0])))
	ground.set_shader_parameter("lake_at",KryosLands.LAKE)
	ground.set_shader_parameter("lake_r",KryosLands.LAKE_R)
	ground.set_shader_parameter("valley",Vector4(KryosLands.VALLEY.x,KryosLands.VALLEY.y,KryosLands.VALLEY_AXIS.x,KryosLands.VALLEY_AXIS.y))
	ground.set_shader_parameter("valley_size",KryosLands.VALLEY_SIZE)
	ground.set_shader_parameter("crystals",Vector3(KryosLands.CRYSTALS.x,KryosLands.CRYSTALS.y,KryosLands.CRYSTALS_R))
	var basin := KryosRegions.frame(KryosRegions.site(&"steam").dir)
	ground.set_shader_parameter("basin_up",basin.y)
	ground.set_shader_parameter("hollow_up",KryosRegions.site(&"caves").dir.normalized())
	for which in ["color","normal"]: ground.set_shader_parameter("rock_"+which,load("res://assets/textures/parts/kryos_rock_%s.webp" % which))
	ground.set_shader_parameter("basin_x",basin.x)
	ground.set_shader_parameter("basin_y",basin.z)
	ground.set_shader_parameter("basin_vents",PackedVector2Array(KryosRegions.VENTS.map(func(v): return v[0])))
	for k in LEVELS:
		var mesh := MeshInstance3D.new()
		mesh.material_override = ground
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.extra_cull_margin = 1200
		add_child(mesh)
		levels.append(mesh)
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://scripts/flight/water.gdshader")
	water = MeshInstance3D.new()
	water.material_override = surface
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.extra_cull_margin = 1200
	add_child(water)
	# v22 flora: decor kinds (trees cast shadows) and the near grass layer.
	grass_paint = Flora.material("grass").duplicate()
	for kind in Scatter.DECOR+Scatter.GRASS:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = kind == "flowers"   # petal colour per spot
		batch.mesh = Flora.mesh(kind)
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		if kind in Scatter.GRASS:
			node.material_override = grass_paint
		else:
			node.visibility_range_end = 900.0 if kind in Flora.TREES else (420.0 if kind in ["bush_berry","hummock","tumbleweed","cactus_barrel"] else 650.0)
			node.visibility_range_end_margin = 60
			# The scattered square ends SPAN cells from the camera: grow out of the ground before that.
			node.material_override = _edge(kind)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Flora.casts_shadow(kind) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = 400
		node.name = "Flora_"+kind
		add_child(node)
		scatter[kind] = node


var edges := {}

func _edge(kind: String) -> ShaderMaterial:
	var base := Flora.material(kind)
	if not edges.has(base):
		edges[base] = base.duplicate()
		edges[base].set_shader_parameter("fade_near",Scatter.CELL*Scatter.SPAN*.78)
		edges[base].set_shader_parameter("fade_far",Scatter.CELL*Scatter.SPAN*.98)
	return edges[base]


func _exit_tree() -> void:
	if task>=0:
		WorkerThreadPool.wait_for_task_completion(task)
		task = -1


func _place() -> void:
	position = world.local(anchor)


## Call once per frame with the active camera position (scene coordinates).
func follow(eye: Vector3) -> void:
	if world == null:
		return
	if task>=0 and WorkerThreadPool.is_task_completed(task):
		WorkerThreadPool.wait_for_task_completion(task)
		task = -1
		_apply(job)
	_place()
	if R != world.radius and task<0:
		R = world.radius
		patch.radius = R
		centers.clear()
		N = 64 if world.icy else 32
		faces.clear()
		lowest = 0
		anchor = PackedFloat64Array([0.0,R,0.0])
		water.visible = not world.icy
	var p := world.planet(eye)
	var biome := Terrain.main().biome_weights(p[0],p[1],p[2])
	if world.icy: biome = Vector3(1,0,0)
	if not biome.is_equal_approx(shown_biome):
		shown_biome = biome
		ground.set_shader_parameter("biome",biome)
	var height := world.altitude(eye)
	# Blend the coarse outer rings into the baked globe during ascent.
	visible = height<HIDE_ABOVE
	var fade := smoothstep(10000.0, HIDE_ABOVE, height)
	if fade != water.transparency:
		water.transparency = fade
		(water.material_override as ShaderMaterial).set_shader_parameter("orbit_fade", fade)
		for ring in levels:
			ring.transparency = fade
	if not visible or task>=0:
		return
	var a := anchor
	var f := frame
	var uv := _project(p,a,f)
	var full := centers.is_empty()
	if full or uv.length()>REANCHOR or Vector3(p[0],p[1],p[2]).dot(f.y)<0:
		# Re-anchor on the sphere directly below the camera.
		var k := R/sqrt(p[0]*p[0]+p[1]*p[1]+p[2]*p[2])
		a = PackedFloat64Array([p[0]*k,p[1]*k,p[2]*k])
		f = World.tangent(a)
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
	var cell := Vector2i(floori(uv.x/Scatter.CELL),floori(uv.y/Scatter.CELL))
	var redo_scatter := want_scatter and (full or cell!=scatter_cell or not scatter_on)
	var redo_water := not world.icy and (full or uv.distance_to(water_center)>maxf(120.0,agl*.08))
	if not want_scatter and scatter_on:
		scatter_on = false
		for kind in Scatter.DECOR:
			scatter[kind].multimesh.instance_count = 0
	# v22 flora: grass window, rebuilt every GRASS_CELL of camera travel.
	var want_grass := not world.icy and agl<GRASS_AGL
	var near := Vector2i(floori(uv.x/Scatter.GRASS_CELL),floori(uv.y/Scatter.GRASS_CELL))
	var redo_grass := want_grass and (full or near!=grass_cell or not grass_on)
	if not want_grass and grass_on:
		grass_on = false
		for kind in Scatter.GRASS:
			scatter[kind].multimesh.instance_count = 0
	if changed.is_empty() and not redo_scatter and not redo_water and not redo_grass:
		return
	job = {"anchor":a,"frame":f,"full":full,"levels":changed,"centers":wanted,"lowest":finest,
		"water":uv if redo_water else null,"scatter":cell if redo_scatter else null,
		"grass":near if redo_grass else null,"density":_grass_density()}
	task = WorkerThreadPool.add_task(_build.bind(job),false,"Chubterra relief")


## v22 flora: Vegetation Density (1-3) thins the grass and pulls its fade in.
func _grass_density() -> float:
	var level := 3.0
	var settings := get_node_or_null("/root/Navigation")
	if settings and "options" in settings and settings.options.has("vegetation"):
		level = float(settings.options.vegetation)
	if grass_paint and level!=grass_level:
		grass_level = level
		# The window reaches at least Scatter.GRASS_SPAN cells (54 m) past the camera.
		grass_paint.set_shader_parameter("fade_near",16.0+8.0*level)
		grass_paint.set_shader_parameter("fade_far",26.0+9.0*level)
	return clampf(level/3.0,.25,1.0)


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


# --- worker thread -------------------------------------------------------------

func _build(order: Dictionary) -> void:
	var a: PackedFloat64Array = order.anchor
	var f: Basis = order.frame
	var out := {}
	for level in order.levels:
		out[level] = _level(a,f,level,order.centers,order.lowest)
	if order.water != null:
		out["water"] = _water(a,f,order.water)
	if order.scatter != null:
		out["scatter"] = flora.scatter(a,f,order.scatter)
	if order.get("grass") != null:
		out["grass"] = flora.grass(a,f,order.grass,order.density)
	order["result"] = out


func _level(a: PackedFloat64Array, f: Basis, level: int, wanted: Dictionary, finest: int) -> Array:
	var size := BASE*pow(2.0,level)
	var c: Vector2i = wanted[level]
	var lo := c-Vector2i(N/2,N/2)
	var side := N+5
	var raw := PackedVector3Array()
	var elev := PackedFloat32Array()
	raw.resize(side*side)
	elev.resize(side*side)
	# The finer ring covers this hole: skip its vertices, and heights no slope needs.
	var hole := Rect2i()
	if level>finest:
		var inner: Vector2i = wanted[level-1]
		hole = Rect2i(inner/2-Vector2i(N/4,N/4)-lo,Vector2i(N/2,N/2))
	var hidden := Rect2i(hole.position+Vector2i.ONE,hole.size-Vector2i.ONE) if level>finest else hole
	var unsampled := Rect2i(hole.position+Vector2i(4,4),hole.size-Vector2i(3,3)) if level>finest else hole
	for j in side:
		for i in side:
			if unsampled.has_point(Vector2i(i,j)): continue
			var s := patch.point(a,f,(lo.x+i-2)*size,(lo.y+j-2)*size,0.0)
			raw[j*side+i] = Vector3(s[0]-a[0],s[1]-a[1],s[2]-a[2])
			elev[j*side+i] = s[3]
	var count := (N+1)*(N+1)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var heights := PackedVector2Array()     # metres above the datum, Terrain.feature
	var covers := PackedByteArray()         # snow, sand, basalt, hollow 0 .. crest 255
	verts.resize(count)
	normals.resize(count)
	colors.resize(count)
	heights.resize(count)
	covers.resize(count*4)
	var frozen := R<100000
	var radial := Vector3(a[0],a[1],a[2])/R
	for j in N+1:
		for i in N+1:
			if hidden.has_point(Vector2i(i,j)): continue
			var at := (j+2)*side+i+2
			var p := raw[at]
			var n := (raw[at+1]-raw[at-1]).cross(raw[at-side]-raw[at+side])
			# Slopes ease into those of the next ring, twice as coarse, so no edge shows.
			var ease := smoothstep(5.0,0.0,mini(mini(i,N-i),mini(j,N-j))) if level<LEVELS-1 else 0.0
			if ease>0.0:
				n = n.lerp((raw[at+2]-raw[at-2]).cross(raw[at-side*2]-raw[at+side*2])*.25,ease)
			var up := (radial+p/R).normalized()
			if n.dot(up)<0: n = -n
			n = n.normalized()
			var steep := clampf(1.0-n.dot(up),0,1)*3.0
			var w := a[0]+p.x
			var k := j*(N+1)+i
			colors[k] = Color("#d4e6f4").lerp(Color("#364454"),smoothstep(.06,.32,steep)) if frozen else shaper.shade(elev[at],steep,w,a[1]+p.y,a[2]+p.z)
			normals[k] = n
			verts[k] = p
			heights[k] = Vector2(elev[at],0.0 if frozen else shaper.feature)
			var bulge := (elev[at]*4.0-elev[at-1]-elev[at+1]-elev[at-side]-elev[at+side])/size
			if ease>0.0:
				bulge = lerpf(bulge,(elev[at]*4.0-elev[at-2]-elev[at+2]-elev[at-side*2]-elev[at+side*2])/(size*2.0),ease)
			var cover := Vector3(1,0,0) if frozen else shaper.cover
			covers[k*4] = int(cover.x*255.0)
			covers[k*4+1] = int(cover.y*255.0)
			covers[k*4+2] = int(cover.z*255.0)
			covers[k*4+3] = clampi(int(127.5+bulge*150.0),0,255)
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
	if not faces.has(hole):
		var list := PackedInt32Array()
		for j in N:
			for i in N:
				if hole.has_point(Vector2i(i,j)):
					continue
				var p00 := j*(N+1)+i
				var p01 := p00+N+1
				list.append_array([p00,p00+1,p01,p00+1,p01+1,p01])
		faces[hole] = list
	var indices: PackedInt32Array = faces[hole]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = heights
	arrays[Mesh.ARRAY_CUSTOM0] = covers
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


func _water(a: PackedFloat64Array, f: Basis, uv: Vector2) -> Array:
	# Ocean floors are 34 m down. Keep the sag of a triangle on the
	# curved planet below that depth even at the edge of the clipmap.
	var rings := 47
	var segments := 144
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var radial := Vector3(a[0],a[1],a[2])/R
	var dist := 0.0
	for r in rings+1:
		if r>0: dist += clampf(dist*.39,12.0,5400.0)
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


# --- main thread ---------------------------------------------------------------

func _apply(order: Dictionary) -> void:
	if not order.has("result"):
		return
	var out: Dictionary = order.result
	anchor = order.anchor
	# Texture coordinates follow the planet through floating-origin shifts.
	var offset := Vector3(fposmod(anchor[0],8192),fposmod(anchor[1],8192),fposmod(anchor[2],8192))
	ground.set_shader_parameter("tile_offset",offset)
	ground.set_shader_parameter("up",order.frame.y)
	ground.set_shader_parameter("radius",R)
	frame = order.frame
	if order.full:
		centers.clear()
		lowest = order.lowest
		for level in LEVELS:
			levels[level].visible = level>=lowest
	for level in order.levels:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,out[level],[],{},Mesh.ARRAY_CUSTOM_RGBA8_UNORM<<Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		levels[level].mesh = mesh
		centers[level] = order.centers[level]
	if out.has("water"):
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,out.water[0])
		water.mesh = mesh
		water_center = out.water[1]
	if out.has("scatter"):
		var data: Dictionary = out.scatter
		for kind in Scatter.DECOR:
			_fill(scatter[kind].multimesh,data.buffers[kind])
		scatter_cell = data.cell
		scatter_on = true
	if out.has("grass"):
		for kind in Scatter.GRASS:
			_fill(scatter[kind].multimesh,out.grass.buffers[kind],20 if kind == "flowers" else 16)
		grass_cell = out.grass.cell
		grass_on = true
	builds += 1
	_place()


static func _fill(batch: MultiMesh, buffer: PackedFloat32Array, stride := 16) -> void:
	batch.instance_count = buffer.size()/stride
	if buffer.size()>0:
		batch.buffer = buffer
