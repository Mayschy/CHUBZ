extends Node
## Exercises staging, recovery and the optional orbiter mission in an exported build.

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
		DirAccess.make_dir_recursive_absolute("user://shots")
		image.save_png("user://shots/"+title+".png")


func ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func run() -> void:
	screenshots = OS.has_feature("editor") and "--capture" in OS.get_cmdline_user_args()
	var tree := get_tree()
	for frame in 120:
		if tree.current_scene and tree.current_scene.scene_file_path==Navigation.HANGAR: break
		await tree.process_frame
	if not tree.current_scene or tree.current_scene.scene_file_path!=Navigation.HANGAR:
		push_error("Hangar did not open")
		tree.quit(1)
		return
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
	check(Workshop.valid() and Workshop.encode()==original,"Save and restore three-stage demo")
	if failed:
		tree.quit(1)
		return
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
	check(flight.stage==3 and flight.detached.size()==2,"Single execution of both separations")
	check(flight.rocket.recovery.chute_state=="Packed","Space never arms the parachute")
	press(KEY_P)
	check(flight.rocket.recovery.chute_state=="Armed","P arms the parachute")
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
	check(tree.current_scene.name==&"Hall" and Workshop.valid() and Workshop.encode()==original,"Workshop restored")
	print("CHUBZ RETURN ", "FAIL" if failed else "PASS")
	if "--verify-orbiter" in OS.get_cmdline_user_args():
		await orbiter()
	tree.quit(1 if failed else 0)


func press(code: Key):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	get_viewport().push_input(event,true)
	event.pressed = false
	get_viewport().push_input(event,true)


func orbiter():
	var tree := get_tree()
	tree.current_scene.staging.demo(true)
	check(Workshop.valid() and Workshop.stages==3,"Packaged Orbiter")
	tree.current_scene._launch()
	await tree.scene_changed
	var f := tree.current_scene
	await ticks(6)
	press(KEY_G)
	check(f.launched and f.pilot.mode=="Climb","G launches Orbiter")
	if not f.launched: return
	var orbit := false
	var split := false
	var entry := false
	var first := true
	var next := 0.0
	for i in 84000:
		await tree.physics_frame
		if f.stage==2 and first:
			first = false
			var lower: RocketBody = f.detached[0]
			var velocity := lower.linear_velocity
			var g := lower.world.gravity(lower.position)
			await ticks(12)
			split = (lower.linear_velocity-velocity).dot(g)>0
		if f.pilot.mode=="Orbit" and not orbit:
			await ticks(90)
			orbit = f.hud.orbit.pe>f.world.top and f.rocket.delivered_thrust==0
			print("Orbit ",f.hud.orbit," fuel ",f.rocket.fuel)
			press(KEY_M)
			await ticks(40)
			check(f.chart.visible and f.chart.path.size()>300,"Map via M")
			press(KEY_M)
			press(KEY_G)
		if orbit and f.rocket.altitude()<f.world.top and f.rocket.recovery.heat>250:
			entry = true
		if f.duration>=next:
			print("MET ",f.duration," altitude ",f.rocket.altitude()," mode ",f.pilot.mode)
			next += 120
		if f.finished or f.rocket.broken: break
	check(split,"Separated booster accelerates inward")
	check(orbit and entry,"Orbit and reentry")
	check(f.success and f.rocket.touchdown<9 and Vector3(f.world.origin).length()>50000,"Remote landing")
	print("CHUBZ ORBITER ", "FAIL" if failed else "PASS"," MET ",f.duration," touchdown ",f.rocket.touchdown," origin ",f.world.origin)
