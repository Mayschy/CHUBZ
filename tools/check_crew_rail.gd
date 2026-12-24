extends SceneTree
## J-1 crew rail as a part and the crew chair's looks. `godot --headless --path . --script tools/check_crew_rail.gd`

const Chair = preload("res://scripts/parts/crew_chair.gd")
var failures := 0
var w: Node


func _initialize(): run.call_deferred()


func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1


func run():
	w = root.get_node("Workshop")
	part()
	joins()
	chair()
	await hall()
	await flight()
	print("Failures: ",failures)
	quit(failures)


func part():
	var p: RocketPart = w.CATALOG.crew_rail
	check(p.title=="J-1 Crew Rail" and p.height==1.9 and p.radius==.085 and p.dry_mass==3. and p.propellant==0.,"The part of the interface")
	check(p.id in RocketPart.RADIAL and "crew_rail" in w.SHOP_ORDER and PartsGuide.shelf("crew_rail")=="Landing","Hangs on a side, on the shelf")
	check(Career.price("crew_rail")==0 and Career.opener("crew_rail").client==&"office" and Career.opener("crew_rail").level==0,"Free and open from the start")
	var model: Node3D = p.model.instantiate()
	var box := AABB()
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		box = mesh.get_aabb() if not box.has_volume() else box.merge(mesh.get_aabb())
		check(mesh.get_surface_override_material(0)!=null,"%s is painted before it enters a scene" % mesh.name)
	check(absf(box.size.y-1.9)<.002 and absf(box.position.y+.95)<.002 and absf(box.position.x+.085)<.004 and box.end.x<.12,"Model is one section, seat on the hull (%s)" % box)
	model.free()


func rocket(bodies: Array, radius: float) -> float:
	w.layout = []
	var y := 0.
	for id in bodies:
		var h: float = w.CATALOG[id].height
		w.layout.append(w.item(id,Vector3.UP*(y+h*.5)))
		y += h
	return y


func joins():
	for row in [[["engine","tank","tank","tank","capsule"],.68,2.0],[["heavy","wide","wide","wide"],1.05,2.5],[["quad","titan","titan"],1.55,2.8],
			[["engine","tank","ring","engine","tank","capsule"],.68,1.95],[["engine","tank","passenger","tank","capsule"],.68,1.95],[["engine","tank","passenger","tank","capsule"],.69,1.95]]:
		var top := rocket(row[0],row[1])
		var rails := []
		var y: float = row[2]
		while y+.95<top-.6 and rails.size()<4:
			rails.append(w.item("crew_rail",Vector3(row[1]+.085,y,0)))
			w.layout.append(rails.back())
			y += 1.9
		var free: int = w.ports(w.layout).filter(func(s): return s.has("slack") and not s.occupied).size()
		var hit := false
		for i in w.layout.size():
			for k in i: hit = hit or w.overlap(w.layout[i],w.layout[k])
		check(rails.size()>1 and free==0 and w.groups(w.layout).size()==1 and not hit,"%d sections in one column on %.2f m over joints" % [rails.size(),row[1]])
		var saved: String = w.encode()
		check(w.decode(saved) and w.groups(w.layout).size()==1 and w.layout.filter(func(r): return r.id=="crew_rail").size()==rails.size(),"Saved and loaded")
		var stack: RocketStack = w.flight_stack()
		var bare := RocketStack.from_rows(w.layout.filter(func(r): return r.id!="crew_rail"),w.CATALOG)
		check(absf(stack.dry_mass-bare.dry_mass-57.-3.*(stack.parts.size()-bare.parts.size()))<.01,"60 kg for the chair, 3 for every further section: %.0f kg" % (stack.dry_mass-bare.dry_mass))
		check(is_equal_approx(preload("res://scripts/flight/aerodynamics.gd").new(stack).broadside,preload("res://scripts/flight/aerodynamics.gd").new(bare).broadside),"No drag")
		var holder := Node3D.new()
		root.add_child(holder)
		stack.assemble(holder,false)
		var line := get_nodes_in_group("chubz_crew_rail").filter(func(n): return holder.is_ancestor_of(n))
		line.sort_custom(func(a,b): return a.position.y<b.position.y)
		var stops := 0
		for node in line:
			for id in ["StopTop","StopBottom"]: stops += int(node.find_child(id,true,false).visible)
		check(line.size()==rails.size() and stops==2 and line[0].find_child("StopBottom",true,false).visible and line[-1].find_child("StopTop",true,false).visible,"End stops only at the two ends")
		holder.free()


