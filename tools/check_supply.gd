extends SceneTree
## Delivery tube: the largest, the tallest and the smallest part, the queue, a blocked
## platform, somebody walking under the hatch, and the guest's copy of the sequence.
var failures := 0
var hall
var orders
var tube

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ",label)
	failures += int(not ok)

func ticks(n: int):
	for i in n: await physics_frame

func until(what: Callable, limit := 400) -> int:
	for i in limit:
		if what.call(): return i
		await physics_frame
	return limit

func clear():
	for part in hall.free_parts.get_children():
		if part.global_position.distance_to(orders.DROP)<16:
			hall.free_parts.remove_child(part)
			part.free()
	await ticks(3)

## One delivery from the order to a part at rest; checks every tick on the way.
func deliver(id: String):
	await clear()
	var part: RocketPart = root.get_node("Workshop").CATALOG[id]
	var half: float = part.height*hall.K*.5
	var stock: int = hall.free_count()
	check(orders.request(id)=="","%s accepted" % part.title)
	var body: RigidBody3D
	var lowest := INF
	var last := INF
	var rose := 0.
	var fastest := 0.
	var petals_shut := true
	var seen := 0
	var landed := [-1]
	var clock := [0]
	var note := func(_id): landed[0] = clock[0]
	tube.landed.connect(note)
	for i in 330:
		await physics_frame
		clock[0] = i
		if tube.id=="" and body: break
		if hall.free_count()>stock and not body: body = hall.free_parts.get_child(-1)
		if not body: continue
		var under: float = body.global_position.y-half
		lowest = minf(lowest,under)
		if under<tube.HATCH and under+half*2.>tube.HATCH:
			seen += 1
			petals_shut = petals_shut and tube.opening()<.4
		if last<INF and landed[0]<0: rose = maxf(rose,under-last)
		if under<3. and landed[0]<0 and last<INF: fastest = maxf(fastest,(last-under)*60.)
		last = under
	tube.landed.disconnect(note)
	check(body!=null and body.get_meta("id")==id and seen>0 and not petals_shut,"%s passes the open hatch (%d ticks)" % [id,seen])
	check(landed[0]>30 and landed[0]<175,"%s lands after %.2f s" % [id,landed[0]/60.])
	check(lowest>tube.PLATE-(.09 if tube.is_small(id) else .03) and rose<.01,"%s never sinks into the platform (%.3f m)" % [id,lowest-tube.PLATE])
	if not tube.is_small(id): check(fastest<8.,"%s slows down over the platform (%.1f m/s)" % [id,fastest])
	await ticks(60)
	var off: Vector3 = body.global_position-orders.DROP
	check(not body.freeze and body.collision_layer==hall.FREE_LAYER and body.linear_velocity.length()<.05,"%s is an ordinary part at rest" % id)
	check(absf(off.y-tube.PLATE-half)<.06 and Vector2(off.x,off.z).length()+part.radius*hall.K<3.9,"%s rests on the platform (%.2f m off centre)" % [id,Vector2(off.x,off.z).length()])
	var skin: Node3D = body.get_child(0)
	check(skin.position.length()<.001 and skin.rotation.length()<.001 and tube.dip==0. and absf(tube.pad.position.y-tube.PARK)<.001 and tube.opening()==0.,"Tube and platform are back in place")
	return body

func run():
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	hall = current_scene
	hall.tests = true
	orders = hall.orders
	tube = orders.tube
	hall.player.position = Vector3(6,.1,14)
	await ticks(20)
	check(not orders.blocked(),"The platform starts clear")
	var body: RigidBody3D
	for id in ["titan","horizon","booster","engine","lamp","fin"]: body = await deliver(id)
	hall.begin_carry(body)
	await ticks(3)
	check(hall.carried==body and body.linear_velocity.length()>.5,"The delivered part can be carried away")
	hall.end_carry()
	# --- queue
	await clear()
	var stock: int = hall.free_count()
	check(orders.request("tank")=="" and orders.request("lamp")=="" and orders.request("ring")=="" and orders.request("fin")=="","Three more orders wait behind the first")
	check(orders.request("engine").contains("full") and orders.waiting_ids()==["lamp","ring","fin"],"The fourth is refused")
	await until(func(): return tube.waiting)
	await ticks(60)
	check(hall.free_count()==stock+1 and orders.queue.size()==3 and tube.id=="","The next one waits for a clear platform")
	await clear()
	await until(func(): return orders.queue.size()==2 and hall.free_count()==stock+1)
	check(orders.queue.size()==2 and tube.id=="lamp" and not tube.waiting,"Clearing it sends the next part")
	for i in 2:
		await until(func(): return tube.waiting)
		await clear()
	await until(func(): return orders.queue.is_empty() and tube.id=="")
	check(orders.queue.is_empty() and hall.free_parts.get_child(-1).get_meta("id")=="fin","The queue runs empty in order")
	# --- blocked
	check(orders.request("tank").contains("blocked"),"An occupied platform refuses the order")
	await clear()
	stock = hall.free_count()
	check(orders.request("tank")=="","Clear again")
	await ticks(10)
	hall.player.position = orders.DROP+Vector3(0,.35,0)
	await ticks(6)
	check(tube.id=="" and orders.pending=="" and hall.free_count()==stock and hall.notice.text.contains("cancelled"),"Walking in before the part leaves cancels the order")
	hall.player.position = Vector3(6,.1,14)
	await ticks(3)
	orders.request("titan")
	await until(func(): return tube.t>1.3)
	var held: RigidBody3D = hall.free_parts.get_child(-1)
	hall.player.position = orders.DROP+Vector3(0,.35,0)
	await ticks(20)
	var y: float = held.global_position.y
	await ticks(60)
	check(tube.hold and absf(held.global_position.y-y)<.001 and held.freeze,"A part stops in the air over somebody's head")
	check(held.collision_layer==0,"and cannot be grabbed there")
	hall.player.position = Vector3(6,.1,14)
	await until(func(): return tube.id=="")
	check(absf(held.global_position.y-.3-3.)<.06 and not held.freeze,"and comes down when they step aside")
	# --- the same clock on a guest: started from the event, moves no bodies
	await clear()
	var state := ["ladder",0.,false,false,["tank"]]
	orders.set_physics_process(false)
	orders.mirror(state,.1)
	check(tube.id=="ladder" and is_equal_approx(tube.t,-.1) and orders.waiting_ids()==["tank"],"A guest starts the sequence from one event")
	orders.mirror(["ladder",.4,true,false,[]],.1)
	check(tube.id=="ladder" and tube.t<0. and tube.hold,"A later event only changes what it says")
	orders.mirror(["",0.,false,false,[]],.1)
	check(tube.id=="","and a cancelled order closes the tube")
	print("Failures: ",failures)
	quit(1 if failures else 0)
