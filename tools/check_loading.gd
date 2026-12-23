extends SceneTree
## Headless check of the v0.0.18 loading screen: threaded scene loads behind the
## overlay (forced with CHUBZ_ASYNC_LOAD=1, headless normally keeps the blocking change),
## retargeting while loading, go() while the new scene settles, Esc while loading,
## and the boot scene opening the menu.

var failures := 0
var nav: Node
var changes := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1


func idle(seconds := 60.0) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if nav.loader.phase == "":
			return
		await process_frame


func path() -> String:
	return current_scene.scene_file_path if current_scene else ""


func esc() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	root.push_input(event, true)


func _run() -> void:
	nav = root.get_node("Navigation")
	scene_changed.connect(func(): changes += 1)
	check(nav.loader.kind_of(nav.HALL) == &"hangar" and nav.loader.kind_of(nav.HANGAR) == &"hangar" and nav.loader.kind_of(nav.PAD) == &"launch" and nav.loader.kind_of(nav.MENU) == &"boot", "Reel kind per scene")
	# Headless default: the old blocking change (checks keep their frame counts).
	change_scene_to_file(nav.BOOT)
	await scene_changed
	for i in 4:
		await process_frame
	check(path() == nav.MENU and nav.loader.phase == "", "Boot opens the menu (headless: at once)")
	OS.set_environment("CHUBZ_ASYNC_LOAD", "1")
	root.get_node("Workshop").example()
	# Threaded load: the menu stays current under the overlay until the hall is loaded.
	changes = 0
	nav.go(nav.HALL)
	check(nav.loading() and nav.loader.screen.active() and path() == nav.MENU, "go() covers the screen and keeps the old scene while loading")
	check(nav.loader.screen.reel != null and nav.loader.screen.reel.kind == &"hangar", "Hangar reel")
	esc()
	await process_frame
	check(nav.page == "", "Esc does not pause over the loading screen")
	await scene_changed
	check(path() == nav.HALL and nav.loader.phase == "settle" and nav.loader.screen.covered(), "Hall arrives still covered")
	await idle()
	check(path() == nav.HALL and changes == 1 and not nav.loader.screen.active() and not paused, "Overlay gone after the hall settled, one scene change")
	# Retarget while loading: the newest target wins, one change only.
	changes = 0
	# A small scene can finish its threaded load before the next line runs (then
	# the second go() is the "settle -> next" path and changes twice).
	nav.go(nav.PAD)
	var racing: bool = nav.loader.phase == "load"
	nav.go(nav.MENU)
	if racing:
		check(nav.loader.target == nav.MENU, "Second go() retargets the load")
	else:
		check(nav.loader.queued == nav.MENU, "Second go() queued after the finished load")
	await idle()
	check(path() == nav.MENU and changes == (1 if racing else 2), "Retargeted load lands in the menu (%d changes)" % changes)
	# go() while the new scene settles: loads the next one right after.
	changes = 0
	nav.go(nav.PAD)
	await scene_changed
	check(path() == nav.PAD and nav.loader.phase == "settle", "Pad arrives")
	nav.go(nav.HALL)
	await idle()
	check(path() == nav.HALL and changes == 2 and not nav.loader.screen.active(), "go() during settle goes on to the hall")
	# Reload of the same scene (relaunch, bench hall reload).
	changes = 0
	var old := current_scene
	nav.go(nav.HALL)
	await idle()
	check(path() == nav.HALL and current_scene != old and changes == 1, "Same scene reloads")
	# Pad's relaunch and the workshop return go through the loading screen.
	nav.go(nav.PAD)
	await idle()
	changes = 0
	current_scene.relaunch()
	check(nav.loading(), "Relaunch uses the loading screen")
	await idle()
	check(path() == nav.PAD and changes == 1, "Relaunch reloads the pad")
	current_scene._return_to_hangar()
	check(nav.loading() and nav.loader.screen.reel.kind == &"hangar", "Return to workshop uses the hangar reel")
	await idle()
	check(path() == nav.HALL, "Back in the hall")
	# A missing scene leaves the current one running.
	nav.open("res://scenes/missing.tscn")
	await idle()
	check(path() == nav.HALL and not paused and not nav.loader.screen.active(), "Missing scene: stays in the hall")
	nav.go(nav.MENU)
	await idle()
	print("Failures: ", failures)
	quit(1 if failures else 0)
