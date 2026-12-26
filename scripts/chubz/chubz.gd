extends Node3D
## One Chubz: model, telescopic arms, walk, gestures and face. The walking
## player, the crew portraits, seat mates and the menu all drive this node:
## set the fields below, then call animate(dt) once per frame.
## Faces +Z, feet on y = 0. Model and textures: tools/build_chubz.py.

const MODEL := preload("res://assets/models/chubz.glb")
const Kit := preload("res://scripts/social/kit.gd")
const Moves := preload("res://scripts/chubz/moves.gd")
const SHOULDER := Vector3(.545,.775,0)
const NECK := Vector3(0,.975,0)
const TIP := .205             # wrist to fingertips
const NEAR := .315            # shoulder to wrist with the arm retracted
const ANKLE := Vector3(.225,.15,0)
const SUIT_LIGHT := Color("#b8ff5a")

# eye: open, size, happy arc, lid. look: gaze x, gaze y, squint, white.
# brow: height, tilt, weight, wink. lips: half width, open, curve, wobble.
# extra: blush, teeth, tears, heat. more: star, dizzy, sweat, clock.
# body: head roll, lift, bounce, tempo, shake. arms: raise, curl. level: scope.
const MOODS := {
	"IDLE": {"lips":[.034,0,.35,0]},
	"LAUGH": {"eye":[1,1,0,1],"look":[0,0,1,0],"lips":[.060,.044,1,0],"extra":[1,.5,0,.12],"body":[.05,.03,.045,20,0],"arms":[.1,.3],"level":.95},
	"SAD": {"eye":[.92,1.16,0,.72],"look":[0,-.5,0,0],"brow":[.25,-.95,.95,0],"lips":[.036,0,-1.25,.35],"extra":[.55,0,1,-.12],"body":[-.12,-.035,.006,2,0],"arms":[-.12,.1],"level":.06},
	"JOY": {"eye":[1,1.06,1,1],"lips":[.056,.034,1,0],"extra":[1.1,.45,0,0],"body":[.07,.03,.05,12,0],"arms":[.35,0],"level":.85},
	"ANGRY": {"eye":[1,1.08,0,.40],"brow":[-.75,.95,1.2,0],"lips":[.046,.016,-.35,0],"extra":[.3,1,0,.95],"body":[0,-.01,.004,30,.011],"arms":[.05,1],"level":1,"alarm":1},
	"AWE": {"eye":[1,1.42,0,1.3],"look":[0,.35,0,0],"brow":[1.2,-.15,.7,0],"lips":[.022,.026,0,0],"more":[.85,0,0,0],"body":[.09,.035,.008,2,0],"level":.6},
	"ORBIT": {"eye":[1,1.36,0,1.3],"lips":[.050,.030,1,0],"extra":[1.1,0,0,0],"more":[1,0,0,0],"body":[-.12,.05,.02,3,0],"arms":[.25,0],"level":.8},
	"RELIEF": {"eye":[1,1,1,1],"lips":[.040,0,1.1,0],"extra":[1.1,0,0,0],"body":[-.05,.0,.010,2.2,0],"level":.3},
	"EXCITED": {"eye":[1,1.22,0,1.2],"brow":[.8,0,.55,0],"lips":[.050,.030,1,0],"extra":[1,.45,0,0],"body":[-.05,.02,.018,9,0],"arms":[.22,0],"level":.75},
	"NERVOUS": {"eye":[1,.92,0,1.2],"look":[0,0,0,.62],"brow":[.6,-.65,.8,0],"lips":[.046,0,-.1,1.7],"extra":[.35,0,0,-.4],"more":[0,0,1,0],"body":[.06,-.015,.004,14,.003],"arms":[.12,.6],"level":.55},
	"SCARED": {"eye":[1,1.18,0,1.3],"look":[0,0,0,1],"brow":[1.25,-.6,.9,0],"lips":[.036,.034,-.35,.7],"extra":[.2,0,0,-.62],"more":[0,0,1,0],"body":[-.02,-.01,.0,30,.009],"arms":[.45,.2],"level":1,"alarm":.6},
	"HIGH_G": {"eye":[1,1,0,1],"look":[0,0,1,0],"brow":[-.6,.7,.9,0],"lips":[.058,.013,-.4,0],"extra":[.8,1,0,.55],"body":[0,-.045,.0,26,.006],"arms":[-.1,.8],"level":.9,"squash":.90},
	"ZERO_G": {"eye":[1,1.14,0,1.2],"lips":[.044,.022,1,0],"extra":[1,0,0,0],"body":[.16,.07,.022,1.5,0],"arms":[.5,-.1],"level":.45},
	"NO_FUEL": {"eye":[1,1.05,0,.12],"look":[.5,-.15,0,0],"brow":[-.35,-.1,1,0],"lips":[.030,0,-.7,0],"extra":[.5,0,0,0],"more":[0,0,.8,0],"body":[-.14,-.02,.004,2,0],"level":.05,"alarm":.5},
	"CRASH": {"eye":[1,1,0,1],"look":[0,0,0,0],"lips":[.044,.018,-.3,1.4],"extra":[.4,0,0,-.35],"more":[0,1,0,0],"body":[.24,-.02,.012,5,0],"arms":[-.15,0],"level":.15,"alarm":1},
}
const FACE_KEYS := ["eye","look","brow","lips","extra","more"]
const NEUTRAL := {"eye":Vector4(1,1,0,1.2),"look":Vector4.ZERO,"brow":Vector4.ZERO,"lips":Vector4(.034,0,.2,0),"extra":Vector4(.85,0,0,0),"more":Vector4.ZERO}
const WALK_MOODS := ["IDLE","LAUGH","SAD","JOY","ANGRY"]

