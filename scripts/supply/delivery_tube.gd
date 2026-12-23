extends Node3D
## The pneumatic delivery tube over the drop zone: rattle in the pipe, petals, the part on
## its telescope or a small one spat out, the sprung platform. The host's tube moves the
## part's body; a guest's tube plays the same clock and the body follows the snapshots.
## Everything is a function of `t`, so a late or paused tube is always in a valid pose.

signal released(id: String)          # host: give the part a body now
signal landed(id: String)
signal finished(id: String)

const Props = preload("res://scripts/props.gd")
const Kit = preload("res://scripts/fx/fx_kit.gd")
const Synth = preload("res://scripts/sound/synth.gd")
const HATCH := 11.8                  # petal hinges (tools/build_supply.py)
const PLATE := .3                    # top of the platform
const PARK := 19.2                   # telescope at rest, above the window
const TOP := 19.6                    # underside of a part when it starts down
const PETALS := 8
const MASTS := 5
const RINGS := 9
const TEAL := Color("#2fc4b4")
const AMBER := Color("#ffa32e")
## Marks on the clock, seconds.
const HEAVY := {"spawn": .5, "open": .7, "opened": 1.0, "land": 2.6, "lift": 2.74, "lifted": 3.3, "close": 3.08, "closed": 3.45, "end": 3.5}
const LIGHT := {"spawn": .42, "open": .36, "opened": .5, "land": .56, "lift": 9., "lifted": 10., "close": .86, "closed": 1.12, "end": 1.95}
const SPIT := 14.0                   # m/s a small part leaves with
const SMALL_OPEN := .5               # the petals do not bother to open fully for a lamp

static var _samples := {}

var hall: HallSession
var id := ""                         # part on its way, "" when idle
var t := 0.0
var hold := false                    # somebody stands under the hatch
var waiting := false                 # the next order waits for a clear platform
var small := false
var marks := HEAVY
var body: RigidBody3D
var half := 1.0                      # half height of the part, world metres
var heavy := 0.0                     # 0..1, how hard it lands
var rate := 1.0
var dip := 0.0                       # platform spring
var dip_speed := 0.0
var clinked := false
var model := SiteModel.new()
var pipe: Node3D
var plate: Node3D
var pad: Node3D
var petals: Array[Node3D] = []
var masts: Array[Node3D] = []
var beacon: StandardMaterial3D
var strips: StandardMaterial3D
var rings: Array[StandardMaterial3D] = []
var glow: OmniLight3D
var dust: GPUParticles3D
var steam: GPUParticles3D
var voices := {}


func _ready() -> void:
	add_child(model.build("supply_tube",Color("#5b646b")))
	pipe = model.find_child("Pipe",true,false)
	plate = model.find_child("Plate",true,false)
	pad = model.find_child("Pad",true,false)
	for i in PETALS: petals.append(model.find_child("Petal%d" % i,true,false))
	for i in MASTS: masts.append(model.find_child("Mast%d" % i,true,false))
	# The kit's paint lays floor dust on everything near its own origin; these hang in the air.
	var clean: ShaderMaterial = SiteModel.paint(Color("#5b646b"),Color.WHITE,0.).duplicate()
	clean.set_shader_parameter("dust_height",-50.)
	for node in petals+masts+[pad,plate]:
		for i in node.mesh.get_surface_count():
			if node.mesh.surface_get_material(i).resource_name=="Paint": node.set_surface_override_material(i,clean)
	var ramp := CollisionShape3D.new()
	ramp.shape = ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for i in 32:
		var out := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/32)
		points.append(out*4.6)
		points.append(out*3.95+Vector3.UP*PLATE)
	ramp.shape.points = points
	model.solid.add_child(ramp)
	beacon = _surface("BeaconRing","BeaconAmber")
	strips = _surface("Pipe","BeaconStrip")
	strips.emission_energy_multiplier = 2.2
	for i in RINGS:
		var shape := TorusMesh.new()
		shape.inner_radius = 4.0
		shape.outer_radius = 4.12
		shape.rings = 48
		shape.ring_segments = 6
		var skin := Props.lit(Props.paint(Color("#3a3226"),.5),AMBER,0.)
		Props.mesh(self,shape,Vector3(0,20.+6.*i,0),skin).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rings.append(skin)
	glow = Props.lamp(self,Vector3(0,HATCH+1.6,0),Color("#ffdca6"),17.,0.)
	glow.visible = false
	_particles()
	for pair in [["tube_run",1.15,Vector3(0,26,0)],["tube_hatch",.9,Vector3(0,HATCH,0)],["tube_thud",.8,Vector3.ZERO],
			["tube_ptoo",.34,Vector3(0,HATCH,0)],["tube_lift",.62,Vector3(0,HATCH,0)]]:
		_voice(pair[0],pair[1],pair[2])
	pose()


