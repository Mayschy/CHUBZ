class_name CrewChair
extends Node3D
## The jump seat on the J-1 crew rail: carriage, curved telescopic boom, seat, heat shell. Only the
## looks: it knows nothing of flying, input or the network. Built in rocket metres.
##   origin   on the track (centre line of the rail part) at the middle of the carriage
##   +x       out from the hull, +y along the rocket; the hull axis lies at x = -(radius+OFFSET)
##   angle    turns around the hull axis like rotation.y: +90 degrees is towards -z
## Models and the numbers in capitals: tools/build_crew_chair.py.

const MODEL := preload("res://assets/models/sites/crew_chair.glb")
const OFFSET := .085             # the rail part's centre line from the hull
const BOOM := .30                # boom centre line out from the track
const BOOM_Y := -.42
const SOLE_Y := -.12             # soles of the sitter
const CENTRE := .38              # shell centre above the soles
const SHELL := .59
const SIDE := .585
const GORES := 6
const STAGES := 5
const SPREAD := deg_to_rad(42.0) # length of one boom stage
const SHARE := 4.6               # stage k stands at angle*k/SHARE, the seat hangs on the last one
const MOST := deg_to_rad(155.0)
const NEAR := .95                # smallest reach beyond the hull radius
const GEAR := .0955              # pitch radius of the pinions
const WRENCH_AT := Transform3D(Basis(Vector3.BACK,.105),Vector3(0,.10,-(SIDE+.130)))
const BOTTLE_AT := Transform3D(Basis(Vector3.UP,-PI/2),Vector3(0,.07,SIDE+.165))

static var _skin: ShaderMaterial
static var _glass: StandardMaterial3D

var radius := .68                # of the hull; set it before build() or call fit()
var rack := 0.0                  # height of any rail section's middle in the parent's frame, so the teeth mesh
var hood := 0.0: set = set_hood
var working := false: set = set_working
var angle := 0.0
var reach := 1.63
var pivot := Node3D.new()        # on the hull axis, turned by the angle
var seat := Node3D.new()         # soles of the sitter
var stages: Array[MeshInstance3D] = []
var gores: Array[Node3D] = []
var pinions: Array[Node3D] = []
var strut: Node3D
var head: Node3D
var wrench: Node3D
var bottle: Node3D
var amber: StandardMaterial3D
var glow := OmniLight3D.new()    # small warm light inside the closed shell
var clock := 0.0


static func skin() -> ShaderMaterial:
	if _skin==null:
		_skin = SiteModel.paint(Color("#5b646b"),Color.WHITE,0.).duplicate()
		_skin.set_shader_parameter("grime",.3)      # small, handled things: hardly any dust
	return _skin


## Gives the vertex-painted meshes below `node` their materials.
static func dress(node: Node, lamp: Material = null) -> void:
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			match String(mesh.mesh.surface_get_material(i).resource_name):
				"Glass": mesh.set_surface_override_material(i,glass())
				"BeaconAmber": mesh.set_surface_override_material(i,lamp)
				_: mesh.set_surface_override_material(i,skin())


static func glass() -> StandardMaterial3D:
	if _glass==null:
		_glass = StandardMaterial3D.new()
		_glass.albedo_color = Color(.95,.62,.25,.34)
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glass.roughness = .08
		_glass.metallic_specular = .9
	return _glass


## Closest the seat may come to the hull axis: the shell clears the hull and the carriage.
static func min_reach(hull: float) -> float:
	return hull+NEAR


func build() -> CrewChair:
	amber = StandardMaterial3D.new()
	amber.albedo_color = Color("#ff9a3a")
	amber.emission_enabled = true
	amber.emission = Color("#ff8a2a")
	var model := MODEL.instantiate()
	dress(model,amber)
	add_child(pivot)
	pivot.add_child(seat)
	seat.position.y = SOLE_Y
	_take(model,"Carriage",self)
	_take(model,"Lamp",self)
	for row in [["PinionA",.15],["PinionB",-.15]]:
		pinions.append(_take(model,row[0],self,Vector3(.1,row[1],0)))
	head = _take(model,"Head",pivot)
	strut = _take(model,"Strut",pivot)
	for id in ["Yoke","Seat","Straps"]: _take(model,id,seat)
	wrench = _take(model,"Wrench",seat)
	wrench.transform = WRENCH_AT
	bottle = _take(model,"Bottle",seat)
	bottle.transform = BOTTLE_AT
	for k in GORES: gores.append(_take(model,"Gore%d" % k,seat,Vector3.UP*CENTRE))
	model.free()
	glow.light_color = Color("#ffb469")
	glow.omni_range = .9
	glow.position = Vector3(-.30,.72,0)
	glow.visible = false
	seat.add_child(glow)
	fit(radius)
	set_hood(hood)
	set_working(working)
	return self


func _take(model: Node, id: String, parent: Node3D, at := Vector3.ZERO) -> Node3D:
	var node := model.find_child(id,true,false) as Node3D
	node.owner = null
	node.get_parent().remove_child(node)
	parent.add_child(node)
	node.position = at
	return node


## Bends the boom for a hull of this radius.
func fit(hull: float) -> void:
	radius = hull
	pivot.position.x = -(hull+OFFSET)
	for old in stages:
		remove_child(old)
		old.free()
	stages.clear()
	for k in STAGES:
		var stage := MeshInstance3D.new()
		stage.name = "Boom%d" % k
		stage.mesh = _arc(boom_radius(),k)
		stage.material_override = skin()
		add_child(stage)
		stage.position = Vector3(pivot.position.x,BOOM_Y,0)
		stages.append(stage)
	pose(angle,maxf(reach,min_reach(hull)))


