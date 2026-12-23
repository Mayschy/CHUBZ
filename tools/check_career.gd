extends SceneTree
## Career money: locks, paying at the pad, refunds, insurance, the office loan; Creative stays free.
var failures := 0

func _initialize(): run.call_deferred()

func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)

func ticks(n: int):
	for i in n: await physics_frame

func on(path: String) -> bool:
	for i in 400:
		await process_frame
		if current_scene and current_scene.scene_file_path==path and not root.get_node("Navigation").loading():
			await ticks(12)
			return true
	return false

func run():
	var s = root.get_node("Session")
	var w = root.get_node("Workshop")
	var nav = root.get_node("Navigation")
	s.career = false
	check(Career.is_open("aurora") and Career.refusal()=="","Creative: everything open and free")
	s.career = true
	Contracts.reset()
	check(Career.money()==Career.START and Career.is_open("engine") and not Career.is_open("titan"),"A new career: %d and a small stock" % Career.money())
	var known := {}
	for client in Career.CLIENTS:
		for row in Career.CLIENTS[client].opens:
			for id in row: known[id] = int(known.get(id,0))+1
	check(w.CATALOG.keys().all(func(id): return known.get(id,0)==1 and Career.PRICES.has(id)),"Every part has a price and exactly one way to open it")
	# The hangar: closed parts are not on show and cannot be ordered.
	w.layout = [w.item("engine",Vector3(0,.5,0)),w.item("tank",Vector3(0,1.9,0)),w.item("capsule",Vector3(0,3.42,0)),w.item("chute",Vector3(0,4.25,0))]
	w.stages = 1
	nav.go(nav.HALL)
	check(await on(nav.HALL),"Hangar")
	var hall = current_scene
	check(not hall.free_parts.get_children().any(func(b): return not Career.is_open(b.get_meta("id"))),"Only open parts on show")
	check(hall.orders.request("titan").contains("Crumb"),"The counter names who opens the T-96: "+hall.orders.request("titan"))
	var price := Career.cost(w.layout)
	check(price==1500 and price==Career.BASIC,"The simplest rocket costs %d" % price)
	hall.open_console()
	check(not hall.launch.disabled and hall.launch.text.contains("1 500"),"Console: "+hall.launch.text)
	# Not flown: everything back.
	nav.go(nav.PAD)
	check(await on(nav.PAD) and Career.money()==Career.START-price,"Paid at the pad: %d left" % Career.money())
	nav.go(nav.HALL)
	check(await on(nav.HALL) and Career.money()==Career.START,"Came back without a launch: full refund")
	# Flown and landed whole.
	nav.go(nav.PAD)
	await on(nav.PAD)
	var f = current_scene
	f.launched = true
	f.rocket.on_ground = true
	f.rocket.freeze = true
	check(Career.bill().flown and f.standing().get("engine",0)==1,"The flight is on the bill")
	nav.go(nav.HALL)
	await on(nav.HALL)
	check(Career.money()==Career.START-150,"Whole rocket: 90 %% back, %d" % Career.money())
	check(current_scene.get_node("Till").slip!=null,"Receipt")
	# Lost.
	nav.go(nav.PAD)
	await on(nav.PAD)
	current_scene.launched = true
	current_scene.rocket.broken = true
	var before := Career.money()
	nav.go(nav.PAD)
	await on(nav.PAD)
	check(Career.money()==before+750-price,"Lost and relaunched: half back, paid again, %d" % Career.money())
	# Short of money: the way leads to the hangar.
	current_scene.launched = true
	Contracts._own().money = 400
	nav.go(nav.PAD)
	check(await on(nav.HALL),"Not enough for another one: back to the hangar")
	check(Career.money()==Career.BASIC and Career.refusal()=="","The office pays up to the simplest rocket")
	w.layout = [w.item("heavy",Vector3(0,.75,0))]
	check(Career.refusal().begins_with("Not open yet"),Career.refusal())
	w.layout = []
	for i in 9: w.layout.append(w.item("tank",Vector3(0,i*2.,0)))
	check(Career.refusal()=="Short by 750. Make the rocket cheaper.",Career.refusal())
	# Reputation.
	var r := Career.reward({"client_id":&"kettle","pay":2000,"rep":25})
	check(r.opened==["taper","titan"] and Career.level(&"kettle")==2 and Career.money()==3500,"Reward opens parts: %s" % [r.opened])
	Contracts.save()
	Contracts._loaded = ""
	check(Career.level(&"kettle")==2 and Career.money()==3500,"Saved and loaded")
	Contracts.reset()
	print("Failures: ",failures)
	quit(1 if failures else 0)