func _surface(node: String, key: String) -> StandardMaterial3D:
	var mesh: MeshInstance3D = model.find_child(node,true,false)
	for i in mesh.mesh.get_surface_count():
		if mesh.mesh.surface_get_material(i).resource_name==key: return mesh.get_surface_override_material(i)
	return null


func _voice(kind: String, seconds: float, at: Vector3) -> void:
	if Navigation.sound.muted_driver: return
	if not _samples.has(kind):
		var random := RandomNumberGenerator.new()
		random.seed = 4127
		_samples[kind] = Synth.sample(kind,seconds,random)
	var player := AudioStreamPlayer3D.new()
	player.stream = _samples[kind]
	player.position = at
	player.unit_size = 16.
	player.max_distance = 140.
	add_child(player)
	voices[kind] = player


func sound(kind: String, gain: float, pitch := 1.0) -> void:
	if not voices.has(kind): return
	voices[kind].volume_linear = gain*Navigation.sound.effects*.01
	voices[kind].pitch_scale = pitch
	voices[kind].play()


func _particles() -> void:
	var p := ParticleProcessMaterial.new()
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_height = .05
	p.emission_ring_radius = 2.4
	p.emission_ring_inner_radius = 2.0
	p.direction = Vector3.UP
	p.spread = 30.
	p.initial_velocity_min = .15
	p.initial_velocity_max = .6
	p.radial_velocity_min = 2.2
	p.radial_velocity_max = 4.2
	p.damping_min = 2.6
	p.damping_max = 3.6
	p.gravity = Vector3(0,.15,0)
	p.scale_min = .5
	p.scale_max = 1.1
	p.scale_curve = Kit.curve([[0.,.3],[.3,.8],[1.,1.3]])
	p.angle_min = -180
	p.angle_max = 180
	p.color_ramp = Kit.ramp(PackedColorArray([Color("#cfc8b8",0.),Color("#cfc8b8",.34),Color("#cfc8b8",0.)]),PackedFloat32Array([0.,.12,1.]))
	dust = _emitter(p,44,1.1,Vector3(0,PLATE+.12,0))
	var q: ParticleProcessMaterial = p.duplicate()
	q.emission_ring_radius = 3.5
	q.emission_ring_inner_radius = 3.3
	q.direction = Vector3.DOWN
	q.spread = 12.
	q.initial_velocity_min = 2.4
	q.initial_velocity_max = 4.6
	q.radial_velocity_min = .4
	q.radial_velocity_max = 1.6
	q.gravity = Vector3(0,.5,0)
	q.color_ramp = Kit.ramp(PackedColorArray([Color("#eef4f5",0.),Color("#eef4f5",.36),Color("#eef4f5",0.)]),PackedFloat32Array([0.,.15,1.]))
	steam = _emitter(q,40,.95,Vector3(0,HATCH-.1,0))


func _emitter(process: ParticleProcessMaterial, count: int, life: float, at: Vector3) -> GPUParticles3D:
	var e := Kit.emitter(count,life,process,Kit.sprite(Kit.smoke(),false,true),Vector2.ONE*1.5)
	e.one_shot = true
	e.explosiveness = .82
	e.position = at
	add_child(e)
	return e


# ---------------------------------------------------------------- the clock


static func is_small(what: String) -> bool:
	var part: RocketPart = Workshop.CATALOG[what]
	return part.dry_mass+part.propellant<=60. and part.radius*HallSession.K<=.8 and part.height*HallSession.K<=2.


