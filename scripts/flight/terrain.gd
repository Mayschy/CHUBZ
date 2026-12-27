class_name Terrain
extends RefCounted
## Provides deterministic Chubterra elevations and surface colors for physics and rendering.
## The pad and its immediate surroundings stay flat.
##
## v0.0.22 biomes. Directions on the planet: the pad is +Y, north is +Z (the map's
## pole axis), east is +X. Four regions, all far from the pad and Kettle Flats:
##   SNOW    both polar caps from ~48 deg latitude (full snow beyond ~59 deg):
##           snow hills, frozen lakes, sea ice with pressure ridges and open leads
##           at the edge; an ice sheet with ice cliffs around the north pole.
##   DESERT  east-north-east of the pad, centred 19N 86E: dunes, mesas with
##           canyons, dry washes, clay pans where other regions have lakes.
##   ALPINE  north-west, centred 40N 60W, running into the north snow cap:
##           dark volcanic highland with sharp peaks, four volcanoes with
##           craters, glaciers.
## Both sit in the daylit hemisphere of the default "day" sun (subsolar point
## ~32N 23E), so they are seen in good light; the sun never moves on Chubterra.
##   TEMPERATE everywhere else (and always within Terrain.LOCK of the pad and
##           Kettle Flats, where nothing changed since v0.0.21).
## Everything is computed from planet coordinates, so there are no seams at map
## tiles or at the poles. Borders are wide noisy blends (biome_weights()).

const RADIUS := 300000.0
const SEA := -6.0
const TOP := 4000.0
const FLAT := 560.0       # great-circle metres from the pad kept at datum level
const BLEND := 4600.0     # rolling hills are fully developed beyond this distance
# Unit direction at DESERT_AT. Chord distance retains precision at metre scales.
const CRATER_DIR := Vector3(.94321534,.06595604,.32556815)
const CRATER_RADIUS := 100.0
const DESERT_AT := Vector2(19.0,86.0)     # v0.0.22 region centres: latitude, longitude
const ALPINE_AT := Vector2(40.0,-60.0)

static var _main: Terrain

var hills := FastNoiseLite.new()
var ridges := FastNoiseLite.new()
var basins := FastNoiseLite.new()
var continents := FastNoiseLite.new()
var grain := FastNoiseLite.new()
# v0.0.22 biomes
var drift := FastNoiseLite.new()     # biome borders (very low frequency)
var patches := FastNoiseLite.new()   # colour patches, ~2 km
var mesas := FastNoiseLite.new()     # desert mesas; polar ice-cliff wiggle
var dunes := FastNoiseLite.new()     # dune crest warp; polar floe pattern
var washes := FastNoiseLite.new()    # dry riverbeds and canyons
var peaks := FastNoiseLite.new()     # sharp alpine ridges
var floes := FastNoiseLite.new()     # pressure ridges on sea ice

# Region frames (unit vectors in the planet frame), built in _init.
var desert_c: Vector3
var desert_e: Vector3
var desert_n: Vector3
var alpine_c: Vector3
var alpine_e: Vector3
var alpine_n: Vector3
var wind: Vector3          # dune-forming wind, tangent at the desert centre
var wind2: Vector3
var volcanoes: Array = []  # [direction, height m, radius m, east, north]
var legacy_dirs := PackedVector3Array()
var station_dirs := PackedVector3Array()
## Left behind by shade() for the soil shader: cover of snow, sand and basalt, and how much
## of the ground is mesa rock (desert) or volcanic cone (highland).
var cover := Vector3.ZERO
var feature := 0.0


## Shared instance for the main thread. Worker threads build their own.
static func main() -> Terrain:
	if _main == null:
		_main = Terrain.new()
	return _main


func _init() -> void:
	continents.seed = 953
	continents.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	continents.frequency = 1.0/147000.0
	continents.fractal_octaves = 4
	continents.fractal_gain = .43
	hills.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	hills.seed = 7741
	hills.frequency = 1.0/8800.0
	hills.fractal_type = FastNoiseLite.FRACTAL_FBM
	hills.fractal_octaves = 4
	hills.fractal_lacunarity = 2.07
	hills.fractal_gain = .4
	ridges.noise_type = FastNoiseLite.TYPE_SIMPLEX
	ridges.seed = 2213
	ridges.frequency = 1.0/19000.0
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridges.fractal_octaves = 2
	basins.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	basins.seed = 991
	basins.frequency = 1.0/11000.0
	basins.fractal_type = FastNoiseLite.FRACTAL_FBM
	basins.fractal_octaves = 2
	grain.noise_type = FastNoiseLite.TYPE_VALUE_CUBIC
	grain.seed = 51
	grain.frequency = 1.0/90.0
	grain.fractal_octaves = 2
	_init_biomes()


