extends RefCounted
## Where plants, rocks and grass stand around the camera: instance buffers for
## the MultiMeshes of terrain_view.gd. Runs on its worker thread.

const Ground := preload("res://scripts/flight/patch_ground.gd")
## v22 flora: the Flora kinds placed here (scripts/flight/flora.gd).
const DECOR := ["spruce","fir","spruce_snow","broadleaf","birch","dead","pine","cactus","hoodoo",
	"bush","bush_berry","hummock","rock","rock_snow","rock_sand","tumbleweed","drift","ice","moss","cactus_barrel"]
const GRASS := ["grass","flowers"]
const LEGACY := ["trunk","cone","crown","shrub","rock"]   # pre-v22 kinds, for the placement trace
const CELL := 96.0            # scatter cell size
const SPAN := 5               # scatter cells on each side of the camera
const STEP := 6.0               # lattice of the finest terrain ring (terrain_view.BASE)
## Share of the 13 candidates per cell kept, by Terrain.Biome.
const DENSITY := [1.0,.55,.86,.85]
const GRASS_CELL := 18.0        # grass window step, a multiple of STEP
const GRASS_SPAN := 3           # grass cells on each side of the camera (>= 54 m reach)
const GRASS_PER_CELL := 48      # patches per grass cell at full vegetation
const GRASS_SHARE := [1.0,0.0,0.0,.4]
## Flower spot colours (white petals times this), one per grass cell.
const PETALS := [Color("#ffffff"),Color("#ffe066"),Color("#ff9cc6"),Color("#a9c2ff"),Color("#d7a8ff"),Color("#ffffff")]
## The near grass layer adds objects, so it stays out of the locked zone.
const GRASS_IN_LOCKED := true

var ground: Ground
var flower_noise := FastNoiseLite.new()
var grove_noise := FastNoiseLite.new()
var force_biome: int = -1     # tests and renders: biome for every unlocked cell
var trace: bool = false       # tests: also return the pre-v22 rows


func _init(patch: Ground) -> void:
	ground = patch
	flower_noise.seed = 4127
	flower_noise.frequency = 1.0/70.0
	grove_noise.seed = 2609
	grove_noise.frequency = 1.0/700.0
	grove_noise.fractal_octaves = 2


## v22 flora: vegetation around the camera, one MultiMesh per Flora kind.
## Inside Terrain.locked (30 km + 6 km fade around the pad and stations) every
## cell runs the pre-v22 generator unchanged: same seeds, same random draws,
## same spots, sizes and turns. Only the look of each object changes (which
## Flora model, a slight lean, a tint). Beyond it, cells follow Terrain.biome().
## With `trace` on, the pre-v22 rows are also returned (tools/check_flora.gd).
func scatter(a: PackedFloat64Array, f: Basis, center: Vector2i) -> Dictionary:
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
			if ground.radius<100000 and _frozen_cell(a,f,ci,cj,rng,look,buffers): continue
			if ground.radius<100000:
				for i in 12:
					var s := ground.point(a,f,(ci+rng.randf())*CELL,(cj+rng.randf())*CELL,0.0)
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


