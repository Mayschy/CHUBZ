extends Node
## The snow park around the Polar Cap: jumps that are always there, and what the Puffin jobs of
## Nobody need: gates against the clock, crates that fell short, the camp. All machines build the same
## things from the same numbers; the host judges (jobs.gd asks done()).

const World := preload("res://scripts/flight/world.gd")
const Props := preload("res://scripts/props.gd")
const PARK := 4200.0
const LENGTH := 13.0
const HEIGHT := 3.2
const WIDTH := 6.0
const CURVE := 1.7
## East, north (m from the middle of the station), heading (degrees from north), size.
const KICKERS := [[190,-210,150,1.0],[-60,-420,175,1.3],[330,-260,95,.7],[-420,-620,260,1.0],[-900,-500,330,1.3],
	[640,-760,140,1.15],[770,95,41,.85],[640,770,302,1.0],[-140,835,291,.85],[-770,390,195,1.0],[-150,-105,80,.55],
	[-120,-101,80,.55],[-90,-97,80,.55],[1450,900,60,1.2],[-1300,1250,310,1.2],[180,1500,10,1.3]]
const GATES := [[230,-120],[600,-70],[900,240],[830,640],[470,870],[60,750],[-330,900],[-700,620],[-830,170],[-470,-130],[-90,-140]]
const LAP := 170.0
const WIDE := 9.0                     # half width of a gate, with some mercy
const DROPS := [[1500,-700],[-600,1750],[-1650,-350]]
const CAMP := [-1750,2050]
const AIR := 2.0                      # s in the air with two aboard

var flight: FlightSession
var puffins: Node
var built := false
var props: Array = []
var gates: Array = []
var beams: Array = []
var markers: Array = []
var camp: Node3D
var spawned := -1                     # contract take the goods lie there for
var last := {}                        # Puffin id -> planet position a tick ago
var missing := 0.0


func _ready() -> void:
	name = "Field"


static func dir(x: float, y: float) -> Vector3:
	var d := Stations.direction(Stations.by_id(&"polar"))
	var east := d.cross(Vector3.UP).normalized()*-1.0
	var north := d.cross(east).normalized()*-1.0
	return (d+(east*x+north*y)/Terrain.RADIUS).normalized()


func point(x: float, y: float) -> Vector3:
	var d := dir(x,y)
	var r: float = Terrain.RADIUS+Terrain.main().elevation_v(d)
	var p: Vector3 = flight.world.local(PackedFloat64Array([d.x*r,d.y*r,d.z*r]))
	return p-flight.world.up(p)*flight.ground.clearance(p)


## On the ground, -Z along the heading.
func place(x: float, y: float, heading: float) -> Transform3D:
	var p := point(x,y)
	var a := deg_to_rad(heading)
	var ahead := point(x+sin(a)*6.0,y+cos(a)*6.0)
	var up: Vector3 = flight.world.up(p)
	return Transform3D(Basis.looking_at((ahead-p).normalized(),up),p)


func job() -> StringName:
	var c: Dictionary = flight.jobs.job()
	return c.get("id",&"")


func away(p: Vector3) -> float:
	return flight.station.goal_distance(&"polar",p)


func _near() -> bool:
	if flight.world.icy: return false
	if away(flight.rocket.global_position)<PARK: return true
	for pair in flight.cargo.everyone():
		if away(pair[1].global_position)<PARK: return true
	return false


# ---------------------------------------------------------------- building it


func _model(file: String) -> Node3D:
	var path := "res://assets/models/%s.glb" % file
	return load(path).instantiate() if ResourceLoader.exists(path) else null


func _build() -> void:
	built = true
	for k in KICKERS:
		var node := kicker(k[3])
		flight.add_child(node)
		node.global_transform = place(k[0],k[1],k[2])*Transform3D(Basis.from_scale(Vector3(lerpf(1.0,k[3],.6),k[3],k[3])),Vector3.UP*-.04)
		props.append(node)
		for v: Puffin in puffins.list.values(): v.add_collision_exception_with(node)