func _init_biomes() -> void:
	drift.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	drift.seed = 4401
	drift.frequency = 1.0/120000.0
	drift.fractal_octaves = 4
	drift.fractal_gain = .6
	patches.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	patches.seed = 919
	patches.frequency = 1.0/1900.0
	patches.fractal_octaves = 2
	mesas.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	mesas.seed = 6113
	mesas.frequency = 1.0/7600.0
	mesas.fractal_octaves = 3
	mesas.fractal_gain = .5
	dunes.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	dunes.seed = 3307
	dunes.frequency = 1.0/2700.0
	dunes.fractal_type = FastNoiseLite.FRACTAL_NONE
	washes.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	washes.seed = 8821
	washes.frequency = 1.0/15000.0
	washes.fractal_octaves = 3
	washes.fractal_gain = .45
	peaks.noise_type = FastNoiseLite.TYPE_SIMPLEX
	peaks.seed = 5150
	peaks.frequency = 1.0/10500.0
	peaks.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	peaks.fractal_octaves = 3
	peaks.fractal_gain = .48
	floes.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	floes.seed = 7272
	floes.frequency = 1.0/950.0
	floes.fractal_octaves = 2
	var f := _frame(DESERT_AT.x,DESERT_AT.y)
	desert_c = f[0]
	desert_e = f[1]
	desert_n = f[2]
	f = _frame(ALPINE_AT.x,ALPINE_AT.y)
	alpine_c = f[0]
	alpine_e = f[1]
	alpine_n = f[2]
	# Trade wind from the north-east: transverse dunes run NW-SE.
	wind = (desert_e*cos(deg_to_rad(205.0))+desert_n*sin(deg_to_rad(205.0))).normalized()
	wind2 = (desert_e*cos(deg_to_rad(285.0))+desert_n*sin(deg_to_rad(285.0))).normalized()
	# Volcanoes: offset east/north from the highland centre (degrees), height, radius.
	for v in [[-6.5,3.0,2350.0,17000.0],[5.0,-4.5,2100.0,14000.0],[8.0,-4.5,1800.0,12000.0],[-9.0,-2.0,1950.0,13000.0]]:
		var d: Vector3 = (alpine_c+alpine_e*tan(deg_to_rad(v[0]))+alpine_n*tan(deg_to_rad(v[1]))).normalized()
		var east := Vector3(0,0,1).cross(d).normalized()
		volcanoes.append([d,v[2],v[3],east,d.cross(east)])
	for s in Stations.LEGACY:
		legacy_dirs.append(Stations.direction(s))
	for s in Stations.LIST:
		station_dirs.append(Stations.direction(s))


## Unit direction, east and north for a latitude/longitude in degrees
## (the map's convention: lon = atan2(x, y), lat = asin(z)).
static func _frame(lat: float, lon: float) -> Array:
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	var c := Vector3(cos(la)*sin(lo),cos(la)*cos(lo),sin(la))
	var e := Vector3(cos(lo),-sin(lo),0.0)
	var n := Vector3(-sin(la)*sin(lo),-sin(la)*cos(lo),cos(la))
	return [c,e,n]


## v0.0.22 biomes. Terrain.biome() picks one for vegetation, shading and the map.
enum Biome {TEMPERATE, SNOW, DESERT, ALPINE}
## Nothing may change within this great-circle distance of the launch pad and
## of Kettle Flats (Hopper landings are calibrated there):
## tools/check_terrain_lock.gd compares against tools/terrain_baseline.json.
const LOCK := 30000.0


## 1 inside LOCK of the pad or a station, 0 well outside (new features fade in
## between LOCK and LOCK + 6 km). Multiply every v0.0.22 change by (1 - locked).
static func locked(x: float, y: float, z: float) -> float:
	var p := Vector3(x,y,z)
	var d := pad_distance(x,y,z)
	for s in Stations.LEGACY:
		d = minf(d,Stations.distance(s,p))
	return 1.0-smoothstep(LOCK,LOCK+6000.0,d)


## Same as locked() for a unit direction, with the station directions cached
## per instance (hot path).
func _locked(x: float, y: float, z: float) -> float:
	var best := y
	for d in legacy_dirs:
		best = maxf(best,x*d.x+y*d.y+z*d.z)
	if best<.9928:    # cos((LOCK + 6 km)/RADIUS)
		return 0.0
	return 1.0-smoothstep(LOCK,LOCK+6000.0,RADIUS*acos(clampf(best,-1.0,1.0)))


## Biome at a planet-centred point: the strongest of biome_weights(), so the
## dominant one across a border. Locked ground is always TEMPERATE.
## Cheap (one noise sample at most) and safe to call from worker threads on
## the thread's own Terrain instance.
func biome(x: float, y: float, z: float) -> int:
	var w := biome_weights(x,y,z)
	var best := Biome.TEMPERATE
	var most := 1.0-w.x-w.y-w.z
	if w.x>most:
		best = Biome.SNOW
		most = w.x
	if w.y>most:
		best = Biome.DESERT
		most = w.y
	if w.z>most:
		best = Biome.ALPINE
	return best


func biome_v(p: Vector3) -> int:
	return biome(p.x,p.y,p.z)


