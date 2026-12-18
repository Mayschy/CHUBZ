extends Node
## SplashFx merges nearby impacts and plays the splash: a torn water crown,
## droplets on ballistic arcs, a central jet for hard entries, spray mist,
## foam and ripple trains on the lake, steam over a hot engine and the sound.
## It also keeps a foam wake with small ripples around every floating hull.
## Shaders and shared sprites: scripts/fx/water_*.

const Kit = preload("res://scripts/fx/water_kit.gd")
const RIPPLE := preload("res://scripts/fx/water_ripple.gdshader")
const CROWN := preload("res://scripts/fx/water_crown.gdshader")
const WAKE := preload("res://scripts/fx/water_wake.gdshader")

var flight: FlightSession
## RocketBody -> {sheet, paint, stir, presence}
var wakes: Dictionary = {}


## Spray, a foam ring and a slap on the water surface. Strength is the entry
## speed in m/s, size the hull length; both only scale the effect.
func splash(point: Vector3, strength: float, size := 4.0) -> void:
	var up := flight.world.up(point)
	var surface := point-up*(flight.world.altitude(point)-Terrain.SEA-.05)
	# Debris arriving together shares one splash.
	var now := Time.get_ticks_msec()
	for recent in flight.recent_splashes:
		if now-recent[0]<450 and recent[1].distance_to(surface)<6.0:
			return
	flight.recent_splashes = flight.recent_splashes.filter(func(r): return now-r[0]<450)
	flight.recent_splashes.append([now,surface])
	var power := clampf(strength/14.0,.25,1.6)
	var root := Node3D.new()
	flight.add_child(root)
	root.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,up)),surface)
	var lod := Kit.detail(surface)
	var keep := 1.0
	if lod>0:
		keep = _dress(root,power,size,lod,_hot(surface,size))
	Navigation.sound.splash(power)
	flight.splashes.append(now)
	get_tree().create_timer(keep+.5,false).timeout.connect(root.queue_free)


## A hot engine or a heat-soaked hull at the splash point boils off steam.
func _hot(surface: Vector3, size: float) -> bool:
	for body in [flight.rocket]+flight.detached:
		if not is_instance_valid(body) or body.global_position.distance_to(surface)>size+4.0:
			continue
		if body.delivered_thrust>0 or body.throttle>0 or body.recovery.heat>140:
			return true
	return false


