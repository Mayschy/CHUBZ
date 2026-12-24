extends SceneTree
## The people of the stations: figures and budget, where they stand, the prompt and
## the talk window, who owns E, offers and Creative, the passenger seat, cost far away.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_people.gd
const Person := preload("res://scripts/people/person.gd")
const Lines := preload("res://scripts/people/lines.gd")
const Deals := preload("res://scripts/people/deals.gd")
var failures := 0
var f
var session


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func ticks(n: int) -> void:
	for i in n: await physics_frame


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await ticks(2)


func run() -> void:
	session = root.get_node("Session")
	figures()
	words()
	session.career = true
	Contracts.reset()
	root.get_node("Workshop").decode(FileAccess.get_file_as_string("res://data/polar.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	await ticks(10)
	check(f.people!=null and f.people.crew.is_empty() and f.people.sleeping,"On the launch pad nobody is built")
	var t := Time.get_ticks_usec()
	for i in 200:
		f.people._physics_process(1./60)
		f.people._process(1./60)
	t = Time.get_ticks_usec()-t
	check(t/200<120,"Far away: %d us a frame" % (t/200))
	for info in Stations.LIST: await station(info)
	await talk()
	await passenger()
	await creative()
	print("Failures: ",failures)
	quit(1 if failures else 0)


func figures() -> void:
	var heights := []
	for id in Person.LOOKS:
		var p := Person.new()
		root.add_child(p)
		p.build(id)
		for i in 30: p.animate(1./60)
		var n: int = p.triangles()
		check(n>4000 and n<13000,"%s: %d triangles of clothes and gear" % [Career.CLIENTS[id].name,n])
		p.wave()
		p.talk(1.)
		p.mood = "JOY"
		for i in 30: p.animate(1./60)
		var box := AABB()
		var ok := true
		for m: MeshInstance3D in p.meshes():
			ok = ok and m.global_transform.is_finite()
			if m.is_visible_in_tree(): box = box.merge(m.global_transform*m.get_aabb())
		check(ok and box.position.y>-.12 and box.size.y<2.9 and box.size.x<3.,"%s: whole and on its feet (%.2f x %.2f m)" % [p.name,box.size.x,box.size.y])
		heights.append(p.height())
		p.free()
	check(heights.max()-heights.min()>.35,"Tall and short ones")
	# The player's own rig keeps its numbers.
	var c := Person.Chubz.new()
	check(c.frame==Vector3.ONE and c.hoist==0. and c.socket==c.SHOULDER and c.stance==c.ANKLE and c.splay==0.,"The players' proportions are untouched")
	c.free()


func words() -> void:
	var ok := true
	var longest := 0
	for client in Lines.SAY:
		var n := 0
		for moment in Lines.SAY[client]:
			for text in Lines.SAY[client][moment]:
				n += 1
				longest = maxi(longest,text.length())
		ok = ok and n>=25 and n<=(40 if client!=&"halfway" else 52)
		ok = ok and Lines.SAY[&"kettle"].keys().all(func(moment): return Lines.SAY[client].has(moment))
	check(ok and Lines.SAY.size()==6,"25-40 lines each, some more on the radio, every moment covered")
	check(longest<95,"Short lines (longest %d)" % longest)


## Puts the resting rocket on a station pad and the local Chubz beside it.
func land(info: Dictionary) -> Node3D:
	var b: RocketBody = f.rocket
	if f.boarding.outside: f.boarding.board()
	f._ignite()
	f.throttle_command = 0
	for row in b.stack.entries: row.active = false
	var d := Stations.direction(info)
	var r: float = Terrain.RADIUS+float(info.level)+.4
	var o: Vector3i = f.world.origin
	b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,d)),Vector3(d.x*r-o.x,d.y*r-Terrain.RADIUS-o.y,d.z*r-o.z))
	b.linear_velocity = -d*.5
	b.angular_velocity = Vector3.ZERO
	b.residual = Vector3.ZERO
	b.reset_physics_interpolation()
	await ticks(30)
	for i in 900:
		if f.boarding.can_exit(): break
		await physics_frame
	f.boarding.disembark()
	await ticks(40)
	return f.people.site(info.id)


## The player `gap` metres in front of the person, face to face.
func meet(client: StringName, gap := 1.3) -> CharacterBody3D:
	var c: Dictionary = f.people.crew[client]
	c.goal = c.at
	c.wait = 60.
	c.act = ""
	var node: Node3D = c.figure.get_parent()
	var p: CharacterBody3D = f.boarding.player
	var front := Vector3(sin(c.rest),0,cos(c.rest))
	p.global_position = node.to_global(c.at+front*gap+Vector3.UP*.05)
	p.velocity = Vector3.ZERO
	var to: Vector3 = p.get_parent_node_3d().global_basis.inverse()*(c.figure.global_position-p.global_position)
	p.rotation = Vector3(0,atan2(-to.x,-to.z),0)
	p.reset_physics_interpolation()
	await ticks(20)
	return p


