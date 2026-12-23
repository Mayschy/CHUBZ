class_name Flora
extends RefCounted
## v0.0.22 flora: procedural cartoon vegetation for Chubterra.
## Every kind is one small vertex-coloured ArrayMesh (base at y = 0, metres),
## drawn through a MultiMesh by scripts/flight/terrain_view.gd and
## scripts/landscape.gd. UV.x carries the wind weight for flora.gdshader.
## Meshes are built once, on first use, and shared.

const TREES := ["spruce","fir","spruce_snow","broadleaf","birch","dead","pine","cactus","hoodoo"]
const LOW := ["bush","bush_berry","hummock","rock","rock_snow","rock_sand","tumbleweed","drift","ice","moss","cactus_barrel"]
const NEAR := ["grass","flowers","tuft","tuft_flower"]
const KINDS := TREES+LOW+NEAR

static var _meshes := {}
static var _materials := {}
static var _lock := Mutex.new()
static var _ico_v := PackedVector3Array()
static var _ico_f := PackedInt32Array()


## Shared mesh of a kind; safe from any thread.
static func mesh(kind: String) -> ArrayMesh:
	_lock.lock()
	if not _meshes.has(kind):
		_meshes[kind] = _build(kind)
	var m: ArrayMesh = _meshes[kind]
	_lock.unlock()
	return m


## The same tree from a few hundred metres: some 25 triangles in the same colours.
static func distant(kind: String) -> ArrayMesh:
	var key := kind+"_far"
	if _meshes.has(key):
		return _meshes[key]
	var near: Array = mesh(kind).surface_get_arrays(0)
	var points: PackedVector3Array = near[Mesh.ARRAY_VERTEX]
	var colours: PackedColorArray = near[Mesh.ARRAY_COLOR]
	var box := mesh(kind).get_aabb()
	# Average colour of the crown, low and high.
	var sums := [Color(0,0,0,0),Color(0,0,0,0)]
	for i in points.size():
		var h := points[i].y/box.size.y
		if h>.3: sums[int(h>.62)] += Color(colours[i],1.0)
	var low: Color = Color(sums[0]/sums[0].a,1.0)
	var high: Color = Color(sums[1]/sums[1].a,1.0)
	var g := Geo.new()
	g.height = box.size.y
	var conifer := kind in ["spruce","fir","spruce_snow","pine"]
	var trunk := Color("#e5e0d4") if kind=="birch" else Color("#5b4334")
	_limb(g,Vector3.ZERO,Vector3(0,box.size.y*.4,0),.2,.12,3,trunk,trunk,[],false)
	if conifer:
		for tier in [[.15,.66,1.0],[.48,1.0,.62]]:
			var r: float = box.size.x*.44*tier[2]
			for k in 6:
				var a := TAU*k/6
				var b := TAU*(k+1)/6
				var n := Vector3(cos((a+b)*.5),.55,sin((a+b)*.5))
				g.tri(g.add(Vector3(cos(a)*r,box.size.y*tier[0],sin(a)*r),n,low),g.add(Vector3(cos(b)*r,box.size.y*tier[0],sin(b)*r),n,low),g.add(Vector3(0,box.size.y*tier[1],0),n,high))
	else:
		_ico()
		var r := Vector3(box.size.x*.46,box.size.y*.27,box.size.z*.46)
		var first := g.v.size()
		for p in _ico_v: g.add(Vector3(0,box.size.y*.71,0)+p*r,p,low.lerp(high,p.y*.5+.5))
		for i in range(0,_ico_f.size(),3): g.tri(first+_ico_f[i],first+_ico_f[i+1],first+_ico_f[i+2])
	_meshes[key] = g.commit(material(kind))
	return _meshes[key]


## Material used by the mesh of a kind (shared; duplicate before changing).
static func material(kind: String) -> ShaderMaterial:
	var group := "rock"
	if kind in NEAR:
		group = "grass"
	elif kind in ["spruce","fir","spruce_snow","broadleaf","birch","dead","pine"]:
		group = "tree"
	elif kind in ["bush","bush_berry","hummock","tumbleweed","moss","cactus","cactus_barrel"]:
		group = "shrub"
	if not _materials.has(group):
		var m := ShaderMaterial.new()
		m.shader = load("res://scripts/flight/flora_grass.gdshader" if group == "grass" else "res://scripts/flight/flora.gdshader")
		m.set_shader_parameter("sway", {"grass": .16, "tree": .28, "shrub": .05, "rock": 0.0}[group])
		m.set_shader_parameter("roughness_value", .78 if group == "rock" else .88)
		_materials[group] = m
	return _materials[group]


static func casts_shadow(kind: String) -> bool:
	return kind in TREES


