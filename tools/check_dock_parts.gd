extends SceneTree
## N-3 docking port, P-9 side parachute and the station the port is for.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_dock_parts.gd

const Landing := preload("check_landing.gd")
var failures := 0
var errors: Landing.ErrorCount
var helper: Landing
var w


func _initialize() -> void:
	errors = Landing.ErrorCount.new()
	OS.add_logger(errors)
	helper = Landing.new()
	run.call_deferred()


func check(ok: bool, text: String) -> void:
	print("PASS " if ok else "FAIL ",text)
	if not ok: failures += 1


func ticks(n: int) -> void:
	for i in n: await physics_frame


func run() -> void:
	w = root.get_node("Workshop")
	var home: Array = w.snapshot()
	catalog()
	port()
	await hall()
	station()
	w.restore(home.duplicate(true))
	await drop("one pack",[0.])
	await drop("two packs opposite",[0.,2.])
	await drop("two packs side by side",[0.,5./6.])
	await drop("three packs and the nose",[0.,4./3.,8./3.],true)
	await drop("one pack and the nose",[1.],true)
	w.restore(home)
	check(errors.count==0,"No errors logged %s" % [errors.first])
	print("Failures: ",failures)
	helper.free()
	quit(1 if failures else 0)


func catalog() -> void:
	for id in ["dock","side_chute"]:
		var p: RocketPart = w.CATALOG[id]
		check(p.id==StringName(id) and id in w.SHOP_ORDER and PartsGuide.ABOUT.has(id),"%s is on sale" % p.title)
		var o := Career.opener(id)
		check(o.client==&"office" and o.level==3 and id in Career.CLIENTS[&"office"].opens[3],"%s opens at Dispatch level 3" % p.title)
		var model: Node3D = p.model.instantiate()
		var size := AABB()
		for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			size = size.merge(mesh.get_aabb()) if size.has_volume() else mesh.get_aabb()
			check(mesh.get_surface_override_material(0) is ShaderMaterial,"%s wears paint" % p.title)
		check(absf(size.position.y+p.height*.5)<.03 and size.end.y>p.height*.5-.03 and size.end.y<p.height*.5+.15,"%s fills its height: %.2f to %.2f" % [p.title,size.position.y,size.end.y])
		model.free()
	check(Career.price("dock")==700 and Career.price("side_chute")==220,"Prices")
	check(PartsGuide.shelf("dock")=="Command" and PartsGuide.shelf("side_chute")=="Landing","Shelves")
	check("side_chute" in RocketPart.RADIAL and not "dock" in RocketPart.RADIAL,"One hangs on a side, the other stands on top")


func top_of(rows: Array) -> float:
	var top := -INF
	for row in rows:
		if row.id not in RocketPart.RADIAL: top = maxf(top,row.pos.y+w.part(row).height*.5)
	return top


func port() -> void:
	var rows: Array = w.layout
	var bare := RocketStack.from_rows(rows.duplicate(true),w.CATALOG)
	rows.append(w.item("dock",Vector3.UP*(top_of(rows)+.3)))
	check(w.valid(),"Port on the capsule")
	var saved: String = w.encode()
	check(w.decode(saved) and w.valid() and w.layout.back().id=="dock","Saved and loaded")
	var sockets: Array = w.CATALOG.dock.sockets(w.layout.back())
	check(sockets.size()==1 and sockets[0].name=="bottom","Nothing can stand on it")
	for id in ["chute","capsule","tank","ring"]:
		var row: Dictionary = w.item(id,Vector3.UP*(top_of(w.layout)+w.CATALOG[id].height*.5))
		w.layout.append(row)
		check(not w.valid(),"No %s on the port" % id)
		w.layout.pop_back()
	var Aero := preload("res://scripts/flight/aerodynamics.gd")
	var nose := Aero.new(RocketStack.from_rows(w.layout.duplicate(true),w.CATALOG))
	check(nose.frontal<Aero.new(bare).frontal*1.3,"Flies nose first with it: drag area %.2f" % nose.frontal)


