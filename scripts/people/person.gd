extends Node3D
## One of the station people: a Chubz rig (scripts/chubz/chubz.gd) with its own
## proportions and suit colours, dressed in assets/models/people/<client>.glb
## (tools/build_people.py). Faces +Z, feet on y = 0, same size as a player at scale 1.
##     person.build(&"kettle"); person.mood = "JOY"; person.animate(dt) once per frame

const Chubz := preload("res://scripts/chubz/chubz.gd")
const Kit := preload("res://scripts/social/kit.gd")
const Props := preload("res://scripts/props.gd")
## frame: barrel scale. legs: foot height scale. head: face and dome over the barrel's
## scale. gear: how the thing in the right claw is held (tilt in degrees), none without.
## eyes: size and how far the lids are open.
const LOOKS := {
	&"kettle": {"suit":["9d4d38","cf9440","5d4a44"],"frame":Vector3(1.24,.95,1.20),"hoist":-.012,"splay":.12,"foot":Vector3(1.12,1.,1.1),"stance":.29,
		"aerial":.62,"gear":Vector3(-16,0,-8),"sway":.7,"eyes":[.95,.80]},
	&"dune": {"suit":["55506b","b98338","3a4257"],"frame":Vector3(.80,1.17,.80),"hoist":.13,"legs":1.75,"splay":-.12,"foot":Vector3(.84,1.,.88),"stance":.17,
		"head":Vector3(1.06,.90,1.06),"gear":Vector3.ZERO,"sway":1.15,"eyes":[.90,.52]},
	&"ridge": {"suit":["5b6b80","b98d42","39424f"],"frame":Vector3(.92,1.05,.92),"hoist":.05,"legs":1.3,"splay":-.06,"foot":Vector3(.92,1.,.95),"stance":.2,
		"sway":.9,"eyes":[1.12,1.]},
	&"polar": {"suit":["267577","ed681d","39282a"],"frame":Vector3(1.10,.96,1.10),"hoist":-.02,"splay":.22,"foot":Vector3(1.15,1.05,1.15),"stance":.27,"socket":Vector3(.63,.79,0),"hold":Vector3(.72,.66,.80),
		"gear":Vector3.ZERO,"sway":.35,"eyes":[.88,.62]},
	&"volcano": {"suit":["454b52","d3682e","33383e"],"frame":Vector3(1.20,1.06,1.10),"hoist":.03,"legs":1.15,"splay":.16,"foot":Vector3(1.25,1.,1.2),"stance":.30,
		"socket":Vector3(.655,.80,0),"gear":Vector3(4,0,6),"sway":.3,"eyes":[.92,.78]},
	&"halfway": {"suit":["4a5a6d","b9762f","2e3946"],"frame":Vector3(.94,1.08,.92),"hoist":.05,"legs":1.25,"splay":-.04,"foot":Vector3(.95,1.,.96),"stance":.2,
		"aerial":.8,"hold":Vector3(.50,.80,.74),"gear":Vector3(-20,-16,0),"sway":.2,"eyes":[.92,.60]},
}

static var _paints := {}

var client: StringName
var suit: Chubz
var mood := "IDLE"
var look := Vector2.ZERO      # where the eyes go: x right, y up, -1..1
var walk := 0.0               # metres per second, drives the legs (own units, scale 1)
var seated := false
var wind := 0.35
var gear: Node3D              # what the right claw holds
var chatter := 0.0            # seconds of talking left
var waving := 0.0             # seconds of waving left
var cheering := 0.0
var reach: Variant = null     # point for the left claw in this node's frame, or null
var _skins: Array = []        # every mesh put on the rig
var _cloth: Array = []        # the ones that sway
var _swing := Vector2.ZERO
var _swing_speed := Vector2.ZERO
var _last := Vector3.INF
var _speed := Vector3.ZERO
var _tilt := Basis()
var _legs := 1.0