func start(what: String, at := 0.0) -> void:
	_let_go()
	var part: RocketPart = Workshop.CATALOG[what]
	id = what
	t = at
	rate = 1.
	hold = false
	waiting = false
	clinked = false
	small = is_small(what)
	marks = LIGHT if small else HEAVY
	half = part.height*hall.K*.5
	heavy = clampf(sqrt((part.dry_mass+part.propellant)/6000.),.12,1.)
	var ring: ParticleProcessMaterial = dust.process_material
	ring.emission_ring_radius = clampf(part.radius*hall.K,.4,3.2)
	ring.emission_ring_inner_radius = ring.emission_ring_radius*.8
	dust.amount_ratio = lerpf(.35,1.,heavy)
	sound("tube_run",.5 if small else .75,1.7 if small else 1.)


## The order was called off before the part left the pipe.
func cancel() -> void:
	_let_go()
	id = ""
	hold = false
	t = 0.
	pose()


## Seconds until the tube is free again.
func left() -> float:
	return maxf(0.,marks.end-t) if id!="" else 0.


## A part can still be stopped in the air until it touches the platform.
func stoppable() -> bool:
	return id!="" and t<marks.land


func _physics_process(dt: float) -> void:
	if id=="" and dip==0. and dip_speed==0.:
		if waiting: _lamps()
		return
	if id!="":
		rate = move_toward(rate,0. if hold and stoppable() else 1.,dt*9.)
		var before := t
		t += dt*rate
		_events(before)
		if id!="": _carry(before)
	# Platform on its springs, in small steps so it cannot blow up on a long frame.
	for i in 2:
		dip_speed += (-430.*dip-11.*dip_speed)*dt*.5
		dip += dip_speed*dt*.5
	if absf(dip)<.0006 and absf(dip_speed)<.01:
		dip = 0.
		dip_speed = 0.
	pose()


func _passed(before: float, mark: String) -> bool:
	return before<marks[mark] and t>=marks[mark]


func _events(before: float) -> void:
	if _passed(before,"open"):
		sound("tube_hatch",.55,1.25 if small else .95)
		if not small: steam.restart()
	if _passed(before,"spawn"):
		released.emit(id)
	if _passed(before,"land"):
		if small:
			sound("tube_ptoo",.8)
		else:
			sound("tube_thud",lerpf(.3,.95,heavy),lerpf(1.35,.92,heavy))
			dip_speed = -lerpf(.5,2.3,heavy)
			dust.restart()
			landed.emit(id)
	if _passed(before,"lift"): sound("tube_lift",.32)
	if _passed(before,"close") and not small: sound("tube_hatch",.3,1.15)
	if t>=marks.end:
		var done := id
		_let_go()
		id = ""
		finished.emit(done)


## Underside of a heavy part above the floor: fast through the pipe, slow over the platform.
func underside() -> float:
	var u := clampf((t-marks.spawn)/(marks.land-marks.spawn),0.,1.)
	return PLATE+(TOP-PLATE)*(.05*(1.-u)+.95*(1.-u)*(1.-u))


## The host's tube takes a fresh body and moves it until it is let go.
func take(part: RigidBody3D) -> void:
	body = part
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.collision_layer = 0
	_carry(t)
	body.reset_physics_interpolation()


func _carry(before: float) -> void:
	if not is_instance_valid(body):
		body = null
		if t<marks.spawn: return
		if hall.net and Session.is_client(): body = _mirror()
		if body==null: return
	var guest: bool = hall.net!=null and Session.is_client()
	var skin: Node3D = body.get_child(0)
	if small:
		var fall := clampf((t-marks.land)/.8,0.,1.)
		if hall.carried!=body: skin.rotation.x = TAU*smoothstep(0.,1.,fall)
		if t<marks.land:
			if not guest:
				var u := clampf((t-marks.spawn)/(marks.land-marks.spawn),0.,1.)
				body.global_position = global_position+Vector3.UP*lerpf(17.,HATCH-1.2-half,u)
		elif body.freeze and not guest:
			var side := Vector3.RIGHT.rotated(Vector3.UP,TAU*fposmod(id.hash()*.137+body.get_index()*.31,1.))
			_free(side*.7+Vector3.DOWN*SPIT,1.6)
		elif not clinked and body.global_position.y-global_position.y<PLATE+half+.12:
			clinked = true
			sound("tube_thud",.22,1.7)
			dip_speed = -.35
			dust.restart()
			landed.emit(id)
	elif t<marks.land:
		if not guest: body.global_position = global_position+Vector3.UP*(underside()+half)
	else:
		if body.freeze and not guest:
			body.global_position = global_position+Vector3.UP*(PLATE+half+.004)
			_free(Vector3.DOWN*.4,0.)
		# The body rests on the still collision; what the eye sees rides the springs.
		if hall.carried!=body: skin.position.y = dip*(1.-smoothstep(marks.land+.5,marks.end,t))


