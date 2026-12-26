extends Node3D
## Powder, booster flames and sound of the Puffin. A child of the vehicle at its origin (the
## ground under its middle, forward -Z). Only looks and noise: nothing is moved from here.
## Snow hangs in planet coordinates, so it stays behind when the floating origin jumps.

const Kit = preload("res://scripts/fx/fx_kit.gd")
const Props = preload("res://scripts/props.gd")
const FLAME = preload("res://scripts/fx/flame.gdshader")
const BODY = preload("res://scripts/fx/flame_body.gdshader")
const HALF := Vector2(.60,1.12)          # skirt: half width, half length
const TAIL := Vector3(0,.62,1.25)        # behind the fan
const HOVER := .12                       # the hem rides this far above the snow
const TOP := 22.0                        # m/s at which the cloud is full
const NOZZLES := {"BoostL":Vector3(-.5,.42,1.12),"BoostR":Vector3(.5,.42,1.12)}
const GIRTH := .34                       # a booster's flame against the S-04's
const FAR := 260.0                       # m: no powder beyond
## colour, how much of it there is, whether it is flakes that fall
const LOOSE := {
	&"snow":[Color("#f1f6fc"),1.0,true], &"ice":[Color("#e6f1fb"),.55,true],
	&"grass":[Color("#aaa283"),.16,false], &"sand":[Color("#d8b98c"),.5,false],
	&"water":[Color("#e4eef2"),.7,true], &"rock":[Color("#a19a94"),.14,false], &"pad":[Color("#c9c4bb"),.05,false],
}

var rpm := 0.0                           # 0..1, smoothed: turn the fan by this
var burn := 0.0                          # 0..1, boosters as drawn
var world: RefCounted
var still := Node3D.new()                # stands still on the planet, carries the powder
var home: PackedFloat64Array             # where it stands
var cloud: GPUParticles3D
var flakes: GPUParticles3D
var layers: Array[ShaderMaterial] = []
var cones: Array[MeshInstance3D] = []
var glow: OmniLight3D
var fan := AudioStreamPlayer3D.new()
var hiss := AudioStreamPlayer3D.new()
var jet := AudioStreamPlayer3D.new()
var strike := AudioStreamPlayer3D.new()
var debt := {}                           # fractions of particles owed, by source
var surface := &""
var before: Variant = null               # planet point of the last frame
var velocity := Vector3.ZERO
var quality := 2
var idle := 0.0
var _step := 0.0
var _retint := 0.0
var _flick := .5
var _flick_to := .5
var _flick_t := 0.0


func _ready() -> void:
	quality = Kit.quality()
	var flight := get_tree().current_scene
	if flight and flight.get("world") is RefCounted: world = flight.world
	still.top_level = true
	still.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	add_child(still)
	var share: float = [.4,.7,1.0,1.0][quality]
	cloud = _emitter(int(1500*share),1.7,1.25,true)      # a long drift used up 640 and went bare
	flakes = _emitter(int(260*share),.8,.06,false)
	for id in NOZZLES: _nozzle(id)
	fit(get_parent())
	glow = Props.lamp(self,Vector3(0,.35,1.7),Color("#ff9a45"),5.5)
	glow.omni_attenuation = 1.3
	glow.light_specular = .3
	glow.light_energy = 0.0
	glow.visible = false
	for row in [[fan,"fan_whirr",5.0],[hiss,"skirt_hiss",3.5],[jet,"burn_light",6.0],[strike,"burn_start",7.0]]:
		var player: AudioStreamPlayer3D = row[0]
		player.name = String(row[1])
		var stream: AudioStreamOggVorbis = load("res://assets/sound/%s.ogg"%row[1])
		stream.loop = row[1]!="burn_start"
		player.stream = stream
		player.unit_size = row[2]
		player.max_distance = 220.0
		player.attenuation_filter_cutoff_hz = 7000.0
		player.position = TAIL if player!=hiss else Vector3.UP*.1
		player.volume_linear = 0.0
		add_child(player)


func _sound() -> Node:
	var nav := get_node_or_null("/root/Navigation")
	return nav.get("sound") if nav else null


