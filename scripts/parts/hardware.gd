extends RefCounted
## Physical attachment hardware shared by the hoist, pad and separated stages.
const Leg := preload("res://scripts/parts/landing_leg.gd")
const SMALL := preload("res://assets/models/engine_cover.glb")
const LARGE := preload("res://assets/models/heavy_cover.glb")
var legs: Array = []


static func dress(model: Node3D, row: Dictionary, rows: Array) -> void:
	if row.id=="ladder":
		model.add_to_group("chubz_ladder")
	if row.id not in ["engine","heavy"]: return
	var spec: RocketPart = preload("res://data/parts/engine.tres") if row.id=="engine" else preload("res://data/parts/heavy.tres")
	var bell: Dictionary = spec.sockets(row)[0]
	for other in rows:
		if other.id not in ["ring","wide_ring"]: continue
		var coupler: RocketPart = preload("res://data/parts/ring.tres") if other.id=="ring" else preload("res://data/parts/wide_ring.tres")
		var release: Dictionary = coupler.sockets(other)[1]
		if bell.pos.distance_to(release.pos)<.001 and RocketPart.compatible(bell,release):
			var cover := (SMALL if row.id=="engine" else LARGE).instantiate()
			cover.name = "Interstage"
			model.add_child(cover)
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
