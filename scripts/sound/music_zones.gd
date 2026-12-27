extends RefCounted
## Which music belongs to a place: pure rules, no players. scripts/sound/jukebox.gd plays it.

## Polar storm around +Z (scripts/horizon.gdshader: r = |n.xy|/.39, swirl fades by r = 1).
## |n.xy| < .31 is the visible swirl, a little inside its outer edge.
const STORM_COS := .95
## Below this height (m above the datum) the storm hands over to the ground:
## Polar Cap Station sits in the eye at 1306 m, terrain tops out near 4 km.
const STORM_LOW := 6000.0
## v0.0.26.1 blizzard around Polar Cap Station (scripts/flight/weather_fx.gd): its own track.
const BLIZZARD_RADIUS := 15000.0


## Which streamed track a listener should hear. dir: unit direction from the planet
## centre (north pole +Z), altitude: metres above the datum.
static func music_zone(dir: Vector3, altitude: float, top: float, snow: bool, blizzard := false) -> String:
	var storm := dir.z>STORM_COS
	if altitude>=top:
		return "storm_orbit" if storm else "space"
	if storm and altitude>STORM_LOW:
		return "storm_orbit"                # v0.0.44.6: the calm one all the way down, no "storm_close"
	if blizzard and altitude<STORM_LOW:
		return "blizzard"
	if snow and altitude<STORM_LOW:
		return "winter"
	return ""


## The listener is the active 3D camera, so every co-op player hears their own view.
static func desert_zone(dir: Vector3, nav: Node) -> String:
	if nav.sandstorm_distance(dir) <= 3000.0:
		return "sandstorm"
	if Terrain.CRATER_DIR.angle_to(dir)*Terrain.RADIUS <= 3000.0:
		return "wreck"
	if Terrain.main().biome_v(dir) == Terrain.Biome.DESERT:
		return "desert_night" if nav.is_night(dir) else "desert"
	return ""


static func route_music(height: float, icy: bool, top: float, rising: bool) -> String:
	if icy: return "kryos_orbit" if height>top else "kryos_ice"
	if height>=400000: return "deep"
	if height>=6000 and height<70000 and rising: return "ascent"
	return ""


static func flight_theme(dir:Vector3,height:float,vertical:float,icy:bool,top:float,nav:Node) -> String:
	var route:=route_music(height,icy,top,vertical>1.)
	if icy or route=="deep": return route
	if height>70000: return music_zone(dir,height,top,false)
	if dir.z>STORM_COS and height>=STORM_LOW: return "storm_orbit"
	if route=="ascent": return route
	if height>=top and vertical>=-1: return "space"
	if Stations.distance(Stations.by_id(&"polar"),dir)<BLIZZARD_RADIUS and height<STORM_LOW: return "blizzard"
	var desert:=desert_zone(dir,nav)
	if desert!="": return desert
	return landscape(dir)


static func landscape(dir:Vector3) -> String:
	var terrain:=Terrain.main()
	for vent in terrain.volcanoes:
		var q:float=dir.angle_to(vent[0])*Terrain.RADIUS/vent[2]
		if q<.08: return "vent"
		if q<1: return "embers"
	match terrain.biome_v(dir):
		Terrain.Biome.SNOW: return "winter"
		Terrain.Biome.ALPINE: return "embers"
	return "forest"