# --- geometry helpers ----------------------------------------------------------

class Geo:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var w := PackedVector2Array()
	var idx := PackedInt32Array()
	var height := 1.0   # sway weight = (y / height)

	## `mark` (UV.y) 1 = petal: tinted by the instance's custom colour.
	func add(p: Vector3, nn: Vector3, col: Color, sway := -1.0, mark := 0.0) -> int:
		v.append(p)
		n.append(nn.normalized())
		c.append(col)
		w.append(Vector2(clampf(p.y/height,0.0,1.0) if sway < 0.0 else sway, mark))
		return v.size()-1

	## Godot treats clockwise triangles as front faces; orient by the normals.
	func tri(a: int, b: int, d: int) -> void:
		var f := (v[b]-v[a]).cross(v[d]-v[a])
		if f.dot(n[a]+n[b]+n[d]) > 0.0:
			idx.append_array([a,d,b])
		else:
			idx.append_array([a,b,d])

	## Flat convex polygon (points in any order) facing away from `inside`.
	func face(points: Array, col: Color, inside: Vector3, sway := -1.0) -> void:
		var mid := Vector3.ZERO
		for p in points:
			mid += p
		mid /= points.size()
		var out := (mid-inside).normalized()
		var e1: Vector3 = (points[0]-mid).normalized()
		var e2 := out.cross(e1)
		var sorted := points.duplicate()
		sorted.sort_custom(func(p, q): return atan2((p-mid).dot(e2),(p-mid).dot(e1)) < atan2((q-mid).dot(e2),(q-mid).dot(e1)))
		var nn := Vector3.ZERO
		for i in sorted.size():
			nn += (sorted[i]-mid).cross(sorted[(i+1)%sorted.size()]-mid)
		if nn.dot(out) < 0.0:
			nn = -nn
		nn = nn.normalized()
		var first := v.size()
		for p in sorted:
			add(p,nn,col,sway)
		for i in range(1,sorted.size()-1):
			tri(first,first+i,first+i+1)

	func commit(mat: Material) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_COLOR] = c
		arrays[Mesh.ARRAY_TEX_UV] = w
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.surface_set_material(0,mat)
		return mesh


static func _ico() -> void:
	if not _ico_v.is_empty():
		return
	var t := (1.0+sqrt(5.0))/2.0
	var base := [Vector3(-1,t,0),Vector3(1,t,0),Vector3(-1,-t,0),Vector3(1,-t,0),
		Vector3(0,-1,t),Vector3(0,1,t),Vector3(0,-1,-t),Vector3(0,1,-t),
		Vector3(t,0,-1),Vector3(t,0,1),Vector3(-t,0,-1),Vector3(-t,0,1)]
	var faces := [0,11,5, 0,5,1, 0,1,7, 0,7,10, 0,10,11, 1,5,9, 5,11,4, 11,10,2, 10,7,6, 7,1,8,
		3,9,4, 3,4,2, 3,2,6, 3,6,8, 3,8,9, 4,9,5, 2,4,11, 6,2,10, 8,6,7, 9,8,1]
	var verts := PackedVector3Array()
	for p in base:
		verts.append(p.normalized())
	var cache := {}
	var out := PackedInt32Array()
	var mid := func(a: int, b: int) -> int:
		var key := Vector2i(mini(a,b),maxi(a,b))
		if not cache.has(key):
			verts.append(((verts[a]+verts[b])*.5).normalized())
			cache[key] = verts.size()-1
		return cache[key]
	for i in range(0,faces.size(),3):
		var a: int = faces[i]
		var b: int = faces[i+1]
		var c: int = faces[i+2]
		var ab: int = mid.call(a,b)
		var bc: int = mid.call(b,c)
		var ca: int = mid.call(c,a)
		out.append_array([a,ab,ca, b,bc,ab, c,ca,bc, ab,bc,ca])
	_ico_v = verts
	_ico_f = out


## Lumpy ellipsoid (subdivided icosahedron, 80 triangles). Darker underneath
## and on the side facing the plant's axis.
static func _blob(g: Geo, centre: Vector3, r: Vector3, low: Color, high: Color, rng: RandomNumberGenerator, bump := .09, sway := -1.0, spots: Array = []) -> void:
	_ico()
	var first := g.v.size()
	for u in _ico_v:
		var p := centre+u*r*(1.0+rng.randf_range(-bump,bump))
		var nn := (u/r).normalized()
		var col := low.lerp(high,clampf(u.y*.55+.5,0.0,1.0))
		var side := Vector3(p.x,0,p.z)
		if side.length() > .05:
			col = col.darkened(.16*clampf(-nn.dot(side.normalized()),0.0,1.0))
		if not spots.is_empty() and rng.randf() < .2:
			col = col.lerp(spots[rng.randi()%spots.size()],.5)
		g.add(p,nn,col,sway)
	for i in range(0,_ico_f.size(),3):
		g.tri(first+_ico_f[i],first+_ico_f[i+1],first+_ico_f[i+2])


