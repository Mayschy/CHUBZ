extends "check_puffin.gd"
## v0.0.43.1: two Puffins, F beside the deck, the one rental, two bays in one rocket.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_puffin_two.gd


func key(code: int):
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	P._input(e)


## Sherpa with a second Vehicle Bay on top of the first.
func twin() -> void:
	w.decode(FileAccess.get_file_as_string("res://data/sherpa.json"))
	var bay: Dictionary = w.layout.filter(func(r): return r.id=="garage")[0]
	for r in w.layout.duplicate():
		if r.id=="ladder": w.layout.erase(r)
		elif r.pos.y>bay.pos.y: r.pos.y += 2.2
	var two := bay.duplicate(true)
	two.uid = 990
	two.pos.y += 2.2
	w.layout.append(two)


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	session.career = true
	session._own_career = true
	check(Career.puffin_count(true)==1 and Career.puffin_count(false)==0 and Career.puffin_count(null)==0 and Career.puffin_count(2.0)==2,"Old and new saves")
	book()
	Contracts._own().money = 20000
	check(Career.buy_puffin()=="" and Career.buy_puffin()=="" and Career.buy_puffin()!="" and Career.money()==15000,"Two for 5000, no third")
	for part in [_two_on_pad,_deck_keys,_twin,_rent]:
		book()
		Contracts._own().puffin = 2
		await part.call()
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)


func _two_on_pad():
	await pad("hopper_xl",&"polar_boots")
	await ticks(10)
	P = f.puffins
	await ticks(90)
	var all: Array = P.list.values()
	check(all.size()==2 and all.all(func(v): return v.freeze),"Two wait at the pad")
	if all.size()==2: check(all[0].global_position.distance_to(all[1].global_position)>2.,"side by side, %.1f m" % all[0].global_position.distance_to(all[1].global_position))


func _deck_keys():
	await pad("sherpa",&"polar_boots")
	await ticks(10)
	P = f.puffins
	check(P.list.size()==1,"One aboard, one at the pad")
	for v in P.list.values(): P.remove(v)
	var g = P.garages()[0]
	f.boarding.disembark()
	await ticks(30)
	P.request("deck",[g.uid()])
	for i in 60*20:
		await physics_frame
		if P.list.size(): break
	await ticks(60)
	var v = P.list.values()[0]
	await walk_to(v,Vector3(-1.2,.2,0))
	check(P.focus.get("act","")=="deck" and P.focus.get("board",-1)==v.id,"Both keys: %s" % P.focus.get("text",""))
	key(KEY_F)
	await ticks(3)
	check(P.riding==v.id and P.seat==0,"F: at the bars on the deck")
	key(KEY_F)
	await ticks(20)
	check(P.riding<0,"F: off again")
	v.kind = "eggs"
	await walk_to(v,Vector3(-1.2,.2,.6))
	key(KEY_F)
	await ticks(3)
	check(P.riding==v.id,"F with a crate in the cradle")
	key(KEY_F)
	await ticks(20)
	v.kind = ""
	v.rental = true
	await walk_to(v,Vector3(-1.2,.2,0))
	check(P.focus.get("board",-1)==v.id and P.focus.act=="","Rental on the deck: %s" % P.focus.get("text",""))
	P.request("deck",[g.uid()])
	await ticks(5)
	check(P.list.size()==1 and not g.loaded() and P.notice!="","Refused: %s" % P.notice)
	v.rental = false
	await walk_to(v,Vector3(-1.2,.2,0))
	key(KEY_E)
	await ticks(5)
	check(P.list.is_empty() and g.loaded(),"The own one goes aboard on E")


func _twin():
	twin()
	await pad("",&"polar_boots")
	P = f.puffins
	check(P.garages().size()==2 and P.garages().all(func(g): return g.loaded()) and P.list.is_empty(),"Two bays, two Puffins aboard")
	f.launch_or_stage()
	f.throttle_command = 1.
	for i in 60*12:
		await physics_frame
		f.throttle_command = 1.
	check(f.launched and not f.rocket.broken and f.rocket.altitude()>100.,"It flies: %.0f m, %.0f kg" % [f.rocket.altitude(),f.rocket.mass])
	Contracts._own().puffin = 1
	var n := 0
	for r in w.flight_stack(true).entries: n += int(Cargo.contents(r)[0]=="puffin") if r.id=="garage" else 0
	check(n==1,"One owned: only one flies along")


func _rent():
	await pad("sherpa",&"polar_boots")
	P = f.puffins
	for v in P.list.values(): P.remove(v)
	take_off()
	await land(&"polar")
	await ticks(200)
	var rented := func(): return P.list.values().filter(func(v): return v.rental)
	check(rented.call().size()==1 and P.garages()[0].loaded(),"A rental although one is aboard")
	P.spawn(rented.call()[0].global_transform.translated(Vector3(5,1,0)))
	await ticks(200)
	check(rented.call().size()==1 and P.list.size()==2,"No more of them")
	var v = rented.call()[0]
	v.global_position += f.world.tangent(f.world.planet(v.global_position)).x*4000.
	await ticks(150)
	check(rented.call().size()==1 and f.station.goal_distance(&"polar",rented.call()[0].global_position)<200.,"Left far away it is back at its post")
