extends Node3D
## Layered engine flame (white-hot core, turbulent flame, outer plume, heat
## shimmer) that follows throttle and air pressure and fans out over the pad,
## plus hot sparks, exhaust smoke, ground dust or water steam and a
## flickering glow light. Purely visual: reads the body, never moves it.
## API used elsewhere: drive(power, delta) every frame (RocketBody, also on
## online clients from the synced per-engine power), `power`, `steam` and
## particles(true) for one-shot dust bursts.

const Kit = preload("res://scripts/fx/fx_kit.gd")
const FLAME = preload("res://scripts/fx/flame.gdshader")
const BODY = preload("res://scripts/fx/flame_body.gdshader")
const HAZE = preload("res://scripts/fx/heat_haze.gdshader")
const SCALE_HEIGHT := 8500.0
const JET_RANGE := 260.0
const HAZE_RANGE := 120.0
const DUST_RANGE := 900.0
const TRAIL_RANGE := 2500.0
const LIGHTS_PER_BODY := 3
const RATIO: Array[float] = [.35,.6,.85,1.0]

@onready var settings := get_node("/root/Navigation")
var power: float = 0.0
## Mid flame body layer (kept under this name for older callers).
var flame := ShaderMaterial.new()
var layers: Array[ShaderMaterial] = []
var haze := ShaderMaterial.new()
var haze_mesh: MeshInstance3D
var glow := OmniLight3D.new()
var jet: GPUParticles3D
var steam: GPUParticles3D
var trail: GPUParticles3D
var quality := 2
var expand := 0.0
var clearance := 1000.0
var phase := randf()*50.0
var lit := true
var index := 0
var _flick := .5
var _flick_to := .5
var _flick_t := 0.0
var _wet := false
var _burning := true
var _up := Vector3.UP
var _mount: Node3D
var _bell: Node3D
var _jet_origin: Transform3D
var _tilt := Vector3.ZERO


var electric := false
var companions: Array[Node3D] = []


func mount(model: Node3D, part: RocketPart, offset := Vector3.ZERO) -> void:
	_mount = model
	electric = part.id=="aurora"
	if electric:
		transform = model.transform.translated_local(Vector3.DOWN*.351)
		return
	_bell = model.get_node_or_null(String(part.id)+"_gimbal")
	# Start well inside the flared lining, including when seen from below.
	var size := 1.5 if part.id=="heavy" else 1.0
	var inset := .29*size if _bell else .08
	_jet_origin = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*size),
		offset+Vector3.DOWN*(part.height*.5-inset))
	if _bell:
		_jet_origin.origin -= _bell.position
	transform = model.transform*(_bell.transform*_jet_origin if _bell else _jet_origin)


func _steer(command: Vector3, delta: float) -> void:
	# A tail engine points opposite the requested body rotation. Roll is
	# handled by the existing attitude controls. Never rotate the fixed mount.
	var target := Vector3(-command.x,0,-command.z).limit_length()
	_tilt = _tilt.move_toward(target,delta*6.0)
	var rotation_axis := _mount.basis.inverse()*_tilt
	_bell.basis = Basis.IDENTITY if _tilt.is_zero_approx() else Basis(
		rotation_axis.normalized(),deg_to_rad(8.0)*_tilt.length())
	transform = _mount.transform*_bell.transform*_jet_origin


func _ready() -> void:
	quality = Kit.quality()
	if electric:
		_plasma()
		return
	# [layer, shader, priority]: plume body, flame body, flame glow, core.
	var stack := [[2,BODY,0],[1,BODY,1],[1,FLAME,2],[0,FLAME,3]]
	for i in stack.size():
		var shader := flame if i==1 else ShaderMaterial.new()
		shader.shader = stack[i][1]
		shader.set_shader_parameter("layer",float(stack[i][0]))
		shader.set_shader_parameter("seed",phase+i*3.1)
		shader.render_priority = stack[i][2]
		layers.append(shader)
		_cone(shader,24 if stack[i][0]>0 else 16,32 if stack[i][0]>0 else 14)
	if quality>=2:
		haze.shader = HAZE
		haze.render_priority = -1
		haze_mesh = _cone(haze,16,12)
	# Engines of one body share the light and particle budget.
	var parent := get_parent()
	if parent:
		index = parent.get_meta("fx_engines",0)
		parent.set_meta("fx_engines",index+1)
	lit = index<LIGHTS_PER_BODY
	glow.light_color = Color("#ff9a45")
	glow.omni_range = 6
	glow.omni_attenuation = 1.3
	glow.light_energy = 0
	glow.position.y = -.6
	glow.shadow_enabled = false
	glow.light_specular = .3
	glow.visible = lit
	add_child(glow)
	jet = particles(false)
	steam = particles(true)
	if quality>0:
		trail = _trail()
	_show(false)


