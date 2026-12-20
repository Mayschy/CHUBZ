extends SceneTree

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:
		failures += 1


func run() -> void:
	var nav = root.get_node("Navigation")
	var heights = preload("res://scripts/flight/highlands.gd")
	var weather = preload("res://scripts/flight/weather_fx.gd")
	var ridge := Stations.by_id(&"ridge")
	var valid := true
	for i in 50:
		var site: Vector3 = heights.search_site(i)
		var distance := Stations.distance(ridge,site)
		valid = valid and distance>5900 and distance<14100 and site==heights.search_site(i)
		valid = valid and Terrain.main().elevation_v(site)>500
	check(valid,"Beacon stays on high ground in the search area")
	check(heights.search_site(1)!=heights.search_site(2),"Seed changes location")
	var fog := 0.0
	var rain := 0.0
	var peak: Vector3 = Terrain.main().volcanoes[0][0]
	for seconds in range(0,6000,15):
		fog = maxf(fog,weather.local_weather(peak,2900,seconds,275).x)
		rain = maxf(rain,weather.local_weather(Vector3.UP,10,seconds,275).z)
	check(fog>.85 and rain>.85,"Fog and drizzle both occur")
	check(weather.local_weather(peak,2900,0,275)==Vector3.ZERO,"Clear intervals")
	check(weather.local_weather(peak,6000,121,275)==Vector3.ZERO,"Cloud ceiling")
	for i in 4:
		check(heights.activity(121-i*43,i)==1 and heights.activity(70-i*43,i)==0,"Vent cycle %d"%i)
	change_scene_to_file(nav.PAD)
	await scene_changed
	for i in 5: await process_frame
	var f = current_scene
	var fx = f.camera_rig.highlands
	var center: Vector3 = f.world.local(heights.surface(peak))
	fx.update(center,121,275,0)
	check(fx.active==0 and fx.sources.size()==4 and fx.sources[0][2].amount_ratio>.95,"Column and three steam jets")
	fx.update(Vector3.ZERO,0,275,0)
	check(fx.active==-1 and fx.sources.is_empty(),"Vents unload away from mountains")
	var point: Vector3 = f.world.local(fx.target)
	fx.update(point,.1,275,0)
	check(fx.flash.is_visible_in_tree(),"Flash visible nearby")
	fx.update(point,2,275,0)
	check(not fx.flash.visible,"Dark between bursts")
	print("Failures: ",failures)
	quit(int(failures>0))