## Builds the visible splash under `root` (Y is the local up). Returns how long
## the longest part lives.
func _dress(root: Node3D, power: float, size: float, lod: float, hot: bool) -> float:
	var n := Kit.density()*maxf(.35,lod)
	var r0 := clampf(size*.13,.55,1.8)
	var seed := randf()*50.0
	var light := Kit.daylight()
	# Crown sheet.
	var crown_life := .95+.55*power
	var tube := CylinderMesh.new()
	tube.top_radius = 1
	tube.bottom_radius = 1
	tube.height = 1
	tube.radial_segments = 64
	tube.rings = 8
	tube.cap_top = false
	tube.cap_bottom = false
	var crown := MeshInstance3D.new()
	crown.mesh = tube
	crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	crown.extra_cull_margin = 8
	var sheet := ShaderMaterial.new()
	sheet.shader = CROWN
	sheet.set_shader_parameter("life",crown_life)
	sheet.set_shader_parameter("r0",r0)
	var crown_height := clampf(size*.26,.8,2.6)*(.55+1.05*power)
	var crown_flare := r0*(.65+.6*power)
	sheet.set_shader_parameter("height",crown_height)
	sheet.set_shader_parameter("flare",crown_flare)
	sheet.set_shader_parameter("spread",.3+.7*power)
	sheet.set_shader_parameter("seed",seed)
	sheet.set_shader_parameter("glow",light)
	crown.material_override = sheet
	root.add_child(crown)
	_age(sheet,crown_life)
	get_tree().create_timer(crown_life,false).timeout.connect(crown.queue_free)
	# Droplets thrown from the rim, stretched along their flight.
	var drops := ParticleProcessMaterial.new()
	drops.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	drops.emission_ring_axis = Vector3.UP
	drops.emission_ring_radius = r0+crown_flare*.6
	drops.emission_ring_inner_radius = r0*.8
	drops.emission_ring_height = crown_height*.5
	drops.emission_shape_offset = Vector3.UP*crown_height*.3
	drops.direction = Vector3.UP
	drops.spread = 30
	drops.initial_velocity_min = 1.5+2.5*power
	drops.initial_velocity_max = 3.5+7.5*power
	drops.radial_velocity_min = .6
	drops.radial_velocity_max = 1.8+3.2*power
	drops.gravity = Vector3.DOWN*9.8
	drops.damping_min = .1
	drops.damping_max = .4
	drops.scale_min = .5
	drops.scale_max = 1.3
	drops.color = Kit.tinted(Color(.97,.99,1,1))
	drops.alpha_curve = Kit.curve([[0,1],[.75,.85],[1,0]])
	var streaks := Kit.emitter(int((80+140*power)*n),1.0+.55*power,drops,Kit.sprite(Kit.streak(),false,false,true),Vector2(.11,.5)*(.8+.4*power))
	streaks.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	streaks.randomness = .4
	root.add_child(streaks)
	Kit.burst(streaks,.85)
	# Beads: rounder, slower drops that sparkle in the light.
	var beads_motion := drops.duplicate() as ParticleProcessMaterial
	beads_motion.spread = 40
	beads_motion.initial_velocity_min = 1+1.5*power
	beads_motion.initial_velocity_max = 2.5+5*power
	beads_motion.scale_min = .35
	beads_motion.scale_max = 1.0
	var beads := Kit.emitter(int((50+90*power)*n),1.1+.5*power,beads_motion,Kit.sprite(Kit.dot()),Vector2(.17,.17)*(.8+.3*power))
	root.add_child(beads)
	Kit.burst(beads,.75)
	# Central jet (Worthington column) after a hard entry.
	if power>.7:
		var jet := ParticleProcessMaterial.new()
		jet.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		jet.emission_sphere_radius = r0*.35
		jet.direction = Vector3.UP
		jet.spread = 7
		jet.initial_velocity_min = 4+4*power
		jet.initial_velocity_max = 6+7*power
		jet.gravity = Vector3.DOWN*9.8
		jet.scale_min = .6
		jet.scale_max = 1.4
		jet.color = Kit.tinted(Color(.93,.97,1,.85))
		jet.alpha_curve = Kit.curve([[0,1],[.8,.8],[1,0]])
		var column := Kit.emitter(int((18+26*power)*n),1.5,jet,Kit.sprite(Kit.streak(),false,false,true),Vector2(.16,.7))
		column.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
		root.add_child(column)
		Kit.burst(column,.45,.32)
	# Spray mist that hangs and drifts.
	var mist_life := 2.4+1.1*power
	if Kit.quality()>0 or power>.6:
		var mist := ParticleProcessMaterial.new()
		mist.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		mist.emission_ring_axis = Vector3.UP
		mist.emission_ring_radius = r0*1.2
		mist.emission_ring_inner_radius = r0*.5
		mist.emission_ring_height = .3
		mist.direction = Vector3.UP
		mist.spread = 50
		mist.initial_velocity_min = .4+.6*power
		mist.initial_velocity_max = 1.0+1.8*power
		mist.radial_velocity_min = 1.0
		mist.radial_velocity_max = 2.5+2.5*power
		mist.damping_min = 1.0
		mist.damping_max = 1.8
		mist.gravity = Vector3(.25,-.35,0)
		mist.angle_min = -180
		mist.angle_max = 180
		mist.angular_velocity_min = -20
		mist.angular_velocity_max = 20
		mist.scale_min = .5+.2*power
		mist.scale_max = .9+.5*power
		mist.scale_curve = Kit.curve([[0,.35],[.4,.85],[1,1.0]])
		mist.color = Color(.96,.98,1,1)
		mist.alpha_curve = Kit.curve([[0,0],[.1,.45],[.45,.22],[1,0]])
		var cloud := Kit.emitter(int((14+22*power)*n),mist_life,mist,Kit.sprite(Kit.haze(),false,true,false,.8),Vector2(2.2,2.2))
		root.add_child(cloud)
		Kit.burst(cloud,.8,.05)
	# Steam off a hot engine or hull.
	if hot:
		var boil := ParticleProcessMaterial.new()
		boil.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		boil.emission_sphere_radius = r0
		boil.direction = Vector3.UP
		boil.spread = 25
		boil.initial_velocity_min = 1.5
		boil.initial_velocity_max = 3.5
		boil.damping_min = .5
		boil.damping_max = 1
		boil.gravity = Vector3(.3,1.2,0)
		boil.angle_min = -180
		boil.angle_max = 180
		boil.scale_min = 1.2
		boil.scale_max = 2.2
		boil.scale_curve = Kit.curve([[0,.3],[1,1]])
		boil.color = Color(.92,.93,.95,1)
		boil.alpha_curve = Kit.curve([[0,0],[.1,.55],[1,0]])
		var steam := Kit.emitter(int(16*n)+4,3.2,boil,Kit.sprite(Kit.haze(),false,true),Vector2(2.4,2.4))
		root.add_child(steam)
		Kit.burst(steam,.4)
	# Foam and ripple trains on the surface.
	var life := 5.0+2.0*power
	var reach := r0+(1.5+1.1*power)*life*.8+1.5
	var foam := Kit.sheet(RIPPLE,reach)
	foam.position = Vector3.UP*.035
	var paint := foam.material_override as ShaderMaterial
	paint.set_shader_parameter("life",life)
	paint.set_shader_parameter("power",power)
	paint.set_shader_parameter("r0",r0)
	paint.set_shader_parameter("extent",reach)
	paint.set_shader_parameter("seed",seed)
	root.add_child(foam)
	_age(paint,life)
	return maxf(life,mist_life+1.0)


