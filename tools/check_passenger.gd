extends SceneTree
## Headless check of the C-02 crew pod: catalog, sockets, seats, flight stack and hall rack.

var failures := 0
var workshop: Node
var stack_script: GDScript = load("res://scripts/parts/rocket_stack.gd")


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool,label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	failures += int(not ok)


func settle(n := 4) -> void:
	for i in n:
		await physics_frame


## Stack parts bottom to top on the axis. Rows are appended in `order` (indices into ids).
func build(ids: Array,order := []) -> Array:
	var rows := []
	var y := 0.0
	for id in ids:
		var height: float = workshop.CATALOG[id].height
		rows.append(workshop.item(id,Vector3.UP*(y+height/2)))
		y += height
	if order.is_empty():
		return rows
	return order.map(func(i): return rows[i])


func part_of(hall: Node,id: String) -> RigidBody3D:
	for body in hall.free_parts.get_children():
		if body.get_meta("id") == id and body != hall.carried and not body.is_queued_for_deletion():
			return body
	return null


func put(hall: Node,id: String,data: Vector3) -> void:
	var body := part_of(hall,id)
	hall.begin_carry(body)
	if hall.hanging:
		body.global_position = hall.rocket.to_global((data - hall.capsule().pos) * hall.K)
	else:
		body.global_position = hall.hook_slot() + data
	body.linear_velocity = Vector3.ZERO
	hall.end_carry()
	await settle(2)


func raise(hall: Node,height: float) -> void:
	hall.hook_goal = height
	for i in 400:
		await physics_frame
		if absf(hall.hook_y - height) < .01:
			break
	await settle(90)