## Tapered prism between two points (trunks, branches, cactus arms).
static func _limb(g: Geo, a: Vector3, b: Vector3, ra: float, rb: float, sides: int, ca: Color, cb: Color, ring_cols: Array = [], capped := true) -> void:
	var axis := (b-a).normalized()
	var side := axis.cross(Vector3.FORWARD if absf(axis.z) < .9 else Vector3.RIGHT).normalized()
	var other := axis.cross(side)
	var first := g.v.size()
	for i in sides:
		var ang := TAU*i/sides
		var d := side*cos(ang)+other*sin(ang)
		var tint: Color = Color.WHITE if ring_cols.is_empty() else ring_cols[i%ring_cols.size()]
		g.add(a+d*ra,d,ca*tint)
		g.add(b+d*rb,d,cb*tint)
	for i in sides:
		var j := (i+1)%sides
		g.tri(first+2*i,first+2*j,first+2*i+1)
		g.tri(first+2*j,first+2*j+1,first+2*i+1)
	# Close the top so tilted branches never show a hole.
	if not capped:
		return
	var cap := g.add(b+axis*rb*.4,axis,cb)
	for i in sides:
		g.tri(cap,first+2*i+1,first+2*((i+1)%sides)+1)


## One jagged skirt of a conifer: apex, a convex middle ring and a star rim
## of drooping tips and tucked notches, closed underneath.
static func _tier(g: Geo, base_y: float, top_y: float, radius: float, points: int, rng: RandomNumberGenerator, top: Color, tip: Color, notch: Color, under: Color, snow := false) -> void:
	var rot := rng.randf()*TAU
	var h := top_y-base_y
	var lean := Vector3(rng.randf_range(-.07,.07),0,rng.randf_range(-.07,.07))*radius
	var white := Color("#f3f7fb")
	var apex := g.add(Vector3(0,top_y,0)+lean*1.6,Vector3.UP,white if snow else top.lightened(.08))
	var mids := []
	var rims := []
	var lows := []
	var count := points*2
	for i in count:
		var ang := rot+TAU*(i+rng.randf_range(-.18,.18))/count
		var d := Vector3(cos(ang),0,sin(ang))
		var tip_point := i%2 == 0
		var rr := radius*(rng.randf_range(.88,1.12) if tip_point else rng.randf_range(.62,.72))
		var y := base_y-(rng.randf_range(.1,.22)*h if tip_point else -.05*h)
		var nn := (d*(h/radius)*.75+Vector3.UP).normalized()
		var rim := d*rr+Vector3(0,y,0)+lean*.4
		var mid := d*rr*.5+Vector3(0,lerpf(top_y,y,.5)+.07*h,0)+lean
		var mid_col := top
		if snow:
			mid_col = white
		mids.append(g.add(mid,(nn+Vector3.UP*.4),mid_col))
		var rim_col := (tip if tip_point else notch)
		if snow and tip_point:
			rim_col = rim_col.lerp(white,.35)
		rims.append(g.add(rim,nn,rim_col))
		lows.append(g.add(rim,Vector3.DOWN*.8+d*.6,under))
	var below := g.add(Vector3(0,base_y+.32*h,0)+lean*.4,Vector3.DOWN,under.darkened(.25))
	for i in count:
		var j := (i+1)%count
		g.tri(apex,mids[i],mids[j])
		g.tri(mids[i],rims[i],rims[j])
		g.tri(mids[i],rims[j],mids[j])
		g.tri(below,lows[j],lows[i])


