extends SceneTree
## Exercise real Godot layout with all crew slots, panels, and long player names.
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func separate(group: Dictionary) -> void:
	var seen := {}
	for key in group:
		var rect: Rect2 = group[key].get_global_rect()
		if not root.get_visible_rect().encloses(rect):
			print("FAIL off screen ", key, rect)
			failures += 1
		for other in seen:
			if rect.intersects(seen[other]):
				print("FAIL ", key, rect, " vs ", other, seen[other])
				failures += 1
		seen[key] = rect


func run() -> void:
	const LONG := "WWWWWWWWWWWWWWWW"
	root.get_node("Session").nick = LONG
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	var hud = f.flight_hud
	var st = f.station
	var panel = hud.crew_panel
	f.hud.set_panel(-1,true)
	await create_timer(.5).timeout
	separate({"solo": panel.main_label, "bubble": hud.bubble, "recovery": f.hud.recovery})
	hud.set_crew([{"peer":1,"name":LONG,"seat":"pilot"},
		{"peer":2,"name":LONG,"seat":"passenger"},{"peer":3,"name":LONG,"seat":"watching"}])
	hud.spectator(true)
	f.boarding.seat = "passenger"
	f.crew.text = LONG + " · Flight systems nominal. Probably."
	st.banner.show()
	st.banner_left = 10
	st.banner_sub.text = "Supply run  ·  Kettle Flats"
	st.pumping = true
	st.set_physics_process(false)
	f.warp.set_process(false)
	f.warp.badge.show()
	f.warp.line.show()
	f.warp.line.text = "Warp stopped"
	f.warp.plate.show()
	f.warp.plate_text.text = "WARP  ×4  proposed by %s   ·   waiting for the crew  2/3   (10 s)" % LONG
	for window in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(3840,2160)]:
		root.size = window
		for opened in [true,false]:
			f.hud.set_panel(4,opened)
			await create_timer(.4).timeout
			print("Layout ",root.size," canvas ",root.get_visible_rect()," F5 ",opened)
			separate({"home":hud.home_prompt.get_parent(), "watch":hud.banner, "objective":st.chip, "complete":st.banner,
				"vote":f.warp.plate,"warp":f.warp.badge,"message":f.warp.line,
				"speech":hud.bubble, "camera":panel.main_caption,
				"flight":f.hud.flight_data,"controls":f.hud.controls,"engines":f.hud.engines,
				"recovery":f.hud.recovery,"ball":f.hud.attitude,"prompt":f.boarding.label,
				"rider":panel.faces[2].caption,"watcher":panel.faces[3].caption,
				"rider_frame":panel.faces[2].frame,"watcher_frame":panel.faces[3].frame,
				"pilot":panel.main_frame,"pump":st.pump_panel})
	f.boarding.disembark()
	f.launched = true
	f.rocket.freeze = false
	await create_timer(1.2).timeout    # the rocket has to rest for .8 s
	if not hud.home_prompt.is_visible_in_tree():
		print("FAIL missing home action on foot")
		failures += 1
	separate({"home":hud.home_prompt,"prompt":f.boarding.label,"jetpack":f.boarding.player.jetpack.gauge,
		"pump":st.pump_panel,"cargo":f.cargo.prompt,"objective":st.chip,"complete":st.banner})
	print("HUD LAYOUT ", "PASS" if failures==0 else "FAILED %d" % failures)
	quit(0 if failures==0 else 1)
