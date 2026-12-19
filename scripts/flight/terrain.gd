class_name Terrain
extends RefCounted
## Provides deterministic Chubterra elevations and surface colors for physics and rendering.
## The pad and its immediate surroundings stay flat.

const RADIUS := 300000.0
const SEA := -6.0
const TOP := 4000.0
const FLAT := 560.0       # great-circle metres from the pad kept at datum level
const BLEND := 4600.0     # rolling hills are fully developed beyond this distance

static var _main: Terrain

var hills := FastNoiseLite.new()
var ridges := FastNoiseLite.new()
var basins := FastNoiseLite.new()
var continents := FastNoiseLite.new()
var grain := FastNoiseLite.new()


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


## Great-circle distance from the pad (planet +Y) for a planet-centred point.
## v0.0.22 biomes. Terrain.biome() picks one for vegetation, shading and the map.
enum Biome {TEMPERATE, SNOW, DESERT, ALPINE}
## Nothing may change within this great-circle distance of the launch pad and
## of every station (Hopper landings are calibrated there):
## tools/check_terrain_lock.gd compares against tools/terrain_baseline.json.
const LOCK := 30000.0


## 1 inside LOCK of the pad or a station, 0 well outside (new features fade in
## between LOCK and LOCK + 6 km). Multiply every v0.0.22 change by (1 - locked).
static func locked(x: float, y: float, z: float) -> float:
	var p := Vector3(x,y,z)
	var d := pad_distance(x,y,z)
	for s in Stations.LIST:
		d = minf(d,Stations.distance(s,p))
	return 1.0-smoothstep(LOCK,LOCK+6000.0,d)


## Biome at a planet-centred point. Stub until the biome pass; locked ground
## is always TEMPERATE.
func biome(x: float, y: float, z: float) -> int:
	return Biome.TEMPERATE


static func pad_distance(x: float, y: float, z: float) -> float:
	return RADIUS*atan2(sqrt(x*x+z*z),y)


## Elevation above the datum sphere, in metres, for a planet-centred point.
## v0.0.20: station plateaus (Stations.flatten) are levelled on top.
func elevation(x: float, y: float, z: float) -> float:
	return Stations.flatten(x,y,z,_raw(x,y,z))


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
	return minf(TOP,lerpf(land,SEA-34.0,sea))


func elevation_v(p: Vector3) -> float:
	return elevation(p.x,p.y,p.z)


## Surface colour for the clipmap: elevation bands, slope and a little grain.
## `steep` is 0 for flat ground and 1 for a vertical face.
func shade(e: float, steep: float, x: float, y: float, z: float) -> Color:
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
