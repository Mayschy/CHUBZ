class_name Stations
extends RefCounted
## v0.0.20: fixed ground stations on Chubterra (asphalt pad + fuel pump).
## Shared by terrain (flattening), the map, contracts, refuelling and the hop
## autopilot. Positions are planet-centred unit directions; the launch pad is +Y.

const FLAT := 1400.0      # great-circle metres kept level around a station
const BLEND := 5200.0     # natural hills fully back beyond this distance
const PAD := 40.0         # half size of the asphalt square, metres

## id, title, unit direction (planet frame), level of the flattened plateau (m).
const LEGACY := [
	{"id": &"kettle", "title": "Kettle Flats Station",
		"azimuth": 285.0, "range": 150000.0, "level": 40.0},
]
const LIST := LEGACY + [
	{"id": &"polar", "title": "Polar Cap Station",
		"azimuth": 90.0, "range": 470000.0, "level": 1306.0},
	{"id": &"dune", "title": "Dune Sea Station",
		"azimuth": 20.0, "range": 400000.0, "level": 383.0},
	{"id": &"ridge", "title": "Ash Ridge Station",
		"azimuth": 135.0, "range": 350000.0, "level": 2124.0},
	{"id": &"volcano", "title": "Caldera Station",
		"azimuth": 135.375102, "range": 391224.79, "level": 2813.0,
		"flat": 380.0, "blend": 475.0},
]


## The only landmark on Kryos: a flag on a flat ice plain. Kryos Express lands beside
## it and the Kryos contract is judged there. Not in LIST: terrain, map and pumps are
## Chubterra business.
const FLAG := {"id": &"kryos", "title": "Kryos Flag", "icy": true,
	"dir": Vector3(-.496619, .074692, .864749), "radius": 75000.0}
const FLAG_SPOT := 34.0   # metres from the flag to where the Express puts its feet


## Planet-centred point `side` metres beside the flag, on the ice.
static func flag_point(side := 0.0) -> Vector3:
	var up: Vector3 = (FLAG.dir as Vector3).normalized()
	var east := up.cross(Vector3.UP).normalized()
	var p := (up*float(FLAG.radius)+east*side).normalized()
	return p*(float(FLAG.radius)+Terrain.frost(p))


static func flag_distance(p: Vector3) -> float:
	return float(FLAG.radius)*(FLAG.dir as Vector3).normalized().angle_to(p)


static func direction(station: Dictionary) -> Vector3:
	if station.has("dir"):
		return (station.dir as Vector3).normalized()
	var az := deg_to_rad(float(station.azimuth))
	var ang := float(station.range)/Terrain.RADIUS
	return Vector3(cos(az)*sin(ang), cos(ang), sin(az)*sin(ang))


static func by_id(id: StringName) -> Dictionary:
	for s in LIST:
		if s.id == id:
			return s
	return {}


## Planet-centred position of the station's pad surface.
static func surface(station: Dictionary) -> Vector3:
	return direction(station)*(Terrain.RADIUS+float(station.level))


## Great-circle metres from a planet-centred point to the station centre.
static func distance(station: Dictionary, p: Vector3) -> float:
	return Terrain.RADIUS*direction(station).angle_to(p)


## Station whose flattened area contains p, or {}.
static func at(p: Vector3, reach := FLAT) -> Dictionary:
	for s in LIST:
		if distance(s, p) <= reach:
			return s
	return {}


## Terrain hook: blend a raw elevation toward the station plateaus.
static func flatten(x: float, y: float, z: float, e: float) -> float:
	var p := Vector3(x, y, z)
	for s in LIST:
		var d := distance(s, p)
		if d < BLEND:
			e = lerpf(float(s.level), e, smoothstep(s.get("flat",FLAT), s.get("blend",BLEND), d))
	return e


## v20 station (terrain_view): a point on a station's levelled plateau close
## enough to the asphalt that the terrain is drawn a little low under it.
## `e` is the elevation already sampled there; only exact plateau levels match.
static func on_pad(x: float, y: float, z: float, e: float) -> bool:
	for s in LIST:
		if e==float(s.level) and distance(s,Vector3(x,y,z))<PAD*1.6:
			return true
	return false


## v20 station (terrain_view scatter): no trees or rocks on and around the pad.
static func clear_of_trees(x: float, y: float, z: float) -> bool:
	for s in LIST:
		if distance(s,Vector3(x,y,z))<PAD+70.0:
			return true
	return false