## Every vertex of the turning pieces, for the hull sizes and the whole sweep.
func chair():
	for hull in [.68,1.0,1.36,1.8]:
		var c := Chair.new()
		c.radius = hull
		root.add_child(c.build())
		var closest := INF
		var back := INF
		for hood in [0.,.5,1.]:
			c.hood = hood
			for deg in (range(-150,151,30) if hood==1. else [150]):
				for out in [Chair.min_reach(hull),hull+1.7]:
					c.pose(deg_to_rad(deg),out)
					var near := clearance(c,hull)
					closest = minf(closest,near)
					var st: Transform3D = c.seat_transform()
					var axis := Vector3(-hull-.085,0,0)
					var away: Vector3 = (st.origin-axis)*Vector3(1,0,1)
					back = minf(back,(-st.basis.z).dot(-away.normalized()))
					if absf(away.length()-out)>.001 or absf(wrapf(atan2(-away.z,away.x)-deg_to_rad(deg),-PI,PI))>.001: closest = -9.
		check(closest>.02,"Hull %.2f m: nothing cuts it from -150 to 150 degrees (closest %.3f m)" % [hull,closest])
		check(back>.9999,"The sitter looks at the hull")
		c.pose(deg_to_rad(150),hull+1.)
		var gap := 0.
		for k in range(1,Chair.STAGES): gap = maxf(gap,absf(c.stages[k].rotation.y-c.stages[k-1].rotation.y))
		check(gap<Chair.SPREAD-.09 and absf(c.pivot.rotation.y-c.stages[-1].rotation.y)<Chair.SPREAD*.5+.06,"Boom stages still hold each other fully out (%.0f of %.0f degrees)" % [rad_to_deg(gap),rad_to_deg(Chair.SPREAD)])
		c.free()
	var c := Chair.new()
	root.add_child(c.build())
	var inside := 0
	for stage in c.stages:
		var data: Array = stage.mesh.surface_get_arrays(0)
		for i in range(0,data[0].size(),3):
			var face: Vector3 = (data[0][i+1]-data[0][i]).cross(data[0][i+2]-data[0][i])
			inside += int(face.dot(data[1][i])>0)             # front faces run clockwise
	check(inside==0,"The boom shows its outside (%d faces turned in)" % inside)
	var end: Vector3 = c.strut.transform*Vector3.RIGHT
	check(end.x>c.seat.position.x-.19,"The strut reaches its sleeve")
	c.hood = 0.
	check(open_share(c)>.55,"Open shell leaves the view free (%.0f%%)" % (100*open_share(c)))
	c.hood = 1.
	check(open_share(c)<.02,"Closed shell has no hole (%.1f%%)" % (100*open_share(c)))
	c.working = true
	check(c.amber.emission_energy_multiplier>1. and c.find_children("*","CollisionObject3D",true,false).is_empty(),"Lamp on, no collisions")
	c.free()


func clearance(c: Node3D, hull: float) -> float:
	var axis := -hull-.085
	var best := INF
	for mesh: MeshInstance3D in c.find_children("*","MeshInstance3D",true,false):
		var id := String(mesh.name)
		if id=="Carriage" or id.begins_with("Pinion") or id=="Lamp": continue
		if not mesh.has_meta("points"):
			var points := PackedVector3Array()
			for i in mesh.mesh.get_surface_count():
				var all: PackedVector3Array = mesh.mesh.surface_get_arrays(i)[0]
				for k in range(0,all.size(),5 if all.size()<900 else 17): points.append(all[k])
			mesh.set_meta("points",points)
		var t := c.global_transform.affine_inverse()*mesh.global_transform
		for p in mesh.get_meta("points"):
			var q: Vector3 = t*p
			best = minf(best,Vector2(q.x-axis,q.z).length()-hull)
	return best


## Part of the sitter's horizon, up and down, that no leaf covers. By angles around the hinge.
func open_share(c) -> float:
	var free := 0
	for i in 360:
		var a := deg_to_rad(i)
		var covered := i>222 and i<318                            # the fixed belly
		for leaf in c.gores: covered = covered or absf(angle_difference(-leaf.rotation.z,a))<=deg_to_rad(25.)
		free += int(not covered)
	return free/360.


func hall():
	rocket(["engine","tank","tank","tank","capsule"],.68)
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	for i in 10: await physics_frame
	var h = current_scene
	h.tests = true
	var a = h.assembly
	var made := []
	for aim in [2.0,3.7,5.2]:                                       # carelessly held up: the sections still close up
		var body: RigidBody3D = a.spawn_part("crew_rail",Vector3(20,0,20))
		check(body.mass>0,"A section on the floor can be carried")
		body.freeze = true
		body.global_position = h.rocket.to_global((Vector3(1.3,aim,.25)-a.capsule().pos)*h.K)
		var hit: Dictionary = a.best_snap(body)
		check(not hit.is_empty(),"Snaps near %.1f m" % aim)
		if hit.is_empty(): continue
		a.attach(body,hit)
		made.append(w.layout.back().pos)
		await physics_frame
	check(made.size()==3 and absf(made[1].y-made[0].y-1.9)<.0005 and absf(made[2].y-made[1].y-1.9)<.0005 and made[0].distance_to(Vector3(made[2].x,made[0].y,made[2].z))<.0005,"Three sections in one line %s" % str(made))
	check(w.valid() and Career.cost(w.layout)==Career.cost(w.layout.filter(func(r): return r.id!="crew_rail")),"Valid rocket, same price")
	var low: RigidBody3D = a.spawn_part("crew_rail",Vector3(20,0,20))
	low.freeze = true
	low.global_position = h.rocket.to_global((Vector3(-1.2,.6,0)-a.capsule().pos)*h.K)
	var hit: Dictionary = a.best_snap(low)
	check(not hit.is_empty() and hit.pos.y>=.949,"Never hangs below the engine (%s)" % str(hit.get("pos")))
	check(a.detach(w.layout.back().uid),"A section comes off again")


func flight():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	for i in 10: await physics_frame
	var f = current_scene
	var rails := get_nodes_in_group("chubz_crew_rail")
	check(rails.size()==2 and is_finite(f.rocket.mass) and absf(f.rocket.mass-f.rocket.stack.dry_mass-f.rocket.fuel)<.5,"Two sections stand on the pad")
	f.rocket.impact_speed = 20.
	f.crash_fx.shatter(f.rocket)
	for i in 5: await physics_frame
	check(f.debris.size()>5 and f.debris.all(func(p): return not is_instance_valid(p) or p.mass>0),"Wreck pieces have mass (%d)" % f.debris.size())
