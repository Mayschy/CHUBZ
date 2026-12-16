extends Node

var failed := false
var screenshots := false


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	failed = failed or not ok


func capture(title: String) -> void:
	if screenshots:
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.resize(1280,720,Image.INTERPOLATE_LANCZOS)
		image.save_png("res://docs/renders/v005/"+title+".png")


func ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func run() -> void:
	screenshots = OS.has_feature("editor") and "--capture" in OS.get_cmdline_user_args()
	var tree := get_tree()
	await ticks(5)
	var hangar := tree.current_scene
	hangar.staging.demo()
	hangar.select_part(0)
	var path := "user://recovery-%d.json" % Time.get_ticks_usec()
	var original := Workshop.encode()
	hangar.save_design(path)
	hangar.remove_part()
	hangar.load_design(path)
	DirAccess.remove_absolute(path)
	check(Workshop.valid() and Workshop.encode()==original,"Save and restore four-stage demo")
	hangar.select_part(0)
	await ticks(30)
	await capture("staging")
	hangar._launch()
	await tree.scene_changed
	var flight := tree.current_scene
	flight._ignite()
	await ticks(100)
	check(flight.rocket.position.y>5,"Liftoff")
	var mass_before: float = flight.rocket.mass
	var fuel_before: float = flight.rocket.fuel
	var camera_before: Vector3 = flight.camera.position
	flight._ignite()
	var lower: RocketBody = flight.detached[0]
	check(absf(fuel_before-lower.fuel-flight.rocket.fuel)<.001,"Fuel conservation")
	check(absf(mass_before-lower.mass-flight.rocket.mass)<1,"Mass conservation")
	check(flight.camera.position.distance_to(camera_before)<.01,"Camera continuity at split")
	await ticks(30)
	check(flight.rocket.active_count()==1 and lower.active_count()==0,"Second engine starts and first stops")
	await capture("split")
	flight._ignite()
	flight._ignite()
	flight._ignite()
	check(flight.stage==4 and flight.detached.size()==2,"Single execution of both separations")
	var seen := false
	for i in 3000:
		await tree.physics_frame
		if flight.rocket.recovery.inflation>=1 and not seen:
			seen = true
			await capture("canopy")
		if flight.finished:
			break
	check(seen and flight.success,"Canopy and safe return")
	print("Mission ",flight.duration," seconds, peak ",flight.ceiling," touchdown ",flight.rocket.touchdown)
	await ticks(48)
	check(flight.portrait.mood=="EXCITED","Landing reaction")
	await capture("landing")
	flight._return_to_hangar()
	await tree.scene_changed
	check(tree.current_scene.name==&"Hangar" and Workshop.encode()==original,"Workshop restored")
	print("CHUBZ RETURN ", "FAIL" if failed else "PASS")
	tree.quit(1 if failed else 0)