## Runs a shader's `age` uniform from 0 to `life` seconds.
func _age(paint: ShaderMaterial, life: float) -> void:
	paint.set_shader_parameter("age",0.0)
	create_tween().tween_method(func(t: float): paint.set_shader_parameter("age",t),0.0,life,life)


## Foam wakes follow every floating hull and fade out when it leaves the water.
func _process(delta: float) -> void:
	if flight==null:
		return
	var bodies: Array = [flight.rocket]+flight.detached
	for body in bodies:
		if not is_instance_valid(body) or body.broken or not body.visible or body.wet<=0 or wakes.has(body):
			continue
		if Kit.detail(body.global_position)<=0:
			continue
		var hull := 0.0
		for part in body.stack.parts:
			hull = maxf(hull,part.radius)
		var extent := hull+7.0
		var sheet := Kit.sheet(WAKE,extent)
		var paint := sheet.material_override as ShaderMaterial
		paint.set_shader_parameter("extent",extent)
		paint.set_shader_parameter("seed",randf()*40.0)
		paint.set_shader_parameter("presence",0.0)
		flight.add_child(sheet)
		wakes[body] = {"sheet": sheet, "paint": paint, "hull": hull, "stir": .6, "presence": 0.0}
	for body in wakes.keys():
		var wake: Dictionary = wakes[body]
		var alive: bool = is_instance_valid(body) and body.is_inside_tree() and not body.broken and body.visible
		var floating: bool = alive and body.wet>0
		wake.presence = move_toward(wake.presence,1.0 if floating else 0.0,delta*(1.5 if floating else .6))
		if not alive or wake.presence<=0 and not floating:
			wake.sheet.queue_free()
			wakes.erase(body)
			continue
		var paint: ShaderMaterial = wake.paint
		paint.set_shader_parameter("presence",wake.presence)
		if not floating:
			continue
		# Centre on the flooded part of the hull: the base when upright, the
		# middle when it lolls on its side.
		var up := flight.world.up(body.global_position)
		var tilt := clampf(1.0-absf(body.global_basis.y.dot(up)),0,1)
		var centre: Vector3 = body.global_transform*(Vector3.UP*body.stack.height*.5*tilt)
		var surface := centre-up*(flight.world.altitude(centre)-Terrain.SEA-.03)
		wake.sheet.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,up)),surface)
		var motion: float = absf(body.linear_velocity.dot(up))*.8+body.linear_velocity.slide(up).length()*.35+body.angular_velocity.length()*.6
		wake.stir = lerpf(wake.stir,clampf(motion,0,1),clampf(delta*1.5,0,1))
		paint.set_shader_parameter("stir",wake.stir)
		paint.set_shader_parameter("hull",lerpf(wake.hull,maxf(wake.hull,body.stack.height*.45),tilt))
