extends SceneTree
## Compare the same hull at different angles, then let Jolt rotate a real stack.
const Aero = preload("res://scripts/flight/aerodynamics.gd")
var failures := 0
var workshop: Node


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures += 1


func build(ids: Array) -> Array:
	var rows := []
	var y := 0.0
	for id in ids:
		var h: float = workshop.CATALOG[id].height
		rows.append(workshop.item(id,Vector3.UP*(y+h*.5)))
		y += h
	return rows


func profile(rows: Array) -> RefCounted:
	return Aero.new(RocketStack.from_rows(rows,workshop.CATALOG))


func run() -> void:
	workshop = root.get_node("Workshop")
	for id in ["booster","tank","passenger","capsule","adapter","ring","shield"]:
		var capped := build([id,"fairing"])
		var bare := profile(build([id]))
		var nose := profile(capped)
		check(workshop.groups(capped).size()==1 and nose.frontal<bare.frontal and nose.rear==bare.rear,"Cone on "+id)
	var rows := build(["engine","tank","tank","capsule"])
	var hull := profile(rows)
	var com := Vector3.UP*2.9
	var axial: float = hull.solve(Vector3.UP*100,Vector3.ZERO,com,1.0,1700).length()
	var side: float = hull.solve(Vector3.RIGHT*100,Vector3.ZERO,com,1.0,1700).length()
	check(side>axial*4,"Broadside / nose %.2f" % (side/axial))
	check(hull.solve(Vector3.RIGHT*100,Vector3.ONE,com,0,1700)==Vector3.ZERO and hull.torque==Vector3.ZERO,"Vacuum")
	for y in [1.8,4.0]:
		var test := rows.duplicate()
		for sign_x in [-1,1]:
			test.append(workshop.item("wing",Vector3(sign_x*1.2,y,0),0 if sign_x==1 else 2))
		var aero := profile(test)
		aero.solve(Vector3(0,100,10),Vector3.ZERO,com,1.0,1700)
		check(aero.torque.x*(y-com.y)<0,"Fin torque at %.1f m = %.1f Nm" % [y,aero.torque.x])
	# One exposed side tank is enough to induce a turn even with SAS on.
	rows.append(workshop.item("brace",Vector3(.82,1.9,0)))
	rows.append(workshop.item("tank",Vector3(1.64,1.9,0)))
	check(workshop.groups(rows).size()==1,"Asymmetric hull is connected")
	var body := RocketBody.new()
	body.configure(RocketStack.from_rows(rows,workshop.CATALOG))
	body.position.y = 500
	root.add_child(body)
	body.linear_velocity = Vector3.UP*120
	for i in 35: await physics_frame
	check(absf(body.angular_velocity.z)>.08,"Asymmetric turn %.3f rad/s" % body.angular_velocity.z)
	body.free()
	print("Failures: ",failures)
	quit(int(failures>0))