func boom_radius() -> float:
	return radius+OFFSET+BOOM


## The arm swung `to` rad around the hull, the seat `out` m from the hull axis.
func pose(to: float, out: float) -> void:
	angle = clampf(to,-MOST,MOST)
	reach = maxf(out,min_reach(radius))
	pivot.rotation.y = angle
	for k in stages.size(): stages[k].rotation.y = angle*k/SHARE
	var from := boom_radius()
	head.position = Vector3(from,BOOM_Y,0)
	strut.position = Vector3(from+.19,BOOM_Y,0)
	strut.scale.x = reach-.14-strut.position.x
	seat.position.x = reach


## Soles of the sitter in the chair's frame, -Z towards the hull like a camera or a HallPlayer.
## A bare Chubz looks along its +Z: turn it by PI around Y. Give it scale .5.
func seat_transform() -> Transform3D:
	return pivot.transform*seat.transform*Transform3D(Basis(Vector3.UP,PI/2),Vector3.ZERO)


func set_hood(value: float) -> void:
	hood = clampf(value,0.,1.)
	var t := smoothstep(0.,1.,hood)
	for k in gores.size():
		# Stacked behind the seat, fanned out just enough to show every rim.
		gores[k].rotation.z = -deg_to_rad(lerpf(209.-2.*k,202.-44.8*k,t))
	glow.visible = hood>.05
	glow.light_energy = .35*t


func set_working(value: bool) -> void:
	working = value
	if amber: amber.emission_energy_multiplier = 2.5 if working else .12


func _process(dt: float) -> void:
	for k in pinions.size(): pinions[k].rotation.z = (position.y-rack+(.15 if k==0 else -.15))/GEAR
	if working:
		clock += dt
		amber.emission_energy_multiplier = 1.2+3.*pow(.5+.5*sin(clock*7.),3.)


# ---------------------------------------------------------------- the boom

const CREAM := Color("#e6e1d3")
const METAL := Color("#b9c2c7")
const ORANGE := Color("#e2692a")


## One stage: a box section bent around the hull axis, with a collar at both ends.
static func _arc(r: float, k: int) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := (.130-.018*k)*.5
	var h := (.200-.026*k)*.5
	var half := SPREAD*.5-.014*k/r                         # no two stages end in one plane
	var rim := .028/r                                     # collar length as an angle
	var painted := k%2==0
	# The shell ends just inside its collars, and an inner collar keeps clear of the next shell:
	# surfaces that lie in each other flicker.
	var lip := .0055 if k==0 else .003
	var shell := half-2.*rim+.004/r
	_bent(tool,r,w,h,-shell,shell,CREAM if painted else METAL,.4 if painted else .22,0. if painted else .8,.80-.03*k)
	for side in [-1,1]:
		var at: float = side*(half-rim)
		_bent(tool,r,w+lip,h+lip,at-rim,at+rim,ORANGE if k==0 else Color("#3a464e"),.45,.1,.95)
	return tool.commit()


## Octagonal section (w, h half sizes) from angle a to b, closed at the ends.
static func _bent(tool: SurfaceTool, r: float, w: float, h: float, a: float, b: float, tint: Color, rough: float, metal: float, shade: float) -> void:
	var c := minf(w,h)*.28
	var ring := [Vector2(w,-h+c),Vector2(w,h-c),Vector2(w-c,h),Vector2(-w+c,h),Vector2(-w,h-c),Vector2(-w,-h+c),Vector2(-w+c,-h),Vector2(w-c,-h)]
	var linear := tint.srgb_to_linear()
	tool.set_color(Color(sqrt(linear.r),sqrt(linear.g),sqrt(linear.b),shade))   # the shader squares it
	tool.set_uv(Vector2(rough,metal))
	var steps := maxi(1,ceili((b-a)/deg_to_rad(3.0)))
	for i in 8:
		var p: Vector2 = ring[i]
		var q: Vector2 = ring[(i+1)%8]
		var flat := Vector2(q.y-p.y,p.x-q.x).normalized()
		for s in steps:
			var u := lerpf(a,b,float(s)/steps)
			var v := lerpf(a,b,float(s+1)/steps)
			for corner in [[p,u],[q,u],[q,v],[p,u],[q,v],[p,v]]:
				tool.set_normal(Vector3(flat.x,flat.y,0).rotated(Vector3.UP,corner[1]))
				tool.add_vertex(Vector3(r+corner[0].x,corner[0].y,0).rotated(Vector3.UP,corner[1]))
	# Low points instead of flat lids, steeper on the thin stages: while the arm swings they
	# pass through each other and must not share a plane.
	for end in [a,b]:
		var out := .0012/w*(1. if end==b else -1.)/r
		tool.set_normal(Vector3(0,0,1 if end==a else -1).rotated(Vector3.UP,end))
		for i in 8:
			var p: Vector2 = ring[i]
			var q: Vector2 = ring[(i+1)%8]
			for corner in [Vector2.ZERO,p,q] if end==b else [Vector2.ZERO,q,p]:
				tool.add_vertex(Vector3(r+corner.x,corner.y,0).rotated(Vector3.UP,end+(out if corner==Vector2.ZERO else 0.)))