## Chamfered box with jittered corners, flat-shaded faces. Faces whose normal
## points up past `top_from` get `top_col` (moss or snow).
static func _stone(g: Geo, xf: Transform3D, half: Vector3, d: float, rng: RandomNumberGenerator, col: Color, top_col: Color, top_from := .62, jitter := .07, sway := 0.0, bands: Array = []) -> void:
	var at := {}
	for axis in 3:
		for sx in [-1,1]:
			for sy in [-1,1]:
				for sz in [-1,1]:
					var s := Vector3(sx,sy,sz)
					var p := (half-Vector3.ONE*d)*s
					p[axis] = s[axis]*half[axis]
					p += Vector3(rng.randf_range(-1,1),rng.randf_range(-1,1),rng.randf_range(-1,1))*jitter*half
					at[Vector4i(axis,sx,sy,sz)] = xf*p
	var centre := xf.origin
	var polys := []
	for axis in 3:
		for s in [-1,1]:
			var ring := []
			for a in [-1,1]:
				for b in [-1,1]:
					var key := [0,0,0]
					key[axis] = s
					key[(axis+1)%3] = a
					key[(axis+2)%3] = b
					ring.append(at[Vector4i(axis,key[0],key[1],key[2])])
			polys.append(ring)
	for k1 in 3:
		for k2 in range(k1+1,3):
			var k3 := 3-k1-k2
			for s1 in [-1,1]:
				for s2 in [-1,1]:
					var ring := []
					for s3 in [-1,1]:
						var key := [0,0,0]
						key[k1] = s1
						key[k2] = s2
						key[k3] = s3
						ring.append(at[Vector4i(k1,key[0],key[1],key[2])])
						ring.append(at[Vector4i(k2,key[0],key[1],key[2])])
					polys.append(ring)
	for sx in [-1,1]:
		for sy in [-1,1]:
			for sz in [-1,1]:
				polys.append([at[Vector4i(0,sx,sy,sz)],at[Vector4i(1,sx,sy,sz)],at[Vector4i(2,sx,sy,sz)]])
	for ring in polys:
		var mid := Vector3.ZERO
		for p in ring:
			mid += p
		mid /= ring.size()
		var up := (mid-centre).normalized().y
		var shade := col.lightened(rng.randf_range(0,.07)) if rng.randf() < .5 else col.darkened(rng.randf_range(0,.08))
		if not bands.is_empty():
			shade = bands[clampi(int((mid.y-centre.y+half.y)/(2.0*half.y)*bands.size()),0,bands.size()-1)]
		if up > top_from:
			shade = top_col
		elif up < -.5:
			shade = col.darkened(.3)
		g.face(ring,shade,centre,sway)


## A grass blade: two-sided, three triangles, normals up so it lights like the ground.
static func _blade(g: Geo, root: Vector3, ang: float, lean: float, length: float, width: float, base: Color, tip: Color) -> void:
	var d := Vector3(cos(ang),0,sin(ang))
	var side := Vector3(-d.z,0,d.x)*width
	var up := Vector3.UP
	var mid := root+d*lean*length*.35+up*length*.55
	var end := root+d*lean*length+up*length*(1.0-.25*lean)
	var a := g.add(root-side,up,base,0.0)
	var b := g.add(root+side,up,base,0.0)
	var c := g.add(mid-side*.7,up,base.lerp(tip,.55),.45)
	var e := g.add(mid+side*.7,up,base.lerp(tip,.55),.45)
	var t := g.add(end,up,tip,1.0)
	g.idx.append_array([a,b,c, b,e,c, c,e,t])


static func _tuft(g: Geo, at: Vector3, blades: int, length: float, rng: RandomNumberGenerator, base: Color, tip: Color) -> void:
	for i in blades:
		var ang := TAU*(i+rng.randf()*.6)/blades
		var off := Vector3(cos(ang),0,sin(ang))*rng.randf_range(.0,.06)
		var t := tip.lerp(Color("#c8c86a"),rng.randf()*.35) if rng.randf() < .3 else tip
		_blade(g,at+off,ang+rng.randf_range(-.4,.4),rng.randf_range(.25,.75),length*rng.randf_range(.6,1.15),rng.randf_range(.035,.05),base,t)


static func _flower(g: Geo, at: Vector3, height: float, petal: Color, heart: Color, rng: RandomNumberGenerator, grow := 1.0, mark := 0.0) -> void:
	var stem := Color("#4d7a34")
	_blade(g,at,rng.randf()*TAU,.15,height,.012,stem,stem.lightened(.15))
	var head := at+Vector3(0,height*.98,0)
	var size := rng.randf_range(.08,.12)*grow
	var centre := g.add(head+Vector3(0,.012,0),Vector3.UP,heart,1.0)
	var ring := []
	var rot := rng.randf()*TAU
	for i in 10:
		var ang := rot+TAU*i/10.0
		var r := size*(1.0 if i%2 == 0 else .45)
		ring.append(g.add(head+Vector3(cos(ang)*r,(.01 if i%2 == 0 else .0),sin(ang)*r),Vector3.UP,petal if i%2 == 0 else petal.lerp(heart,.3),1.0,mark))
	for i in 10:
		g.idx.append_array([centre,ring[i],ring[(i+1)%10]])