func run() -> void:
	workshop = root.get_node("Workshop")
	var pod: Resource = workshop.CATALOG.get("passenger")
	check(pod != null and pod.id == &"passenger" and pod.title.begins_with("C-02"),"Catalog has the crew pod")
	check(pod == stack_script.PASSENGER,"RocketStack.PASSENGER is the catalog part")
	var capsule: Resource = workshop.CATALOG["capsule"]
	check(is_equal_approx(pod.radius,capsule.radius) and pod.height > 1.0 and pod.height < 1.35,"Pod matches the capsule diameter")
	check(pod.thrust == 0 and pod.propellant == 0 and pod.dry_mass > 0 and pod.action() == "","Pod is inert cargo mass")
	var model: Node3D = pod.model.instantiate()
	var bounds := AABB()
	for mesh in model.find_children("*","MeshInstance3D",true,false):
		var box: AABB = mesh.transform * mesh.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	check(absf(bounds.size.y - pod.height) < .02 and absf(bounds.get_center().y) < .02,"Model height %.3f m, centred" % bounds.size.y)
	check(bounds.size.x < pod.radius * 2 + .05 and bounds.end.z > pod.radius - .02 and bounds.end.z < pod.radius + .04,"Model fits the radius, hatch on +Z (%.3f)" % bounds.end.z)
	model.free()

	var entry: Dictionary = workshop.item("passenger",Vector3.ZERO)
	var sockets: Array = pod.sockets(entry)
	var rails := sockets.filter(func(s): return s.kind == "mount")
	check(sockets.any(func(s): return s.name == "top" and s.size == "Small") and sockets.any(func(s): return s.name == "bottom" and s.size == "Small"),"Small couplings top and bottom")
	check(rails.size() == 24 and rails.all(func(s): return s.accepts == ["rung","utility"]),"Pod rails take ladders, lights and legs only")

	# engine + tank + pod + capsule: valid, one pilot and one passenger seat.
	workshop.stages = 1
	workshop.layout = build(["engine","tank","passenger","capsule"])
	check(workshop.valid(),"Engine, tank, pod, capsule is valid")
	var seats: Array = stack_script.seat_rows(workshop.layout)
	check(seats.size() == 2 and seats[0].kind == "pilot" and seats[0].uid == workshop.layout[3].uid
		and seats[1].kind == "passenger" and seats[1].uid == workshop.layout[2].uid,"seat_rows: pilot then passenger")
	var stack = workshop.flight_stack()
	check(stack.parts.any(func(p): return p.id == &"passenger"),"Flight stack carries the pod")
	var mass := 0.0
	for id in ["engine","tank","passenger","capsule"]:
		mass += workshop.CATALOG[id].dry_mass
	check(is_equal_approx(stack.dry_mass,mass),"Dry mass includes the pod (%.0f kg)" % stack.dry_mass)
	var json: String = workshop.encode()
	check(workshop.decode(json) and workshop.valid() and workshop.layout.any(func(r): return r.id == "passenger"),"JSON round-trip keeps the pod")

	# The pod does not count as a cabin.
	workshop.layout = build(["engine","tank","passenger"])
	check(not workshop.valid(),"Pod alone is not a cabin")
	workshop.layout = build(["engine","tank","capsule","passenger","capsule"])
	check(not workshop.valid(),"Still exactly one capsule")

	# Two pods, capsule between them, rows out of order: passengers bottom to top.
	workshop.layout = build(["engine","tank","passenger","capsule","passenger","chute"],[5,4,3,2,1,0])
	check(workshop.valid() and workshop.groups(workshop.layout).size() == 1,"Pod stacks on the capsule, chute on the pod")
	seats = stack_script.seat_rows(workshop.layout)
	var lower: Dictionary = workshop.layout[3]
	var upper: Dictionary = workshop.layout[1]
	check(seats.size() == 3 and seats[0].kind == "pilot" and seats[1].uid == lower.uid and seats[2].uid == upper.uid
		and seats[1].kind == "passenger" and seats[2].kind == "passenger","Passengers ordered bottom to top")
	check(stack_script.seat_rows([]).is_empty(),"Empty layout has no seats")

	# Hall: the pod sits on a rack and attaches under the hooked capsule.
	workshop.layout = []
	workshop.stages = 1
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall := current_scene
	hall.tests = true
	await settle(60)
	var row: int = -1
	var bay: int = -1
	for r in hall.ROWS.size():
		if "passenger" in hall.ROWS[r]:
			row = r
			bay = hall.ROWS[r].find("passenger")
	check(row >= 0,"Pod has a rack bay (row %d, bay %d)" % [row,bay])
	var inside := true
	for r in hall.ROWS.size():
		for i in hall.ROWS[r].size():
			for copy in 2:
				inside = inside and absf(hall.slot_x(i,copy,r)) + 2.6 < hall.INNER
	check(inside,"All pallets inside the hall walls")
	var pods: Array = hall.free_parts.get_children().filter(func(b): return b.get_meta("id") == "passenger")
	var racked := 0
	for body in pods:
		var home: Vector3 = body.get_meta("home")
		if not home in [hall.slot_position(row,bay,0),hall.slot_position(row,bay,1)]:
			continue
		var flat := Vector2(body.global_position.x - home.x,body.global_position.z - home.z)
		racked += int(flat.length() < .6 and body.global_position.y > .3 and body.global_position.y < 3.5)
	check(pods.size() == 2 and racked == 2,"Two pods rest on their pallet (%d)" % racked)

	await put(hall,"capsule",Vector3(.6,.4,.3))
	check(hall.hanging and workshop.layout.size() == 1,"Capsule hooked")
	await raise(hall,14.0)
	var cap: Dictionary = hall.capsule()
	await put(hall,"passenger",cap.pos + Vector3(.1,-1.2,0))
	check(workshop.layout.size() == 2 and workshop.layout[1].id == "passenger","Pod attaches under the capsule")
	await raise(hall,16.0)
	await put(hall,"tank",cap.pos + Vector3(0,-2.7,0))
	await raise(hall,18.0)
	await put(hall,"engine",cap.pos + Vector3(0,-4.1,0))
	check(workshop.layout.size() == 4 and workshop.valid(),"Capsule, pod, tank, engine valid in the hall")
	seats = stack_script.seat_rows(workshop.layout)
	check(seats.size() == 2 and seats[1].uid == workshop.layout[1].uid,"Hall rocket has a passenger seat")
	for cabin in workshop.layout.slice(0,2):
		for id in ["lamp","leg"]:
			var body = hall.spawn_part(id,Vector3(-9,0,11))
			var side := Vector3.RIGHT if id=="lamp" else Vector3.LEFT
			var center: Vector3 = cabin.pos+side*(workshop.part(cabin).radius+workshop.CATALOG[id].radius)
			hall.begin_carry(body)
			body.global_position = hall.rocket.to_global((center-cap.pos)*hall.K)
			hall.end_carry()
			await settle(2)
			check(workshop.layout.back().id==id and workshop.layout.back().pos.distance_to(center)<.001,"%s snaps to %s" % [id,cabin.id])
	check(hall.rig.legs.size()==2 and workshop.decode(workshop.encode()) and workshop.valid(),"Cabin gear survives JSON round trip")
	print("Failures: ",failures)
	quit(1 if failures else 0)