static var _materials := {}
static var _targets := {}

var mood := "IDLE"
var action := 0               # gesture id (Kit.MOVES, 12-13 tools, Kit.DANCE)
var played := 99.0
var equipped := false         # an item in the right claw
var aiming := false           # and it is held out in front (extinguisher)
var seated := false
var phase := 0.0
var stride := 0.0             # 0 standing .. 1 walking
var swimming := false
var skiing := false           # skis on: the feet slide, they do not step
var crouch := 0.0             # 0..1 with speed
var airborne := false
var lean := 0.0
var targets: Array = [null,null]     # fingertip points in this node's frame, or null
var partner_hand: Variant = null     # high five: fingertip point in this frame
var hand_up := 0.0            # crew vote, 0..1
var gaze := Vector2.ZERO
# Proportions. The players keep these; scripts/people/person.gd sets its own.
var frame := Vector3.ONE      # the barrel with everything on it
var hoist := 0.0              # longer legs lift the barrel
var socket := SHOULDER        # arm joint on the barrel
var stance := ANKLE
var splay := 0.0              # how far the arms hang from the sides
var accent := SUIT_LIGHT:
	set(value):
		if accent!=value:
			accent = value
			for m in lamps: m.set_instance_shader_parameter("accent",value)

var torso := Node3D.new()
var head: Node3D
var face: MeshInstance3D
var dial: Node3D
var aerials: Array = []
var arms: Array = []          # shoulders
var hands: Array = []         # wrists; fingertips at local (0,-TIP,0)
var booms: Array = []         # telescopes, visible when an arm is out
var clamps: Array = []
var feet: Array = []
var fingers: Array = []       # per hand: [[knuckle, joint] x 4], the last is the thumb
var body_meshes: Array = []
var limb_meshes: Array = []
var lamps: Array = []
var clock := 0.0

var _face := {}
var _body := [0.,0.,0.,1.,0.]
var _arm := [0.,0.]
var _level := .25
var _alarm := 0.0
var _squash := 1.0
var _kick := 0.0              # landing squash, springs back
var _kick_speed := 0.0
var _bounce := 0.0
var _blink := 2.0
var _shut := 0.0
var _dart := Vector2.ZERO
var _dart_at := 0.0
var _grip := [[.25,.15,0.],[.25,.15,0.]]
var _out := [0.,0.]
var _sway := Vector3.ZERO
var _sway_speed := Vector3.ZERO
var _last := Vector3.INF
var _speed := Vector3.ZERO
var _was_airborne := false