static func _ribbed(g: Geo, a: Vector3, length: float, radius: float, ribs: int, ridge: Color, groove: Color, dome := true) -> void:
	# Upright ribbed column from `a` with a rounded top.
	var rings := [[0.0,1.0],[length,1.0]]
	if dome:
		for k in [.45,.78,.95]:
			var ang: float = k*PI*.5
			rings.append([length+sin(ang)*radius*.85,cos(ang)])
	var first := g.v.size()
	for r in rings:
		for i in ribs*2:
			var ang := TAU*i/(ribs*2)
			var d := Vector3(cos(ang),0,sin(ang))
			var k: float = r[1]
			var rr := radius*k*(1.0 if i%2 == 0 else .84)
			var nn := (d*k+Vector3.UP*(1.0-k)*1.4).normalized()
			g.add(a+d*rr+Vector3(0,r[0],0),nn,ridge if i%2 == 0 else groove)
	var per := ribs*2
	for r in rings.size()-1:
		for i in per:
			var j := (i+1)%per
			var p0 := first+r*per
			var p1 := p0+per
			g.tri(p0+i,p0+j,p1+i)
			g.tri(p0+j,p1+j,p1+i)
	if dome:
		var top := g.add(a+Vector3(0,length+radius*.85,0),Vector3.UP,ridge.lightened(.1))
		var last := first+(rings.size()-1)*per
		for i in per:
			g.tri(top,last+i,last+(i+1)%per)


# --- kinds --------------------------------------------------------------------

