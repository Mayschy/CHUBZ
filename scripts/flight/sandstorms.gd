extends RefCounted
## A new front every 600 game seconds. Lifetime <= two intervals, so only
## the current and previous birth can ever matter, even after a late join.
const INTERVAL := 600.0
const EDGE := .65
var fronts: Array = []
var _seed := -1
var _period := -1
var _births: Array = []


func _birth(world_seed: int, index: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, index])
	var t := Terrain.main()
	var dune := Stations.direction(Stations.by_id(&"dune"))
	var origin := t.desert_c
	# Frequent crossings of the station and wreck, plus roaming fronts.
	var roll := rng.randf()
	var anchor := dune if roll < .35 else t.desert_c
	var spread := 8500.0 if roll < .55 else 150000.0
	for attempt in 32:
		var offset := (t.desert_e*rng.randf_range(-1,1) + t.desert_n*rng.randf_range(-.7,.7))*spread
		var candidate := (anchor + offset/Terrain.RADIUS).normalized()
		if t.biome_v(candidate) == Terrain.Biome.DESERT:
			origin = candidate
			break
	var wind := t.wind.slide(origin).normalized()
	# Entire footprint stays within 10 km of its desert birth point,
	# even at maximum speed and lifetime (4.8 km travel + 5.2 km radius).
	return {"origin":origin, "axis":origin.cross(wind).normalized(),
		"speed":rng.randf_range(2.5,4.0), "radius":rng.randf_range(3900,5200),
		"life":rng.randf_range(660,1200), "start":index*INTERVAL}


func sample(world_seed: int, seconds: float) -> void:
	var period := floori(seconds/INTERVAL)
	if period != _period or world_seed != _seed:
		_period = period
		_seed = world_seed
		_births = [_birth(world_seed,period-1), _birth(world_seed,period)]
	fronts.clear()
	for b in _births:
		var age: float = seconds-b.start
		if age >= b.life or age <= 0:
			continue
		var dir: Vector3 = b.origin.rotated(b.axis, age*b.speed/Terrain.RADIUS)
		var fade := smoothstep(0,55,age)*smoothstep(0,60,b.life-age)
		fronts.append(Vector4(dir.x,dir.y,dir.z,b.radius*fade))


func strength(dir: Vector3) -> float:
	var result := 0.0
	for f: Vector4 in fronts:
		var d := dir.angle_to(Vector3(f.x,f.y,f.z))*Terrain.RADIUS
		result = maxf(result, (1.0-smoothstep(EDGE*f.w,f.w,d))*smoothstep(0,3000,f.w))
	return result


func distance(dir: Vector3) -> float:
	var nearest := INF
	for f: Vector4 in fronts:
		nearest = minf(nearest,dir.angle_to(Vector3(f.x,f.y,f.z))*Terrain.RADIUS-f.w)
	return maxf(0,nearest)