func station(info: Dictionary) -> void:
	var client: StringName = info.id
	var title: String = Career.CLIENTS[client].name
	var node: Node3D = await land(info)
	check(f.people.crew.has(client) and f.people.crew.size()<=2,"%s is there after landing" % title)
	if not f.people.crew.has(client): return
	var c: Dictionary = f.people.crew[client]
	c.at = c.home
	f.people._put(c)
	await ticks(2)
	check(absf(f.ground.agl(c.figure.global_position))<.03,"%s stands on the ground" % title)
	# A ray finds the same ground under the feet, and no wall is touching.
	var up := node.global_basis.y
	var from: Vector3 = c.figure.global_position
	await meet(client,1.6)
	var space: PhysicsDirectSpaceState3D = f.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from+up*.9,from-up,1))
	check(not hit.is_empty() and absf((hit.position-from).dot(up))<.08,"%s: ground under the feet (%.3f m)" % [title,(hit.position-from).dot(up) if hit else 9.])
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = .45
	shape.height = 1.2
	query.shape = shape
	query.collision_mask = 1|2|4|16
	query.transform = Transform3D(node.global_basis,from+up*.75)
	check(space.intersect_shape(query,1).is_empty(),"%s stands clear of everything" % title)
	check(f.people.addressed()==client and f.people.hint.visible and title.to_upper() in f.people.hint_text.text,"%s: %s" % [title,f.people.hint_text.text])
	# Turns to whoever comes, and walks around but not away.
	var p: CharacterBody3D = f.boarding.player
	p.global_position = node.to_global(c.at+Vector3(1.7,.05,-.3))
	await ticks(90)
	var to: Vector3 = node.to_local(p.global_position)-c.at
	check(absf(wrapf(atan2(to.x,to.z)-c.yaw,-PI,PI))<.6,"%s looks at the visitor" % title)
	p.global_position = node.to_global(Vector3(0,.05,0))
	p.reset_physics_interpolation()
	for i in 8:
		f.people._idle(client,c)
		await ticks(60)
	check(c.at.distance_to(c.home)<f.people.ROAM+.05,"%s stays around (%.1f m)" % [title,c.at.distance_to(c.home)])


## At the last station (Caldera): the window and everything that competes for E.
func talk() -> void:
	var ppl = f.people
	var p := await meet(&"volcano")
	await key(KEY_E,true)
	await key(KEY_E,false)
	check(ppl.talk.client==&"volcano" and ppl.talk.visible and not p.active,"E opens the window and the player stands still")
	check(Input.mouse_mode==Input.MOUSE_MODE_VISIBLE or DisplayServer.get_name()=="headless","The mouse is free")
	check(not ppl.hint.visible and ppl.talk.line.text!="","The person speaks: \"%s\"" % ppl.talk.line.text)
	check(ppl.talk.offers.size()>2 and ppl.talk.list.get_child_count()==ppl.talk.offers.size(),"%d offers are listed" % ppl.talk.offers.size())
	check(not ppl.talk.go.disabled,"The first offer can be taken")
	ppl.talk.choose(ppl.talk.offers.size()-1)
	check(ppl.talk.go.disabled and ppl.talk.note.text.contains("Level "),"A later one is shut: %s" % ppl.talk.note.text)
	check(ppl.talk.next_line.text.contains("level 1") and ppl.talk.next_line.text.contains(Career.shop().CATALOG["big_leg"].title),ppl.talk.next_line.text)
	var before := p.global_position
	await key(KEY_W,true)
	await ticks(20)
	await key(KEY_W,false)
	check(p.global_position.distance_to(before)<.15,"W does nothing behind the window")
	check(not paused and f.is_physics_processing(),"The flight goes on")
	ppl.talk.choose(0)
	ppl.talk.accept()
	check(Contracts.active() and String(Contracts.current().id)==String(ppl.talk.offers[0].id),"Accept takes the contract")
	check(ppl.talk.drop.visible and not ppl.talk.go.visible,"The running one can be dropped here")
	await key(KEY_ESCAPE,true)
	await key(KEY_ESCAPE,false)
	check(ppl.talk.client==&"" and p.active and root.get_node("Navigation").page=="","Esc closes the window, not the game")
	# Done near the client: the person of that contract cheers and the window tells what opened.
	Contracts.decline()
	await meet(&"volcano")
	Contracts._own().rep["volcano"] = 0
	Contracts.revision += 1
	ppl._notice()
	ppl._was = "supply_kettle active"
	Contracts._own().id = "supply_kettle"
	Contracts._own().status = Contracts.COMPLETE
	Contracts._own().rep["volcano"] = 12
	var row: Dictionary = Contracts.LIST[0]
	var client := Deals.client_of(row)
	Contracts._own().rep[String(client)] = 12
	var c: Dictionary = ppl.crew[&"volcano"]
	ppl.crew[client] = c             # Rivet stands in for Crumb, who is far away
	Contracts.revision += 1
	ppl._notice()
	check(ppl.fresh.has(client) and "taper" in ppl.fresh[client].opened,"A finished contract knows what it opened")
	check(c.figure.cheering>0 and ppl.caption.visible,"Cheers and says \"%s\"" % ppl.caption_text.text)
	if client!=&"volcano": ppl.crew.erase(client)
	ppl.fresh[&"volcano"] = {"title":"Loose bolts","opened":["big_leg"],"pay":1200,"rep":12}
	ppl.talk.open(&"volcano")
	check(ppl.talk.news.visible and ppl.talk.news_text.text.contains("OPENED"),ppl.talk.news_text.text.replace("\n","   "))
	ppl.talk.close()
	Contracts.reset()
	# A crate keeps E.
	p = await meet(&"volcano")
	var crate = f.cargo.spawn("S",Transform3D(p.global_basis.orthonormalized(),p.global_position+p.global_basis.y.normalized()*.4))
	await ticks(2)
	check(ppl.addressed()==&"volcano","A crate on the ground is no obstacle")
	f.cargo.focus = {"action":"take","crate":crate}
	check(ppl.addressed()==&"","A crate in the crosshair owns E")
	f.cargo.focus = {}
	crate.carrier = root.get_node("Session").me()
	check(ppl.addressed()==&"","So does one in the hands")
	crate.carrier = 0
	crate.global_position += p.global_basis.y.normalized()*200.
	# The pump.
	f.rocket.fuel = f.rocket.liquid_capacity()*.4
	p.global_position = ppl.site(&"volcano").to_global(StationSite.PUMP+Vector3(1.4,.05,0))
	p.reset_physics_interpolation()
	await ticks(10)
	await key(KEY_E,true)
	await ticks(20)
	check(f.station.pumping and ppl.talk.client==&"","E still pumps fuel")
	await key(KEY_E,false)
	# Landing and crash next to them, snowballs.
	await meet(&"volcano",6.)
	c = ppl.crew[&"volcano"]
	ppl._witness("landed",c.figure.global_position)
	check(c.figure.waving>0,"Waves when a rocket comes down")
	ppl._witness("crash",c.figure.global_position)
	check(c.figure.mood=="SCARED","Does not like a crash")
	ppl.caption_left = 0.
	var goal: Vector3 = c.figure.global_position+c.figure.global_basis.y*.8
	var start: Vector3 = goal+c.figure.global_basis.z.normalized()*2.
	f.social.snow.throw(f.world.planet(start),(goal-start).normalized()*14.,1)
	for i in 60:
		await physics_frame
		if ppl.caption_left>0: break
	check(ppl.caption_left>0 and c.figure.is_ancestor_of(f.social.snow.stuck[-1].node),"A snowball sticks and gets an answer: \"%s\"" % ppl.caption_text.text)


