extends Node3D
## Displays terrain rings, water and local vegetation around the active camera.
## Worker-built geometry uses a tangent anchor so origin shifts do not require a rebuild.

const N := 32                 # cells per level side, must be divisible by 4
const LEVELS := 11
const BASE := 6.0             # metres per cell on the finest level
var R := Terrain.RADIUS
const REANCHOR := 24000.0
const HIDE_ABOVE := 24000.0
const CELL := 96.0            # scatter cell size
const SPAN := 5               # scatter cells on each side of the camera
const SCATTER_AGL := 850.0
## v22 flora: one MultiMesh per Flora kind (scripts/flight/flora.gd).
const DECOR := ["spruce","fir","spruce_snow","broadleaf","birch","dead","pine","cactus","hoodoo",
	"bush","bush_berry","hummock","rock","rock_snow","rock_sand","tumbleweed","drift","ice","moss","cactus_barrel"]
const GRASS := ["grass","flowers"]
const LEGACY := ["trunk","cone","crown","shrub","rock"]   # pre-v22 kinds, for the placement trace
## Share of the 13 candidates per cell kept, by Terrain.Biome.
const DENSITY := [1.0,.55,.86,.85]
const GRASS_CELL := 18.0        # grass window step, a multiple of BASE
const GRASS_SPAN := 3           # grass cells on each side of the camera (>= 54 m reach)
const GRASS_AGL := 140.0
const GRASS_PER_CELL := 48      # patches per grass cell at full vegetation
const GRASS_SHARE := [1.0,0.0,0.0,.4]
## Flower spot colours (white petals times this), one per grass cell.
const PETALS := [Color("#ffffff"),Color("#ffe066"),Color("#ff9cc6"),Color("#a9c2ff"),Color("#d7a8ff"),Color("#ffffff")]
## The near grass layer adds objects, so it stays out of the locked zone.
const GRASS_IN_LOCKED := true

const World = preload("res://scripts/flight/world.gd")
var site: Node
var world: World   # flight world.gd instance: origin and datum
var shaper := Terrain.new()   # owned by the worker thread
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
var flower_noise := FastNoiseLite.new()   # worker thread only
var grove_noise := FastNoiseLite.new()    # worker thread only
var force_biome: int = -1     # tests and renders: biome for every unlocked cell
var trace: bool = false       # tests: also return the pre-v22 rows
var task: int = -1
var job: Dictionary = {}
var builds: int = 0               # completed swaps, for tests
var faces: Dictionary = {}        # worker only: index lists by hole, the same few every time
var shown_biome := Vector3(-1,0,0)
var grass_level := -1.0
var lowest: int = 0               # finest level drawn; finer ones add nothing from high up


func _init() -> void:
	# v22 flora: noise for flower spots and groves (read on the worker only).
	flower_noise.seed = 4127
	flower_noise.frequency = 1.0/70.0
	grove_noise.seed = 2609
	grove_noise.frequency = 1.0/700.0
	grove_noise.fractal_octaves = 2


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
	for kind in DECOR+GRASS:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = kind == "flowers"   # petal colour per spot
		batch.mesh = Flora.mesh(kind)
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		if kind in GRASS:
			node.material_override = grass_paint
		else:
			node.visibility_range_end = 900.0 if kind in Flora.TREES else (420.0 if kind in ["bush_berry","hummock","tumbleweed","cactus_barrel"] else 650.0)
			node.visibility_range_end_margin = 60
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Flora.casts_shadow(kind) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = 400
		node.name = "Flora_"+kind
		add_child(node)
		scatter[kind] = node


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
		centers.clear()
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
	var cell := Vector2i(floori(uv.x/CELL),floori(uv.y/CELL))
	var redo_scatter := want_scatter and (full or cell!=scatter_cell or not scatter_on)
	var redo_water := not world.icy and (full or uv.distance_to(water_center)>maxf(120.0,agl*.08))
	if not want_scatter and scatter_on:
		scatter_on = false
		for kind in DECOR:
			scatter[kind].multimesh.instance_count = 0
	# v22 flora: grass window, rebuilt every GRASS_CELL of camera travel.
	var want_grass := not world.icy and agl<GRASS_AGL
	var near := Vector2i(floori(uv.x/GRASS_CELL),floori(uv.y/GRASS_CELL))
	var redo_grass := want_grass and (full or near!=grass_cell or not grass_on)
	if not want_grass and grass_on:
		grass_on = false
		for kind in GRASS:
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
		# The window reaches at least GRASS_SPAN cells (54 m) past the camera.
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