## Kryos beyond the plain of the flag: every country has its own small things. False: not such a country.
func _frozen_cell(a: PackedFloat64Array, f: Basis, ci: int, cj: int, rng: RandomNumberGenerator, look: RandomNumberGenerator, buffers: Dictionary) -> bool:
	var u0 := (ci+.5)*CELL
	var v0 := (cj+.5)*CELL
	var mid := Vector3(a[0]+f.x.x*u0+f.z.x*v0,a[1]+f.x.y*u0+f.z.y*v0,a[2]+f.x.z*u0+f.z.z*v0).normalized()
	var land := KryosRegions.at(mid)
	if land<0: return false
	var near: Dictionary = KryosRegions.LIST[KryosRegions.nearest(mid)]
	var clear: float = near.flat if mid.distance_to(near.dir)*75000.0<near.flat+CELL else 0.0
	var clump := clampf(grove_noise.get_noise_3d(mid.x*75000.0,mid.y*75000.0,mid.z*75000.0)*1.4+.5,0.0,1.0)
	var count: int = [22,13,6,24,19,24][land]
	for i in int(count*(.35+1.3*clump)):
		var s := ground.point(a,f,(ci+rng.randf())*CELL,(cj+rng.randf())*CELL,0.0)
		var place := Vector3(s[0]-a[0],s[1]-a[1],s[2]-a[2])
		var pick := rng.randf()
		var size := .22+pow(rng.randf(),2.6)*2.9
		var turn := f*Basis(Vector3.UP,rng.randf()*TAU)
		if clear>0.0 and Vector3(s[0],s[1],s[2]).normalized().distance_to(near.dir)*75000.0<clear: continue
		match land:
			0:      # splintered dark rock, snow in its lee
				if pick<.72: _push(buffers.rock_snow,turn.scaled_local(Vector3(.8,look.randf_range(.7,1.9),.9)*size*1.5),place,Color("#7c8494"))
				else: _push(buffers.drift,turn.scaled_local(Vector3(1.4,.6,1.0)*size),place,Color("#e4edf6"))
			1:      # plates that froze on edge, blown snow
				if pick<.6:
					var tilt := Basis(Vector3.RIGHT,look.randf_range(-.5,.5))
					_push(buffers.ice,(turn*tilt).scaled_local(Vector3(2.4,look.randf_range(.5,1.3),.5)*size),place,Color("#8fc4dc"))
				else: _push(buffers.drift,turn.scaled_local(Vector3(2.6,.32,.9)*size),place,Color("#e8f2fa"))
			2:      # low drifts, now and then a stone that fell from somewhere
				if pick<.8: _push(buffers.drift,turn.scaled_local(Vector3(2.2,.45,1.1)*size),place,Color("#f4f4f0"))
				else: _push(buffers.rock,turn.scaled_local(Vector3.ONE*size*.7),place,Color("#5e5a5c"))
			3:      # rubble and towers of old ice
				if Vector3(s[0],s[1],s[2]).normalized().distance_to(near.dir)*75000.0<470.0:      # the stony bowl round the cave
					_push(buffers.rock,turn.scaled_local(Vector3(1.0,look.randf_range(.55,1.1),1.2)*size*(.7 if pick<.7 else 1.5)),place,[Color("#6d6f76"),Color("#5b5c63"),Color("#7d7b7c")][look.randi()%3])
				elif pick<.55: _push(buffers.rock_snow,turn.scaled_local(Vector3(1.0,.8,1.2)*size*1.6),place,Color("#8b929e"))
				elif pick<.85: _push(buffers.ice,turn.scaled_local(Vector3(1.0,look.randf_range(1.0,2.6),1.0)*size*1.3),place,Color("#7fbdd8"))
				else: _push(buffers.drift,turn.scaled_local(Vector3(1.3,.7,1.0)*size),place,Color("#dce9f3"))
			4:      # crusts and warm stones
				if pick<.7: _push(buffers.rock,turn.scaled_local(Vector3(1.4,.5,1.2)*size),place,Color("#c98a58") if look.randf()<.6 else Color("#b8a45e"))
				else: _push(buffers.rock_snow,turn.scaled_local(Vector3(1.0,.7,1.0)*size),place,Color("#c7a88a"))
			5:      # shards
				if pick<.8:
					for k in 3:
						var lean_ := Basis(Vector3(look.randf()-.5,0,look.randf()-.5).normalized(),look.randf_range(.1,.7))
						var aside := (f.x*look.randf_range(-.8,.8)+f.z*look.randf_range(-.8,.8))*size
						_push(buffers.ice,(turn*lean_).scaled_local(Vector3(.36,look.randf_range(.8,2.0),.36)*size),place+aside-f.y*.1*size,[Color("#a884ff"),Color("#d59bff"),Color("#86c8ff")][look.randi()%3])
				else: _push(buffers.rock_snow,turn.scaled_local(Vector3(1.1,.7,1.0)*size),place,Color("#8f7fb0"))
	return true