func passenger() -> void:
	var fake: Node = f.jobs
	fake.set_physics_process(false)     # the script decides who rides
	var lounge := -1
	for row in f.rocket.stack.entries: if row.id=="lounge": lounge = int(row.uid)
	check(lounge>=0,"The Polar Express has a Vista")
	fake.riding = &"volcano"
	fake.seat_uid = lounge | RocketStack.OPPOSITE
	await ticks(40)
	check(not f.people.crew.has(&"volcano"),"A passenger is not on the pad")
	f.boarding.board()
	await ticks(5)
	f.boarding.enter_seat(lounge,"passenger")
	await ticks(5)
	f.cockpit.enable()
	for i in 6: await process_frame
	var guest = f.people.passenger
	check(is_instance_valid(guest) and guest.client==&"volcano" and guest.seated and guest.is_visible_in_tree(),"Rivet sits in the Vista")
	check(is_instance_valid(guest) and guest.get_parent()==f.cockpit.interior and not f.cockpit.opposite.visible,"In the seat across, instead of a crew mate")
	# At the destination for the rest of the flight.
	f.people.moved[&"volcano"] = &"kettle"
	fake.riding = &""
	await ticks(40)
	check(not is_instance_valid(f.people.passenger) and not f.people.crew.has(&"volcano"),"Gets out, and is not at home")
	f.cockpit.disable()
	await land(Stations.by_id(&"kettle"))
	check(f.people.crew.has(&"volcano") and f.people.crew.has(&"kettle"),"Stands next to Crumb at the destination")
	var a: Vector3 = f.people.crew[&"volcano"].home
	check(a.distance_to(f.people.crew[&"kettle"].home)>2.,"With room between them")


func creative() -> void:
	session.career = false
	await meet(&"kettle")
	check(f.people.addressed()==&"kettle","Creative: Crumb is there")
	f.people.talk.open(&"kettle")
	check(f.people.talk.line.text!="" and f.people.talk.list==null and f.people.talk.offers.is_empty(),"Talks, offers nothing: \"%s\"" % f.people.talk.line.text)
	f.people.talk.more.pressed.emit()
	var one: String = f.people.talk.line.text
	f.people.talk.more.pressed.emit()
	check(one!=f.people.talk.line.text,"Small talk moves on")
	f.people.talk.close()
	check(f.people.talk.get_child_count()==0,"Nothing is left of the window")