func _surface_point(a: PackedFloat64Array, f: Basis, u: float, v: float, lift: float) -> PackedFloat64Array:
	var x := a[0]+f.x.x*u+f.z.x*v
	var y := a[1]+f.x.y*u+f.z.y*v
	var z := a[2]+f.x.z*u+f.z.z*v
	var e := shaper.elevation(x,y,z)
	if lift==0.0 and e==0.0:
		e = -.035   # visual only: let pad aprons and decals win the depth test
	elif lift==0.0 and Stations.on_pad(x,y,z,e):
		e -= .035   # v20 station: same for the asphalt of a station pad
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
	if order.get("grass") != null:
		out["grass"] = _grass(a,f,order.grass,order.density)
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
			var s := _surface_point(a,f,(lo.x+i-2)*size,(lo.y+j-2)*size,0.0)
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


## v22 flora: vegetation around the camera, one MultiMesh per Flora kind.
## Inside Terrain.locked (30 km + 6 km fade around the pad and stations) every
## cell runs the pre-v22 generator unchanged: same seeds, same random draws,
## same spots, sizes and turns. Only the look of each object changes (which
## Flora model, a slight lean, a tint). Beyond it, cells follow Terrain.biome().
## With `trace` on, the pre-v22 rows are also returned (tools/check_flora.gd).
func _scatter(a: PackedFloat64Array, f: Basis, center: Vector2i) -> Dictionary:
	var buffers := {}
	for kind in DECOR:
		buffers[kind] = PackedFloat32Array()
	var legacy := {}
	if trace:
		for kind in LEGACY:
			legacy[kind] = PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	var look := RandomNumberGenerator.new()
	for cj in range(center.y-SPAN,center.y+SPAN+1):
		for ci in range(center.x-SPAN,center.x+SPAN+1):
			rng.seed = hash(Vector3i(ci,cj,int(a[0])^int(a[2])))
			look.seed = rng.seed+7919
			if R<100000:
				for i in 12:
					var s := _surface_point(a,f,(ci+rng.randf())*CELL,(cj+rng.randf())*CELL,0.0)
					var place := Vector3(s[0]-a[0],s[1]-a[1],s[2]-a[2])
					var scale_k := .14+pow(rng.randf(),4)*1.95
					var turn := f*Basis(Vector3.UP,rng.randf()*TAU)
					var kind := "rock_snow" if i%3 else "ice"
					_push(buffers[kind],turn.scaled_local(Vector3(1,.62,1.3)*scale_k),place,Color("#c4d6e8"))
					if kind=="ice":
						# Crystals: a few narrow shards leaning out of each block.
						for k in 3:
							var lean := Basis(Vector3(look.randf()-.5,0,look.randf()-.5).normalized(),look.randf_range(.15,.6))
							var shard := f*Basis(Vector3.UP,look.randf()*TAU)*lean
							var aside := f.x*look.randf_range(-.9,.9)*scale_k+f.z*look.randf_range(-.9,.9)*scale_k
							_push(buffers.ice,shard.scaled_local(Vector3(.42,look.randf_range(1.0,2.1),.42)*scale_k),place+aside-f.y*.1*scale_k,Color("#a9d4ee"))
			elif _locked_cell(a,f,(ci+.5)*CELL,(cj+.5)*CELL,CELL):
				_settled_cell(a,f,ci,cj,rng,look,buffers,legacy)
			else:
				_wild_cell(a,f,ci,cj,rng,look,buffers)
	return {"buffers":buffers,"cell":center,"legacy":legacy}