## Share of each new biome at a point: x = SNOW, y = DESERT, z = ALPINE, the rest
## (1 - x - y - z) is TEMPERATE. Depends on the direction only, so it is the
## same at any height. Zero within Terrain.LOCK of the pad and Kettle Flats.
func biome_weights(x: float, y: float, z: float) -> Vector3:
	var r := sqrt(x*x+y*y+z*z)
	if r<=0.0:
		return Vector3.ZERO
	return _weights(x/r,y/r,z/r)


## biome_weights() for a unit direction.
func _weights(dx: float, dy: float, dz: float) -> Vector3:
	var az := absf(dz)
	var cd := dx*desert_c.x+dy*desert_c.y+dz*desert_c.z
	var ca := dx*alpine_c.x+dy*alpine_c.y+dz*alpine_c.z
	# Most of the planet (the pad side, between the polar circles) is quick.
	if az<.5 and cd<.66 and ca<.8:
		return Vector3.ZERO
	# Clamped so the quick test above stays exact.
	var n := clampf(drift.get_noise_3d(dx*RADIUS,dy*RADIUS,dz*RADIUS),-.7,.7)
	var w := Vector3.ZERO
	if az>=.5:
		w.x = smoothstep(.75,.81,az+.34*n)
	if cd>=.66:
		var u := (dx*desert_e.x+dy*desert_e.y+dz*desert_e.z)/cd/.7265
		var v := (dx*desert_n.x+dy*desert_n.y+dz*desert_n.z)/cd/.4245
		w.y = 1.0-smoothstep(.66,.92,sqrt(u*u+v*v)+.8*n)
	if ca>=.8:
		var u := (dx*alpine_e.x+dy*alpine_e.y+dz*alpine_e.z)/ca/.4877
		var v := (dx*alpine_n.x+dy*alpine_n.y+dz*alpine_n.z)/ca/.3057
		w.z = 1.0-smoothstep(.66,.92,sqrt(u*u+v*v)-.8*n)
	var sum := w.x+w.y+w.z
	if sum<=0.0:
		return w
	if sum>1.0:
		w /= sum
	# The regions keep well away from the pad and Kettle Flats: their noisy
	# borders are pushed back near them (no round bites), and nothing at all
	# comes within 150 km (which also covers Terrain.locked()).
	var best := dy
	for d in legacy_dirs:
		best = maxf(best,dx*d.x+dy*d.y+dz*d.z)
	if best>.4536:       # cos(330 km / RADIUS)
		var far := RADIUS*acos(minf(best,1.0))
		var keep := smoothstep(150000.0,175000.0,far)
		if keep<=0.0:
			return Vector3.ZERO
		w = _shares(dx,dy,dz,az,cd,ca,n,.42*(1.0-smoothstep(120000.0,330000.0,far)))
		w *= keep*(1.0-_locked(dx,dy,dz))
	return w


## Biome shares from the region shapes (same as inline in _weights()); `push`
## pulls the borders back.
func _shares(dx: float, dy: float, dz: float, az: float, cd: float, ca: float, n: float, push: float) -> Vector3:
	var w := Vector3.ZERO
	if az>=.5:
		w.x = smoothstep(.75,.81,az+.34*n-push)
	if cd>=.66:
		var u := (dx*desert_e.x+dy*desert_e.y+dz*desert_e.z)/cd/.7265   # tan 36
		var v := (dx*desert_n.x+dy*desert_n.y+dz*desert_n.z)/cd/.4245   # tan 23
		w.y = 1.0-smoothstep(.66,.92,sqrt(u*u+v*v)+.8*n+push)
	if ca>=.8:
		var u := (dx*alpine_e.x+dy*alpine_e.y+dz*alpine_e.z)/ca/.4877   # tan 26
		var v := (dx*alpine_n.x+dy*alpine_n.y+dz*alpine_n.z)/ca/.3057   # tan 17
		w.z = 1.0-smoothstep(.66,.92,sqrt(u*u+v*v)-.8*n+push)
	var sum := w.x+w.y+w.z
	if sum>1.0:
		w /= sum
	return w


## Great-circle distance from the pad (planet +Y) for a planet-centred point.
# Home spaceport in pad metres, including a margin for the width of grass clumps.
static func port_paving(x: float, z: float) -> bool:
	return (x*x+z*z<15.0*15.0
		or (absf(x)<6 and z<0 and z>-90)
		or (absf(x)<83 and z<-16 and z>-47)
		or (absf(absf(x)-19)<2 and z<-7 and z>-17)
		or (x>-67 and x<-27 and z<-45 and z>-87)
		or (x>23 and x<49 and z<-45 and z>-64))


static func pad_distance(x: float, y: float, z: float) -> float:
	return RADIUS*atan2(sqrt(x*x+z*z),y)


## Elevation above the datum sphere, in metres, for a planet-centred point.
## v0.0.20: station plateaus (Stations.flatten) are levelled on top.
static var icy := false

## Level of the water here. Kryos has none, however deep one falls.
static func tide() -> float:
	return -1.0e6 if icy else SEA