static func profile(u: float) -> float:
	return HEIGHT*pow(u,CURVE)


## A jump: the way up, a sheer back. Collision always from the profile, the looks from the model.
func kicker(_size: float) -> Node3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 14
	var h := WIDTH*.5
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3):
		for v in [a,b,c,a,c,d]: tool.add_vertex(v)
	for i in steps:
		var u := float(i)/steps
		var v := float(i+1)/steps
		var za := LENGTH*(.5-u)
		var zb := LENGTH*(.5-v)
		var ya := profile(u)
		var yb := profile(v)
		quad.call(Vector3(-h,ya,za),Vector3(-h,yb,zb),Vector3(h,yb,zb),Vector3(h,ya,za))
		quad.call(Vector3(-h,-.8,za),Vector3(-h,-.8,zb),Vector3(-h,yb,zb),Vector3(-h,ya,za))
		quad.call(Vector3(h,ya,za),Vector3(h,yb,zb),Vector3(h,-.8,zb),Vector3(h,-.8,za))
	var back := -LENGTH*.5
	quad.call(Vector3(-h,-.8,back),Vector3(h,-.8,back),Vector3(h,HEIGHT,back),Vector3(-h,HEIGHT,back))
	tool.generate_normals()
	var mesh := tool.commit()
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	(shape.shape as ConcavePolygonShape3D).backface_collision = true
	body.add_child(shape)
	# The cushion rides on the profile by its rays; the hull only bumps into the heap under it.
	body.add_to_group("chubz_kicker")
	var heap := []
	for i in range(2,7):
		var u := i/7.0
		var tall := profile(u)-.45
		if tall>.1: heap.append([Vector3(0,tall*.5-.4,LENGTH*(.5-(i+.5)/7.0)),Vector3(WIDTH-.2,tall+.8,LENGTH/7.0)])
	_boxes(body,heap)
	var look := _model("snow_kicker")
	if not look:
		look = MeshInstance3D.new()
		look.mesh = mesh
		look.material_override = Props.paint(Color("#e4eef5"),.8)
	body.add_child(look)
	return body


func _boxes(node: Node3D, list: Array) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	for b in list:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = b[1]
		shape.position = b[0]
		body.add_child(shape)
	node.add_child(body)