## Placement for tests: the pre-v22 rows (trunk, cone, crown, shrub, rock).
func legacy_scatter(a: PackedFloat64Array, f: Basis, center: Vector2i) -> Dictionary:
	trace = true
	var out := _scatter(a,f,center)
	trace = false
	return out.legacy


## True when any point of a square of `size` around (u, v) may be locked.
static func _locked_cell(a: PackedFloat64Array, f: Basis, u: float, v: float, size: float) -> bool:
	var p := Vector3(a[0]+f.x.x*u+f.z.x*v,a[1]+f.x.y*u+f.z.y*v,a[2]+f.x.z*u+f.z.z*v)
	var d := Terrain.pad_distance(p.x,p.y,p.z)
	for station in Stations.LEGACY:
		d = minf(d,Stations.distance(station,p))
	return d < Terrain.LOCK+6000.0+size


## The pre-v22 generator, draw for draw. Do not reorder the rng calls.
func _settled_cell(a: PackedFloat64Array, f: Basis, ci: int, cj: int, rng: RandomNumberGenerator, look: RandomNumberGenerator, buffers: Dictionary, legacy: Dictionary) -> void:
	for n in 13:
		var u := (ci+rng.randf())*CELL
		var v := (cj+rng.randf())*CELL
		var s := _surface_point(a,f,u,v,0.0)
		var e := s[3]
		if e<Terrain.SEA+.8 or Terrain.pad_distance(s[0],s[1],s[2])<260.0 or Stations.clear_of_trees(s[0],s[1],s[2]):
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
			var shape := Vector3(rng.randf_range(.8,2.2),rng.randf_range(.5,1.4),rng.randf_range(.8,2.0))
			if trace:
				_push(legacy.rock,spin.scaled(shape*size),at+up*.15*size,Color(.48+tone,.46+tone,.44+tone))
			_push(buffers.rock,spin*Basis.from_scale(shape*size),at+up*.15*size,_tint(tone,look,.03))
		elif e<Terrain.SEA+5.0 or pick<.42:
			if trace:
				_push(legacy.shrub,spin.scaled(Vector3(1,.62,.85)*size),at+up*.38*size,Color(.33+tone,.45+tone,.22+tone))
			var r := look.randf()
			var kind := "bush" if r<.55 else ("bush_berry" if r<.7 else "hummock")
			var shape := Vector3(1,.8,.9) if kind!="hummock" else Vector3.ONE*1.15
			_push(buffers[kind],spin*_lean(look,.08)*Basis.from_scale(shape*size),at-up*.04,_tint(tone,look,.06))
		else:
			var conifer := e>230 or pick>.78
			var tall := size*(1.25 if conifer else 1.0)
			if trace:
				var trunk := spin.scaled(Vector3.ONE*tall)
				_push(legacy.trunk,trunk,at+up*1.0*tall,Color(.36+tone,.28+tone,.21+tone))
				if conifer:
					_push(legacy.cone,trunk,at+up*3.9*tall,Color(.16+tone,.29+tone,.2+tone))
				else:
					_push(legacy.crown,trunk,at+up*3.4*tall,Color(.2+tone,.36+tone,.18+tone))
			var r := look.randf()
			var kind := ("spruce" if r<.62 else "fir") if conifer else ("broadleaf" if r<.72 else "birch")
			var stretch := look.randf_range(.92,1.1)
			_push(buffers[kind],spin*_lean(look,.07)*Basis.from_scale(Vector3(1,stretch,1)*tall),at-up*.12,_tint(tone,look,.07))