## Broad ice plains between folded ridges. Sample the same unit direction
## for collision tiles and the concentric render meshes.
static func frost(p: Vector3) -> float:
	var n := p.normalized()
	var a := sin(n.x*24+n.z*14)*cos(32*n.y-8*n.x)
	var b := sin(n.z*91+n.x*47)*sin(n.y*76-n.z*34)
	var crags := absf(sin(n.z*370+n.y*80)*cos(n.x*210))
	var ridge := pow(maxf(0,a+.28*b),2)*(620+48*crags)
	var near := n.dot(KryosRegions.FLAG)
	if near<KryosRegions.PURE: return KryosRegions.shape(n,ridge,4*b)
	var e := 45.0+ridge+4*b
	return KryosLands.shape(n,e) if near>KryosLands.NEAR else e

func elevation(x: float, y: float, z: float) -> float:
	if icy: return frost(Vector3(x,y,z))
	var e := _raw(x,y,z)
	# v0.0.22: Stations.flatten() only matters within its BLEND radius; skip the
	# (comparatively slow) call elsewhere. Same result either way.
	var r := sqrt(x*x+y*y+z*z)
	if r>0 and x*CRATER_DIR.x+y*CRATER_DIR.y+z*CRATER_DIR.z > r*.999999:
		var distance := Vector3(x/r,y/r,z/r).distance_to(CRATER_DIR)*RADIUS
		# Level impact floor, raised lip, blend back into the original dunes.
		var profile := 104.0+32.0*smoothstep(.22,.91,distance/CRATER_RADIUS)
		return lerpf(profile,e,smoothstep(.94,1.35,distance/CRATER_RADIUS))
	for d in station_dirs:
		if (x*d.x+y*d.y+z*d.z)>r*.99984:     # cos((Stations.BLEND + 100 m) / RADIUS)
			return Stations.flatten(x,y,z,e)
	return e


func _raw(x: float, y: float, z: float) -> float:
	var distance := pad_distance(x,y,z)
	var flat := smoothstep(FLAT,BLEND,distance)
	if flat<=0.0:
		return 0.0
	var k := RADIUS/sqrt(x*x+y*y+z*z)
	x *= k
	y *= k
	z *= k
	var a := hills.get_noise_3d(x,y,z)
	var ridge := ridges.get_noise_3d(x,y,z)*.5+.5
	var t := clampf(.47+.86*a,0.0,1.0)
	# Rolling lowlands, then ridged massifs that only rise out of high ground.
	var land := 16.0+590.0*t*t+560.0*smoothstep(.4,.88,t)*ridge*ridge
	land = clampf(land,0.0,1000.0)
	# Lakes sit in low valleys only.
	var b := basins.get_noise_3d(x,y,z)
	var lake := smoothstep(-.14,-.42,b)*(1.0-smoothstep(.22,.5,t))
	land = lerpf(land,SEA-34.0,lake)
	if distance<54000.0:
		return land*flat
	# Curving mountain chain northeast of the pad. Work in planet coordinates
	# so the same ridges cross map tiles and the poles without seams.
	var belt := 0.0
	if y>210000.0:
		var along := (x-z)*.7071
		var across := (x+z)*.7071-115000.0-9600.0*sin(along/23000.0)
		belt = (1.0-smoothstep(52000,90000,absf(along)))*(1.0-smoothstep(4000,42000,absf(across+5200*a)))
		land = lerpf(land,550.0+2900.0*ridge*ridge+600.0*t,belt)
	var shelf := continents.get_noise_3d(x,y,z)+.065*a
	var sea := (1.0-smoothstep(-.16,-.015,shelf))*smoothstep(54000,98000,distance)
	sea *= 1.0-smoothstep(0,.28,belt)
	var e := minf(TOP,lerpf(land,SEA-34.0,sea))
	# v0.0.22 biomes (all zero on the pad side of the planet).
	var w := _weights(x/RADIUS,y/RADIUS,z/RADIUS)
	if w.x>0.0:
		e = lerpf(e,_polar(x,y,z,a,t,ridge,lake,shelf,w.x),w.x)
	if w.y>0.0:
		e = lerpf(e,_desert(x,y,z,t,b,shelf),w.y)
	if w.z>0.0:
		e = lerpf(e,_alpine(x,y,z,a,t,ridge,shelf),w.z)
	return e


## Smoothly squeezes anything above 3400 m under TOP.
static func _cap(e: float) -> float:
	if e<=3400.0:
		return e
	var over := e-3400.0
	return 3400.0+over/(1.0+over/(TOP-3400.0))


# --- v0.0.22 relief of the new regions (x, y, z are on the datum sphere) -------

