extends SceneTree
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ",label)
	failures += int(not ok)

func run():
	var w = root.get_node("Workshop")
	change_scene_to_file("res://scenes/menu.tscn")
	await scene_changed
	var menu = current_scene
	check(menu.solo_box.get_child_count()==3 and menu.solo_box.get_child(0).text=="Play","Play, settings and exit")
	menu.solo_box.get_child(0).pressed.emit()
	await scene_changed
	var h = current_scene
	h.tests = true
	var panel = h.console_panel
	h.open_console()
	panel.begin_save()
	for i in 6: await process_frame
	check(panel.library.visible and not h.staging.visible,"Saved Rockets tab")
	check(root.get_visible_rect().encloses(panel.library.get_global_rect()),"Library fits viewport")
	var title := "Test / "+str(Time.get_ticks_usec())
	var starter: String = w.encode()
	panel.save_named(title)
	var path: String = panel.designs()[title]
	for key in panel.BUILT_INS:
		panel.load_design(panel.BUILT_INS[key])
		check(w.valid() and Cargo.loaded(w.layout)==0 and w.stages==(3 if key in ["Chubz Orbiter Mk.I","Courier"] else 2 if key=="Kryos Express" else 1),key)
	panel.load_design("res://data/polar.json")
	var polar: String = w.encode()
	panel.save_named(title)
	check(panel.confirm.visible,"Overwrite requests confirmation")
	panel.confirm.hide()
	panel.pending.call()
	panel.choose("Load",title,path)
	check(w.encode()==polar and polar!=starter,"Overwrite and load")
	panel.choose("Delete",title,path)
	panel.confirm.hide()
	panel.pending.call()
	check(not panel.designs().has(title),"Delete")
	panel.show_library(false)
	for i in 6: await process_frame
	check(root.get_visible_rect().encloses(h.staging.get_global_rect()),"Stage panel fits")
	var legacy = JSON.parse_string(polar)
	legacy.stages = 2
	for row in legacy.parts:
		if row[0]=="chute": row[7]=1
	check(w.decode(JSON.stringify(legacy)) and w.stages==1 and w.matches_file("res://data/polar.json"),"Legacy chute stage removed")
	var express := "res://data/kryos_vista.json"
	var original = JSON.parse_string(FileAccess.get_file_as_string(express))
	for row in original.parts:
		if row[0]=="aurora": row[2] += .56
		elif row[2]>8.46: row[2] += 1.12
	check(w.decode(JSON.stringify(original)) and w.valid() and w.matches_file("res://data/kryos_express.json"),"Original Express refitted")
	print("Failures: ",failures)
	quit(int(failures>0))
