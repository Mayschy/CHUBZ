extends Node3D
## Layered engine flame (white-hot core, turbulent flame, outer plume, heat
## shimmer) that follows throttle and air pressure and fans out over the pad,
## plus hot sparks, exhaust smoke, ground dust or water steam and a
## flickering glow light. Purely visual: reads the body, never moves it.
## API used elsewhere: drive(power, delta) every frame (RocketBody, also on
## online clients from the synced per-engine power), `power`, `steam` and
## particles(true) for one-shot dust bursts.

const Props = preload("res://scripts/props.gd")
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
const SNAP := .42            # s from ignition to the flash of the plasma
const FLASH := .9            # s until nothing of the ignition is left
const PLASMA = preload("res://scripts/fx/aurora.gdshader")
static var _rings: ArrayMesh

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
var shine := 0.0              # throttle of the plasma as drawn, whatever the air allows
var charge := 0.0
var lit_for := 0.0
var dark_for := 1.0
var arcs: GPUParticles3D
var burst: Array[MeshInstance3D] = []
var rims: Array[OmniLight3D] = []
var companions: Array[Node3D] = []
var girth := 1.0              # size of the nozzle, 1 is the S-04


func mount(model: Node3D, part: RocketPart, offset := Vector3.ZERO) -> void:
	_mount = model
	electric = part.id=="aurora"
	if electric:
		transform = model.transform.translated_local(Vector3.DOWN*.351)
		return
	_bell = model.get_node_or_null(String(part.id)+"_gimbal")
	# Start well inside the flared lining, including when seen from below.
	var size := 1.5 if part.id=="heavy" else 1.9 if part.id=="big_booster" else 1.0
	girth = size
	var inset := .29*size if _bell else .30 if part.id=="big_booster" else .08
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


## Injector face, four nested sheets of ionised gas, shock rings, ignition ring, bloom.
func _plasma() -> void:
	for i in 8:
		var mesh := MeshInstance3D.new()
		var shader := ShaderMaterial.new()
		shader.shader = PLASMA
		shader.set_shader_parameter("layer",i)
		shader.set_shader_parameter("seed",phase)
		# Wide sheets first, the core over them.
		shader.render_priority = [5,4,3,2,1,3,6,7][i]
		layers.append(shader)
		if i in [0,6]:
			var disc := PlaneMesh.new()
			disc.size = Vector2.ONE*(4. if i==0 else 10.)
			mesh.mesh = disc
		elif i==5: mesh.mesh = _shock_rings()
		elif i==7:
			var quad := QuadMesh.new()
			quad.size = Vector2.ONE*5.2
			mesh.mesh = quad
		else:
			var shell := CylinderMesh.new()
			shell.radial_segments = [28,40,48,40][i-1]
			shell.rings = 28
			shell.top_radius = 1.
			shell.bottom_radius = 1.
			shell.height = 1.
			shell.cap_bottom = false
			shell.cap_top = false
			mesh.mesh = shell
		if i>0: mesh.custom_aabb = AABB(Vector3(-10,-24,-10),Vector3(20,25,20))
		if i==6:
			mesh.position.y = -.25
			burst.append(mesh)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mesh.material_override = shader
		add_child(mesh)
	# One light under the face for legs and ground, three beside it that graze the hull.
	glow.light_color = Color("#4cc8ff")
	glow.omni_range = 11
	glow.position.y = -1.5
	glow.shadow_enabled = false
	add_child(glow)
	if quality>=2:
		for i in 3:
			var rim := Props.lamp(self,Vector3(3.1,-.9,0).rotated(Vector3.UP,TAU*i/3.+.5),Color("#3fb4ff"),6.5)
			rim.omni_attenuation = 1.2
			rim.light_specular = .4
			rims.append(rim)
	arcs = _ions()
	visible = false


## Four rings, each a flat strip and an upright one, so that none vanishes edge-on.
static func _shock_rings() -> ArrayMesh:
	if _rings: return _rings
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var row := 0
	for ring in 4:
		for flat in 2:
			for i in 49:
				var a := TAU*i/48.
				for edge in 2:
					st.set_uv(Vector2(edge,ring/4.))
					st.set_normal(Vector3(0,flat,0))
					st.add_vertex(Vector3(cos(a),0,sin(a)))
			for i in 48:
				var c := row+i*2
				for v in [c,c+2,c+1,c+1,c+2,c+3]: st.add_index(v)
			row += 98
	_rings = st.commit()
	return _rings


