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
	change_scene_to_file(nav.PAD)
	await scene_changed
	await process_frame
	var f = current_scene
	var site = f.site
	nav.day_offset = 0
	nav.world_seconds = 0
	var last: Vector3 = nav.solar_dir()
	var continuous := true
	for i in 1201:
		nav.world_seconds = float(i)
		site.apply_day(Vector3.UP)
		continuous = continuous and last.angle_to(site.sun.basis.z)<.006
		last = site.sun.basis.z
		if i%300==0:
			check(site.colors[1].is_equal_approx(Color(site.TIMES[(i/300)%4][1])),"Horizon at %d"%i)
	check(continuous and nav.day_phase()==0,"Solar orbit continuous across wrap")
	nav.world_seconds = 900
	f.camera_rig.update_sky()
	check(nav.is_night() and not nav.is_night(Vector3.DOWN),"Opposite hemispheres")
	check(f.camera_rig.work_light.visible and site.environment.ambient_light_energy>.2,"Night lights")
	nav.world_seconds = 150
	site.apply_day(Vector3.UP)
	check(site.colors[0].is_equal_approx(Color(site.TIMES[0][0]).lerp(Color(site.TIMES[1][0]),.5)),"Midpoint interpolation")
	Engine.time_scale = 4
	var before: float = nav.day_phase()
	await create_timer(.3,true,false,true).timeout
	Engine.time_scale = 1
	check((nav.day_phase()-before)*nav.DAY_SECONDS>.75,"Warp advances the cycle")
	print("Failures: ",failures)
	quit(int(failures>0))