## v22 flora beyond the locked zone: one draw per candidate, sets per biome.
func _wild_cell(a: PackedFloat64Array, f: Basis, ci: int, cj: int, rng: RandomNumberGenerator, look: RandomNumberGenerator, buffers: Dictionary) -> void:
	# Groves and clearings: a slow noise sets how many candidates a cell gets
	# and how many of them grow into trees.
	var u0 := (ci+.5)*CELL
	var v0 := (cj+.5)*CELL
	var grove := clampf(grove_noise.get_noise_3d(a[0]+f.x.x*u0+f.z.x*v0,a[1]+f.x.y*u0+f.z.y*v0,a[2]+f.x.z*u0+f.z.z*v0)*1.1+.5,0.0,1.0)
	for n in 7+int(grove*16.0):
		var u := (ci+rng.randf())*CELL
		var v := (cj+rng.randf())*CELL
		var pick := rng.randf()
		var keep := rng.randf()
		var turn := rng.randf()*TAU
		var size := rng.randf_range(.7,1.35)
		var tone := rng.randf_range(-.06,.06)
		var s := _surface_point(a,f,u,v,0.0)
		var e := s[3]
		if e<Terrain.SEA+.8 or Stations.clear_of_trees(s[0],s[1],s[2]):
			continue
		if Vector3(s[0],s[1],s[2]).normalized().distance_to(Terrain.CRATER_DIR)*R < Terrain.CRATER_RADIUS:
			continue
		var biome := force_biome if force_biome>=0 else shaper.biome(s[0],s[1],s[2])
		if keep>DENSITY[biome]:
			continue
		var east := _surface_point(a,f,u+3.0,v,0.0)
		var north := _surface_point(a,f,u,v+3.0,0.0)
		var steep := clampf((absf(east[3]-e)+absf(north[3]-e))/4.2,0,1)
		var up := Vector3(s[0],s[1],s[2]).normalized()
		var spin := Basis(Quaternion(Vector3.UP,up))*Basis(Vector3.UP,turn)
		var at := Vector3(s[0]-a[0],s[1]-a[1],s[2]-a[2])
		var kind := ""
		var shape := Vector3.ONE*size
		var lift := 0.0
		var lean := .06
		match biome:
			Terrain.Biome.SNOW:
				if steep>.42 or pick<.2:
					kind = "rock_snow"
					shape = Vector3(look.randf_range(.8,2.0),look.randf_range(.6,1.3),look.randf_range(.8,1.8))*size
					lift = .15*size
				elif pick<.58-.3*grove:
					kind = "drift"
					shape = Vector3(look.randf_range(.8,1.4),look.randf_range(.6,1.1),look.randf_range(.8,1.3))*size
					lean = .03
				elif pick<.68-.3*grove:
					kind = "ice"
				else:
					kind = "spruce_snow"
					shape = Vector3(1,look.randf_range(.9,1.15),1)*size*1.15
			Terrain.Biome.DESERT:
				if steep>.42 or pick<.36:
					kind = "rock_sand"
					shape = Vector3(look.randf_range(.8,2.2),look.randf_range(.5,1.3),look.randf_range(.8,2.0))*size
					lift = .12*size
				elif pick<.44:
					kind = "hoodoo"
					shape = Vector3.ONE*size*look.randf_range(.8,1.6)
					lean = .02
				elif pick<.63:
					kind = "cactus"
					shape = Vector3(1,look.randf_range(.85,1.3),1)*size
					lean = .1
				elif pick<.78:
					kind = "cactus_barrel"
				else:
					kind = "tumbleweed"
					shape = Vector3.ONE*size*look.randf_range(.7,1.2)
			Terrain.Biome.ALPINE:
				if steep>.42 or e>1400 or pick<.32:
					kind = "rock"
					shape = Vector3(look.randf_range(.8,2.4),look.randf_range(.5,1.4),look.randf_range(.8,2.2))*size
					lift = .15*size
				elif pick<.72-.3*grove:
					kind = "moss"
					shape = Vector3(look.randf_range(.7,1.3),look.randf_range(.7,1.2),look.randf_range(.7,1.3))*size
					lean = .03
				elif pick<.92 or e>900:
					kind = "pine"
					shape = Vector3(1,look.randf_range(.8,1.15),1)*size*1.3
					lean = .12
				else:
					kind = "spruce"
					shape = Vector3.ONE*size*.85
			_:
				if steep>.42 or e>800 or (e>520 and pick<.45) or pick<.07:
					kind = "rock"
					shape = Vector3(look.randf_range(.8,2.2),look.randf_range(.5,1.4),look.randf_range(.8,2.0))*size
					lift = .15*size
				elif e<Terrain.SEA+5.0 or pick<.78-.5*grove:
					var r := look.randf()
					kind = "bush" if r<.5 else ("bush_berry" if r<.68 else "hummock")
					shape = (Vector3(1,.8,.9) if kind!="hummock" else Vector3.ONE*1.15)*size
					lift = -.04
				elif e>230 or pick>.78:
					kind = "spruce" if look.randf()<.6 else "fir"
					shape = Vector3(1,look.randf_range(.92,1.1),1)*size*1.25
					lift = -.12
				else:
					var r := look.randf()
					kind = "broadleaf" if r<.66 else ("birch" if r<.95 else "dead")
					shape = Vector3(1,look.randf_range(.92,1.1),1)*size
					lift = -.12
		_push(buffers[kind],spin*_lean(look,lean)*Basis.from_scale(shape),at+up*lift,_tint(tone,look,.07))
		if kind=="rock_sand" and steep<.18:
			# Loose chips beside sandstone blocks. Follow the local slope.
			for k in 3:
				var angle := turn+k*2.35
				var offset := Vector2(cos(angle),sin(angle))*(.8+.46*k)*size
				var rise := ((east[3]-e)*offset.x+(north[3]-e)*offset.y)/3.0
				var place := at+f.x*offset.x+f.z*offset.y+up*rise
				var chip := spin.rotated(up,angle).scaled_local(shape*(.32-.075*k))
				_push(buffers[kind],chip,place,_tint(tone,look,.09))


