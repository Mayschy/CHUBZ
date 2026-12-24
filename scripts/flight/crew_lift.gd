extends Node3D
## The pad's crew lift: mast, deck and, on wide rockets, a bridge to the hatch.
## boarding.gd moves the deck and carries the riders.

const Props = preload("res://scripts/props.gd")
const MODEL := preload("res://assets/models/sites/crew_lift.glb")   # tools/build_crew_lift.py
const MAST_X := 1.53
const POST_Z := .56
const SHEAVE := .16              # rope wheels
const ROPES := .30               # left and right of the middle
const BUTTONS := Vector3(1.103,.44,.16)
const LAMP := Color("#ff9a3a")

static var _skin: ShaderMaterial

# The rider is carried manually. AnimatableBody3D would defer Jolt's
# collision pose to the next step even after force_update_transform().
var deck: StaticBody3D
var bridge: StaticBody3D
var reach := 0.0                 # highest deck
var crown := 0.0                 # top of the mast
var weight: Node3D
var ropes: Array[Node3D] = []    # deck side, deck side, weight side, weight side
var wheels: Array[Node3D] = []
var buttons := {}                # KEY -> node
var beacons: Array[Node3D] = []
var amber: StandardMaterial3D
var glow := OmniLight3D.new()
var going := 0.0                 # deck speed, m/s
var clock := 0.0


## Stands beside `stack`: `hatch_local` in the rocket, `capsule` the same hatch in
## the scene, the deck at `height`, the bridge at `exit_level`, the mast tall enough for `travel`.
func build(stack: RocketStack, hatch_local: Vector3, capsule: Vector3, height: float, exit_level: float, travel: float) -> void:
	# Choose the least obstructed side for asymmetric boosters.
	var gap := INF
	for k in 24:
		var axis := Vector3.BACK.rotated(Vector3.UP,k*TAU/24)
		var clearance := .78
		for i in stack.parts.size():
			var offset := stack.positions[i]-Vector3(hatch_local.x,0,hatch_local.z)
			var radius := stack.parts[i].radius
			if not stack.entries.is_empty() and RocketPart.lying(stack.entries[i]): radius = maxf(radius,stack.parts[i].height*.5)
			if absf(offset.dot(axis.cross(Vector3.UP))) < radius+.74:
				clearance = maxf(clearance,offset.dot(axis)+radius+.035)
		if clearance < gap-.0001:
			gap = clearance
			rotation.y = k*TAU/24 - PI/2
	position = Vector3(capsule.x,0,capsule.z)+basis.x*(gap+1.25)
	reach = travel
	var pieces := MODEL.instantiate()
	_materials()
	# On rockets with wide booster clusters, bridge the remaining distance
	# at hatch height rather than moving the lift through the boosters.
	if gap>1.17:
		bridge = StaticBody3D.new()
		bridge.collision_layer = 16
		bridge.position = Vector3(-1.25-(gap-.78)*.5,exit_level,0)
		add_child(bridge)
		Props.collider(bridge,Vector3(gap-.78,.075,.86),Vector3.DOWN*.038)
		_dress_bridge(pieces,gap-.78)
	var mast := StaticBody3D.new()
	mast.collision_layer = 16
	add_child(mast)
	var length := reach+2.55
	crown = length
	Props.collider(mast,Vector3(.68,.16,1.56),Vector3(1.58,.08,0))
	for side in [-1,1]: Props.collider(mast,Vector3(.19,length,.17),Vector3(MAST_X,length*.5,side*POST_Z))
	Props.collider(mast,Vector3(.48,.22,1.46),Vector3(MAST_X,length,0))
	for i in range(1,ceili(length)): Props.collider(mast,Vector3(.1,.085,1.08),Vector3(MAST_X,i,0))
	_dress_mast(pieces,mast,length)
	deck = StaticBody3D.new()
	deck.collision_layer = 16
	deck.position.y = height
	add_child(deck)
	Props.collider(deck,Vector3(2.5,.14,1.48),Vector3(0,-.07,0))
	for side in [-1,1]: Props.collider(deck,Vector3(1.1,.048,.05),Vector3(-.68,.5,side*.7))
	Props.collider(deck,Vector3(.12,.91,1.27),Vector3(1.2,.455,0))
	_dress_deck(pieces)
	pieces.free()
	run(height,0.0)


# ---------------------------------------------------------------- the model


func _materials() -> void:
	if _skin==null:
		_skin = SiteModel.paint(Color("#5b646b"),Color.WHITE,0.).duplicate()
		_skin.set_shader_parameter("grime",.45)
	amber = Props.lit(Props.paint(LAMP,.4),LAMP,.3)


