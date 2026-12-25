extends SceneTree
## Models of P-02 Duo, S-19 Stampede and G-06 Freight Hold: size, nodes, materials, seats, cabin.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_parts42.gd

const Landing := preload("check_landing.gd")
var failures := 0
var errors: Landing.ErrorCount
var w


func _initialize() -> void:
	errors = Landing.ErrorCount.new()
	OS.add_logger(errors)
	run.call_deferred()


func check(ok: bool, text: String) -> void:
	print("PASS " if ok else "FAIL ",text)
	if not ok: failures += 1


func ticks(n: int) -> void:
	for i in n: await physics_frame


## All triangles of a model in its own frame: [corners, normals].
func faces(model: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for m: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		var t := m.transform
		var p := m.get_parent()
		while p!=model.get_parent():
			t = p.transform*t
			p = p.get_parent()
		for v in m.mesh.get_faces(): out.append(t*v)
	return out


## Area (cm2) where a face lies closer than a millimetre over another one that looks the same way.
func flicker(tri: PackedVector3Array) -> float:
	var cells := {}
	var data := []
	for i in range(0,tri.size(),3):
		var a := tri[i]
		var n := (tri[i+2]-a).cross(tri[i+1]-a)
		var area := n.length()*.5
		if area<2e-4: continue
		n = n.normalized()
		var row := [a,tri[i+1],tri[i+2],n,area,n.dot(a)]
		var key := Vector4i(roundi(n.x*24.),roundi(n.y*24.),roundi(n.z*24.),roundi(row[5]*100.))
		if not cells.has(key): cells[key] = []
		cells[key].append(data.size())
		data.append(row)
	var sum := 0.
	for i in data.size():
		var r: Array = data[i]
		var c: Vector3 = (r[0]+r[1]+r[2])/3.
		for dw in [-1,0,1]:
			for j in cells.get(Vector4i(roundi(r[3].x*24.),roundi(r[3].y*24.),roundi(r[3].z*24.),roundi(r[5]*100.)+dw),[]):
				if j==i: continue
				var o: Array = data[j]
				if absf(o[3].dot(c)-o[5])>.0009 or o[3].dot(r[3])<.995: continue
				var hit = Geometry3D.ray_intersects_triangle(c+r[3]*.01,-r[3],o[0],o[1],o[2])
				if hit!=null and absf((Vector3(hit)-c).dot(r[3]))<.0009:
					sum += r[4]*1e4
					break
	return sum


func run() -> void:
	w = root.get_node("Workshop")
	var home: Array = w.snapshot()
	for id in ["duo","big_booster","hold"]:
		var spec: RocketPart = w.CATALOG[id]
		var model: Node3D = spec.model.instantiate()
		var box := Node3D.new()
		root.add_child(box)
		box.add_child(model)
		var tri := faces(model)
		var low := INF
		var high := -INF
		var wide := 0.
		for v in tri:
			low = minf(low,v.y)
			high = maxf(high,v.y)
			wide = maxf(wide,maxf(absf(v.x),absf(v.z)))
		check(absf(high-spec.height*.5)<.004 and absf(low+spec.height*.5)<.004,"%s is %.2f m high" % [spec.title,high-low])
		check(wide>spec.radius-.01 and wide<spec.radius+.04,"%s: half width %.3f of %.2f m" % [id,wide,spec.radius])
		check(tri.size()/3<64000,"%s: %d triangles" % [id,tri.size()/3])
		var names := {}
		var bare := 0
		for m: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			for i in m.mesh.get_surface_count():
				var mat := m.get_active_material(i)
				if not mat: bare += 1
				else: names[mat.resource_name] = mat
		var skin: BaseMaterial3D = names.get(id+" baked")
		check(bare==0 and skin and skin.albedo_texture and skin.normal_texture,"%s wears its own paint, no bare face" % id)
		var z := flicker(tri)
		check(z<40.,"%s: %.0f cm2 of doubled faces" % [id,z])
		if id=="hold": hold(model)
		if id=="duo":
			for lens in ["LampLens","NavPort","NavStarboard","Deep teal glazing"]: check(names.has(lens),"duo has %s" % lens)
		box.queue_free()
	hull()
	await cabin()
	w.restore(home)
	check(errors.count==0,"No errors logged %s" % [errors.first])
	print("Failures: ",failures)
	quit(1 if failures else 0)


func hold(model: Node3D) -> void:
	var at := []
	for i in 6:
		var slot := model.find_child("Slot%d" % i,true,false) as Node3D
		var beam := model.find_child("Emitter%d" % i,true,false) as Node3D
		check(slot!=null and beam!=null,"Slot%d and Emitter%d" % [i,i])
		if not slot or not beam: return
		at.append(slot.position)
		var corner: Vector3 = slot.position.abs()+Vector3.ONE*.31
		check(Vector2(corner.x,corner.z).length()<1.46 and corner.y<1.05 and beam.position.z<slot.position.z-.35,"A crate fits in cell %d, its beam behind it" % i)
	check(at[0].x<at[1].x and at[1].x<at[2].x and at[3].y>at[0].y and is_equal_approx(at[4].x,at[1].x),"0-2 below from the left, 3-5 above")
	for side in [["DoorL",1.],["DoorR",-1.]]:
		var door := model.find_child(side[0],true,false) as Node3D
		check(door!=null and door.position.x*side[1]>1.,"%s hangs on its own side" % side[0])
		var shut := AABB()
		var open := AABB()
		var spin := Transform3D(Basis(Vector3.UP,side[1]*1.8326),Vector3.ZERO)
		for v in faces(door):
			shut = AABB(v,Vector3.ZERO) if shut==AABB() else shut.expand(v)
			var q: Vector3 = door.transform*(spin*(door.transform.affine_inverse()*v))
			open = AABB(q,Vector3.ZERO) if open==AABB() else open.expand(q)
		check(shut.size.x>1. and shut.size.y>2.1,"%s covers %.2f x %.2f m" % [side[0],shut.size.x,shut.size.y])
		var inner: float = open.position.x if side[1]>0 else -open.end.x
		check(inner>1.08 and open.end.z>1.9,"%s opens outwards, %.2f m clear of the middle" % [side[0],inner])


## Struts of side parts reach the leaning wall.
func hull() -> void:
	var Hardware = load("res://scripts/parts/hardware.gd")
	check(is_equal_approx(Hardware._wall({"id":"duo"},-.47),1.004) and is_equal_approx(Hardware._wall({"id":"duo"},.8),.69) and Hardware._wall({"id":"duo"},.2)<.88,"The hull of the Duo is known")
	w.stages = 1
	var duo: Dictionary = w.item("duo",Vector3(0,3,0))
	var side: Dictionary = w.item("lamp",Vector3(1.05+w.CATALOG.lamp.radius,3.2,0))
	var model := Node3D.new()
	Hardware.cabin_bracket(model,side,[duo,side])
	check(model.get_child_count()==1,"A lamp on the Duo gets a bracket")
	model.free()


func cabin() -> void:
	var rows := []
	var y := 0.
	for id in ["heavy","wide","duo","chute"]:
		var h: float = w.CATALOG[id].height
		rows.append(w.item(id,Vector3.UP*(y+h*.5)))
		y += h
	w.layout = rows
	var uid := int(rows[2].uid)
	var seats: Array = RocketStack.seat_rows(rows)
	check(seats.size()==2 and seats[0]=={"uid":uid,"kind":"pilot"} and seats[1]=={"uid":uid|RocketStack.OPPOSITE,"kind":"passenger"},"Pilot and passenger")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	await ticks(30)
	var f := current_scene
	var view = f.cockpit
	var eyes := []
	for row in seats:
		f.boarding.seat = row.kind
		f.boarding.seat_uid = row.uid
		check(view.enable() and view.kind=="duo","Cabin from the seat of the %s" % row.kind)
		view.look_at_angles(0.,0.)
		var eye: Vector3 = view.local_eye()
		eyes.append(eye)
		var ahead: Vector3 = view.interior.global_basis.inverse()*-view.camera.global_basis.z
		check(ahead.z>.99,"The %s looks at the windscreen" % row.kind)
		var mate: Vector3 = view.opposite.position
		check(absf(mate.x+eye.x)<.02 and absf(mate.z-eye.z)<.1 and view.opposite.rotation.y==0.,"and has the other one beside him")
		check(view.interior.find_child("ScreenL",true,false)!=null and view.interior.find_child("ScreenR",true,false)!=null,"Two live screens")
		window(view.interior,eye,row.kind)
		view.look_at_angles(0.,.3)
		view.disable()
		await ticks(2)
	check(eyes[0].x>.25 and eyes[1].x< -.25,"Pilot left, friend right")


## Glass lets the eye out, everything else keeps the sun in.
func window(room: Node3D, eye: Vector3, who: String) -> void:
	var solid := []
	for m: MeshInstance3D in room.find_children("*","MeshInstance3D",true,false):
		if m.owner==null and not String(m.name).begins_with("duo_interior"): continue
		for i in m.mesh.get_surface_count():
			var mat := m.get_active_material(i)
			if mat and "glazing" in mat.resource_name.to_lower(): continue
			var arrays := m.mesh.surface_get_arrays(i)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for k in arrays[Mesh.ARRAY_INDEX]: solid.append(m.transform*v[k])
	var open := 0
	var leaks := 0
	var side := signf(eye.x)
	# Straight ahead and at the two front panes the way is free.
	for goal in [Vector3(side*.27,.25,1.),Vector3(side*.31,.30,1.),Vector3(-side*.27,.25,1.)]: open += int(not blocked(solid,eye,(goal-eye).normalized()))
	# Up, back, down and below the windows it is not.
	for goal in [Vector3(0,1,.2),Vector3(.4,1,-.6),Vector3(-.6,.2,-1),Vector3(.6,.2,-1),Vector3(0,.1,-1),Vector3(1,-.6,.2),Vector3(-1,-.6,.2),Vector3(0,-1,0),Vector3(.6,-.6,1),Vector3(-.6,-.6,1),Vector3(.3,.9,1),Vector3(-.3,.9,1)]: leaks += int(not blocked(solid,eye,goal.normalized()))
	check(open==3 and leaks==0,"%s: %d of 3 windows open, %d holes elsewhere (%d faces)" % [who,open,leaks,solid.size()/3])


func blocked(solid: Array, from: Vector3, dir: Vector3) -> bool:
	for i in range(0,solid.size(),3):
		if Geometry3D.ray_intersects_triangle(from,dir,solid[i],solid[i+1],solid[i+2])!=null: return true
	return false
