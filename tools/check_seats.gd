extends SceneTree
## Seats and boarding (v0.0.14): pilot capsule, passenger pods, the net hook.
## Runs the passenger part only when the passenger pod part exists.

var failures := 0


class FakeNet:
	extends RefCounted
	var requests: Array = []
	var left: Array = []
	func request_seat(uid: int) -> void:
		requests.append(uid)
	func seat_left(uid: int) -> void:
		left.append(uid)


func _initialize():
	run.call_deferred()


func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1


func ticks(count: int):
	for i in count:
		await physics_frame


func key(code: Key, pressed: bool):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await ticks(2)


func uid_of(workshop, id: String) -> int:
	for row in workshop.layout:
		if row.id==id: return int(row.uid)
	return -1


func launch_scene():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	await ticks(8)
	return current_scene


func run():
	var workshop = root.get_node("Workshop")
	var changes := [0]
	# --- pilot only (Solo) ---------------------------------------------------
	var pad = await launch_scene()
	var access = pad.boarding
	access.seat_changed.connect(func(): changes[0] += 1)
	var pilot := uid_of(workshop,"capsule")
	check(access.seat=="pilot" and access.seat_uid==pilot,"Solo starts in the pilot seat")
	var list: Array = access.hatches()
	check(list.size()==1 and list[0].kind=="pilot" and list[0].uid==pilot,"One hatch: the capsule")
	var index: int = pad.rocket.stack.parts.find(load("res://data/parts/capsule.tres"))
	check(list[0].position.distance_to(pad.rocket.to_global(pad.rocket.stack.positions[index]))<.001,"Hatch at the capsule")
	access.disembark()
	await ticks(4)
	check(access.outside and access.seat=="" and access.seat_uid==-1 and access.exit_uid==pilot,"Outside: no seat")
	check(changes[0]==1,"seat_changed on leaving")
	check(access.near_seat().get("uid",-2)==pilot,"near_seat at the capsule hatch")
	check(access.label.text.begins_with("F   Board capsule"),"Prompt: Board capsule")
	access.board()
	check(not access.outside and access.seat=="pilot" and access.seat_uid==pilot and changes[0]==2,"Solo board() takes the pilot seat")
	# --- net hook --------------------------------------------------------------
	var fake := FakeNet.new()
	access.net = fake
	access.disembark()
	await ticks(4)
	check(fake.left==[pilot],"net.seat_left(uid) on exit")
	await key(KEY_F,true)
	await key(KEY_F,false)
	check(access.outside and fake.requests==[pilot],"Online F asks the host instead of boarding")
	access.refuse("Cockpit taken")
	await ticks(2)
	check(access.outside and access.label.text.begins_with("Cockpit taken"),"Refusal shown")
	access.taken[pilot] = 1
	access.board()
	check(fake.requests.size()==1 and access.notice=="Cockpit taken","Taken cockpit refused locally")
	access.taken.clear()
	access.enter_seat(pilot,"pilot")
	check(not access.outside and access.seat=="pilot","Host enter_seat boards")
	access.net = null
	# --- bodies override ---------------------------------------------------------
	access.bodies = func(): return []
	check(access.hatches().is_empty(),"bodies Callable used for hatches")
	access.bodies = Callable()
	# --- passenger pod -----------------------------------------------------------
	if not workshop.CATALOG.has("passenger"):
		print("SKIP passenger pod part not in the catalogue yet")
	else:
		await passenger(workshop)
	print("Failures: ",failures)
	quit(1 if failures else 0)


func passenger(workshop):
	var pod_h: float = workshop.CATALOG.passenger.height
	var cap_h: float = workshop.CATALOG.capsule.height
	workshop.layout = [workshop.item("engine",Vector3(0,.5,0)),workshop.item("tank",Vector3(0,1.9,0)),
		workshop.item("passenger",Vector3(0,2.8+pod_h/2,0)),workshop.item("capsule",Vector3(0,2.8+pod_h+cap_h/2,0))]
	var pod := uid_of(workshop,"passenger")
	var pilot := uid_of(workshop,"capsule")
	var pad = await launch_scene()
	var access = pad.boarding
	var list: Array = access.hatches()
	check(list.size()==2 and list[0].kind=="pilot" and list[1].kind=="passenger" and list[1].uid==pod,"Hatches: pilot, then pod")
	check(list[1].position.y<list[0].position.y,"Pod hatch below the capsule")
	check(access.boardable().size()==1,"Solo offers only the capsule")
	# Host puts Chubz into the pod (Solo path, net = null).
	access.enter_seat(pod,"passenger")
	await ticks(3)
	check(access.seat=="passenger" and access.seat_uid==pod and not access.outside,"enter_seat from inside: passenger")
	check(access.label.visible and access.label.text==access.PASSENGER_HINT,"Passenger hint")
	access.disembark()
	await ticks(10)
	var pip = access.player
	check(access.outside and access.exit_uid==pod,"Leaves from the pod")
	check(absf(access.deck_height-access.levels[pod])<.001 and access.high>access.deck_height+.5,"Lift starts at the pod hatch")
	check(pip.is_on_floor() and absf(pip.position.y-access.deck_height)<.1,"Standing on the lift at the pod")
	check(access.near_seat().is_empty(),"Solo: pod hatch not boardable")
	await key(KEY_E,true)
	await ticks(90)
	await key(KEY_E,false)
	await ticks(10)
	check(is_equal_approx(access.deck_height,access.high) and access.near_seat().get("uid",-2)==pilot,"Ride up to the capsule")
	await key(KEY_Q,true)
	await ticks(40)
	check(is_equal_approx(access.deck_height,access.levels[pod]),"Lift pauses at the pod on the way down")
	await key(KEY_Q,false)
	await ticks(4)
	# Online: the pod is boardable, F requests it.
	var fake := FakeNet.new()
	access.net = fake
	await ticks(2)
	check(access.near_seat().get("uid",-2)==pod and access.label.text.begins_with("F   Board crew pod"),"Online: Board crew pod")
	await key(KEY_F,true)
	await key(KEY_F,false)
	check(fake.requests==[pod] and access.outside,"request_seat(pod)")
	access.enter_seat(pod,"passenger")
	check(access.seat=="passenger" and not access.outside,"Host seats the passenger")
	access.disembark()
	await ticks(4)
	check(fake.left==[pod] and access.exit_uid==pod,"seat_left(pod)")
	access.net = null
	access.board()
	check(access.seat=="pilot" and access.seat_uid==pilot,"Solo board() is always the pilot seat")