func _init() -> void:
	name = "Chubz"
	add_child(torso)
	torso.name = "Torso"
	var model := MODEL.instantiate()
	for key in FACE_KEYS: _face[key] = NEUTRAL[key]
	var nodes := {}
	for node in model.get_children(): nodes[String(node.name)] = node
	for id in ["Body","Glass","Dial","Aerial_L","Aerial_R"]:
		_take(nodes[id],torso)
		body_meshes.append(nodes[id])
	head = Node3D.new()
	head.position = NECK
	torso.add_child(head)
	face = nodes.Head
	_take(face,head)
	face.position = Vector3.ZERO
	body_meshes.append(face)
	dial = nodes.Dial
	aerials = [nodes.Aerial_L,nodes.Aerial_R]
	for i in 2:
		var tag := "_L" if i==0 else "_R"
		var hand := Node3D.new()
		hand.name = "Hand"+tag
		add_child(hand)
		hands.append(hand)
		var fore: Node3D = nodes["Fore"+tag]
		for id in ["Shoulder","Boom","Clamp","Foot","Fore"]:
			_take(nodes[id+tag],self)
			limb_meshes.append(nodes[id+tag])
		_take(nodes["Palm"+tag],hand)
		nodes["Palm"+tag].position = Vector3.ZERO
		limb_meshes.append(nodes["Palm"+tag])
		arms.append(nodes["Shoulder"+tag])
		booms.append(nodes["Boom"+tag])
		clamps.append(nodes["Clamp"+tag])
		feet.append(nodes["Foot"+tag])
		hand.set_meta("fore",fore)
		var row := []
		for k in 4:
			var a: Node3D = nodes["FingerA%d%s" % [k,tag]]
			var b: Node3D = nodes["FingerB%d%s" % [k,tag]]
			_take(a,hand)
			_take(b,a)
			var side := i*2-1
			a.position = Vector3((k-1)*.048,-.09,0) if k<3 else Vector3(-side*.060,-.040,-.022)
			b.position = Vector3(0,-.066,0)
			if k==3: a.scale = Vector3(1.15,1.0,1.15)
			row.append([a,b])
			limb_meshes.append_array([a,b])
		fingers.append(row)
	model.free()
	for mesh in body_meshes+limb_meshes: _dress(mesh)
	for i in 2: _place(i,_rest(i,0,.62))
	_pose_fingers()
	_push_face()


static func _take(node: Node, parent: Node) -> void:
	node.owner = null
	if node.get_parent(): node.get_parent().remove_child(node)
	parent.add_child(node)


static func _material(id: String) -> Material:
	if not _materials.has(id):
		var m := ShaderMaterial.new()
		m.shader = load("res://scripts/chubz/"+{"Skin":"face","Glass":"glass","Screen":"screen"}.get(id,"lamp")+".gdshader")
		if id=="Glow": m.set_shader_parameter("own",0.0)
		if id=="Glass": m.render_priority = 1
		_materials[id] = m
	return _materials[id]


func _dress(mesh: MeshInstance3D) -> void:
	for i in mesh.mesh.get_surface_count():
		var id := String(mesh.mesh.surface_get_material(i).resource_name)
		if id in ["Skin","Glass","Screen","Glow","Lamp"]:
			mesh.set_surface_override_material(i,_material(id))
			if id in ["Screen","Glow","Lamp"] and mesh not in lamps: lamps.append(mesh)
	if mesh.name=="Glass": mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Render layers: `body` for what the wearer must not see from inside.
func set_layers(body: int, limbs: int) -> void:
	for m in body_meshes: m.layers = body
	for m in limb_meshes: m.layers = limbs


static func _target(id: String) -> Dictionary:
	if not _targets.has(id):
		var row: Dictionary = MOODS.get(id,MOODS.IDLE)
		var t := {}
		for key in FACE_KEYS:
			var v: Vector4 = NEUTRAL[key]
			if row.has(key): v = Vector4(row[key][0],row[key][1],row[key][2],row[key][3])
			t[key] = v
		t.body = row.get("body",[0.,0.,.008,2.2,0.])
		t.arms = row.get("arms",[0.,0.])
		t.level = row.get("level",.25)
		t.alarm = row.get("alarm",0.)
		t.squash = row.get("squash",1.)
		_targets[id] = t
	return _targets[id]


func perform(id: int, from := 0.0) -> void:
	action = id
	played = from


