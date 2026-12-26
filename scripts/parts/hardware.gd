extends RefCounted
## Physical attachment hardware shared by the hoist, pad and separated stages.
const Props = preload("res://scripts/props.gd")
const LEGS := {&"leg":preload("res://scripts/parts/landing_leg.gd"),&"big_leg":preload("res://scripts/parts/titan_leg.gd")}
const SMALL := preload("res://assets/models/engine_cover.glb")
const LARGE := preload("res://assets/models/heavy_cover.glb")
var legs: Array = []
var cushioned := false          # some legs soften a landing, see absorb()


static func dress(model: Node3D, row: Dictionary, rows: Array) -> void:
	if RocketPart.lying(row): _saddle(model,row,rows)
	if row.id=="ladder":
		model.add_to_group("chubz_ladder")
		_ladder_mount(model,row,rows)
	if row.id=="crew_rail":
		model.add_to_group("chubz_crew_rail")
		model.join(row,rows)
		_rail_struts(model,row,rows)
	if row.id in ["lamp","leg","rcs","solar","sunbook","drogue","side_chute"]:
		cabin_bracket(model,row,rows)
	if row.id=="garage":
		var bay := preload("res://scripts/puffin/garage.gd").new()
		bay.row = row
		model.add_child(bay)
	if row.id in Cargo.CRATES:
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
	var spec: RocketPart = load("res://data/parts/%s.tres"%row.id)
	var contact: Vector3 = row.pos - RocketPart.orientation(row).x*spec.radius
	for other in rows:
		if other.id not in ["capsule","passenger","duo"]: continue
		var cabin: RocketPart = load("res://data/parts/%s.tres"%other.id)
		var p := RocketPart.orientation(other).inverse() * (contact - Vector3(other.pos))
		if absf(p.y)>cabin.height*.5 or absf(Vector2(p.x,p.z).length()-cabin.radius)>.001: continue
		var hull := _wall(other,p.y)
		var depth := cabin.radius-hull+.025
		SetDressing.box(model,Vector3(depth,.14,.15),Vector3(-spec.radius-depth*.5+.005,0,0),Color("#495766"))
		return


func install(body: RigidBody3D, model: Node3D, frame: Transform3D, scale_factor: float, row: Dictionary) -> void:
	var shapes := []
	for i in 3:
		var shape := Props.collider(body,Vector3.ONE)
		shape.set_meta("uid",row.uid)
		shapes.append(shape)
	var kit: GDScript = LEGS[StringName(row.id)]
	var leg := {"model":model,"frame":frame,"k":scale_factor,"row":row,"shapes":shapes,"kit":kit,"value":float(row.get("extension",0.))}
	cushioned = cushioned or kit.ABSORB<1.
	legs.append(leg)
	update_leg(leg)


func update_leg(leg: Dictionary) -> void:
	var t: float = leg.value
	var k: float = leg.k
	var kit: GDScript = leg.kit
	kit.pose(leg.model,t)
	var joints: Array = kit.joints(t)
	var ends := [kit.HIP,joints[2],joints[3]]
	for i in 2:
		var length: float = ends[i].distance_to(ends[i+1])
		leg.shapes[i].shape.size = Vector3(kit.BEAMS[i].x,length,kit.BEAMS[i].y)*k
		leg.shapes[i].transform = leg.frame*Transform3D(Basis(Vector3.BACK,joints[i]),(ends[i]+ends[i+1])*k*.5)
	var pad := Basis(Vector3.BACK,joints[4])
	leg.shapes[2].shape.size = kit.PLATE*k
	leg.shapes[2].transform = leg.frame*Transform3D(pad,(kit.sole(t)+pad.y*kit.PLATE.y*.5)*k)
	leg.shapes[2].set_meta("absorb",kit.ABSORB if t>.95 else 1.)


func step(dt: float) -> void:
	for leg in legs:
		var goal := float(leg.row.get("deployed",false))
		if leg.value==goal: continue
		leg.value = move_toward(leg.value,goal,dt/leg.kit.SECONDS)
		leg.row.extension = leg.value
		update_leg(leg)