## Placement for tests: the pre-v22 rows (trunk, cone, crown, shrub, rock).
func legacy_scatter(a: PackedFloat64Array, f: Basis, center: Vector2i) -> Dictionary:
	trace = true
	var out := scatter(a,f,center)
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
		var s := ground.point(a,f,u,v,0.0)
		var e := s[3]
		if e<Terrain.SEA+.8 or Terrain.pad_distance(s[0],s[1],s[2])<260.0 or Stations.clear_of_trees(s[0],s[1],s[2]):
			continue
		var east := ground.point(a,f,u+3.0,v,0.0)
		var north := ground.point(a,f,u,v+3.0,0.0)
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
			_push(buffers.rock,spin*Basis.from_scale(shape*size),at+up*.15*size,tint(tone,look,.03))
		elif e<Terrain.SEA+5.0 or pick<.42:
			if trace:
				_push(legacy.shrub,spin.scaled(Vector3(1,.62,.85)*size),at+up*.38*size,Color(.33+tone,.45+tone,.22+tone))
			var r := look.randf()
			var kind := "bush" if r<.55 else ("bush_berry" if r<.7 else "hummock")
			var shape := Vector3(1,.8,.9) if kind!="hummock" else Vector3.ONE*1.15
			_push(buffers[kind],spin*lean(look,.08)*Basis.from_scale(shape*size),at-up*.04,tint(tone,look,.06))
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
			_push(buffers[kind],spin*lean(look,.07)*Basis.from_scale(Vector3(1,stretch,1)*tall),at-up*.12,tint(tone,look,.07))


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
		var s := ground.point(a,f,u,v,0.0)
		var e := s[3]
		if e<Terrain.SEA+.8 or Stations.clear_of_trees(s[0],s[1],s[2]):
			continue
		if Vector3(s[0],s[1],s[2]).normalized().distance_to(Terrain.CRATER_DIR)*ground.radius < Terrain.CRATER_RADIUS:
			continue
		var biome := force_biome if force_biome>=0 else ground.shaper.biome(s[0],s[1],s[2])
		if keep>DENSITY[biome]:
			continue
		var east := ground.point(a,f,u+3.0,v,0.0)
		var north := ground.point(a,f,u,v+3.0,0.0)
		var steep := clampf((absf(east[3]-e)+absf(north[3]-e))/4.2,0,1)
		var up := Vector3(s[0],s[1],s[2]).normalized()
		var spin := Basis(Quaternion(Vector3.UP,up))*Basis(Vector3.UP,turn)
		var at := Vector3(s[0]-a[0],s[1]-a[1],s[2]-a[2])
		var kind := ""
		var shape := Vector3.ONE*size
		var lift := 0.0
		var slant := .06
		match biome:
			Terrain.Biome.SNOW:
				if steep>.42 or pick<.2:
					kind = "rock_snow"
					shape = Vector3(look.randf_range(.8,2.0),look.randf_range(.6,1.3),look.randf_range(.8,1.8))*size
					lift = .15*size
				elif pick<.58-.3*grove:
					kind = "drift"
					shape = Vector3(look.randf_range(.8,1.4),look.randf_range(.6,1.1),look.randf_range(.8,1.3))*size
					slant = .03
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
					slant = .02
				elif pick<.63:
					kind = "cactus"
					shape = Vector3(1,look.randf_range(.85,1.3),1)*size
					slant = .1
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
					slant = .03
				elif pick<.92 or e>900:
					kind = "pine"
					shape = Vector3(1,look.randf_range(.8,1.15),1)*size*1.3
					slant = .12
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
		_push(buffers[kind],spin*lean(look,slant)*Basis.from_scale(shape),at+up*lift,tint(tone,look,.07))
		if kind=="rock_sand" and steep<.18:
			# Loose chips beside sandstone blocks. Follow the local slope.
			for k in 3:
				var angle := turn+k*2.35
				var offset := Vector2(cos(angle),sin(angle))*(.8+.46*k)*size
				var rise := ((east[3]-e)*offset.x+(north[3]-e)*offset.y)/3.0
				var place := at+f.x*offset.x+f.z*offset.y+up*rise
				var chip := spin.rotated(up,angle).scaled_local(shape*(.32-.075*k))
				_push(buffers[kind],chip,place,tint(tone,look,.09))