func animate(dt: float) -> void:
	clock += dt
	if action and played>=Kit.length(action): action = 0
	var dance := {}
	if action==Kit.DANCE: dance = Moves.dance(played)
	var w := 1.0-exp(-12.0*dt)
	var blend := Kit.weight(played,action) if action else 0.0
	_emote(dt,w,dance,blend)
	_inertia(dt)
	# Torso: breathing, mood bounce, walk, landing squash.
	var tempo := clock*float(_body[3])
	var hop := absf(sin(phase))*stride*.06*float(not skiing)
	_bounce = hop+float(_body[2])*(absf(sin(tempo)) if _body[2]>.02 else sin(tempo))
	var twist := sin(phase)*stride*.10
	var roll := sin(phase)*stride*.075+lean
	var shake: float = float(_body[4])*sin(clock*61.0)
	var squeeze := (_squash+_kick+.006*sin(clock*2.4))*(1.0-.035*stride*absf(cos(phase)))
	var move := Vector3(shake,_bounce,0)
	var pitch := .10*stride+.20*crouch
	move.y -= .075*crouch
	if not dance.is_empty():
		move += dance.shift*blend
		roll += dance.roll*blend
		twist += dance.twist*blend
		squeeze *= lerpf(1.0,dance.squash,blend)
	torso.position = move+Vector3(0,hoist,0)
	torso.basis = Basis.from_euler(Vector3(pitch,twist,roll)).scaled_local(Vector3(1.0/sqrt(squeeze),squeeze,1.0/sqrt(squeeze))*frame)
	head.position = NECK+Vector3(0,float(_body[1])*.55,0)+Vector3(-_sway.x,-absf(_sway.y)*.4,-_sway.z)*.35
	head.basis = Basis.from_euler(Vector3(_sway.z*1.1-gaze.y*.12+float(_body[1])*-.9,gaze.x*.42+sin(clock*.9)*.03,
		-_sway.x*1.1+float(_body[0])+sin(clock*1.7)*.02))
	for i in 2:
		var side := i*2-1
		aerials[i].rotation = Vector3(_sway.z*2.2+.02*sin(clock*3.1+i),0,-side*.06-_sway.x*2.2+.02*sin(clock*2.6+i*2))
	dial.rotation.z = -(clock*(.25+1.6*_level)+played*2.0*float(action>0 and action<12))
	_walk(dance,blend)
	for i in 2: _arm_pose(i,dt,w,dance,blend)
	_pose_fingers()
	_push_face()


## Head jelly and aerials react to acceleration of this node.
func _inertia(dt: float) -> void:
	if dt<=0.0 or not is_inside_tree(): return
	var here := global_position
	var local := Vector3.ZERO
	if _last!=Vector3.INF:
		var speed := (here-_last)/dt
		# A floating-origin shift or a respawn is not a push.
		if (here-_last).length()<2.0 and speed.length()<40.0:
			local = global_basis.orthonormalized().transposed()*(speed-_speed)
			_speed = speed
	_last = here
	local = local.limit_length(6.0)
	_sway_speed += local*.05
	var left := minf(dt,.05)
	while left>0.0:
		var h := minf(left,.012)
		_sway_speed += (-_sway*190.0-_sway_speed*9.0)*h
		_sway += _sway_speed*h
		_kick_speed += (-_kick*260.0-_kick_speed*15.0)*h
		_kick += _kick_speed*h
		left -= h
	_sway = _sway.limit_length(.22)
	if _was_airborne and not airborne: _kick_speed -= 1.5
	_was_airborne = airborne


func _emote(dt: float, w: float, dance: Dictionary, blend: float) -> void:
	var goal := _target("JOY" if not dance.is_empty() and blend>.5 and fmod(played,3.7)<2.4 else ("EXCITED" if not dance.is_empty() else mood))
	for key in FACE_KEYS: _face[key] = _face[key].lerp(goal[key],w)
	for i in 5: _body[i] = lerpf(_body[i],goal.body[i],w) if i!=3 else float(goal.body[3])
	for i in 2: _arm[i] = lerpf(_arm[i],goal.arms[i],w)
	_level = lerpf(_level,goal.level,w)
	_alarm = lerpf(_alarm,goal.alarm,w)
	_squash = lerpf(_squash,goal.squash,w)
	_blink -= dt
	if _blink<0.0:
		_blink = randf_range(1.6,4.6) if randf()>.22 else .28
		_shut = 1.0
	_shut = move_toward(_shut,0.0,dt*6.5)
	_dart_at -= dt
	if _dart_at<0.0:
		_dart_at = randf_range(.25,.7) if mood in ["NERVOUS","SCARED"] else randf_range(.9,3.0)
		var wide := 1.0 if mood in ["NERVOUS","SCARED"] else .45
		_dart = Vector2(randf_range(-wide,wide),randf_range(-.35,.35)*wide) if randf()>.35 else Vector2.ZERO


