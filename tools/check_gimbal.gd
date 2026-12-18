extends SceneTree
## Verify the imported pivots and jet transforms in vehicle space.

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL ",label)
		failures += 1


func run() -> void:
	var workshop = root.get_node("Workshop")
	for id in ["engine","heavy","booster"]:
		var item: Dictionary = workshop.item(id, Vector3.ZERO, 1.0)
		var body := RocketBody.new()
		body.freeze = true
		body.configure(RocketStack.from_rows([item],workshop.CATALOG))
		root.add_child(body)
		var model := body.get_child(0) as Node3D
		var mount := model.transform
		var plume: Node3D = body.engines[0]
		var rest := plume.transform
		var bell := model.get_node_or_null(id+"_gimbal") as Node3D
		check((bell == null) == (id == "booster"),id+" articulated only on liquids")
		var jet_local := (model.transform*bell.transform).affine_inverse()*rest if bell else rest
		check(rest.origin.y>0.0,id+" jet starts inside nozzle")
		for axis in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK,Vector3(1,0,1)]:
			body.steering = axis
			body._process(.4)
			check(model.transform.is_equal_approx(mount),id+" mount fixed")
			if bell:
				check(plume.transform.is_equal_approx(mount*bell.transform*jet_local),id+" jet follows bell")
				var expected: Vector3 = Basis(axis.normalized(),deg_to_rad(-8.0))*Vector3.UP
				check(expected.is_equal_approx(plume.basis.y.normalized()),id+" vehicle axes")
			else:
				check(plume.transform.is_equal_approx(rest),id+" booster fixed")
		body.steering = Vector3.UP
		body._process(.4)
		check(plume.transform.is_equal_approx(rest),id+" centres on release or roll")
		body.free()
	print("Failures: ",failures)
	quit(int(failures>0))