## v22 flora: grass patches and flower spots in a small window around the
## camera (GRASS_CELL squares). Heights follow the finest terrain ring
## (6 m lattice, same triangle split as _level) so the tufts sit on the
## drawn ground. Never inside the locked zone unless GRASS_IN_LOCKED.
func _grass(a: PackedFloat64Array, f: Basis, center: Vector2i, density: float) -> Dictionary:
	var buffers := {}
	for kind in GRASS:
		buffers[kind] = PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	var steps := int(GRASS_CELL/BASE)
	var side := steps+1
	var grid := PackedFloat32Array()
	grid.resize(side*side)
	for gj in range(center.y-GRASS_SPAN,center.y+GRASS_SPAN+1):
		for gi in range(center.x-GRASS_SPAN,center.x+GRASS_SPAN+1):
			var u0 := gi*GRASS_CELL
			var v0 := gj*GRASS_CELL
			if not GRASS_IN_LOCKED and _locked_cell(a,f,u0+GRASS_CELL*.5,v0+GRASS_CELL*.5,GRASS_CELL):
				continue
			var mid := _surface_point(a,f,u0+GRASS_CELL*.5,v0+GRASS_CELL*.5,0.0)
			if Stations.clear_of_trees(mid[0],mid[1],mid[2]):
				continue
			var biome := force_biome if force_biome>=0 else shaper.biome(mid[0],mid[1],mid[2])
			var share: float = GRASS_SHARE[biome]
			if share<=0.0:
				continue
			for j in side:
				for i in side:
					grid[j*side+i] = _surface_point(a,f,u0+i*BASE,v0+j*BASE,0.0)[3]
			rng.seed = hash(Vector3i(gi,gj,(int(a[0])^int(a[2]))+77))
			var bloom := clampf(flower_noise.get_noise_3d(mid[0],mid[1],mid[2])*1.6,0.0,1.0) if biome==Terrain.Biome.TEMPERATE else 0.0
			var dry := flower_noise.get_noise_3d(mid[1],mid[2],mid[0])
			var petals: Color = PETALS[absi(hash(Vector2i(gi,gj)))%PETALS.size()]
			var count := int(GRASS_PER_CELL*density*share)
			for n in count:
				var fu := rng.randf()*steps
				var fv := rng.randf()*steps
				var turn := rng.randf()*TAU
				var grow := rng.randf_range(.8,1.25)
				var tall := rng.randf_range(.8,1.3)
				var flower := rng.randf()<bloom*.8
				var shade := rng.randf_range(-.07,.07)
				var i := mini(int(fu),steps-1)
				var j := mini(int(fv),steps-1)
				var x := fu-i
				var y := fv-j
				var e00 := grid[j*side+i]
				var e10 := grid[j*side+i+1]
				var e01 := grid[(j+1)*side+i]
				var e11 := grid[(j+1)*side+i+1]
				var e: float
				var du: float
				var dv: float
				if x+y<1.0:
					e = e00+(e10-e00)*x+(e01-e00)*y
					du = (e10-e00)/BASE
					dv = (e01-e00)/BASE
				else:
					e = e11+(e01-e11)*(1.0-x)+(e10-e11)*(1.0-y)
					du = (e11-e01)/BASE
					dv = (e11-e10)/BASE
				if e<Terrain.SEA+1.2 or e>760.0 or absf(du)+absf(dv)>.9:
					continue
				var u := u0+fu*BASE
				var v := v0+fv*BASE
				var px := a[0]+f.x.x*u+f.z.x*v
				var py := a[1]+f.x.y*u+f.z.y*v
				var pz := a[2]+f.x.z*u+f.z.z*v
				if py>0 and Terrain.port_paving(px,pz):
					continue
				var k := (R+e)/sqrt(px*px+py*py+pz*pz)
				var up := Vector3(px,py,pz).normalized()
				var normal := (up-f.x*du-f.z*dv).normalized()
				var b := Basis(Quaternion(Vector3.UP,normal))*Basis(Vector3.UP,turn)*Basis.from_scale(Vector3(grow,grow*tall*(.75 if biome==Terrain.Biome.ALPINE else 1.0),grow))
				var at := Vector3(px*k-a[0],py*k-a[1],pz*k-a[2])-normal*.03
				var tint := Color(1.0+dry*.22+shade,1.0+dry*.06+shade,1.0-dry*.3+shade)
				if flower:
					_push(buffers.flowers,b,at,tint)
					buffers.flowers.append_array([petals.r,petals.g,petals.b,1.0])
				else:
					_push(buffers.grass,b,at,tint)
	return {"buffers":buffers,"cell":center}