func _free(speed: Vector3, spin: float) -> void:
	body.freeze = false
	body.collision_layer = hall.FREE_LAYER
	body.sleeping = false
	body.linear_velocity = speed
	body.angular_velocity = Vector3.UP*spin


func _let_go() -> void:
	if is_instance_valid(body):
		if body.freeze and not (hall.net and Session.is_client()): _free(Vector3.ZERO,0.)
		if hall.carried!=body and body.get_child(0) is Node3D:
			var skin: Node3D = body.get_child(0)
			skin.position = Vector3.ZERO
			skin.rotation = Vector3(PI if body.get_meta("flipped",false) else 0.,0.,0.)
	body = null


## Guest: the newest part of this kind on the tube's axis.
func _mirror() -> RigidBody3D:
	for i in range(hall.free_parts.get_child_count()-1,-1,-1):
		var part: RigidBody3D = hall.free_parts.get_child(i)
		var off := part.global_position-global_position
		if part.get_meta("id")==id and Vector2(off.x,off.z).length()<2.5 and off.y>PLATE+half+.3: return part
	return null


# ---------------------------------------------------------------- the pose


func opening() -> float:
	if id=="": return 0.
	var up := clampf(inverse_lerp(marks.open,marks.opened,t),0.,1.)
	var shut := smoothstep(marks.close,marks.closed,t)
	# A little overshoot when the petals reach their stops.
	return (SMALL_OPEN if small else 1.)*(1.-pow(1.-up,3.)*cos(up*4.2))*(1.-shut)


func pose() -> void:
	var open := opening()
	for i in petals.size():
		petals[i].basis = Basis(Vector3.RIGHT.rotated(Vector3.UP,TAU*i/PETALS),deg_to_rad(94.)*open)
	var y := PARK
	if id!="" and not small and t>=marks.spawn:
		y = lerpf(underside()+half*2.+dip,PARK,smoothstep(marks.lift,marks.lifted,t))
	pad.position.y = y
	for i in masts.size(): masts[i].position.y = lerpf(PARK,y,(i+1.)/MASTS)+(.9 if i==MASTS-1 else .9*(i+1.)/MASTS)
	plate.position.y = PLATE+dip
	var shake := 0.
	if id!="":
		shake = smoothstep(0.,.1,t)*(1.-smoothstep(marks.open,marks.opened+.2,t))*(.012 if small else .035)
	pipe.position = Vector3(sin(t*71.),0.,cos(t*83.))*shake
	glow.visible = open>.02
	glow.light_energy = 5.*open
	_lamps()


func _lamps() -> void:
	var now := Time.get_ticks_msec()*.001
	var tint := AMBER if id!="" or waiting else TEAL
	var power := 1.5
	if id!="": power = 2.2+1.6*sin(t*TAU*(3.2 if hold else 1.6))
	elif waiting: power = 3.4 if fmod(now,1.)<.5 else .3
	beacon.albedo_color = tint
	beacon.emission = tint
	beacon.emission_energy_multiplier = power
	for i in rings.size():
		# Lit one after another from the roof down, then fading together.
		var due: float = .04+(RINGS-1-i)*(marks.open-.06)/RINGS
		rings[i].emission_energy_multiplier = 0. if id=="" or t<due else 1.1+5.*exp(-9.*(t-due))-1.1*smoothstep(marks.close,marks.end,t)