func _push_face() -> void:
	var eye: Vector4 = _face.eye
	var look: Vector4 = _face.look
	var more: Vector4 = _face.more
	var lips: Vector4 = _face.lips
	# A blink is a quick close and a slower reopen.
	eye.x *= 1.0-(sin(PI*_shut) if _shut>0.0 else 0.0)*.97
	look.x += _dart.x+gaze.x
	look.y += _dart.y+gaze.y
	more.w = fmod(clock,600.0)
	if mood=="LAUGH": lips.y *= .72+.38*absf(sin(clock*10.0))
	elif mood=="SCARED" or mood=="CRASH": lips.y *= .9+.16*sin(clock*17.0)
	face.set_instance_shader_parameter("eye",eye)
	face.set_instance_shader_parameter("look",look)
	face.set_instance_shader_parameter("brow",_face.brow)
	face.set_instance_shader_parameter("lips",lips)
	face.set_instance_shader_parameter("extra",_face.extra)
	face.set_instance_shader_parameter("more",more)
	var pulse := Vector4(_level,more.w,_alarm,0)
	for m in lamps: m.set_instance_shader_parameter("pulse",pulse)


func _walk(dance: Dictionary, blend: float) -> void:
	for i in 2:
		var side := i*2-1
		var foot: Node3D = feet[i]
		var at := Vector3(side*stance.x,stance.y,0)
		var turn := Vector3.ZERO
		if seated:
			at += Vector3(0,.05,.30)
			turn.x = -.75+.05*sin(clock*2.1+i)
		elif swimming:
			at += Vector3(0,.02,.12*sin(phase*1.6+i*PI))
			turn.x = .5*sin(phase*1.6+i*PI)+.4
		elif skiing:
			at += Vector3(-side*.03,0,.17*side*sin(phase)*stride)
		elif airborne:
			at += Vector3(0,-.035,.03*side)
			turn = Vector3(.32+.10*side,0,side*.06)
		else:
			var s := side*sin(phase)*stride
			at += Vector3(0,.12*maxf(0,side*cos(phase))*stride,.15*s)
			turn.x = -.36*s
		if not dance.is_empty():
			at = at.lerp(Vector3(side*stance.x,stance.y,0)+dance.feet[i],blend)
			turn = turn.lerp(dance.toes[i],blend)
		foot.position = at
		foot.rotation = turn


func _rest(i: int, swing: float, splay: float) -> Transform3D:
	var side := i*2-1
	var b := Basis.from_euler(Vector3(swing,0,side*splay))
	return Transform3D(b,Vector3(side*socket.x,socket.y,0)*frame-b.y*NEAR)