static func _build(kind: String) -> ArrayMesh:
	var g := Geo.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	var bark := Color("#5b4334")
	var bark_hi := Color("#735540")
	match kind:
		"spruce", "spruce_snow":
			var snow := kind == "spruce_snow"
			g.height = 6.6
			_limb(g,Vector3.ZERO,Vector3(0,1.7,0),.21,.12,6,bark,bark_hi)
			var tiers := [[1.0,3.2,1.58],[2.15,4.3,1.28],[3.3,5.45,.98],[4.45,6.6,.62]]
			for i in tiers.size():
				var t: Array = tiers[i]
				var lift := i/3.0
				_tier(g,t[0],t[1],t[2],7,rng,Color("#3f7f52").lerp(Color("#5a9a5e"),lift),
					Color("#3a7550").lerp(Color("#4f8c58"),lift),Color("#1f4a36"),Color("#1b3a2c"),snow)
		"fir":
			g.height = 7.0
			_limb(g,Vector3.ZERO,Vector3(0,1.4,0),.18,.1,6,bark,bark_hi)
			var tiers := [[.9,3.6,1.3],[2.5,5.3,.98],[4.1,7.0,.66]]
			for i in tiers.size():
				var t: Array = tiers[i]
				var lift := i/2.0
				_tier(g,t[0],t[1],t[2],6,rng,Color("#5f9a4c").lerp(Color("#7fb258"),lift),
					Color("#548d47").lerp(Color("#6aa451"),lift),Color("#2c5a30"),Color("#22432a"))
		"broadleaf":
			g.height = 5.2
			_limb(g,Vector3.ZERO,Vector3(.08,2.5,.04),.24,.14,6,bark,bark_hi)
			_limb(g,Vector3(.05,1.7,0),Vector3(.75,2.85,.25),.09,.05,5,bark,bark_hi)
			_limb(g,Vector3(.06,2.0,0),Vector3(-.55,3.0,-.45),.08,.05,5,bark,bark_hi)
			var low := Color("#2f5d2e")
			var high := Color("#8ab752")
			_blob(g,Vector3(.05,3.55,0),Vector3(1.38,1.05,1.32),low,high,rng)
			_blob(g,Vector3(.95,3.2,.35),Vector3(.86,.74,.84),low,high,rng)
			_blob(g,Vector3(-.78,3.35,-.55),Vector3(.9,.78,.86),low,high,rng)
			_blob(g,Vector3(-.25,4.3,.3),Vector3(.88,.72,.84),low.lightened(.05),high.lightened(.06),rng)
		"birch":
			g.height = 5.4
			var white := Color("#eeeae0")
			var dash := [Color.WHITE,Color.WHITE,Color("#3a3a36"),Color.WHITE,Color.WHITE,Color.WHITE]
			var pts := [Vector3.ZERO,Vector3(.05,1.2,0),Vector3(-.04,2.4,.04),Vector3(.06,3.5,-.03),Vector3(0,4.6,0)]
			for i in pts.size()-1:
				var r0 := lerpf(.11,.05,i/4.0)
				var r1 := lerpf(.11,.05,(i+1)/4.0)
				var cols := dash.duplicate()
				cols.shuffle()
				_limb(g,pts[i],pts[i+1],r0,r1,6,white.darkened(.06 if i == 0 else 0.0),white,cols)
			_limb(g,Vector3(.0,2.7,.02),Vector3(.55,3.4,.1),.04,.025,4,white,white)
			var low := Color("#5c8e36")
			var high := Color("#b6d265")
			_blob(g,Vector3(.15,3.55,.05),Vector3(.72,.95,.7),low,high,rng)
			_blob(g,Vector3(-.3,4.1,-.1),Vector3(.62,.85,.62),low,high,rng)
			_blob(g,Vector3(.1,4.75,.1),Vector3(.5,.7,.5),low,high,rng)
		"dead":
			g.height = 4.4
			var grey := Color("#7d6c5c")
			var light := Color("#9c8a76")
			_limb(g,Vector3.ZERO,Vector3(.1,2.6,0),.2,.11,6,grey,light)
			_limb(g,Vector3(.1,2.6,0),Vector3(.02,3.4,.1),.11,.06,5,light,light)
			_limb(g,Vector3(.08,1.6,0),Vector3(.9,2.7,.3),.08,.03,4,grey,light)
			_limb(g,Vector3(.09,2.2,0),Vector3(-.7,3.6,-.2),.07,.03,4,grey,light)
			_limb(g,Vector3(-.3,2.7,-.08),Vector3(-.5,3.1,.4),.04,.02,4,light,light)
			_limb(g,Vector3(.1,2.4,0),Vector3(.3,3.3,-.6),.05,.02,4,grey,light)
		"pine":
			# Wind-bent mountain pine: a crooked trunk and a ragged cone of
			# small dark pads, heavier on the lee side.
			g.height = 3.9
			var k1 := Vector3(.3,1.0,.05)
			var k2 := Vector3(.05,2.0,.12)
			var k3 := Vector3(.35,3.5,0)
			_limb(g,Vector3.ZERO,k1,.2,.15,6,bark,bark_hi)
			_limb(g,k1,k2,.15,.11,6,bark,bark_hi)
			_limb(g,k2,k3,.11,.05,5,bark,bark_hi)
			var low := Color("#1d3a2c")
			var high := Color("#4a7650")
			var pads := [[Vector3(.95,1.35,.1),Vector3(.72,.3,.6)],[Vector3(-.6,1.75,.3),Vector3(.62,.28,.55)],
				[Vector3(.75,2.3,-.35),Vector3(.6,.27,.52)],[Vector3(-.35,2.75,-.2),Vector3(.52,.25,.48)],
				[Vector3(.5,3.15,.25),Vector3(.45,.24,.42)],[Vector3(.32,3.62,0),Vector3(.34,.3,.32)]]
			for pad in pads:
				var at: Vector3 = pad[0]
				var stem := Vector3(lerpf(k1.x,k3.x,clampf((at.y-1.0)/2.5,0,1)),at.y-.25,0)
				_limb(g,stem,at,.05,.035,4,bark,bark_hi,[],false)
				_blob(g,at,pad[1],low,high,rng,.14)
		"bush", "bush_berry":
			g.height = 1.1
			var low := Color("#355f2b")
			var high := Color("#77a646")
			if kind == "bush_berry":
				low = Color("#3d672f")
				high = Color("#86b04c")
			_blob(g,Vector3(0,.42,0),Vector3(.66,.52,.62),low,high,rng,.1)
			_blob(g,Vector3(.46,.32,.22),Vector3(.46,.4,.46),low,high,rng,.1)
			_blob(g,Vector3(-.38,.36,-.24),Vector3(.5,.42,.46),low,high,rng,.1)
			if kind == "bush_berry":
				var berries := [Color("#e04848"),Color("#f2f0e8"),Color("#f08aa8")]
				for i in 14:
					var u := Vector3(rng.randf_range(-1,1),rng.randf_range(.15,1),rng.randf_range(-1,1)).normalized()
					var p := Vector3(0,.42,0)+u*Vector3(.68,.54,.64)
					var col: Color = berries[i%berries.size()]
					var r := .055
					var pts := [p+Vector3(r,0,0),p-Vector3(r,0,0),p+Vector3(0,r,0),p-Vector3(0,r,0),p+Vector3(0,0,r),p-Vector3(0,0,r)]
					for f in [[0,2,4],[2,1,4],[1,3,4],[3,0,4],[2,0,5],[1,2,5],[3,1,5],[0,3,5]]:
						g.face([pts[f[0]],pts[f[1]],pts[f[2]]],col,p)
		"hummock":
			g.height = .9
			_blob(g,Vector3(0,.02,0),Vector3(.5,.28,.48),Color("#3e5a2a"),Color("#5f7f38"),rng,.08)
			_tuft(g,Vector3(0,.16,0),18,.85,rng,Color("#55752f"),Color("#c3c46c"))
			_tuft(g,Vector3(.24,.08,.12),12,.65,rng,Color("#55752f"),Color("#a6bb58"))
			_tuft(g,Vector3(-.22,.08,-.1),12,.6,rng,Color("#55752f"),Color("#b5c062"))
		"rock", "rock_snow":
			var top := Color("#7f9450") if kind == "rock" else Color("#f1f5f8")
			_stone(g,Transform3D(Basis(Vector3(.2,1,.1).normalized(),.5)*Basis(Vector3(1,0,.3).normalized(),.12),Vector3(0,.02,0)),Vector3(.6,.44,.54),.26,rng,Color("#8a857d"),top,.66 if kind == "rock" else .42,.2)
			_stone(g,Transform3D(Basis(Vector3.UP,.7),Vector3(.58,-.1,.32)),Vector3(.26,.22,.22),.09,rng,Color("#7a7670"),top,.7,.16)
		"rock_sand":
			var sand := [Color("#b06a40"),Color("#c47c4c"),Color("#d39a66")]
			_stone(g,Transform3D(Basis(Vector3(.2,1,.1).normalized(),.5),Vector3(0,.02,0)),Vector3(.6,.42,.54),.22,rng,Color("#c07a4c"),Color("#e0b07a"),.7,.16,0.0,sand)
			_stone(g,Transform3D(Basis(Vector3.UP,.7),Vector3(.58,-.1,.32)),Vector3(.26,.22,.22),.09,rng,Color("#b06a40"),Color("#e0b07a"),.7,.16)
		"hoodoo":
			# Desert stack: banded sandstone with a wide cap.
			var sand := [Color("#a95a36"),Color("#c4744a"),Color("#d99c66"),Color("#b8683f")]
			_stone(g,Transform3D(Basis(),Vector3(0,.7,0)),Vector3(.95,.95,.85),.25,rng,Color("#b8683f"),Color("#d9a46c"),.8,.06,0.0,sand)
			_stone(g,Transform3D(Basis(Vector3.UP,.4),Vector3(.05,2.2,.05)),Vector3(.62,.8,.58),.18,rng,Color("#c4744a"),Color("#d9a46c"),.8,.07,0.0,sand)
			_stone(g,Transform3D(Basis(Vector3.UP,-.3),Vector3(.1,3.25,0)),Vector3(1.05,.32,.9),.14,rng,Color("#8f4c2e"),Color("#c98a58"),.6)
			_stone(g,Transform3D(Basis(Vector3.UP,1.1),Vector3(1.2,.05,.6)),Vector3(.3,.22,.26),.08,rng,Color("#b8683f"),Color("#d9a46c"),.6)
		"cactus":
			g.height = 3.4
			var ridge := Color("#6fae58")
			var groove := Color("#3d7a43")
			_ribbed(g,Vector3(0,-.1,0),2.7,.33,7,ridge,groove)
			# Two "horns": out, then up.
			_limb(g,Vector3(0,1.3,0),Vector3(.62,1.35,0),.17,.17,7,groove,ridge)
			_blob(g,Vector3(.66,1.36,0),Vector3(.19,.19,.19),groove,ridge,rng,.0)
			_ribbed(g,Vector3(.66,1.36,0),.75,.19,6,ridge,groove)
			_limb(g,Vector3(0,1.75,0),Vector3(-.5,1.82,.12),.15,.15,7,groove,ridge)
			_blob(g,Vector3(-.53,1.83,.13),Vector3(.16,.16,.16),groove,ridge,rng,.0)
			_ribbed(g,Vector3(-.53,1.83,.13),.5,.16,6,ridge,groove)
			_flower(g,Vector3(0,2.9,0),.05,Color("#f07ab0"),Color("#ffe066"),rng)
		"cactus_barrel":
			g.height = 1.0
			_ribbed(g,Vector3(0,-.05,0),.35,.42,9,Color("#7cb45e"),Color("#467f45"))
			_flower(g,Vector3(0,.68,0),.03,Color("#ffcf4a"),Color("#f06a3a"),rng)
			_flower(g,Vector3(.12,.66,.05),.03,Color("#ff9a3c"),Color("#ffe066"),rng)
			_stone(g,Transform3D(Basis(),Vector3(.6,0,.2)),Vector3(.18,.12,.15),.05,rng,Color("#c59b6b"),Color("#d8b280"),.6)
		"tumbleweed":
			_ico()
			g.height = 1.0
			var straw := [Color("#b89a62"),Color("#a7854f"),Color("#cdb27a")]
			for shell in 2:
				var radius := .55 if shell == 0 else .4
				var turn := Basis(Vector3(1,.3,.2).normalized(),shell*.9+.2)
				var c := Vector3(0,.48,0)
				# The 30 edges of the base icosahedron (its first 12 points).
				for i in 12:
					for j in range(i+1,12):
						if _ico_v[i].distance_to(_ico_v[j]) < 1.1:
							_limb(g,c+turn*_ico_v[i]*radius,c+turn*_ico_v[j]*radius*1.05,.024,.02,3,straw[i%3],straw[j%3],[],false)
		"drift":
			g.height = 1.0
			_blob(g,Vector3(0,-.12,0),Vector3(1.6,.6,1.05),Color("#9fbcd8"),Color("#ffffff"),rng,.05,0.0)
			_blob(g,Vector3(1.05,-.1,.35),Vector3(.8,.38,.6),Color("#9fbcd8"),Color("#ffffff"),rng,.05,0.0)
		"ice":
			var pale := Color("#bfe2f2")
			var top := Color("#f4fbff")
			_stone(g,Transform3D(Basis(Vector3(0,0,1),.35)*Basis(Vector3.UP,.3),Vector3(0,.55,0)),Vector3(.32,.95,.42),.1,rng,pale,top,.55,.1)
			_stone(g,Transform3D(Basis(Vector3(1,0,0),-.5),Vector3(.5,.3,.45)),Vector3(.26,.6,.3),.08,rng,pale.darkened(.05),top,.55,.1)
			_stone(g,Transform3D(Basis(Vector3(0,0,1),-.7),Vector3(-.55,.25,-.2)),Vector3(.22,.5,.28),.07,rng,pale,top,.55,.1)
		"moss":
			# A few soft cushions with lichen spots.
			g.height = .5
			var lichen := [Color("#b8b45a"),Color("#c99a52"),Color("#9fb860"),Color("#d9d6b0")]
			var low := Color("#3f5c2c")
			var high := Color("#7f9c48")
			_blob(g,Vector3(0,-.02,0),Vector3(.55,.34,.5),low,high,rng,.07,0.0,lichen)
			_blob(g,Vector3(.52,-.03,.3),Vector3(.36,.26,.34),low,high.lightened(.06),rng,.07,0.0,lichen)
			_blob(g,Vector3(-.44,-.04,.3),Vector3(.3,.22,.3),low,high,rng,.07,0.0,lichen)
			_blob(g,Vector3(.1,-.03,-.5),Vector3(.32,.22,.3),low,high.darkened(.05),rng,.07,0.0,lichen)
		"grass":
			# A patch of five tufts about two metres across.
			g.height = .5
			for i in 5:
				var ang := TAU*i/5.0+rng.randf()
				var at := Vector3(cos(ang),0,sin(ang))*rng.randf_range(.15,.95) if i > 0 else Vector3.ZERO
				_tuft(g,at,8,rng.randf_range(.32,.5),rng,Color("#3b6a2a"),Color("#9cc65a"))
		"flowers":
			g.height = .7
			var palette := [[Color("#fbfbf4"),Color("#ffd23f")],[Color("#ffd84a"),Color("#f08b2c")],
				[Color("#f58fb6"),Color("#ffe8a0")],[Color("#8fb0ff"),Color("#fff1a8")]]
			for i in 9:
				var ang := TAU*i/9.0+rng.randf()
				var at := Vector3(cos(ang),0,sin(ang))*rng.randf_range(.05,.85)
				# White petals take the spot's colour (instance custom data);
				# a few strays keep their own.
				if rng.randf() < .75:
					_flower(g,at,rng.randf_range(.42,.62),Color("#fbfbf4"),Color("#ffd23f"),rng,1.35,1.0)
				else:
					var pair: Array = palette[rng.randi()%palette.size()]
					_flower(g,at,rng.randf_range(.38,.55),pair[0],pair[1],rng,1.2)
			_tuft(g,Vector3(.3,0,-.2),6,.38,rng,Color("#3b6a2a"),Color("#9cc65a"))
			_tuft(g,Vector3(-.35,0,.25),6,.34,rng,Color("#3b6a2a"),Color("#9cc65a"))
		"tuft":
			g.height = .4
			_tuft(g,Vector3.ZERO,7,.34,rng,Color("#43702e"),Color("#a2c75c"))
		"tuft_flower":
			g.height = .4
			_tuft(g,Vector3.ZERO,5,.3,rng,Color("#43702e"),Color("#a2c75c"))
			_flower(g,Vector3(.05,0,.03),.34,Color("#fbfbf4"),Color("#ffd23f"),rng)
			_flower(g,Vector3(-.06,0,-.04),.27,Color("#ffd84a"),Color("#f08b2c"),rng)
	return g.commit(material(kind))