func _polar(x: float, y: float, z: float, a: float, t: float, ridge: float, lake: float, shelf: float, w: float) -> float:
	# Soft snow hills: the temperate shapes, lower and rounder.
	var land := 20.0+330.0*t*t+300.0*smoothstep(.45,.9,t)*ridge*ridge
	land = lerpf(land,SEA+.8,lake)                    # frozen lakes: flat ice
	# Sea ice with pressure ridges (torosy) along the floes' seams. Towards the
	# ice edge the pack breaks into floes with open water between them.
	var r := floes.get_noise_3d(x,y,z)
	var ridged := 1.0-absf(r)
	ridged *= ridged
	ridged *= ridged
	var ice := SEA+.9+5.5*ridged*ridged*(.4+.6*smoothstep(-.3,.5,a))
	var pack := smoothstep(.75,.97,w)
	var cover := smoothstep(-.05,.05,dunes.get_noise_3d(x,y,z)+1.7*pack-.6)
	var sea := 1.0-smoothstep(-.16,-.015,shelf)
	var e := lerpf(land,lerpf(SEA-34.0,ice,cover),sea)
	# North pole: an ice sheet that ends in ragged ice cliffs.
	if z>0.0:
		var s := z/RADIUS+.009*mesas.get_noise_3d(x,y,z)+.006*a-.946
		if s>-.002:
			var sheet := 260.0+1050.0*smoothstep(0.0,.054,s)+55.0*a
			e = lerpf(e,maxf(e,sheet),smoothstep(-.0005,.0002,s))
	return e


func _desert(x: float, y: float, z: float, t: float, b: float, shelf: float) -> float:
	var e := 60.0+320.0*t*t
	# Mesas and buttes: flat caprock tables in two steps.
	var m := mesas.get_noise_3d(x,y,z)
	var table := smoothstep(.17,.215,m)*150.0+smoothstep(.40,.43,m)*125.0
	# Dry washes wander across the plain; where they meet a mesa they cut a canyon.
	var wd := absf(washes.get_noise_3d(x,y,z))
	var bed := 1.0-smoothstep(.01,.045,wd)
	table *= 1.0-.9*(1.0-smoothstep(.004,.03,wd))
	e += table-15.0*bed
	# Dune seas on the low ground: transverse crests across the wind, a gentle
	# windward slope and a short steep lee face, with a smaller cross set.
	var erg := smoothstep(.1,-.16,m)*(1.0-.85*bed)
	if erg>0.0:
		var warp := dunes.get_noise_3d(x,y,z)
		var s := (x*wind.x+y*wind.y+z*wind.z)/620.0+1.8*warp
		var f := s-floorf(s)
		var crest := smoothstep(0.0,.8,f) if f<.8 else 1.0-smoothstep(.8,1.0,f)
		var s2 := (x*wind2.x+y*wind2.y+z*wind2.z)/210.0+.9*warp
		var f2 := s2-floorf(s2)
		var ripple := smoothstep(0.0,.7,f2) if f2<.7 else 1.0-smoothstep(.7,1.0,f2)
		# Secondary slip faces break up the long ridges beyond station approaches.
		var dune_gain := 1.0
		for station in station_dirs:
			var dot_m := x*station.x+y*station.y+z*station.z
			dune_gain = minf(dune_gain,smoothstep(0.0,1.0,(RADIUS*cos(LOCK/RADIUS)-dot_m)/750.0))
		var short_wave := fposmod((x*wind.x+y*wind.y+z*wind.z)/94.0+warp*2.7,1.0)
		var short_crest := smoothstep(0,.72,short_wave)*(1.0-smoothstep(.72,1.0,short_wave))
		e += erg*dune_gain*(13.0*crest+4.4*short_crest)
		e += erg*(44.0*crest*(.62+.38*warp)+7.0*ripple*crest)
	# Clay pans (takyr) where wetter regions would have lakes: dead flat.
	var pan := smoothstep(-.14,-.42,b)*(1.0-smoothstep(.22,.5,t))
	e = lerpf(e,32.0,pan)
	# Fewer, cleaner coasts: the desert is mostly land.
	var sea := 1.0-smoothstep(-.25,-.11,shelf)
	return lerpf(e,SEA-34.0,sea)


func _alpine(x: float, y: float, z: float, a: float, t: float, ridge: float, shelf: float) -> float:
	# A high dark plateau, long ranges along the old ridges and knife-edge
	# peaks rising out of the high ground.
	var p := peaks.get_noise_3d(x,y,z)*.5+.5
	var floor_ := 650.0+760.0*t
	var range_ := smoothstep(.3,.85,ridge)
	var e := floor_+1100.0*range_*range_+2300.0*smoothstep(.15,.6,range_+.25*t)*p*p*p
	var sea := 1.0-smoothstep(-.27,-.13,shelf)          # fjord coasts only
	var v := _volcano(x,y,z,a)
	if v.y>0.0:
		# The cone owns its centre (crater intact) and stands on land, on a
		# level base so the plateau's hills do not fill the crater.
		var base := lerpf(floor_,980.0,smoothstep(1.0,.45,v.y))
		e = lerpf(e,maxf(e,base+v.x),smoothstep(1.0,.55,v.y))
		e = lerpf(e,base+v.x,smoothstep(.6,.3,v.y))
		sea *= smoothstep(.55,1.0,v.y)
	return _cap(lerpf(e,SEA-34.0,sea))