func lowest_y() -> float:
	var low := 0.
	for leg in legs:
		var foot: Vector3 = leg.frame*(leg.kit.low(leg.value)*leg.k)
		low = minf(low,foot.y)
	return low


## Share of a contact speed that shape `index` of the body passes on to the hull.
func absorb(body: RigidBody3D, index: int) -> float:
	var shape := body.shape_owner_get_owner(body.shape_find_owner(index))
	return shape.get_meta("absorb",1.) if shape else 1.


## Outline of the Duo: height above its middle, radius (DUO in tools/build_parts42.py).
const DUO := [[-.8,1.05],[-.47,1.004],[-.30,.985],[-.10,.945],[.10,.892],[.30,.826],[.50,.750],[.62,.702],[.70,.69],[.8,.69]]


static func duo_wall(h: float) -> float:
	for i in range(1,DUO.size()):
		if h<=DUO[i][0]: return lerpf(DUO[i-1][1],DUO[i][1],clampf((h-DUO[i-1][0])/(DUO[i][0]-DUO[i-1][0]),0.,1.))
	return DUO.back()[1]


## Wall of a part `h` above its middle, INF where nothing can hold a strut.
static func _wall(row: Dictionary, h: float) -> float:
	var spec: RocketPart = load("res://data/parts/%s.tres"%row.id)
	if row.id in RocketPart.RADIAL or absf(h)>spec.height*.5: return INF
	match String(row.id):
		"passenger": return .63
		"capsule": return clampf(.69-(h+.495)*.3125,.325,.69)
		"duo": return duo_wall(h)
		"shoulder": return lerpf(1.55,.69,h/spec.height+.5)
		"taper": return lerpf(1.55,1.05,h/spec.height+.5)
		"adapter": return lerpf(1.05,.68,h/spec.height+.5)
	return spec.radius


## The track is straight, the hull is not: feet that hang in the air get a strut.
static func _rail_struts(model: Node3D, row: Dictionary, rows: Array) -> void:
	var turn := RocketPart.orientation(row)
	for foot in [-.76,-.255,.255,.76]:
		var at: Vector3 = row.pos+turn*Vector3(-.085,foot,0)
		for other in rows:
			var off: Vector3 = at-other.pos
			var gap := off.slide(Vector3.UP).length()-_wall(other,off.y*(-1. if other.get("flipped",false) else 1.))
			if gap<.02 or gap>.9 or off.slide(Vector3.UP).normalized().dot(turn.x)<.99: continue
			for z in [-.06,.06]:
				SetDressing.box(model,Vector3(gap+.03,.05,.035),Vector3(-.08-gap*.5,foot,z),Color("#495766"))
			break


## A flat end on a round hull: a short drum fills the gap.
static func _saddle(model: Node3D, row: Dictionary, rows: Array) -> void:
	var spec: RocketPart = load("res://data/parts/%s.tres"%row.id)
	var side := -1. if RocketPart.tilt(row)==1 else 1.
	var out := RocketPart.orientation(row).y*-side
	var foot: Vector3 = row.pos-out*spec.height*.5
	for other in rows:
		if other.uid==row.uid or RocketPart.lying(other): continue
		var off: Vector3 = foot-other.pos
		var hull := _wall(other,off.y*(-1. if other.get("flipped",false) else 1.))
		var gap := off.slide(Vector3.UP).length()-hull
		if gap< -.01 or gap>.9 or off.slide(Vector3.UP).normalized().dot(out)<.99: continue
		var r := minf(spec.radius,hull)*.62
		var deep := gap+hull-sqrt(maxf(0.,hull*hull-r*r))+.02
		Props.drum(model,r,deep+.06,Vector3.UP*side*(spec.height*.5+deep*.5-.03),Props.paint(Color("#495766"),.44,.21))
		return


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
		elif absf(radius-.775)<.002 and h>.9 and h<4.7:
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