func hall() -> void:
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	await ticks(20)
	var h = current_scene
	var a = h.assembly
	var cap: Dictionary = a.capsule()
	w.layout = w.layout.filter(func(r): return r.id!="dock")
	a.rebuild(true)
	await ticks(5)
	for want in [["dock",Vector3.UP*(w.CATALOG.capsule.height*.5+.3)],["side_chute",Vector3.RIGHT*(.69+.24)]]:
		var body: RigidBody3D = a.spawn_part(want[0],Vector3(20,0,20))
		body.freeze = true
		cap = a.capsule()
		body.global_position = h.rocket.to_global(want[1]*h.K)+Vector3(.15,.2,.1)
		var hit: Dictionary = a.best_snap(body)
		check(not hit.is_empty() and hit.pos.distance_to(cap.pos+want[1])<.15,"%s snaps to the hanging capsule %s" % [want[0],hit.get("pos")])
		if hit: a.attach(body,hit)
		await ticks(3)
	check(w.valid() and w.layout.size()>=5,"Rocket with both is valid")
	check(a.is_leaf(w.layout.back().uid) and a.detach(w.layout.back().uid),"Comes off again")
	await ticks(3)


func station() -> void:
	var st := OrbitalModel.new()
	root.add_child(st)
	st.assemble()
	st.greet()
	st._process(.1)
	check(st.resident.waving>3.,"The resident waves")
	var file: Dictionary = st.data
	for i in 4:
		check(OrbitalModel.HOOKS[i].distance_to(SiteModel._v(file.hooks[i]))<.002 and Vector2(OrbitalModel.HOOKS[i].x,OrbitalModel.HOOKS[i].z).length()<8.,"Hook %d as in the model" % i)
	check(OrbitalModel.WINDOW.distance_to(SiteModel._v(file.window))<.002,"Window as in the model")
	var low := INF
	var face := INF
	var tris := 0
	var draws := 0
	var span := AABB()
	for mesh: MeshInstance3D in st.find_children("*","MeshInstance3D",true,false):
		if st.far.is_ancestor_of(mesh) or st.resident.is_ancestor_of(mesh): continue
		var t := mesh.transform
		var up := mesh.get_parent()
		while up!=st:
			t = up.transform*t
			up = up.get_parent()
		draws += mesh.mesh.get_surface_count()
		span = span.merge(t*mesh.get_aabb()) if span.has_volume() else t*mesh.get_aabb()
		for v in mesh.mesh.get_faces():
			v = t*v
			tris += 1
			if Vector2(v.x,v.z).length()<12.: low = minf(low,v.y)
			if Vector2(v.x,v.z).length()<3.: face = minf(face,v.y)
	check(absf(face)<.001 and low>-.3,"Docking face at y = %.3f, nothing around it below %.3f" % [face,low])
	check(tris/3<300000 and draws<=24,"%d triangles, %d draw calls, size %s" % [tris/3,draws,span.size.snappedf(.1)])
	var far := 0
	for mesh: MeshInstance3D in st.far.find_children("*","MeshInstance3D",true,false): far += mesh.mesh.get_faces().size()/3
	check(far<3000,"Far model %d triangles" % far)
	check(st.ring!=null and not st.ring.find_children("*","CollisionShape3D",true,false),"Nothing on the wheel to bump into")
	var angle: float = st.ring.rotation.y
	st._process(1.)
	check(st.ring.rotation.y!=angle,"The wheel turns")
	for shape: CollisionShape3D in st.solid.get_children():
		var half: float = shape.shape.height*.5 if shape.shape is CylinderShape3D else shape.shape.size.y*.5
		if shape.position.y-half<(.1 if Vector2(shape.position.x,shape.position.z).length()<3. else -.3): check(false,"Collider below the face at %s" % shape.position)
	st.free()