## v22 flora: grass patches and flower spots in a small window around the
## camera (GRASS_CELL squares). Heights follow the finest terrain ring
## (6 m lattice, same triangle split as terrain_view.gd) so the tufts sit on the
## drawn ground. Never inside the locked zone unless GRASS_IN_LOCKED.
func grass(a: PackedFloat64Array, f: Basis, center: Vector2i, density: float) -> Dictionary:
	var buffers := {}
	for kind in GRASS:
		buffers[kind] = PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	var steps := int(GRASS_CELL/STEP)
	var side := steps+1
	var grid := PackedFloat32Array()
	grid.resize(side*side)
	for gj in range(center.y-GRASS_SPAN,center.y+GRASS_SPAN+1):
		for gi in range(center.x-GRASS_SPAN,center.x+GRASS_SPAN+1):
			var u0 := gi*GRASS_CELL
			var v0 := gj*GRASS_CELL
			if not GRASS_IN_LOCKED and _locked_cell(a,f,u0+GRASS_CELL*.5,v0+GRASS_CELL*.5,GRASS_CELL):
				continue
			var mid := ground.point(a,f,u0+GRASS_CELL*.5,v0+GRASS_CELL*.5,0.0)
			if Stations.clear_of_trees(mid[0],mid[1],mid[2]):
				continue
			var biome := force_biome if force_biome>=0 else ground.shaper.biome(mid[0],mid[1],mid[2])
			var share: float = GRASS_SHARE[biome]
			if share<=0.0:
				continue
			for j in side:
				for i in side:
					grid[j*side+i] = ground.point(a,f,u0+i*STEP,v0+j*STEP,0.0)[3]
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
					du = (e10-e00)/STEP
					dv = (e01-e00)/STEP
				else:
					e = e11+(e01-e11)*(1.0-x)+(e10-e11)*(1.0-y)
					du = (e11-e01)/STEP
					dv = (e11-e10)/STEP
				if e<Terrain.SEA+1.2 or e>760.0 or absf(du)+absf(dv)>.9:
					continue
				var u := u0+fu*STEP
				var v := v0+fv*STEP
				var px := a[0]+f.x.x*u+f.z.x*v
				var py := a[1]+f.x.y*u+f.z.y*v
				var pz := a[2]+f.x.z*u+f.z.z*v
				if py>0 and Terrain.port_paving(px,pz):
					continue
				var k := (ground.radius+e)/sqrt(px*px+py*py+pz*pz)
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
static func tint(tone: float, look: RandomNumberGenerator, hue: float) -> Color:
	return shade(1.0+tone*1.8,look,hue)


static func shade(k: float, look: RandomNumberGenerator, hue: float) -> Color:
	var h := look.randf_range(-hue,hue)
	return Color(k*(1.0+h),k*(1.0+h*.25),k*(1.0-h*.9))


static func lean(look: RandomNumberGenerator, most: float) -> Basis:
	var ang := look.randf()*TAU
	return Basis(Vector3(cos(ang),0,sin(ang)),look.randf_range(0,most))


static func _push(buffer: PackedFloat32Array, b: Basis, o: Vector3, c: Color) -> void:
	buffer.append_array([b.x.x,b.y.x,b.z.x,o.x,b.x.y,b.y.y,b.z.y,o.y,b.x.z,b.y.z,b.z.z,o.z,c.r,c.g,c.b,1.0])