## The nearest volcano: x = cone height above the plateau, y = distance from
## its summit in cone radii (0 outside all of them). Concave flanks with
## radial lava ribs, a summit crater.
func _volcano(x: float, y: float, z: float, a: float) -> Vector2:
	var best := Vector2.ZERO
	for v in volcanoes:
		var d: Vector3 = v[0]
		var c := (x*d.x+y*d.y+z*d.z)/RADIUS
		var reach: float = v[2]
		if c<cos(reach/RADIUS):
			continue
		var q := RADIUS*acos(minf(c,1.0))/reach
		if best.y>0.0 and q>=best.y:
			continue
		var h: float = v[1]
		var rim := .08
		var cone := h*pow(1.0-maxf(q,rim),1.7)
		if q<rim:
			cone -= h*.11*(1.0-q*q/(rim*rim))
		else:
			var east: Vector3 = v[3]
			var north: Vector3 = v[4]
			var angle := atan2(x*north.x+y*north.y+z*north.z,x*east.x+y*east.y+z*east.z)
			cone *= 1.0+(.07*sin(angle*19.0+5.0*a)+.04*a)*smoothstep(rim,.3,q)
		best = Vector2(cone,maxf(q,1e-6))
	return best


func elevation_v(p: Vector3) -> float:
	return elevation(p.x,p.y,p.z)


# --- colours ---------------------------------------------------------------------

## Surface colour for the clipmap: elevation bands, slope and a little grain.
## `steep` is 0 for flat ground and 1 for a vertical face.
## v0.0.22: richer palettes and one per biome; within Terrain.LOCK the v0.0.21
## colours are kept exactly (blended out over the next 6 km).
func shade(e: float, steep: float, x: float, y: float, z: float) -> Color:
	cover = Vector3.ZERO
	feature = 0.0
	var r := sqrt(x*x+y*y+z*z)
	var dx := x/r
	var dy := y/r
	var dz := z/r
	var best := dy
	for d in legacy_dirs:
		best = maxf(best,dx*d.x+dy*d.y+dz*d.z)
	if best>=.9928:    # within LOCK + 6 km: v0.0.21 colours, no biomes this close
		var lock := 1.0-smoothstep(LOCK,LOCK+6000.0,RADIUS*acos(minf(best,1.0)))
		if lock>=1.0:
			return _shade_v21(e,steep,x,y,z)
		var fresh := _shade_temperate(e,steep,grain.get_noise_3d(x,y,z),patches.get_noise_3d(x,y,z),0.0)
		return fresh.lerp(_shade_v21(e,steep,x,y,z),lock)
	var g := grain.get_noise_3d(x,y,z)
	var p := patches.get_noise_3d(x,y,z)
	var w := _weights(dx,dy,dz)
	# Patchy, noisy cover across the wide borders: snow, sand and basalt take
	# over in drifts rather than as a flat cross-fade.
	var snow := smoothstep(.3,.62,w.x+.16*p+.05*g) if w.x>0.0 else 0.0
	var sand := smoothstep(.32,.66,w.y+.18*p) if w.y>0.0 else 0.0
	var high := smoothstep(.3,.62,w.z+.16*p+.05*g) if w.z>0.0 else 0.0
	var c := Color()
	if snow<1.0 and sand<1.0 and high<1.0:
		c = _shade_temperate(e,steep,g,p,w.y)
	# Region noises are sampled on the datum sphere, as in _raw(), so colours
	# line up with the shapes they belong to at any height.
	if snow>0.0:
		c = c.lerp(_shade_polar(e,steep,g,p,w.x,dz),snow)
	if sand>0.0:
		c = c.lerp(_shade_desert(e,steep,g,p,dx*RADIUS,dy*RADIUS,dz*RADIUS),sand)
	if high>0.0:
		c = c.lerp(_shade_alpine(e,steep,g,p,dx*RADIUS,dy*RADIUS,dz*RADIUS),high)
	cover = Vector3(snow*(1.0-sand)*(1.0-high),sand*(1.0-high),high)
	if dx*CRATER_DIR.x+dy*CRATER_DIR.y+dz*CRATER_DIR.z > .999999:
		var q := Vector3(dx,dy,dz).distance_to(CRATER_DIR)*RADIUS/CRATER_RADIUS
		c = c.lerp(Color("#392827"),(1.0-smoothstep(.29,.92,q+.16*g))*.92)
		c = c.lerp(Color("#f3c58a"),.56*(1.0-smoothstep(.02,.19,absf(q-.94)+.08*g)))
	return c


## The v0.0.21 colours, kept for the locked area around the pad and stations.
func _shade_v21(e: float, steep: float, x: float, y: float, z: float) -> Color:
	var g := grain.get_noise_3d(x,y,z)
	var c: Color
	if e < SEA+.6:
		c = Color("#7c7558").lerp(Color("#3f4a40"),clampf((SEA-e)/18.0,0,1))
	elif e < SEA+5.0:
		c = Color("#b6a77a")
	else:
		var low := Color("#6d824d").lerp(Color("#7d9052"),.5+.5*g)
		var forest := Color("#3c5a36").lerp(Color("#466640"),.5+.5*g)
		var heath := Color("#7a7a55")
		c = low.lerp(forest,smoothstep(120,260,e)*(.55+.45*g))
		c = c.lerp(heath,smoothstep(480,640,e))
	var rock := Color("#77716a").lerp(Color("#5d5a57"),.5+.5*g)
	c = c.lerp(rock,smoothstep(.28,.5,steep)+smoothstep(700,840,e)*.6)
	var snow := smoothstep(2260,2680,e+g*145)*(1.0-smoothstep(.35,.55,steep))
	return c.lerp(Color("#eef2f4"),snow)


