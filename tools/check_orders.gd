extends SceneTree
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ",label)
	failures += int(not ok)

func key(code: Key):
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)

func run():
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	var orders = hall.orders
	hall.tests = true
	hall.player.position = orders.DESK+Vector3.BACK*2.7
	for i in 12: await physics_frame
	key(KEY_E)
	check(orders.ui.visible and not hall.player.active,"E opens the parts counter")
	# v20: the Parts / Contracts tabs and the contract buttons are not cards.
	var cards = orders.ui.find_children("*","Button",true,false).filter(func(b): return b.icon!=null)
	var w = root.get_node("Workshop")
	check(cards.size()==w.CATALOG.size() and cards.size()==w.SHOP_ORDER.size(),"One card per part")
	var sheet: Image = orders.SHEET.get_image()
	if sheet.is_compressed(): sheet.decompress()
	var seen := {}
	for i in cards.size():
		var id: String = w.SHOP_ORDER[i]
		var tile: AtlasTexture = cards[i].icon
		var cell := Rect2i(i%6*320,floori(i/6.)*200,320,200)
		check(not seen.has(id) and cards[i].get_child(0).text==w.CATALOG[id].title and Rect2i(tile.region)==cell and sheet.get_region(cell).get_used_rect().has_area(),"Card "+id)
		seen[id] = true
	key(KEY_ESCAPE)
	check(not orders.ui.visible and hall.player.active and not paused,"Esc restores hall input")
	key(KEY_E)
	if cards.size()==w.CATALOG.size():
		cards[w.SHOP_ORDER.find("wide")].pressed.emit()
	check(not orders.ui.visible and hall.free_count()==38,"Reservoir order closes menu before dispatch")
	for i in 33: await physics_frame
	var body = hall.free_parts.get_child(-1)
	check(hall.free_count()==39 and body.get_meta("id")=="wide" and body.linear_velocity.y<0,"Reservoir ejected")
	check(hall.player.camera.is_position_in_frustum(orders.DROP+Vector3.UP*3),"Chute in view")
	for i in 125: await physics_frame
	key(KEY_E)
	orders.order("tank")
	check(orders.ui.visible and hall.free_count()==39 and orders.status.text.contains("blocked"),"Busy pad prevents stacking")
	body.position = Vector3(-23,3,14)
	for i in 4: await physics_frame
	orders.order("tank")
	hall.player.turn(Vector2(50,0))
	var mouse := InputEventMouseMotion.new()
	mouse.relative = Vector2(50,0)
	root.push_input(mouse)
	var yaw: float = hall.player.rotation.y
	for i in 35: await physics_frame
	check(hall.free_count()==40 and hall.free_parts.get_child(-1).get_meta("id")=="tank","Clearing the bay enables another delivery")
	check(is_equal_approx(hall.player.rotation.y,yaw),"Mouse overrides auto-aim")
	print("Failures: ",failures)
	quit(1 if failures else 0)