func _emitter(amount: int, seconds: float, size: float, soft: bool) -> GPUParticles3D:
	var motion := ParticleProcessMaterial.new()
	motion.damping_min = 1.6 if soft else .2
	motion.damping_max = 3.0 if soft else .6
	motion.angle_min = -35
	motion.angle_max = 35
	motion.angular_velocity_min = -24
	motion.angular_velocity_max = 24
	motion.scale_min = .55
	motion.scale_max = 1.25
	motion.scale_curve = Kit.curve([[0,.30],[.2,.62],[1,1.0]]) if soft else Kit.curve([[0,1.0],[.7,.8],[1,.2]])
	motion.color_ramp = Kit.ramp(PackedColorArray([Color(1,1,1,0),Color(1,1,1,.55),Color(1,1,1,.26),Color(1,1,1,0)]) if soft else PackedColorArray([Color.WHITE,Color.WHITE,Color(1,1,1,.9),Color(1,1,1,0)]),PackedFloat32Array([0,.07,.5,1]))
	var e := Kit.emitter(amount,seconds,motion,Kit.sprite(powder() if soft else Kit.soft(),false,false,false,.35 if soft else 0.0),Vector2.ONE*size)
	e.local_coords = true
	e.fixed_fps = 0                      # at 30 every other throw is lost
	e.visibility_aabb = AABB(Vector3.ONE*-3000,Vector3.ONE*6000)
	still.add_child(e)
	return e


static var _powder_tex: ImageTexture


## The smoke puff in snow colours: white on top, pale blue below, so that it shows on snow.
static func powder() -> Texture2D:
	if _powder_tex: return _powder_tex
	var img := Kit.smoke().get_image()
	img.clear_mipmaps()
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x,y)
			var c2 := Color(.66,.79,.95).lerp(Color(1,1,1),smoothstep(.62,.93,c.r))
			c2.a = c.a
			img.set_pixel(x,y,c2)
	img.generate_mipmaps()
	_powder_tex = ImageTexture.create_from_image(img)
	return _powder_tex


## Two sheets and a core per booster; the shared glow light is one.
func _nozzle(id: String) -> void:
	var at := Node3D.new()
	at.name = "Flame"+id
	add_child(at)
	at.position = NOZZLES[id]
	# The flame shader burns towards -Y; here that is backwards.
	at.basis = Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP).scaled(Vector3.ONE*GIRTH)
	var seed_ := randf()*50.0
	for row in [[1.0,BODY,1],[1.0,FLAME,2],[0.0,FLAME,3]]:
		var paint := ShaderMaterial.new()
		paint.shader = row[1]
		paint.render_priority = row[2]
		paint.set_shader_parameter("layer",row[0])
		paint.set_shader_parameter("seed",seed_+row[2]*3.1)
		layers.append(paint)
		var tube := CylinderMesh.new()
		tube.height = 1
		tube.top_radius = .5
		tube.bottom_radius = .5
		tube.radial_segments = 16
		tube.rings = 18
		tube.cap_top = false
		tube.cap_bottom = false
		var cone := MeshInstance3D.new()
		cone.mesh = tube
		cone.material_override = paint
		cone.custom_aabb = AABB(Vector3(-12,-22,-12),Vector3(24,23,24))
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		cone.visible = false
		at.add_child(cone)
		cones.append(cone)


## Puts the flames at the nozzle mouths of the model: empties whose -Z points along the flame.
func fit(model: Node) -> void:
	for id in NOZZLES:
		var mouth := model.find_child(id,true,false) as Node3D
		if not mouth: continue
		var there := global_transform.affine_inverse()*mouth.global_transform
		var b := there.basis.orthonormalized()
		(get_node("Flame"+id) as Node3D).transform = Transform3D(Basis(b.x,b.z,-b.y).scaled_local(Vector3.ONE*GIRTH),there.origin)


## Once per frame. `speed` m/s, `throttle` -1..1, `surface`: &"snow", &"ice", &"grass", &"sand",
## &"rock", &"water", &"pad"; anything else is air. `skid`: sideways m/s, any sign.
func drive(speed: float, throttle: float, boost: bool, on: StringName, skid: float) -> void:
	var dt := minf(get_process_delta_time(),.1)
	if dt<=0.0: return
	speed = absf(speed)
	var push := absf(clampf(throttle,-1,1))
	rpm = lerpf(rpm,push,1-exp(-dt*(2.6 if push>rpm else 1.3)))
	if boost and burn<.02: _ignite()
	burn = move_toward(burn,1.0 if boost else 0.0,dt*(7.0 if boost else 3.5))
	_follow(dt)
	_retint -= dt
	if LOOSE.has(on) and (on!=surface or _retint<0):
		_retint = .25
		_tint(on)
	surface = on
	_flames(dt)
	_powder(speed,push,on,absf(skid),dt)
	_noise(speed,on,absf(skid),dt)


