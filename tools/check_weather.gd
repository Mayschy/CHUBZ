extends SceneTree
## v0.0.26.1: polar storm and Polar Cap blizzard are visual only and stay away
## from the rest of the planet.

const Weather = preload("res://scripts/flight/weather_fx.gd")
var failures := 0


func _init():
	run.call_deferred()


func check(ok: bool, test: String) -> void:
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1


func run() -> void:
	var polar: Dictionary = Stations.by_id(&"polar")
	var station: Vector3 = Stations.direction(polar)
	var level := float(polar.level)
	var w := Weather.strength(station,level+10,station)
	check(w.x>.99 and w.y>.99,"Polar Cap Station: storm and blizzard %s" % w)
	var away := station.rotated(Vector3.RIGHT,13000.0/Terrain.RADIUS)
	w = Weather.strength(away,level+10,station)
	check(w.y>0 and w.y<1,"13 km out: blizzard thinning %.2f" % w.y)
	away = station.rotated(Vector3.RIGHT,16000.0/Terrain.RADIUS)
	w = Weather.strength(away,level+10,station)
	check(w.y==0 and w.x>.99,"16 km out: storm only %s" % w)
	check(Weather.strength(station,30000,station)==Vector2.ZERO,"Clear above the storm deck")
	check(Weather.strength(Vector3.UP,0,station)==Vector2.ZERO,"Launch pad unaffected")
	for s in Stations.LIST:
		if s.id!=&"polar":
			check(Weather.strength(Stations.direction(s),1000,station)==Vector2.ZERO,String(s.id)+" unaffected")
	var edge := Vector3(sqrt(1-.94*.94),0,.94)
	w = Weather.strength(edge,2000,station)
	check(w.x>0 and w.x<1,"Storm edge blends %.2f" % w.x)
	# In the running flight scene: thick fog and snow streaks at the station, clear at the pad.
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	for i in 4: await process_frame
	var f = current_scene
	var rig = f.camera_rig
	var env = f.site.environment
	var clear: float = env.fog_density
	check(rig.weather!=null and rig.weather.storm==0 and rig.weather.blizzard==0,"No weather at the pad")
	var gravity: float = f.rocket.gravity_scale if "gravity_scale" in f.rocket else 1.0
	env.fog_density = .0001
	rig.weather.apply(f.camera.global_position,station,level+20,true,1/60.0)
	check(env.fog_density>.006,"Blizzard fog %.4f (clear %.5f)" % [env.fog_density,clear])
	check(rig.weather.snow.emitting and rig.weather.snow.amount_ratio>.9,"Snow streaks in the blizzard")
	check(env.fog_sky_affect>.9,"Blizzard hides the sky")
	check(absf(f.camera.h_offset)+absf(f.camera.v_offset)<.2,"Light camera buffeting")
	check(f.rocket.gravity_scale==gravity if "gravity_scale" in f.rocket else true,"Visual only")
	env.fog_density = .0001
	rig.weather.apply(f.camera.global_position,Vector3.UP,10,true,1/60.0)
	check(absf(env.fog_density-.0001)<1e-7 and not rig.weather.snow.emitting and f.camera.h_offset==0,"Back to clear weather")
	print("Failures: ",failures)
	quit(int(failures>0))