func _arm_pose(i: int, dt: float, w: float, dance: Dictionary, blend: float) -> void:
	var side := i*2-1
	var grip := [.28+.7*float(_arm[1]),.18,0.]
	var target: Variant = targets[i]
	_out[i] = move_toward(_out[i],float(target!=null),dt*(7.0 if target!=null else 5.0))
	var swing := .62*side*sin(phase)*stride+.05*sin(clock*1.7+i)
	var hang := .62+splay+.05*sin(clock*2.1)+float(_arm[0])
	if swimming: swing = 1.0+.8*side*sin(phase*1.2)
	elif airborne: hang += .75
	var pose := _rest(i,-swing if not swimming else -absf(swing),hang)
	pose.origin.y += torso.position.y
	if i==1 and equipped:
		pose = _rest(i,-1.32,.05)
		if aiming: pose.origin += Vector3(-.12,.30,.30)
		grip = [.95,0.,.1]
	if action:
		var move: Dictionary = dance.arms[i] if not dance.is_empty() else Moves.gesture(action,played,side)
		if not move.is_empty():
			var goal: Transform3D = move.pose
			if action==11 and i==1 and partner_hand!=null:
				var dir: Vector3 = ((partner_hand as Vector3)-SHOULDER)
				goal.origin = SHOULDER+dir.limit_length(1.5)-Vector3(0,TIP*.75,.04)
			pose = Transform3D(pose.basis.orthonormalized().slerp(goal.basis,blend),pose.origin.lerp(goal.origin,blend))
			for k in 3: grip[k] = lerpf(grip[k],move.grip[k],blend)
	if hand_up>.001 and i==1:
		var up := Moves.vote(clock)
		var h := smoothstep(0.0,1.0,hand_up)
		pose = Transform3D(pose.basis.orthonormalized().slerp(up.basis,h),pose.origin.lerp(up.origin,h))
		grip = [lerpf(grip[0],0.,h),lerpf(grip[1],.9,h),lerpf(grip[2],.6,h)]
	if _out[i]>0.0:
		var last: Vector3 = target if target!=null else hands[i].get_meta("tip",pose.origin)
		hands[i].set_meta("tip",last)
		var from := torso.transform*Vector3(side*socket.x,socket.y,0)
		var axis := (from-last).normalized()
		if axis.is_zero_approx(): axis = Vector3.UP
		# Palms face each other around whatever is carried.
		var b := aim(-axis,Vector3(-side,-.35,0)).orthonormalized()
		var hold := Transform3D(b,last+axis*TIP)
		var e: float = _out[i]
		e = 1.0 if e>=1.0 else 1.0+2.2*pow(e-1.0,3.0)+1.2*pow(e-1.0,2.0)
		pose = Transform3D(pose.basis.orthonormalized().slerp(b,clampf(e,0,1)),pose.origin.lerp(hold.origin,e))
		grip = [lerpf(grip[0],.34,e),lerpf(grip[1],.5,e),lerpf(grip[2],.35,e)]
	for k in 3: _grip[i][k] = lerpf(_grip[i][k],grip[k],minf(1.0,w*1.6))
	_place(i,pose)


## Basis of a claw whose fingers point along f with the palm facing n.
static func aim(f: Vector3, n: Vector3) -> Basis:
	var y := -f.normalized()
	var z := -(n-y*n.dot(y))
	if z.length_squared()<1e-5: z = Vector3.BACK-y*y.z if absf(y.z)<.9 else Vector3.RIGHT
	z = z.normalized()
	return Basis(y.cross(z),y,z)


static func _along(y: Vector3) -> Basis:
	var z := Vector3.BACK-y*y.z
	if z.length_squared()<.02: z = Vector3.UP-y*y.y
	z = z.normalized()
	return Basis(y.cross(z),y,z)


## Shoulder, telescope and cuff follow the wrist.
func _place(i: int, wrist: Transform3D) -> void:
	var side := i*2-1
	var from := torso.transform*Vector3(side*socket.x,socket.y,0)
	var link := from-wrist.origin
	var length := link.length()
	var axis := link/length if length>.02 else Vector3.UP
	var b := _along(axis)
	hands[i].transform = wrist
	arms[i].transform = Transform3D(b,from)
	var fore: Node3D = hands[i].get_meta("fore")
	fore.transform = Transform3D(b,wrist.origin)
	var span := length-.10-.17
	var boom: Node3D = booms[i]
	boom.visible = span>.07
	clamps[i].visible = boom.visible
	if boom.visible:
		boom.transform = Transform3D(Basis(b.x,b.y*span,b.z),from-axis*.10)
		clamps[i].transform = Transform3D(b,from-axis*(.10+span*.36))


func _pose_fingers() -> void:
	for i in 2:
		var side := i*2-1
		var curl: float = _grip[i][0]
		var spread: float = _grip[i][1]
		var thumb: float = _grip[i][2]
		for k in 3:
			fingers[i][k][0].basis = Basis.from_euler(Vector3(.12+curl*1.35,0,(k-1)*spread*.42))
			fingers[i][k][1].basis = Basis(Vector3.RIGHT,.16+curl*1.5)
		var t: Node3D = fingers[i][3][0]
		t.basis = (Basis(Vector3.BACK,-side*(.72+.95*thumb+.25*spread))*Basis(Vector3.RIGHT,curl*.9*(1.0-thumb))).scaled_local(Vector3(1.15,1.0+.25*thumb,1.15))
		fingers[i][3][1].basis = Basis(Vector3.RIGHT,(.2+curl*.8)*(1.0-thumb))