## Instance tint: brightness from the placement tone, a little warm/cool hue.
static func _tint(tone: float, look: RandomNumberGenerator, hue: float) -> Color:
	var k := 1.0+tone*1.8
	var h := look.randf_range(-hue,hue)
	return Color(k*(1.0+h),k*(1.0+h*.25),k*(1.0-h*.9))


static func _lean(look: RandomNumberGenerator, most: float) -> Basis:
	var ang := look.randf()*TAU
	return Basis(Vector3(cos(ang),0,sin(ang)),look.randf_range(0,most))


static func _push(buffer: PackedFloat32Array, b: Basis, o: Vector3, c: Color) -> void:
	buffer.append_array([b.x.x,b.y.x,b.z.x,o.x,b.x.y,b.y.y,b.z.y,o.y,b.x.z,b.y.z,b.z.z,o.z,c.r,c.g,c.b,1.0])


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
		for kind in DECOR:
			_fill(scatter[kind].multimesh,data.buffers[kind])
		scatter_cell = data.cell
		scatter_on = true
	if out.has("grass"):
		for kind in GRASS:
			_fill(scatter[kind].multimesh,out.grass.buffers[kind],20 if kind == "flowers" else 16)
		grass_cell = out.grass.cell
		grass_on = true
	builds += 1
	_place()


static func _fill(batch: MultiMesh, buffer: PackedFloat32Array, stride := 16) -> void:
	batch.instance_count = buffer.size()/stride
	if buffer.size()>0:
		batch.buffer = buffer