# --- looks ----------------------------------------------------------------------------

func _tint(on: StringName) -> void:
	# Unlit sprites, coloured by the hour; the boosters warm them from behind.
	var c := shine(self,world,LOOSE[on][0]).lerp(Color("#ffd7a6"),.22*burn)
	cloud.process_material.color = Color(c,1.0)
	flakes.process_material.color = Color(c,1.0)


## `base` as unlit powder looks at this hour. Kryos has no coloured sky, only sun and shade.
static func shine(at: Node3D, where: RefCounted, base: Color) -> Color:
	if where==null or not where.icy: return Kit.tinted(base)
	var high: float = where.up(at.global_position).dot(at.get_node("/root/Navigation").solar_dir())
	var light := lerpf(.34,1.0,smoothstep(-.10,.15,high))
	return Kit.tint(base,Color(.80,.91,1.0)*light)


func _follow(dt: float) -> void:
	var here := get_global_transform_interpolated().origin
	if not world:
		velocity = Vector3.ZERO if before==null else velocity.lerp((here-before)/dt,1-exp(-12*dt))
		before = here
		return
	var p: PackedFloat64Array = world.planet(here)
	if before is PackedFloat64Array:
		var step := Vector3(p[0]-before[0],p[1]-before[1],p[2]-before[2])
		velocity = Vector3.ZERO if step.length()>20.0 else velocity.lerp(step/dt,1-exp(-12*dt))
	before = p
	var off := INF if home.is_empty() else Vector3(p[0]-home[0],p[1]-home[1],p[2]-home[2]).length()
	if off>2500.0 or (off>300.0 and idle>1.6):
		home = p
		var down: Vector3 = -world.up(here)
		var thin: bool = world.icy
		cloud.process_material.gravity = down*(.5 if thin else .35)
		flakes.process_material.gravity = down*(1.6 if thin else 5.5)
	still.global_transform = Transform3D(Basis.IDENTITY,world.local(home))


func _throw(e: GPUParticles3D, from: Vector3, speed: Vector3) -> void:
	# A fast hull moves most of a metre in a frame: spread the snow along the way.
	e.emit_particle(Transform3D(Basis.IDENTITY,from-still.global_position-velocity*_step*randf()),speed,Color.WHITE,Color.WHITE,
		GPUParticles3D.EMIT_FLAG_POSITION|GPUParticles3D.EMIT_FLAG_VELOCITY)


## How many particles a source with `rate` per second owes this frame.
func _due(source: String, rate: float, dt: float) -> int:
	var owed: float = debt.get(source,randf())+rate*dt*[.4,.7,1.0,1.0][quality]
	var n := mini(floori(owed),14)
	debt[source] = fposmod(owed,1.0)
	return n