## Green hills: sandy shores, sunny and shady meadow patches, darker forest
## belts, heath, warm and cool rock, snow on the high peaks. `dry` (the desert
## weight) turns the fringe of the desert into yellow steppe.
func _shade_temperate(e: float, steep: float, g: float, p: float, dry: float) -> Color:
	var c: Color
	if e<SEA+.6:
		c = Color("#857c5c").lerp(Color("#34494a"),clampf((SEA-e)/16.0,0,1))
	else:
		c = Color("#6f8c4a").lerp(Color("#8fa155"),smoothstep(-.35,.55,p)).lerp(Color("#7b9550"),.3+.3*g)
		if e>40.0:
			var forest := Color("#3a5a35").lerp(Color("#4b6c3c"),.5+.5*p)
			c = c.lerp(forest,smoothstep(110,270,e+60.0*p)*(.6+.4*g))
			if e>410.0:
				var heath := Color("#857c56").lerp(Color("#77755a"),.5+.5*g)
				c = c.lerp(heath,smoothstep(470,650,e+50.0*p))
		if dry>0.0:
			var steppe := Color("#a7995d").lerp(Color("#b9a46a"),.5+.5*p)
			c = c.lerp(steppe,smoothstep(.04,.3,dry+.1*p))
		if e<SEA+11.0:
			# Beaches: wet dark sand at the waterline, dry pale sand above.
			var sand := Color("#b9a576").lerp(Color("#d8c58f"),smoothstep(SEA+.8,SEA+3.0,e))
			c = sand.lerp(c,smoothstep(SEA+3.5,SEA+8.0+3.0*g,e))
	if steep>.28 or e>720.0:
		var rock := Color("#857a6b").lerp(Color("#63656a"),.5+.5*p).lerp(Color("#706a63"),.35+.35*g)
		c = c.lerp(rock,clampf(smoothstep(.28,.52,steep)+smoothstep(720,900,e)*.55,0.0,1.0))
	if e>1900.0:
		var snow := smoothstep(2200,2620,e+g*150.0+p*120.0)
		var snow_c := Color("#e6edf3").lerp(Color("#bfd3e6"),smoothstep(.25,.65,steep))
		c = c.lerp(snow_c,snow*(1.0-smoothstep(.5,.75,steep)))
	return c


func _shade_polar(e: float, steep: float, g: float, p: float, w: float, dz: float) -> Color:
	var c: Color
	if e<SEA+.6:
		c = Color("#6e8a96").lerp(Color("#2b4656"),clampf((SEA-e)/14.0,0,1))
	elif e<SEA+8.0:
		# Sea ice and frozen lakes: snow-dusted floes, grey-blue young ice by
		# the pressure ridges, white ridge crests.
		var floe := Color("#d3e2ec").lerp(Color("#c2d7e6"),.5+.5*p).lerp(Color("#dae7ef"),.3+.3*g)
		c = floe.lerp(Color("#8fb3c9"),smoothstep(SEA+1.15,SEA+1.6,e)*(1.0-smoothstep(SEA+2.2,SEA+3.2,e)))
		c = c.lerp(Color("#eef4f8"),smoothstep(SEA+3.0,SEA+5.0,e+g))
	else:
		# Not pure white: the filmic tonemapper would burn the shading away.
		var snow := Color("#dbe6ef").lerp(Color("#c8d9e8"),.5+.5*p).lerp(Color("#e7eef4"),.3+.3*g)
		# Tundra peeks through at the fringe and on wind-scoured ground.
		var tundra := Color("#878763").lerp(Color("#76705a"),.5+.5*g)
		c = tundra.lerp(snow,smoothstep(.42,.75,w+.2*p+.1*g-smoothstep(.3,.5,steep)*.25))
		# High ice sheet: faintly blue, with glassy blue-ice fields.
		if dz>.93 and e>200.0:
			c = c.lerp(Color("#d2e5f1"),smoothstep(500,1100,e)*.5)
			c = c.lerp(Color("#b9d9ec"),smoothstep(.35,.6,p+.2*g)*.7)
	# Blue snow in the steep shade; ice cliffs at the sheet's edge, bare
	# slate only on the steepest rock faces elsewhere.
	c = c.lerp(Color("#c4d7ea"),smoothstep(.04,.3,steep)*.7)
	c = c.lerp(Color("#a8c2dc"),smoothstep(.3,.55,steep)*.7)
	if dz>.93 and e>40.0:
		return c.lerp(Color("#8ec1dd").lerp(Color("#a9d3e8"),.5+.5*g),smoothstep(.4,.7,steep))
	var slate := Color("#5d6573").lerp(Color("#6f7480"),.5+.5*g)
	return c.lerp(slate,smoothstep(.55,.8,steep+.1*g))


