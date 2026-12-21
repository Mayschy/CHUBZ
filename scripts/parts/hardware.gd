extends RefCounted
## Physical attachment hardware shared by the hoist, pad and separated stages.
const Leg := preload("res://scripts/parts/landing_leg.gd")
const SMALL := preload("res://assets/models/engine_cover.glb")
const LARGE := preload("res://assets/models/heavy_cover.glb")
var legs: Array = []


static func dress(model: Node3D, row: Dictionary, rows: Array) -> void:
	if row.id=="ladder":
		model.add_to_group("chubz_ladder")
		_ladder_mount(model,row,rows)
	if row.id in ["lamp","leg"]:
		cabin_bracket(model,row,rows)
	if row.id=="cargo":
		# v18 cargo: doors, tractor beams and the crates in both cells.
		var rig := preload("res://scripts/cargo/cargo_bay.gd").new()
		rig.row = row
		model.add_child(rig)
	if row.id not in ["engine","heavy","quad","aurora"]: return
	var spec: RocketPart = load("res://data/parts/%s.tres" % row.id)
	var bell: Dictionary = spec.sockets(row)[0]
	for other in rows:
		if other.id not in ["ring","wide_ring","titan_ring"]: continue
		var coupler: RocketPart = load("res://data/parts/%s.tres" % other.id)
		var release: Dictionary = coupler.sockets(other)[1]
		if bell.pos.distance_to(release.pos)<.001 and RocketPart.compatible(bell,release):
			var cover := (SMALL if row.id=="engine" else LARGE).instantiate()
			if row.id in ["quad","aurora"]:
				cover.scale = Vector3(1.55/1.05,spec.height/1.5,1.55/1.05)
			cover.name = "Interstage"
			model.add_child(cover)
			return


# Rails follow the full collision radius. Bridge the gap to the tapered shell.
static func cabin_bracket(model: Node3D, row: Dictionary, rows: Array) -> void:
	var spec: RocketPart = preload("res://data/parts/leg.tres") if row.id=="leg" else preload("res://data/parts/lamp.tres")
	var contact: Vector3 = row.pos - RocketPart.orientation(row).x*spec.radius
	for other in rows:
		if other.id not in ["capsule","passenger"]: continue
		var cabin: RocketPart = preload("res://data/parts/capsule.tres") if other.id=="capsule" else preload("res://data/parts/passenger.tres")
		var p := RocketPart.orientation(other).inverse() * (contact - Vector3(other.pos))
		if absf(p.y)>cabin.height*.5 or absf(Vector2(p.x,p.z).length()-cabin.radius)>.001: continue
		var hull := .63 if other.id=="passenger" else clampf(.69-(p.y+.495)*.3125,.325,.69)
		var depth := cabin.radius-hull+.025
		SetDressing.box(model,Vector3(depth,.14,.15),Vector3(-spec.radius-depth*.5+.005,0,0),Color("#495766"))
		return


func install(body: RigidBody3D, model: Node3D, frame: Transform3D, scale_factor: float, row: Dictionary) -> void:
	var shapes := []
	for i in 3:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.set_meta("uid",row.uid)
		body.add_child(shape)
		shapes.append(shape)
	var leg := {"model":model,"frame":frame,"k":scale_factor,"row":row,"shapes":shapes,"value":float(row.get("extension",0.))}
	legs.append(leg)
	update_leg(leg)


func update_leg(leg: Dictionary) -> void:
	var t: float = leg.value
	var k: float = leg.k
	Leg.pose(leg.model,t)
	var joints := Leg.joints(t)
	var ends := [Leg.HIP,joints[2],joints[3]]
	for i in 2:
		var length: float = ends[i].distance_to(ends[i+1])
		leg.shapes[i].shape.size = Vector3(.112,length,.132)*k
		leg.shapes[i].transform = leg.frame*Transform3D(Basis(Vector3.BACK,joints[i]),(ends[i]+ends[i+1])*k*.5)
	var pad := Basis(Vector3.BACK,joints[4])
	leg.shapes[2].shape.size = Vector3(.32,.08,.36)*k
	leg.shapes[2].transform = leg.frame*Transform3D(pad,(Leg.sole(t)+pad.y*.04)*k)


func step(dt: float) -> void:
	for leg in legs:
		var goal := float(leg.row.get("deployed",false))
		if leg.value==goal: continue
		leg.value = move_toward(leg.value,goal,dt/1.35)
		leg.row.extension = leg.value
		update_leg(leg)


func lowest_y() -> float:
	var low := 0.
	for leg in legs:
		var foot: Vector3 = leg.frame*(Leg.sole(leg.value)*leg.k)
		low = minf(low,foot.y)
	return low


static func _ladder_mount(model:Node3D,row:Dictionary,rows:Array) -> void:
	var axis := RocketPart.orientation(row).x
	for base in rows:
		if base.id not in ["aurora","shoulder"]: continue
		var offset:Vector3 = row.pos-base.pos
		var h := offset.y
		var radius := offset.slide(Vector3.UP).length()
		if base.id=="aurora":
			# Bottom tank rail includes a drop section for low-gravity landings.
			if absf(radius-1.635)<.002 and h>.34 and h<.50:
				var drop := preload("res://assets/models/ladder.glb").instantiate()
				drop.position.y=-.93
				model.add_child(drop)
				drop.add_to_group("chubz_ladder")
			continue
		# Stand-offs keep a continuous climbing line above the reducer.
		var depth := 0.0
		if absf(radius-1.635)<.002 and absf(h)<.9:
			depth=.86*(h+.9)/1.8
		elif absf(radius-.775)<.002 and h>.9 and h<3.85:
			var aligned := false
			for lower in rows:
				if lower.id=="ladder" and (lower.pos-base.pos-axis*1.635).slide(Vector3.UP).length()<.002 and absf(lower.pos.y-base.pos.y)<.9:
					aligned=true
					break
			if not aligned: continue
			model.position+=model.basis.x*.86
			model.set_meta("stand_off",true)
			depth=.86
		else: continue
		for side in [-.15,.15]:
			SetDressing.box(model,Vector3(depth+.1,.055,.05),Vector3(-depth*.5-.05,0,side),Color("#495766"))
		return
