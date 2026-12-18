extends Node
## Checks scene transitions, graphics settings and restoration across launches.

var failed := false
var capture := false


func check(ok: bool,label: String) -> void:
	failed = failed or not ok
	print("PASS " if ok else "FAIL ",label)


func wait_frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func shot(title: String) -> void:
	if capture:
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.resize(1280,720,Image.INTERPOLATE_LANCZOS)
		DirAccess.make_dir_recursive_absolute("user://shots")
		img.save_png("user://shots/"+title+".png")


func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	get_viewport().push_input(event,true)
	event.pressed = false
	get_viewport().push_input(event,true)


func run() -> void:
	capture = OS.has_feature("editor") and "--capture" in OS.get_cmdline_user_args()
	var tree := get_tree()
	await wait_frames(40)
	check(tree.current_scene.scene_file_path==Navigation.MENU,"Main menu")
	if "--restore-test" in OS.get_cmdline_user_args():
		check(Navigation.time_index==3 and Navigation._preset()==2,"Restored night and High")
		tree.quit(int(failed))
		return
	for i in [0,1,3,2]:
		Navigation.apply_preset(i)
		check(Navigation._preset()==i,"Preset "+str(i))
		await wait_frames(4)
	Navigation.set_time(1)
	await wait_frames(65)
	await shot("menu")
	Navigation.settings()
	await wait_frames(16)
	await shot("settings")
	Navigation.resume()
	tree.current_scene.new_rocket()
	await tree.scene_changed
	var hangar := tree.current_scene
	check(Workshop.valid(),"New rocket")
	var original := Workshop.snapshot()
	var lamp := Workshop.item("lamp",Vector3(.83,1.9,0))
	Workshop.layout.append(lamp)
	hangar.rebuild()
	check(Workshop.decode(Workshop.encode()) and Workshop.valid(),"Lamp JSON")
	await wait_frames(4)
	key(KEY_L)
	await wait_frames(3)
	var light = hangar.rocket.find_children("*","SpotLight3D",true,false)[0]
	check(light.visible and Workshop.lights,"L lights")
	Navigation.set_time(3)
	await wait_frames(60)
	await shot("night-hall")
	Workshop.restore(original)
	hangar._launch()
	await tree.scene_changed
	var flight := tree.current_scene
	for hour in [0,1,2,3]:
		Navigation.set_time(hour)
		await wait_frames(68)
		await shot(Navigation.TIMES[hour].to_lower())
		var site = flight.find_children("*","WorldEnvironment",false,false)[0]
		check(absf(site.artificial-[.54,0.,.72,1.][hour])<.01 and not site.emissive.is_empty(),"Building lights "+str(hour))
	flight._ignite()
	await wait_frames(30)
	key(KEY_ESCAPE)
	var frozen: Vector3 = flight.rocket.position
	await wait_frames(20)
	await shot("pause")
	check(tree.paused and frozen==flight.rocket.position,"Physics paused")
	key(KEY_ESCAPE)
	await wait_frames(22)
	check(not tree.paused and flight.rocket.position.y>frozen.y,"Resume")
	await shot("night-launch")
	Navigation.leave(Navigation.MENU)
	check(Navigation.page=="confirm","Confirm flight exit")
	Navigation.go(Navigation.MENU)
	await tree.scene_changed
	check(tree.current_scene.scene_file_path==Navigation.MENU,"Return to menu")
	if not tree.current_scene.saved.is_empty():
		var design = tree.current_scene.saved.duplicate(true)
		tree.current_scene.load_rocket()
		await tree.scene_changed
		check(Workshop.snapshot()==design,"Load Rocket from menu")
		Navigation.go(Navigation.MENU)
		await tree.scene_changed
	print("VISUAL ", "FAIL" if failed else "PASS")
	tree.quit(int(failed))
