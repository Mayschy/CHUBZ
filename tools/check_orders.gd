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
	var w = root.get_node("Workshop")
	var cards: Dictionary = orders.ui.cards
	check(cards.size()==w.CATALOG.size() and cards.size()==w.SHOP_ORDER.size(),"One card per part")
	var sheet: Image = preload("res://assets/order_sheet.png").get_image()
	if sheet.is_compressed(): sheet.decompress()
	for i in w.SHOP_ORDER.size():
		var id: String = w.SHOP_ORDER[i]
		var tile: AtlasTexture = cards[id].icon
		var cell := Rect2i(i%6*320,floori(i/6.)*200,320,200)
		check(tile!=null and Rect2i(tile.region)==cell and sheet.get_region(cell).get_used_rect().has_area() and cards[id].get_child(0).text==w.CATALOG[id].title,"Card "+id)
	var shelved := 0
	for row in PartsGuide.SHELVES:
		orders.ui.shelves[row[0]].pressed.emit()
		var shown: Array = cards.keys().filter(func(id): return cards[id].visible)
		check(shown==PartsGuide.stock(row[0]) and shown.size()>0,"Shelf %s shows its %d parts" % [row[0],shown.size()])
		shelved += shown.size()
	check(shelved==w.CATALOG.size(),"Every part stands on one shelf")
	check(PartsGuide.shelf("something_new")=="Utility","An unknown part falls into Utility")
	cards["quad"].mouse_entered.emit()
	check(orders.ui.title.text==w.CATALOG.quad.title and orders.ui.figures.get_child_count()==5,"Hover explains the part")
	key(KEY_ESCAPE)
	check(not orders.ui.visible and hall.player.active and not paused,"Esc restores hall input")
	key(KEY_E)
	var stock: int = hall.free_count()
	cards["wide"].pressed.emit()
	check(not orders.ui.visible and hall.free_count()==stock and orders.pending=="wide" and orders.busy>0,"Order closes the menu, the tube is busy")
	for i in 40: await physics_frame
	var body = hall.free_parts.get_child(-1)
	check(hall.free_count()==stock+1 and body.get_meta("id")=="wide" and body.position.y>8,"Reservoir comes down the tube")
	check(hall.player.camera.is_position_in_frustum(orders.DROP+Vector3.UP*3) and hall.player.camera.is_position_in_frustum(orders.DROP+Vector3.UP*11),"Platform and hatch in view")
	for i in 220: await physics_frame
	key(KEY_E)
	orders.order("tank")
	check(orders.ui.visible and hall.free_count()==stock+1 and orders.status.text.contains("blocked"),"Busy platform prevents stacking")
	body.position = Vector3(-15,3,14)
	for i in 4: await physics_frame
	orders.order("tank")
	hall.player.turn(Vector2(50,0))
	var mouse := InputEventMouseMotion.new()
	mouse.relative = Vector2(50,0)
	root.push_input(mouse)
	var yaw: float = hall.player.rotation.y
	for i in 40: await physics_frame
	check(hall.free_count()==stock+2 and hall.free_parts.get_child(-1).get_meta("id")=="tank","Clearing the platform enables another delivery")
	check(is_equal_approx(hall.player.rotation.y,yaw),"Mouse overrides auto-aim")
	print("Failures: ",failures)
	quit(1 if failures else 0)