## One discharge annulus and nested expanding sheets of ionised gas.
func _plasma() -> void:
	for i in 5:
		var mesh := MeshInstance3D.new()
		var shader := ShaderMaterial.new()
		shader.shader = preload("res://scripts/fx/aurora.gdshader")
		shader.set_shader_parameter("face",i==0)
		layers.append(shader)
		if i==0:
			var disc := PlaneMesh.new()
			disc.size = Vector2(4,4)
			mesh.mesh = disc
		else:
			var shell := CylinderMesh.new()
			shell.radial_segments = 80
			shell.rings = 12
			shell.top_radius = .65+.17*i
			shell.bottom_radius = shell.top_radius
			shell.height = 1.
			shell.cap_bottom = false
			shell.cap_top = false
			mesh.mesh = shell
			mesh.position.y = -.5
			mesh.extra_cull_margin = 9.
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.material_override = shader
		add_child(mesh)
	glow.light_color = Color("#38bcff")
	glow.omni_range = 5
	glow.position.y = -.62
	glow.shadow_enabled = false
	add_child(glow)
	visible = false


func _cone(shader: ShaderMaterial, sides: int, rings: int) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.height = 1
	mesh.top_radius = .5
	mesh.bottom_radius = .5
	mesh.radial_segments = sides
	mesh.rings = rings
	mesh.cap_top = false
	mesh.cap_bottom = false
	var cone := MeshInstance3D.new()
	cone.mesh = mesh
	cone.material_override = shader
	# The shader stretches the unit cylinder up to ~20 m and fans it out.
	cone.custom_aabb = AABB(Vector3(-12,-22,-12),Vector3(24,23,24))
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cone.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(cone)
	return cone


## dust=false: hot glowing gas pockets inside the flame (local space).
## dust=true: ground dust / steam billowing out from under the engine (world
## space, top level). Touchdown and crash effects reuse it as a one-shot.
func particles(dust: bool) -> GPUParticles3D:
	var q: float = RATIO[quality]
	var motion := ParticleProcessMaterial.new()
	var emitter: GPUParticles3D
	if dust:
		motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		motion.emission_ring_axis = Vector3.UP
		motion.emission_ring_radius = 1.4
		motion.emission_ring_inner_radius = .5
		motion.emission_ring_height = .2
		motion.direction = Vector3.UP
		motion.spread = 30
		motion.initial_velocity_min = .8
		motion.initial_velocity_max = 2.6
		motion.radial_velocity_min = 4.0
		motion.radial_velocity_max = 10.0
		motion.damping_min = 2.5
		motion.damping_max = 4.0
		motion.gravity = Vector3.UP*.45
		motion.angle_min = -25
		motion.angle_max = 25
		motion.angular_velocity_min = -10
		motion.angular_velocity_max = 10
		motion.scale_min = 3.4
		motion.scale_max = 6.2
		motion.scale_curve = Kit.curve([[0,.3],[.3,.75],[1,1.0]])
		motion.color_ramp = Kit.ramp(PackedColorArray([Color(1,1,1,0),Color(1,1,1,.9),Color(1,1,1,.55),Color(1,1,1,0)]),PackedFloat32Array([0,.08,.5,1]))
		motion.color = Kit.tinted(Color("#cdc3b0"))
		emitter = Kit.emitter(int(200*q),2.4,motion,Kit.sprite(Kit.smoke(),false,false,false,1.2))
		emitter.top_level = true
		emitter.local_coords = false
		emitter.visibility_aabb = AABB(Vector3(-40,-6,-40),Vector3(80,30,80))
	else:
		motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		motion.emission_sphere_radius = .14
		motion.direction = Vector3.DOWN
		motion.spread = 5
		motion.initial_velocity_min = 10
		motion.initial_velocity_max = 16
		motion.scale_min = .22
		motion.scale_max = .55
		motion.scale_curve = Kit.curve([[0,.35],[.45,1.0],[1,.55]])
		motion.color_ramp = Kit.ramp(PackedColorArray([Color("#fff4d0"),Color("#ffb347c0"),Color("#ff5a1440"),Color("#ff300000")]))
		emitter = Kit.emitter(int(40*q),.26,motion,Kit.sprite(Kit.soft(),true),Vector2(.7,.7))
		emitter.local_coords = true
		emitter.visibility_aabb = AABB(Vector3(-4,-8,-4),Vector3(8,9,8))
	add_child(emitter)
	return emitter


## Exhaust smoke left hanging in the air behind a powered rocket.
func _trail() -> GPUParticles3D:
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	motion.emission_sphere_radius = .5
	motion.direction = Vector3.DOWN
	motion.spread = 10
	motion.initial_velocity_min = 5
	motion.initial_velocity_max = 10
	motion.damping_min = 2
	motion.damping_max = 4
	motion.gravity = Vector3.UP*.3
	motion.angle_min = -30
	motion.angle_max = 30
	motion.angular_velocity_min = -8
	motion.angular_velocity_max = 8
	motion.scale_min = 1.6
	motion.scale_max = 2.8
	motion.scale_curve = Kit.curve([[0,.3],[.2,.85],[1,2.6]])
	motion.color_ramp = Kit.ramp(PackedColorArray([Color(1,1,1,0),Color(1,1,1,.5),Color(1,1,1,.26),Color(1,1,1,0)]),PackedFloat32Array([0,.05,.45,1]))
	motion.color = Kit.tinted(Color("#e6e2dc"))
	var e := Kit.emitter(int(160*RATIO[quality]),4.0,motion,Kit.sprite(Kit.smoke()))
	e.local_coords = false
	e.visibility_aabb = AABB(Vector3(-600,-600,-600),Vector3(1200,1200,1200))
	e.position.y = -2.0
	add_child(e)
	return e