## A copy of one piece of the model, painted.
func _piece(pieces: Node, id: String, parent: Node3D, at := Vector3.ZERO) -> MeshInstance3D:
	var copy := MeshInstance3D.new()
	copy.name = id
	copy.mesh = (pieces.find_child(id,true,false) as MeshInstance3D).mesh
	for i in copy.mesh.get_surface_count():
		match String(copy.mesh.surface_get_material(i).resource_name):
			"BeaconAmber": copy.set_surface_override_material(i,amber)
			"BeaconStrip": copy.set_surface_override_material(i,Props.lit(Props.paint(Color("#fff1cd")),Color("#ffe9c0"),1.6))
			_: copy.set_surface_override_material(i,_skin)
	parent.add_child(copy)
	copy.position = at
	return copy


func _dress_mast(pieces: Node, mast: Node3D, length: float) -> void:
	_piece(pieces,"Base",mast)
	_piece(pieces,"Crown",mast,Vector3.UP*length)
	var count := maxi(1,roundi(length-.1))
	var part := pieces.find_child("Section",true,false) as MeshInstance3D
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = part.mesh
	many.instance_count = count
	var tall := (length-.1)/count
	for i in count: many.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3(1,tall,1)),Vector3.UP*(.1+i*tall)))
	var tower := MultiMeshInstance3D.new()
	tower.name = "Tower"
	tower.multimesh = many
	tower.material_override = _skin
	mast.add_child(tower)
	for side in [-1,1]: wheels.append(_piece(pieces,"Sheave",mast,Vector3(1.56,length+.24,side*ROPES)))
	for x in [1.56-SHEAVE,1.56+SHEAVE]:
		for side in [-1,1]: ropes.append(_piece(pieces,"Rope",mast,Vector3(x,length+.24,side*ROPES)))
	weight = _piece(pieces,"Weight",self,Vector3(1.56+SHEAVE,1,0))


func _dress_deck(pieces: Node) -> void:
	_piece(pieces,"Deck",deck)
	buttons[KEY_E] = _piece(pieces,"ButtonUp",deck,BUTTONS+Vector3.FORWARD*.11)
	buttons[KEY_Q] = _piece(pieces,"ButtonDown",deck,BUTTONS+Vector3.BACK*.11)
	for side in [-1,1]: beacons.append(_piece(pieces,"Beacon",deck,Vector3(1.15,.577,side*.7)))
	glow.light_color = Color("#ffc58a")
	glow.omni_range = 2.6
	glow.light_energy = .5
	glow.position = Vector3(.75,.95,0)
	deck.add_child(glow)


func _dress_bridge(pieces: Node, span: float) -> void:
	_piece(pieces,"Bridge",bridge).scale.x = span
	var posts := maxi(2,ceili(span/.7)+1)
	for side in [-1,1]:
		for i in posts: _piece(pieces,"Rail",bridge,Vector3((float(i)/(posts-1)-.5)*(span-.06),0,side*.415))
		for y in [.24,.455]: _piece(pieces,"Bar",bridge,Vector3(0,y,side*.415)).scale.x = span-.06


## The deck stands at `height` and moves with `speed`: ropes, wheels and the counterweight follow.
func run(height: float, speed: float) -> void:
	going = speed
	var wheel := crown+.24
	weight.position.y = clampf(reach-height+.70,.66,crown-.5)
	for i in ropes.size():
		var low: float = height+.90 if i<2 else weight.position.y+.38
		ropes[i].position.y = low
		ropes[i].scale.y = maxf(.05,wheel-low)
	for node in wheels: node.rotation.z = -height/SHEAVE


func _process(dt: float) -> void:
	if not visible: return
	clock += dt
	for code in buttons:
		var held := going>.05 if code==KEY_E else going<-.05
		buttons[code].position.x = move_toward(buttons[code].position.x,BUTTONS.x+(.006 if held else 0.),dt*.12)
	# The lamps flash while the deck moves and glow faintly at rest.
	amber.emission_energy_multiplier = lerpf(.6,5.,pow(.5+.5*sin(clock*9.),4.)) if absf(going)>.05 else .3


## Hidden, it has no collisions either and never catches the rocket on the way up.
func show_lift(on: bool) -> void:
	if visible==on:
		return
	visible = on
	# v21: the mask too. Layer 0 alone still lets the rocket (layer 1) hit the
	# hidden bridge: Jolt collides when either side's mask has the other's
	# layer. The Hopper's wide tanks touched it 3 m up -> on_ground -> _finish()
	# cut the hop autopilot in co-op (owner's bug, v0.0.20).
	for child in get_children():
		if child is StaticBody3D:
			child.collision_layer = 16 if on else 0
			child.collision_mask = 1 if on else 0