func _powder(speed: float, push: float, on: StringName, skid: float, dt: float) -> void:
	idle += dt
	_step = dt
	var camera := get_viewport().get_camera_3d()
	if not LOOSE.has(on) or not camera or camera.global_position.distance_to(global_position)>FAR: return
	var much: float = LOOSE[on][1]
	var falls: bool = LOOSE[on][2]
	var pose := get_global_transform_interpolated()
	var side := pose.basis.x.normalized()
	var up := pose.basis.y.normalized()
	var back := pose.basis.z.normalized()
	var fast := clampf(speed/TOP,0,1)
	var slip := clampf(skid/6.0,0,1)
	var drag := velocity*.22
	pose.origin -= up*HOVER
	# Air escapes all around the hem: a low collar at rest, two plumes on the move.
	var lively := maxf(push,fast)
	for i in _due("hem",(7.0*float(lively>.02)+16.0*push*(1-fast)+190.0*fast)*much,dt):
		var s := 1.0 if randf()<.5 else -1.0
		var z := randf_range(-.9,1.0) if fast<.25 else randf_range(-.1,1.1)
		var from := pose.origin+side*s*HALF.x*randf_range(.92,1.08)+back*z*HALF.y+up*.04
		var out := side*s*randf_range(.7,2.0)*(.55+1.3*fast)+up*randf_range(.12,.55)*(.4+1.3*fast)
		_throw(cloud,from,out+drag)
	# Fan wash and the tail that stands up behind a fast hull.
	for i in _due("wash",(26.0*push*push+62.0*fast)*much,dt):
		var from := pose.origin+back*(HALF.y+randf_range(-.1,.4))+side*randf_range(-.5,.5)+up*randf_range(.03,.2)
		_throw(cloud,from,back*randf_range(1.0,3.6)*push+up*randf_range(.3,.9+1.5*fast)+side*randf_range(-.6,.6)+drag)
	# Boosters stir up everything behind them.
	for i in _due("boost",62.0*burn*much,dt):
		var from := pose.origin+back*(HALF.y+randf_range(.5,1.5))+side*randf_range(-.6,.6)+up*.05
		_throw(cloud,from,back*randf_range(2.0,5.5)+up*randf_range(.5,1.9)+side*randf_range(-1.3,1.3))
	# Drifting: the leading side ploughs.
	var aside := side*signf(velocity.dot(side))
	var fan := clampf((skid-4.0)/14.0,0,1)
	for i in _due("skid",(90.0*slip+230.0*fan)*much,dt):
		var from := pose.origin+aside*HALF.x*1.02+back*randf_range(-1.,1.)*HALF.y+up*.05
		_throw(cloud,from,aside*randf_range(1.2,3.2)*(.5+slip+1.1*fan)+up*randf_range(.5,1.7)*(1.0+1.3*fan)+drag*(1.0+1.2*fan))
	if falls:
		# Clods and flakes in short arcs: what makes the plume read as snow, not as smoke.
		for i in _due("flakes",(95.0*fast+120.0*slip+50.0*burn)*much,dt):
			var s := signf(velocity.dot(side)) if randf()<slip else (1.0 if randf()<.5 else -1.0)
			var from := pose.origin+side*s*HALF.x*1.03+back*randf_range(-.7,1.05)*HALF.y+up*.03
			_throw(flakes,from,side*s*randf_range(.8,3.0)*(.4+.8*fast+slip)+up*randf_range(.7,2.4)*(.45+.6*fast+.5*slip)+velocity*.45)
	if lively>.02 or burn>0: idle = 0.0


func _ignite() -> void:
	var sound := _sound()
	if not sound or sound.muted_driver: return
	strike.volume_linear = .55*sound.effects*.01
	strike.pitch_scale = randf_range(1.5,1.62)
	strike.play()


func _flames(dt: float) -> void:
	var on := burn>.02
	for cone in cones: cone.visible = on
	glow.visible = on
	if not on: return
	_flick_t -= dt
	if _flick_t<=0:
		_flick_t = randf_range(.035,.075)
		_flick_to = randf()
	_flick = lerpf(_flick,_flick_to,clampf(dt*22,0,1))
	var thin: bool = world!=null and world.icy
	for paint in layers:
		paint.set_shader_parameter("power",burn)
		paint.set_shader_parameter("flicker",_flick)
		paint.set_shader_parameter("expand",.30 if thin else 0.0)
	glow.light_energy = burn*(3.4+1.6*_flick)


# --- sound ----------------------------------------------------------------------------

func _noise(speed: float, on: StringName, skid: float, dt: float) -> void:
	var fast := clampf(speed/TOP,0,1)
	var grip: float = {&"snow":1.0,&"ice":.6,&"sand":.9,&"grass":.7,&"rock":.5,&"pad":.4,&"water":.8}.get(on,0.0)
	fan.pitch_scale = lerpf(fan.pitch_scale,.55+.75*rpm+.06*fast,1-exp(-6*dt))
	_loop(fan,(.10+.42*rpm)*smoothstep(0.0,.05,rpm),dt)
	hiss.pitch_scale = lerpf(hiss.pitch_scale,.82+.3*fast+.18*clampf(skid/6.0,0,1),1-exp(-5*dt))
	_loop(hiss,grip*(.10*smoothstep(0.0,.05,rpm)+.34*fast+.26*clampf(skid/6.0,0,1)),dt)
	jet.pitch_scale = 1.42+.1*burn
	_loop(jet,.55*burn,dt,12.0)


func _loop(player: AudioStreamPlayer3D, gain: float, dt: float, rate := 7.0) -> void:
	var sound := _sound()
	if not sound: return
	var level: float = lerpf(player.get_meta("gain",0.0),gain,1-exp(-rate*dt))
	if gain<=0.0 and level<.003:
		player.set_meta("gain",0.0)
		if player.playing: player.stop()
		return
	player.set_meta("gain",level)
	player.volume_linear = level*sound.effects*.01
	if not player.playing and not sound.muted_driver: player.play()