func _show(on: bool) -> void:
	if on==_burning:
		return
	_burning = on
	for child in get_children():
		if child is MeshInstance3D:
			child.visible = on


func drive(thrust: float, delta: float) -> void:
	for jet in companions:
		jet.drive(thrust,delta)
	power = move_toward(power,thrust,delta*5)
	if electric:
		visible = power>.0001
		if visible:
			for shader in layers: shader.set_shader_parameter("drive",power)
			glow.light_energy = 2.6*sqrt(power)
		return
	var burning := power>.02
	_show(burning)
	var body := get_parent() as RocketBody
	if _bell and body:
		_steer(body.steering if body.controlled and not body.broken else Vector3.ZERO,delta)
	var altitude := body.world.altitude(global_position) if body else global_position.y
	expand = clampf(1.0-exp(-maxf(altitude,0)/SCALE_HEIGHT),0,1)
	var up := body.up() if body else Vector3.UP
	var wet := false
	var h := global_position.y
	if body:
		var ground: float = body.shaper.elevation_v(body.world.radial(global_position))
		wet = ground<Terrain.SEA
		h = altitude-maxf(ground,Terrain.SEA)
	# Distance from the nozzle to the ground along the flame, in local metres.
	var axis := global_basis.y
	var size := maxf(axis.length(),.01)
	var aim := axis.dot(up)/size
	clearance = h/aim/size if aim>.25 and h>0 else 1000.0
	# Smoothed random flicker (~18 Hz) instead of white noise per frame.
	_flick_t -= delta
	if _flick_t<=0:
		_flick_t = randf_range(.035,.075)
		_flick_to = randf()
	_flick = lerpf(_flick,_flick_to,clampf(delta*22,0,1))
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var distance := camera.global_position.distance_to(global_position) if camera else 0.0
	var share: float = 1.0/sqrt(float(maxi(1,get_parent().get_meta("fx_engines",1)))) if get_parent() else 1.0
	if burning:
		for shader in layers:
			shader.set_shader_parameter("power",power)
			shader.set_shader_parameter("expand",expand)
			shader.set_shader_parameter("flicker",_flick)
			shader.set_shader_parameter("ground",clearance)
	if haze_mesh:
		haze_mesh.visible = burning and distance<HAZE_RANGE and expand<.85
		if haze_mesh.visible:
			haze.set_shader_parameter("power",power)
			haze.set_shader_parameter("expand",expand)
			haze.set_shader_parameter("ground",clearance)
			haze.set_shader_parameter("fade",1.0-smoothstep(HAZE_RANGE*.6,HAZE_RANGE,distance))
	var night := smoothstep(.5,.75,settings.local_phase())*(1.0-smoothstep(.75,1,settings.local_phase()))
	glow.visible = lit and burning
	glow.light_energy = power*lerpf(4.5,9.0,night)*(.78+.22*_flick)*(1-.6*expand)
	glow.light_color = Color("#ff7a2a").lerp(Color("#ffc27a"),power)
	glow.omni_range = 6+7*power
	# Sit the light where the flame meets the pad so the ground lights up.
	glow.position.y = -minf(.6+1.2*power,maxf(clearance-.4,.3))
	jet.emitting = burning and distance<JET_RANGE
	jet.amount_ratio = power*(1.0-.7*expand)
	jet.speed_scale = .45 + power*.55
	if trail:
		var air := 1.0-expand
		var near := 1.0-smoothstep(TRAIL_RANGE*.6,TRAIL_RANGE,distance)
		trail.emitting = burning and air>.15 and near>0
		trail.amount_ratio = clampf(power*air*1.3*near*share*1.4,0,1)
		trail.position.y = -1.4-3.0*power
	steam.global_position = global_position-up*(h-.15)
	steam.global_basis = Basis(Quaternion(Vector3.UP,up))
	var reach := 16.0*size
	var close := clampf(1-h/reach,0,1)
	steam.emitting = power>.05 and h<reach and aim>.6 and distance<DUST_RANGE
	steam.amount_ratio = power*close*minf(1.0,share*1.3)
	var motion := steam.process_material as ParticleProcessMaterial
	motion.emission_ring_radius = 1.0+1.2*close
	if wet!=_wet or up.dot(_up)<.999:
		_wet = wet
		_up = up
		motion.color = Kit.tinted(Color("#f4f7f8") if wet else Color("#cdc3b0"))
		motion.gravity = up*(2.5 if wet else .45)
