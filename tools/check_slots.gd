extends SceneTree
## The saved careers: three slots, the rocket on the crane, erasing, a spoiled file.
## godot --headless --path . --script res://tools/check_slots.gd
var failures := 0
var session: Node
var shop: Node
var nav: Node


func _initialize(): run.call_deferred()


func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func opened(path: String):
	for i in 600:
		await process_frame
		if current_scene and current_scene.scene_file_path==path and not nav.loading(): break
	for i in 4: await process_frame


func run():
	session = root.get_node("Session")
	shop = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session.set_career(true)
	for n in range(1,Contracts.SLOTS+1): Contracts.erase_slot(n)
	check([1,2,3].all(func(n): return Contracts.peek(n).is_empty()),"Three careers, all new")
	session.set_slot(1)
	Contracts._own().money = 20000
	Contracts._own().rep = {"office":100}
	Contracts._own().done = {"office_ground":2,"office_ten":1}
	Contracts.save()
	change_scene_to_file(Career.MENU)
	await opened(Career.MENU)
	check(current_scene.slots.visible and "20 000" in current_scene.slots.get_child(0).text and "3 done" in current_scene.slots.get_child(0).text and "New" in current_scene.slots.get_child(1).text,"The menu shows them: %s" % current_scene.slots.get_child(0).text.replace("\n"," / "))
	current_scene._choose(false)
	check(not current_scene.slots.visible and not current_scene.erase.visible,"Creative has no careers to pick")
	current_scene._choose(true)
	current_scene.play()
	await opened(Career.HALL)
	check(shop.layout.size()==nav.starter[0].size(),"The first rocket is the simplest one")
	shop.decode(FileAccess.get_file_as_string("res://data/hopper.json"))
	var hopper: int = shop.layout.size()
	nav.go(Career.MENU)
	await opened(Career.MENU)
	current_scene._slot(2)
	check(Career.money()==Career.START and Career.level(&"office")==0,"Career 2 starts from nothing")
	current_scene.play()
	await opened(Career.HALL)
	check(shop.layout.size()==nav.starter[0].size(),"and has no rocket of career 1")
	Contracts._own().rep = {"office":3}
	nav.go(Career.MENU)
	await opened(Career.MENU)
	current_scene._slot(1)
	check(Career.money()==20000 and Career.rep(&"office")==100,"Career 1 is as it was")
	current_scene.play()
	await opened(Career.HALL)
	check(shop.layout.size()==hopper,"with its rocket on the crane (%d parts)" % shop.layout.size())
	# The game is closed on the pad and in flight.
	nav.go(Career.PAD)
	await opened(Career.PAD)
	var paid: int = Career.money()
	check(paid<20000,"Paid for (%d)" % paid)
	Contracts._loaded = ""
	Career.settle({})
	check(Career.money()==20000,"Closed on the pad: all of it comes back")
	Career.charge()
	Career.flown()
	Contracts._loaded = ""
	Career.settle({})
	var insured: int = Career.money()-paid
	check(absi(insured-Career.cost(shop.layout)/2)<=20,"Closed in flight: the insurance (%d)" % insured)
	# A spoiled file.
	Contracts._loaded = ""
	Career.money()
	var file := FileAccess.open(Contracts.slot_file(1),FileAccess.WRITE)
	file.store_string('{"money": 12')
	file.close()
	Contracts._loaded = ""
	check(Career.rep(&"office")==100 and Career.money()==paid+insured,"A spoiled save falls back on its copy")
	change_scene_to_file(Career.MENU)
	await opened(Career.MENU)
	current_scene._slot(2)
	current_scene._erase()
	check(not Contracts.peek(2).is_empty(),"The first press only asks")
	current_scene._erase()
	check(Contracts.peek(2).is_empty() and not Contracts.peek(1).is_empty(),"The second one erases career 2 alone")
	for n in range(1,Contracts.SLOTS+1): Contracts.erase_slot(n)
	session.set_slot(1)
	session.set_career(false)
	print("Failures: ",failures)
	quit(failures)