## Stray ions thrown out of the ring.
func _ions() -> GPUParticles3D:
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	motion.emission_ring_axis = Vector3.UP
	motion.emission_ring_radius = 1.02
	motion.emission_ring_inner_radius = .72
	motion.emission_ring_height = .1
	motion.direction = Vector3.DOWN
	motion.spread = 9
	motion.initial_velocity_min = 6
	motion.initial_velocity_max = 15
	motion.radial_velocity_min = .2
	motion.radial_velocity_max = 1.6
	motion.gravity = Vector3.ZERO
	motion.scale_min = .35
	motion.scale_max = 1.
	motion.scale_curve = Kit.curve([[0,.4],[.2,1.0],[1,.15]])
	motion.color_ramp = Kit.ramp(PackedColorArray([Color("#d8ffffd0"),Color("#5fd6ffb0"),Color("#5a6cff60"),Color("#7040ff00")]))
	var e := Kit.emitter(int(64*RATIO[quality]),.62,motion,Kit.sprite(Kit.soft(),true),Vector2(.11,.11))
	e.local_coords = true
	e.visibility_aabb = AABB(Vector3(-4,-13,-4),Vector3(8,14,8))
	add_child(e)
	return e


## Click, charge, snap, plume. Only looks: the thrust is there from the first tick.
func _discharge(thrust: float, delta: float) -> void:
	var body := get_parent() as RocketBody
	var limit := RocketForces.aurora_limit(body.altitude()) if body else 1.0
	var push := clampf(thrust/limit,0,1)
	if thrust>.0001:
		if dark_for>.25: lit_for = 0
		dark_for = 0
		lit_for += delta
		charge = minf(1.,maxf(charge,lit_for/SNAP))
	else:
		dark_for += delta
		charge = move_toward(charge,0,delta*2.5)
	var since := lit_for-SNAP
	shine = lerpf(shine,push if since>=0 else 0.,1-exp(-delta*(16. if push>shine else 6.)))
	if thrust<=.0001 and shine<.004: shine = 0
	visible = shine>0 or charge>.01
	arcs.emitting = shine>.03
	if not visible: return
	expand = (limit-.2)/.8
	clearance = _to_ground(body) if body and body.altitude()<9000 else 1000.0
	for shader in layers:
		shader.set_shader_parameter("drive",shine)
		shader.set_shader_parameter("charge",charge)
		shader.set_shader_parameter("snap",since)
		shader.set_shader_parameter("expand",expand)
		shader.set_shader_parameter("ground",clearance)
	var kick := exp(-since*7.) if since>=0 else 0.0
	for ring in burst: ring.visible = since>=0 and since<FLASH
	for i in range(1,6): get_child(i).visible = shine>0
	arcs.amount_ratio = .25+.75*shine
	var beat := .94+.06*sin(Time.get_ticks_msec()*.027)
	var energy := (sqrt(shine)*beat+.12*charge*(1.-shine)+1.2*kick)
	glow.light_energy = 6.5*energy
	glow.position.y = -minf(1.5,maxf(clearance-.4,.3))
	# Near the ground they would paint three spots on it.
	for rim in rims: rim.light_energy = 1.9*energy*smoothstep(2.,8.,clearance)


## Metres from the nozzle to the ground along the flame.
func _to_ground(body: RocketBody) -> float:
	var h := body.world.altitude(global_position)-maxf(body.shaper.elevation_v(body.world.radial(global_position)),Terrain.tide())
	var size := maxf(global_basis.y.length(),.01)
	var aim := global_basis.y.dot(body.up())/size
	return h/aim/size if aim>.25 and h>0 else 1000.0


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
	# The Stampede leaves a road in the sky, not a line.
	var large := girth>1.7
	var e := Kit.emitter(int((260 if large else 160)*RATIO[quality]),6.0 if large else 4.0,motion,Kit.sprite(Kit.smoke()))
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
		_discharge(thrust,delta)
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
		wet = ground<Terrain.tide()
		h = altitude-maxf(ground,Terrain.tide())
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
	glow.omni_range = (6+7*power)*(1.6 if girth>1.7 else 1.0)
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