func build(id: StringName) -> Node3D:
	client = id
	name = String(Career.CLIENTS[id].name)
	var row: Dictionary = LOOKS[id]
	suit = Chubz.new()
	add_child(suit)
	suit.frame = row.frame
	suit.hoist = row.hoist
	suit.splay = row.splay
	suit.socket = row.get("socket",Chubz.SHOULDER)
	suit.accent = Color("ffd9a0")
	_legs = row.get("legs",1.)
	suit.stance = Vector3(row.stance,Chubz.ANKLE.y*_legs,0)
	for foot in suit.feet: foot.scale = Vector3(row.foot.x,_legs*row.foot.y,row.foot.z)
	suit.stance.y *= row.foot.y
	var head: Vector3 = row.get("head",Vector3.ONE)
	suit.face.scale = head
	var glass: MeshInstance3D = suit.torso.get_node("Glass")
	glass.transform = Transform3D(Basis.from_scale(head),Vector3(0,Chubz.NECK.y*(1.-head.y),0))
	for m in suit.aerials:
		if row.has("aerial"): m.scale = Vector3.ONE*row.aerial
		else: m.visible = id==&"ridge"
	if id==&"ridge": glass.hide()
	if id==&"polar": glass.set_surface_override_material(0,_paint("Frost"))
	for mesh in suit.body_meshes+suit.limb_meshes:
		for i in mesh.mesh.get_surface_count():
			if String(mesh.mesh.surface_get_material(i).resource_name).begins_with("chubz"): mesh.set_surface_override_material(i,_suit(id,row.suit))
	_dress(row)
	animate(0.)
	return self


func _dress(row: Dictionary) -> void:
	var model: Node3D = load("res://assets/models/people/%s.glb" % client).instantiate()
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		var id := String(mesh.name)
		var side := int(id.ends_with("_R"))
		var home: Node3D = suit.torso
		var at := Vector3.ZERO
		match id.get_slice("_",0):
			"Head": at = Chubz.NECK        # on the dome: the face moves under it
			"Shoulder": home = suit.arms[side]
			"Fore": home = suit.hands[side].get_meta("fore")
			"Hand":
				gear = Node3D.new()
				gear.name = "Gear"
				suit.hands[side].add_child(gear)
				gear.position = Vector3(0,-.135,-.03)
				_tilt = Basis.from_euler(row.gear*PI/180.)
				home = gear
		Chubz._take(mesh,home)
		mesh.position = at
		for i in mesh.mesh.get_surface_count():
			mesh.set_surface_override_material(i,_paint(String(mesh.mesh.surface_get_material(i).resource_name)))
		_skins.append(mesh)
		if id=="Cloth": _cloth.append(mesh)
		(suit.body_meshes if home==suit.torso else suit.limb_meshes).append(mesh)
	model.free()
	if client==&"polar":
		var lamp := Props.lamp(gear,Vector3(0,-.33,0),Color("ffb968"),4.5,1.3)
		lamp.shadow_enabled = false
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 60
		lamp.distance_fade_length = 20


static func _paint(key: String) -> Material:
	if _paints.has(key): return _paints[key]
	var m: Material
	match key:
		"Lens","LensAmber":
			m = ShaderMaterial.new()
			m.shader = preload("res://scripts/people/lens.gdshader")
			if key=="LensAmber": m.set_shader_parameter("tint",Color("ffb13c5c"))
		"Flame": m = Props.lit(Props.paint(Color("ffb45a")),Color("ffa03c"),3.5)
		_:
			m = ShaderMaterial.new()
			m.shader = preload("res://scripts/people/frost.gdshader") if key=="Frost" else preload("res://scripts/people/cloth.gdshader")
			m.set_shader_parameter("grain",StationSite.grain())
	_paints[key] = m
	return m


static func _suit(id: StringName, colours: Array) -> ShaderMaterial:
	if not _paints.has(id):
		var m := ShaderMaterial.new()
		m.shader = preload("res://scripts/people/suit.gdshader")
		var baked: ORMMaterial3D = load("res://assets/textures/chubz/chubz.tres")
		m.set_shader_parameter("color",baked.albedo_texture)
		m.set_shader_parameter("orm",baked.orm_texture)
		m.set_shader_parameter("bump",baked.normal_texture)
		for i in 3: m.set_shader_parameter(["main","trim","keel"][i],Color(String(colours[i])))
		_paints[id] = m
	return _paints[id]


