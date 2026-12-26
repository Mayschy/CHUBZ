extends SceneTree
## Models of v0.0.43: Puffin, Vehicle Bay, rental post, ramp, gate, marker, camp. Size, nodes, materials, movement.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_polar_parts.gd

const Landing := preload("check_landing.gd")
var failures := 0
var errors: Landing.ErrorCount


func _initialize() -> void:
	errors = Landing.ErrorCount.new()
	OS.add_logger(errors)
	run.call_deferred()


func check(ok: bool, text: String) -> void:
	print("PASS " if ok else "FAIL ",text)
	if not ok: failures += 1


func place(node: Node3D, top: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while node!=top:
		t = node.transform*t
		node = node.get_parent() as Node3D
	return t


## Corners of all faces below `from`, in the frame of `top`.
func faces(from: Node, top: Node) -> PackedVector3Array:
	var out := PackedVector3Array()
	var all := from.find_children("*","MeshInstance3D",true,false)
	if from is MeshInstance3D: all.append(from)
	for m: MeshInstance3D in all:
		var t := place(m,top)
		for v in m.mesh.get_faces(): out.append(t*v)
	return out


func box_of(points: PackedVector3Array) -> AABB:
	var b := AABB(points[0],Vector3.ZERO)
	for p in points: b = b.expand(p)
	return b


func open_model(id: String, budget: int) -> Node3D:
	var path := "res://assets/models/%s.glb" % id
	if not ResourceLoader.exists(path):
		check(false,"%s exists" % path)
		return null
	var model: Node3D = load(path).instantiate()
	root.add_child(model)
	var bare := 0
	var textured := false
	var lods := false
	for m: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		for i in m.mesh.get_surface_count():
			var mat := m.get_active_material(i)
			if mat==null: bare += 1
			elif not mat is ORMMaterial3D: print("  own: ",mat.resource_name)
			else: textured = mat.albedo_texture!=null and mat.normal_texture!=null and mat.orm_texture!=null
			if RenderingServer.mesh_get_surface(m.mesh.get_rid(),i).get("lods",[]).size()>0: lods = true
	var count := faces(model,model).size()/3
	check(count>500 and count<=budget,"%s: %d triangles (at most %d)" % [id,count,budget])
	check(bare==0 and textured,"%s: every surface has a material, the baked one all three textures" % id)
	check(lods,"%s: levels of detail" % id)
	return model


func has(model: Node3D, names: Array) -> void:
	var gone := names.filter(func(n): return model.find_child(n,true,false)==null)
	check(gone.is_empty(),"%s: nodes %s%s" % [model.name,", ".join(names)," missing: "+str(gone) if gone else ""])


func at(model: Node3D, id: String) -> Vector3:
	return place(model.find_child(id,true,false),model).origin


func run() -> void:
	puffin()
	garage()
	field()
	check(errors.count==0,"No errors logged %s" % [errors.first])
	print("Failures: ",failures)
	quit(1 if failures else 0)


func puffin() -> void:
	var m := open_model("puffin",72000)
	if not m: return
	has(m,["Hull","Skirt","Fan","RudderL","RudderR","Bars","Seat0","Seat1","Seat2","Slot","BoostL","BoostR","Lamp"])
	var b := box_of(faces(m,m))
	check(absf(b.position.y)<.005 and b.end.y<=1.285 and absf(b.size.z-2.31)<.04 and absf(b.size.x-1.21)<.04,"puffin: %.2f x %.2f x %.2f m, stands on the ground" % [b.size.x,b.size.y,b.size.z])
	check(at(m,"Seat0").z<at(m,"Seat1").z and at(m,"Seat1").x<-.2 and at(m,"Seat2").x>.2,"Pilot in front, Seat1 left, Seat2 right")
	check(at(m,"RudderL").x<0 and at(m,"BoostL").x<0 and at(m,"Lamp").z<-1.1,"L is the left side, the lamp is in front")
	for id in ["BoostL","BoostR"]:
		check((-place(m.find_child(id,true,false),m).basis.z).dot(Vector3.BACK)>.99,"%s blows backwards" % id)
	# The fan turns free of everything that stands still; the crate fits.
	var fan := m.find_child("Fan",true,false) as Node3D
	var reach := 0.
	var deep := 0.
	for v in faces(fan,fan):
		reach = maxf(reach,Vector2(v.x,v.y).length())
		deep = maxf(deep,absf(v.z))
	check(reach<.434 and deep<.042,"Fan stays inside its cage: radius %.3f, half depth %.3f" % [reach,deep])
	var crate := AABB(at(m,"Slot")-Vector3.ONE*.308,Vector3.ONE*.616)
	var inside := 0
	for v in faces(m.find_child("Hull",true,false),m):
		if crate.has_point(v): inside += 1
	check(inside==0,"An L crate fits in the cradle (%d corners in its way)" % inside)
	m.queue_free()


func garage() -> void:
	var m := open_model("garage",60000)
	if not m: return
	has(m,["Hull","Door","Deck","ArmL","ArmR","ArmL2","ArmR2","Hook0","Hook1","Hook2","Hook3","Eye0","Eye1","Eye2","Eye3"])
	var b := box_of(faces(m,m))
	check(absf(b.size.y-2.2)<.01 and absf(b.get_center().y)<.005 and b.size.x<3.2 and b.size.z<3.2,"garage: %.2f x %.2f x %.2f m around its middle" % [b.size.x,b.size.y,b.size.z])
	var deck := box_of(faces(m.find_child("Deck",true,false),m))
	check(absf(at(m,"Deck").y+.86)<.002 and absf(deck.size.z-2.5)<.02 and absf(deck.size.x-1.44)<.02,"Deck %.2f x %.2f m, top at -.86" % [deck.size.x,deck.size.z])
	var ok := true
	for i in 4:
		var d := at(m,"Hook%d" % i)-at(m,"Eye%d" % i)
		ok = ok and Vector2(d.x,d.z).length()<.01 and d.y>1.2 and m.find_child("Hook%d" % i,true,false).get_parent().name==("ArmL" if i<2 else "ArmR")
	check(ok,"Every hook is on its arm, straight above its eye")
	# Clear opening with the door up: nothing of hull or door in 1.55 x 1.52 m (the kick strips take 2 cm on each side).
	var spin := Basis(Vector3.RIGHT,deg_to_rad(-100.))
	var door := m.find_child("Door",true,false) as Node3D
	var gate := AABB(Vector3(-.775,-.86,1.10),Vector3(1.55,1.52,.6))
	var block := 0
	for v in faces(m.find_child("Hull",true,false),m): if gate.has_point(v):
			block += 1
			print("hull ",v)
	var high := -INF
	for v in faces(door,door):
		var p: Vector3 = door.position+spin*(v-Vector3.ZERO)
		if gate.has_point(p):
			block += 1
			print("door ",p)
		high = maxf(high,p.z)
	check(block==0 and high>3.,"Door at -100 degrees leaves the opening free and reaches out %.2f m" % high)
	check(box_of(faces(door,m)).size.x>1.55,"Door closes the opening")
	var spec: RocketPart = root.get_node("Workshop").CATALOG.garage
	check(is_equal_approx(spec.height,2.2) and is_equal_approx(spec.radius,1.55) and is_equal_approx(spec.dry_mass,780.) and spec.diameter(true)=="XL","Part data: 2.2 m, XL, 780 kg")
	check("garage" in root.get_node("Workshop").SHOP_ORDER and Career.PRICES.garage==2200 and "garage" in Career.CLIENTS[&"polar"].opens[1],"In the shop for 2200, opens at Nobody level 1 with the battery")
	var sheet := Image.load_from_file("res://assets/order_sheet.png")
	var n: int = root.get_node("Workshop").SHOP_ORDER.find("garage")
	var filled := false
	if sheet and sheet.get_height()>floori(n/6.)*200+100:
		filled = sheet.get_pixel(n%6*320+160,floori(n/6.)*200+100).a>.5
	check(filled,"Picture on the order sheet")
	m.queue_free()


func field() -> void:
	var ramp := open_model("snow_kicker",16000)
	if ramp:
		# The driving surface follows 3.2 u^1.7 within 5 cm.
		var tri := faces(ramp,ramp)
		var worst := 0.
		var holes := 0
		for ix in 7:
			for iz in 24:
				var x := -2.4+.8*ix
				var z := 6.3-12.7*iz/23.
				var top := -INF
				for i in range(0,tri.size(),3):
					var a := tri[i]
					var b := tri[i+1]
					var c := tri[i+2]
					if minf(a.x,minf(b.x,c.x))>x or maxf(a.x,maxf(b.x,c.x))<x or minf(a.z,minf(b.z,c.z))>z or maxf(a.z,maxf(b.z,c.z))<z: continue
					var hit = Geometry3D.ray_intersects_triangle(Vector3(x,9,z),Vector3.DOWN,a,b,c)
					if hit!=null: top = maxf(top,hit.y)
				if top==-INF: holes += 1
				else: worst = maxf(worst,absf(top-3.2*pow((6.5-z)/13.,1.7)))
		check(holes==0 and worst<.05,"Ramp surface within %.1f cm of its profile" % (worst*100.))
		ramp.queue_free()
	var gate := open_model("race_gate",20000)
	if gate:
		has(gate,["LampL","LampR"])
		check(absf(at(gate,"LampL").x+7.)<.01 and absf(at(gate,"LampR").x-7.)<.01 and at(gate,"LampL").y>3.1,"Lamps on both pylons")
		var free := true
		for v in faces(gate,gate): free = free and absf(v.x)>4.8
		check(free,"9.6 m between the ropes")
		gate.queue_free()
	var marker := open_model("drop_marker",9000)
	if marker:
		has(marker,["Lamp"])
		var near := INF
		for v in faces(marker,marker): if v.y>.03: near = minf(near,Vector2(v.x,v.z).length())
		check(near>=.66,"Marker leaves %.2f m around the middle free" % near)
		check(absf(at(marker,"Lamp").y-1.75)<.15,"Lamp at %.2f m" % at(marker,"Lamp").y)
		marker.queue_free()
	var camp := open_model("polar_camp",28000)
	if camp:
		has(camp,["Lamp"])
		var b := box_of(faces(camp,camp))
		check(b.size.x<11. and b.size.z<8. and at(camp,"Lamp").y>3.,"camp: %.1f x %.1f m, lamp at %.1f m" % [b.size.x,b.size.z,at(camp,"Lamp").y])
		camp.queue_free()
	var post := SiteModel.new()
	root.add_child(post)
	post.build(&"puffin_post")
	var b := box_of(faces(post,post))
	check(b.end.y<=1.4 and b.end.y>1.2 and b.position.y>-.05,"post: %.2f m high" % b.end.y)
	post.queue_free()