## Side packs at these quarter turns, dropped from 260 m under the P key.
func drop(label: String, turns: Array, nose := false) -> void:
	var cap: Dictionary = w.layout.filter(func(r): return r.id=="capsule")[0]
	var before: int = w.layout.size()
	for t in turns: w.layout.append(w.item("side_chute",cap.pos+Vector3.RIGHT.rotated(Vector3.UP,t*PI/2)*.93,t))
	if nose: w.layout.append(w.item("chute",Vector3.UP*(top_of(w.layout)+.21)))
	check(w.valid(),"%s: valid" % label)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	w.layout.resize(before)
	await ticks(4)
	var f = current_scene
	var b: RocketBody = f.rocket
	var r = b.recovery
	var n: int = turns.size()+int(nose)
	check(b.has_chute and r.canopies==n,"%s: %d main parachutes" % [label,n])
	f._ignite()
	f.throttle_command = 0
	b.throttle = 0
	helper.teleport.call(f,[0.,1.,0.],260.,12.)
	await ticks(2)
	check(r.inflation==0.,"%s: shut until P" % label)
	r.toggle_arm()
	var worst := 0.
	var tilt := 0.
	var speed := 0.
	for i in 6000:
		await physics_frame
		b.throttle = 0
		worst = maxf(worst,r.braking.length()/b.mass/9.81)
		if r.chute_state=="Deployed" and b.altitude()>30:
			tilt = rad_to_deg(b.basis.y.angle_to(b.up()))
			speed = b.linear_velocity.length()
		if r.chute_state=="Deployed" and r.sails.size()==n and not b.has_meta("seen"):
			await process_frame
			b.set_meta("seen",true)
			var at_pack := true
			for k in n: at_pack = at_pack and r.sails[k].visible and r.sails[k].position.distance_to(b.stack.positions[r.mains[k]]+Vector3.UP*b.stack.parts[r.mains[k]].height*.5)<.001
			check(at_pack,"%s: every canopy starts at its pack" % label)
			var gap := INF
			for k in n:
				for j in k: gap = minf(gap,rad_to_deg(r.spread[k].angle_to(r.spread[j])))
			check(n==1 or gap>20.,"%s: canopies stand apart, %.0f degrees" % [label,gap])
		if b.on_ground or b.broken: break
	check(b.has_meta("seen"),"%s: %d canopies drawn" % [label,n])
	check(b.on_ground and not b.broken and speed<9.,"%s: down whole, %.1f m/s, shock %.1f g" % [label,speed,worst])
	check(worst<=6.05,"%s: opening limited" % label)
	var lean := 0. if label.contains("opposite") or label.contains("three") else 2.
	check(tilt<9. and tilt>=lean,"%s: hangs %.1f degrees out of plumb" % [label,tilt])
	await ticks(int(r.CUT_SECONDS*60)+30)
	check(r.chute_state=="Cut" and r.canopy==null and r.sails.is_empty(),"%s: cut and gone after touchdown" % label)
	for i in 600:
		await physics_frame
		if b.linear_velocity.length()<.1 and b.angular_velocity.length()<.1: break
	var pack: int = r.mains[0]
	var feet: Vector3 = b.to_global(b.stack.positions[pack])-b.up()*1.25
	check(b.up().dot(b.basis.y)>.9 and f.boarding.nearby_chute(feet)==b,"%s: stands, can be repacked at the pack" % label)
	for i in 6: f.boarding._repack_tick(1.,b,true)
	check(r.chute_state=="Packed" and r.toggle_arm(),"%s: repacked, armed" % label)
	helper.teleport.call(f,[0.,1.,0.],260.,15.)
	await ticks(90)
	check(r.inflation>0. and r.sails.size()==n,"%s: opens again" % label)
	b.linear_velocity = -b.up()*300.
	await ticks(2)
	check(r.chute_state=="Damaged","%s: tears when far too fast" % label)