func _shade_desert(e: float, steep: float, g: float, p: float, x: float, y: float, z: float) -> Color:
	if e<SEA+.6:
		return Color("#a99a74").lerp(Color("#3a5652"),clampf((SEA-e)/16.0,0,1))
	var light := Color("#ecd29a").lerp(Color("#e5c083"),.5+.5*p)
	var warm := Color("#dba66a").lerp(Color("#cf955a"),.5+.5*g)
	var c := light.lerp(warm,smoothstep(-.1,.6,p+.35*g))
	c = c.lerp(Color("#c98d55"),smoothstep(260,520,e)*.6)          # ochre uplands
	# The dune pattern itself (same as _desert): pale windward slopes, a bright
	# crest line and warm shadowed lee faces, so the dunes read under haze.
	var m := mesas.get_noise_3d(x,y,z)
	var erg := smoothstep(.1,-.16,m)
	if erg>0.0:
		var warp := dunes.get_noise_3d(x,y,z)
		var s := (x*wind.x+y*wind.y+z*wind.z)/620.0+1.8*warp
		var f := s-floorf(s)
		var lee := smoothstep(.8,.84,f)*(1.0-smoothstep(.93,1.0,f))
		c = c.lerp(Color("#f6e6bf"),erg*smoothstep(.55,.79,f)*(1.0-smoothstep(.79,.82,f))*.55)
		c = c.lerp(Color("#c58f57").lerp(Color("#b98250"),.5+.5*g),erg*lee*.6)
	# Clay pans and washes: pale, almost white flats.
	var b := basins.get_noise_3d(x,y,z)
	c = c.lerp(Color("#e3d6bb").lerp(Color("#d4c4a2"),.5+.5*g),smoothstep(-.2,-.32,b)*(1.0-smoothstep(.2,.4,steep)))
	var wd := absf(washes.get_noise_3d(x,y,z))
	c = c.lerp(Color("#cfbc96").lerp(Color("#b9a988"),.5+.5*g),(1.0-smoothstep(.012,.04,wd))*.85)
	# Caprock on the mesa tops, dark desert varnish.
	c = c.lerp(Color("#b5713f").lerp(Color("#9c6038"),.5+.5*g),smoothstep(.18,.23,m)*(1.0-smoothstep(.2,.35,steep))*.8)
	# Banded cliffs: terracotta, cream and rust strata.
	var band := sin(e*.115+g*1.3)*.5+.5
	var band2 := sin(e*.043+1.7)*.5+.5
	var strata := Color("#b6603b").lerp(Color("#e2c193"),band*band).lerp(Color("#8e4a31"),band2*.45)
	feature = smoothstep(.1,.16,m)
	c = c.lerp(strata,smoothstep(.16,.36,steep)*feature)
	# Wet sand on the few coasts.
	return Color("#c9b384").lerp(c,smoothstep(SEA+1.0,SEA+6.0,e))


func _shade_alpine(e: float, steep: float, g: float, p: float, x: float, y: float, z: float) -> Color:
	if e<SEA+.6:
		return Color("#5d6858").lerp(Color("#203a44"),clampf((SEA-e)/16.0,0,1))
	# Meadows and lichen low down, dark basalt above, scoria near the volcanoes.
	var meadow := Color("#5a7843").lerp(Color("#71864b"),.5+.5*p)
	var lichen := Color("#878657").lerp(Color("#9c9560"),.5+.5*g)
	var basalt := Color("#4d4b4b").lerp(Color("#5d5856"),.5+.5*p)
	var c := meadow.lerp(lichen,smoothstep(780,1080,e+90.0*p))
	c = c.lerp(basalt,smoothstep(1150,1650,e+120.0*g)*(.7+.3*p))
	var burn := 0.0
	for v in volcanoes:
		var d: Vector3 = v[0]
		var r := sqrt(x*x+y*y+z*z)
		var near := (x*d.x+y*d.y+z*d.z)/r
		burn = maxf(burn,smoothstep(cos(float(v[2])*1.3/RADIUS),cos(float(v[2])*.5/RADIUS),near))
	feature = burn
	var scoria := Color("#704838").lerp(Color("#857a70"),smoothstep(-.6,.8,p)*.7)
	c = c.lerp(scoria,burn*smoothstep(700,1000,e)*.85)
	var rock := Color("#45434a").lerp(Color("#5a5452"),.5+.5*g)
	c = c.lerp(rock,smoothstep(.25,.5,steep))
	# Snow from ~2.5 km (higher on the warm volcanic cones), glaciers in the
	# gentler high hollows; the dark rock of the steep faces stays bare.
	var line := 2650.0+350.0*burn
	var snow := smoothstep(line,line+380.0,e+g*170.0+p*160.0)*(1.0-smoothstep(.3,.52,steep+.08*g))
	var glacier := Color("#e2ebf2").lerp(Color("#aecde2"),clampf(smoothstep(.1,.4,steep)+.25*g,0.0,1.0))
	c = c.lerp(glacier,snow)
	return c