## Everything drawn on this figure, for layers and render distances.
func meshes() -> Array:
	return suit.body_meshes+suit.limb_meshes


func triangles() -> int:
	var sum := 0
	for m in _skins:
		for i in m.mesh.get_surface_count(): sum += m.mesh.surface_get_array_index_len(i)/3
	return sum


## Top of the figure, metres at scale 1.
func height() -> float:
	return 1.75*suit.frame.y+suit.hoist


func talk(seconds: float) -> void:
	chatter = maxf(chatter,seconds)


func wave(seconds := 2.4) -> void:
	waving = seconds


func cheer(seconds := 3.0) -> void:
	cheering = seconds
	mood = "JOY"


func animate(dt: float) -> void:
	chatter = maxf(0,chatter-dt)
	waving = maxf(0,waving-dt)
	cheering = maxf(0,cheering-dt)
	suit.seated = seated
	suit.mood = mood
	suit.gaze = look
	suit.equipped = gear!=null and not seated
	if gear: gear.visible = not seated
	suit.stride = move_toward(suit.stride,clampf(walk/2.2,0,1),dt*4.)
	suit.phase = fmod(suit.phase+dt*(5.+walk*1.6)*float(suit.stride>0),TAU)
	suit.targets[0] = _left(suit.clock+dt)
	suit.targets[1] = LOOKS[client].get("hold") if not seated else null
	suit.animate(dt)
	if cheering>0: suit.torso.position.y += .05*absf(sin(suit.clock*9.))
	if chatter>0:                 # the mouth of the mood, moving
		var lips: Vector4 = suit._face.lips
		var say := absf(sin(suit.clock*11.3))*.6+absf(sin(suit.clock*7.1+1.))*.4
		lips.y = maxf(lips.y*.4,.006+.030*say)
		lips.x *= .86+.2*say
		suit.face.set_instance_shader_parameter("lips",lips)
	if client == &"polar" and mood == "IDLE" and chatter <= 0.0:
		suit.face.set_instance_shader_parameter("brow",Vector4(-.28,.8,1.,0.))
		suit.face.set_instance_shader_parameter("lips",Vector4(.031,0.,-.12,0.))
	# Grown-ups: hardly any blush, and lids of their own.
	var eye: Vector4 = suit.face.get_instance_shader_parameter("eye")
	eye.y *= LOOKS[client].eyes[0]
	eye.w *= lerpf(LOOKS[client].eyes[1],1.,clampf(eye.z,0,1))
	suit.face.set_instance_shader_parameter("eye",eye)
	var extra: Vector4 = suit._face.extra
	extra.x *= .28
	suit.face.set_instance_shader_parameter("extra",extra)
	if gear: gear.basis = suit.hands[1].basis.orthonormalized().inverse()*_tilt
	_blow(dt)


## The left claw waves, cheers or points; the right one is busy with the gear.
func _left(t: float) -> Variant:
	var up := Vector3(-suit.socket.x*suit.frame.x,suit.socket.y*suit.frame.y+suit.hoist,0)
	if cheering>0: return up+Vector3(-.28,.62+.14*sin(t*9.),.1)
	if waving>0: return up+Vector3(-.36+.20*sin(t*8.),.60,.16)
	return reach


## Hems trail behind a step or a turn and flutter a little in the wind.
func _blow(dt: float) -> void:
	if dt>0. and is_inside_tree():
		var here := global_position
		var pull := Vector3.ZERO
		if _last!=Vector3.INF and here.distance_to(_last)<1.:
			var speed := (here-_last)/dt
			pull = global_basis.orthonormalized().transposed()*(speed*.9+(speed-_speed)*.4)
			_speed = speed
		_last = here
		var goal := Vector2(-pull.x,-pull.z).limit_length(1.6)*.075
		var h := minf(dt,.03)
		_swing_speed += ((goal-_swing)*70.-_swing_speed*6.)*h
		_swing = (_swing+_swing_speed*h).limit_length(.16)
	var sway: float = LOOKS[client].sway
	for m in _cloth: m.set_instance_shader_parameter("push",Vector4(_swing.x,_swing.y,sway*(.4+wind)*float(not seated),fmod(suit.clock,600.)))