## A thin column of light over the thing to go to.
func _beam(tint: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var pipe := CylinderMesh.new()
	pipe.top_radius = .25
	pipe.bottom_radius = .5
	pipe.height = 60
	pipe.radial_segments = 10
	pipe.cap_top = false
	pipe.cap_bottom = false
	node.mesh = pipe
	var skin := StandardMaterial3D.new()
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	skin.albedo_color = Color(tint,.42)
	skin.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = skin
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position.y = 30
	node.visibility_range_begin = 38
	node.visibility_range_begin_margin = 10
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return node


func _gate(i: int) -> Node3D:
	var a: Array = GATES[i]
	var b: Array = GATES[(i+1)%GATES.size()]
	var c: Array = GATES[posmod(i-1,GATES.size())]
	var way := Vector2(b[0]-a[0],b[1]-a[1]).normalized()+Vector2(a[0]-c[0],a[1]-c[1]).normalized()
	var node := _model("race_gate")
	if not node:
		node = Node3D.new()
		for side in [-1,1]:
			Props.drum(node,.42,3.2,Vector3(7*side,1.6,0),Props.paint(Color("#e2662c"),.6))
			Props.drum(node,.43,.5,Vector3(7*side,2.2,0),Props.paint(Color("#f1eee4"),.6))
	flight.add_child(node)
	node.global_transform = place(a[0],a[1],rad_to_deg(atan2(way.x,way.y)))
	_boxes(node,[[Vector3(-7,1.6,0),Vector3(.7,3.2,.7)],[Vector3(7,1.6,0),Vector3(.7,3.2,.7)]])
	for side in [-1,1]:
		var beam := _beam(Color("#58d8c8"))
		beam.position.x = 7*side
		node.add_child(beam)
		beams.append(beam)
	return node


func _clear(list: Array) -> void:
	for node in list:
		if is_instance_valid(node): node.queue_free()
	list.clear()


func _dress() -> void:
	var id := job()
	if (id==&"polar_round")!=(gates.size()>0):
		beams.clear()
		_clear(gates)
		if id==&"polar_round":
			for i in GATES.size(): gates.append(_gate(i))
	if (id==&"polar_drops")!=(markers.size()>0):
		_clear(markers)
		if id==&"polar_drops":
			for d in DROPS:
				var node := _model("drop_marker")
				if not node:
					node = Node3D.new()
					Props.drum(node,.03,1.8,Vector3(.9,.9,0),Props.paint(Color("#e2662c"),.6))
				var beam := _beam(Color("#f39a3b"))
				beam.name = "Beam"
				node.add_child(beam)
				flight.add_child(node)
				node.global_transform = place(d[0],d[1],40)
				markers.append(node)
	if not camp:
		camp = _model("polar_camp")
		if not camp:
			camp = Node3D.new()
			for s in [-1,1]:
				var dome := SphereMesh.new()
				dome.radius = 1.7
				dome.height = 2.9
				Props.mesh(camp,dome,Vector3(2.2*s,.1,0),Props.paint(Color("#e2662c") if s>0 else Color("#2c9c8e"),.7))
		flight.add_child(camp)
		camp.global_transform = place(CAMP[0],CAMP[1],180)
		_boxes(camp,[[Vector3(-2.2,.8,0),Vector3(2.6,1.6,2.6)],[Vector3(2.2,.8,0),Vector3(2.6,1.6,2.6)]])
		props.append(camp)
	for i in beams.size(): beams[i].visible = i/2==int(flight.jobs.run.get("gate",0)) and flight.jobs.kind()=="flight"
	for i in markers.size():
		var full := false
		for id2 in flight.cargo.crates:
			var crate: CargoCrate = flight.cargo.crates[id2]
			if crate.is_inside_tree() and crate.global_position.distance_to(markers[i].global_position)<4.0: full = true
		markers[i].get_node("Beam").visible = full


# ---------------------------------------------------------------- the host judges


func _physics_process(dt: float) -> void:
	missing -= dt
	if missing<=0.0:
		missing = 1.0
		if _near():
			if not built: _build()
			_dress()
			if puffins.host(): _supply()
		elif built and not flight.world.icy or flight.world.icy and built:
			_clear(props)
			_clear(gates)
			_clear(markers)
			beams.clear()
			camp = null
			built = false
	if puffins.host() and built: _round(dt)


func _supply() -> void:
	var run: Dictionary = flight.jobs.run
	var id := job()
	if not id in [&"polar_drops",&"polar_breakfast"]: return
	if spawned==run.take: 
		# Whatever was lost or broken falls from the sky once more, where it was.
		if flight.jobs.note=="" and id==&"polar_drops":
			var good: Dictionary = puffins.goods()
			for key in flight.cargo.crates:
				var crate: CargoCrate = flight.cargo.crates[key]
				if crate.cond>0.0: good[crate.kind] = int(good.get(crate.kind,0))+1
			for k in flight.jobs.job().need:
				if int(good.get(k,0))<1: flight.jobs._fail("One crate is beyond saving.")
			return
		if flight.jobs.note=="": return
		flight.jobs.note = ""
		run.picked = false
	spawned = run.take
	var need: Dictionary = flight.jobs.job().need
	for key in flight.cargo.crates.keys():
		if need.has(flight.cargo.crates[key].kind): flight.cargo.remove(flight.cargo.crates[key])
	for v: Puffin in puffins.list.values():
		if need.has(v.kind): v.kind = ""
	if id==&"polar_breakfast":
		flight.cargo.spawn("eggs",flight.jobs._stack_spot(&"polar",0,"eggs"))
		return
	var kinds := []
	for k in need:
		for i in int(need[k]): kinds.append(k)
	for i in kinds.size():
		var at := place(DROPS[i][0],DROPS[i][1],65.0*i)
		at.origin += at.basis.y*(Cargo.SIZE[kinds[i]]*.5+.03)
		flight.cargo.spawn(kinds[i],at)


func _round(dt: float) -> void:
	var run: Dictionary = flight.jobs.run
	var id := job()
	if id==&"polar_breakfast" and not run.picked:
		# Out of the station with them: from here the way to the camp is shown.
		for v: Puffin in puffins.list.values():
			if v.kind=="eggs": run.picked = true
	if id==&"polar_air":
		for j in puffins.jumps:
			if j[1]>1: run.air = maxf(run.air,j[0])
	puffins.jumps.clear()
	if id!=&"polar_round": return
	if run.gate>0:
		run.lap += dt
		if run.lap>LAP:
			run.gate = 0
			run.lap = 0.0
			flight.jobs.news("lap",[false,0.0])
	for v: Puffin in puffins.list.values():
		if v.crew[0]==0 or run.gate>=gates.size(): continue
		var node: Node3D = gates[run.gate]
		var p := node.to_local(v.global_position)
		var was: Vector3 = last.get(v.id,p)
		last[v.id] = p
		if absf(p.x)<WIDE and absf(p.y)<30.0 and p.z<=0.0 and was.z>0.0 and was.z-p.z<12.0:
			run.gate += 1
			last.erase(v.id)
			if run.gate==1: run.lap = 0.0
			flight.jobs.news("gate",[run.gate])


func done(id: StringName) -> bool:
	var run: Dictionary = flight.jobs.run
	match id:
		&"polar_round": return int(run.gate)>=GATES.size()
		&"polar_air": return run.air>=AIR
		&"polar_drops": return flight.jobs._enough(flight.station.zone_counts)
		&"polar_breakfast": return run.picked and flight.jobs._enough(flight.station.zone_counts)
	return false


# ---------------------------------------------------------------- words


static func ours(id: StringName) -> bool:
	return id in [&"polar_round",&"polar_drops",&"polar_breakfast",&"polar_air"]


## Where the arrow points once somebody is there: {title, dir} or {}.
func target() -> Dictionary:
	var id := job()
	if not built or not ours(id): return {}
	if id==&"polar_round":
		var i := mini(int(flight.jobs.run.gate),GATES.size()-1)
		return {"id": &"beacon","title":"Start" if i==0 else "Gate %d" % (i+1),"dir":dir(GATES[i][0],GATES[i][1])}
	if id==&"polar_drops":
		if puffins.list.values().any(func(v): return v.kind!="") or flight.cargo.carried_by(Session.me()): return {}
		var here: Vector3 = flight.boarding.player.global_position if flight.boarding.outside and is_instance_valid(flight.boarding.player) else flight.rocket.global_position
		var gap := INF
		var out := {}
		for i in markers.size():
			if not markers[i].get_node("Beam").visible: continue
			var far := here.distance_to(markers[i].global_position)
			if far<gap:
				gap = far
				out = {"id": &"beacon","title":"Lost crate","dir":dir(DROPS[i][0],DROPS[i][1])}
		return out
	return {}


func task() -> String:
	var run: Dictionary = flight.jobs.run
	if not built: return "Fly to the Polar Cap"
	match job():
		&"polar_round":
			return "Take the Puffin through the first gate" if run.gate==0 else "Gate %d of %d" % [run.gate+1,GATES.size()]
		&"polar_drops": return "Bring the three crates to the station"
		&"polar_breakfast": return "Bring the eggs to the camp, in one piece" if run.picked else "Put the eggs into the cradle of the Puffin"
		&"polar_air": return "Two aboard, one jump of %d seconds" % int(AIR)
	return ""
