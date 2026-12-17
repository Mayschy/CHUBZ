class_name Terrain
extends RefCounted
## Chubterra relief. One deterministic function of the direction from the planet
## centre, shared by the visible clipmap, the collision patches, the scatter and
## the instruments. Land lies 0..1000 m above the launch-pad datum; a few shallow
## basins dip below the water line. The pad and its surroundings stay exactly flat.

const RADIUS := 300000.0
const SEA := -6.0
const TOP := 1000.0
const FLAT := 560.0       # great-circle metres from the pad kept at datum level
const BLEND := 4600.0     # rolling hills are fully developed beyond this distance

static var _main: Terrain

var hills := FastNoiseLite.new()
var ridges := FastNoiseLite.new()
var basins := FastNoiseLite.new()
var grain := FastNoiseLite.new()


## Shared instance for the main thread. Worker threads build their own.
static func main() -> Terrain:
	if _main == null:
		_main = Terrain.new()
	return _main


func _init() -> void:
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
static func pad_distance(x: float, y: float, z: float) -> float:
	return RADIUS*atan2(sqrt(x*x+z*z),y)


## Elevation above the datum sphere, in metres, for a planet-centred point.
func elevation(x: float, y: float, z: float) -> float:
	var flat := smoothstep(FLAT,BLEND,pad_distance(x,y,z))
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
	land = clampf(land,0.0,TOP)
	# Lakes sit in low valleys only.
	var b := basins.get_noise_3d(x,y,z)
	var lake := smoothstep(-.14,-.42,b)*(1.0-smoothstep(.22,.5,t))
	land = lerpf(land,SEA-34.0,lake)
	return land*flat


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
	var snow := smoothstep(870,930,e+g*25)*(1.0-smoothstep(.35,.55,steep))
	return c.lerp(Color("#eef2f4"),snow)
