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
	var field = nav.sand
	var dune := Stations.direction(Stations.by_id(&"dune"))
	var crossings := 0
	var valid := true
	for i in 300:
		field.sample(27,i*600.0+120)
		var b: Dictionary = field._births.back()
		valid = valid and field.fronts.size() in [1,2] and b.life>=600 and b.life<=1200
		valid = valid and Terrain.main().biome_v(b.origin)==Terrain.Biome.DESERT and b.speed*b.life+b.radius<=10000
		if field.strength(dune)>.5:
			crossings += 1
	check(valid and crossings>5,"Lifetimes, desert bounds and Dune Sea crossings: %d"%crossings)
	change_scene_to_file(nav.PAD)
	await scene_changed
	for i in 4: await process_frame
	var f = current_scene
	field.sample(27,150)
	var front: Vector4 = field.fronts.back()
	var d := Vector3(front.x,front.y,front.z)
	field.sample(27,250)
	var moved: Vector4 = field.fronts.back()
	var travel := d.angle_to(Vector3(moved.x,moved.y,moved.z))*Terrain.RADIUS
	check(travel>249 and travel<401,"Drift over 100 seconds")
	field.sample(27,150)
	var edge := d.rotated(d.cross(Vector3.BACK).normalized(),front.w*.82/Terrain.RADIUS)
	check(nav.sandstorm_strength(d)>.99 and nav.sandstorm_distance(d)==0,"Core")
	check(nav.sandstorm_strength(edge)>0 and nav.sandstorm_strength(edge)<1,"Soft boundary")
	check(nav.sandstorm_strength(Vector3.UP)==0 and nav.sandstorm_distance(Vector3.UP)>10000,"Clear pad")
	var fx = f.camera_rig.weather
	var env = f.site.environment
	fx.apply(Vector3.ZERO,d,300,true,.1)
	check(env.fog_density>.008 and env.fog_light_color.r>env.fog_light_color.b and fx.snow.emitting,"Dust and amber fog")
	f.cockpit.active = true
	fx.apply(Vector3.ZERO,d,300,true,.1)
	check(not fx.snow.emitting and f.camera.h_offset==0 and f.camera.v_offset==0,"Cabin stays steady")
	fx.apply(Vector3.ZERO,d,8000,true,.1)
	check(fx.sand==0,"Clear above deck")
	print("Failures: ",failures)
	quit(int(failures>0))
