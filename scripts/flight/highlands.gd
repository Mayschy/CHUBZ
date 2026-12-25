extends Node3D
## Planet-anchored distress beacon and volcanic vents, driven by the host clock.
const Props = preload("res://scripts/props.gd")
const Kit := preload("res://scripts/fx/fx_kit.gd")
const World := preload("res://scripts/flight/world.gd")
var flight: Node
var beacon := Node3D.new()
var flash := MeshInstance3D.new()
var lamp := OmniLight3D.new()
var target: PackedFloat64Array
var quiet := false                # somebody switched it off (contract ridge_beacon)
var last_seed := -1
var active := -1
var vents := Node3D.new()
var sources: Array = []
var fire: OmniLight3D            # lake light on rockets and rock, with the vents
var halo: MeshInstance3D
var embers: GPUParticles3D


const LAKE := 14.0                # metres of lava over the crater's lowest point


static func surface(d: Vector3) -> PackedFloat64Array:
	var r := Terrain.RADIUS+Terrain.main().elevation_v(d)
	return PackedFloat64Array([d.x*r,d.y*r,d.z*r])


static func search_site(world_seed: int) -> Vector3:
	var t := Terrain.main()
	var ridge := Stations.direction(Stations.by_id(&"ridge"))
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	var best := ridge
	var score := -INF
	for i in 48:
		var bearing := t.alpine_e.slide(ridge).normalized().rotated(ridge,rng.randf()*TAU)
		var d := (ridge+bearing*rng.randf_range(6000,14000)/Terrain.RADIUS).normalized()
		var height := t.elevation_v(d)
		var slope := absf(t.elevation_v(d+bearing*20/Terrain.RADIUS)-height)
		var quality := height-70*slope
		if quality>score:
			score = quality
			best = d
	return best


static func activity(seconds: float, index: int) -> float:
	var phase := fposmod(seconds+index*43,155.0)
	return smoothstep(97,119,phase)*(1.0-smoothstep(129,154,phase))


func _ready() -> void:
	name = "Highlands"
	add_to_group("chubz_highlands")
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	add_child(beacon)
	add_child(vents)
	for i in 7:
		var block := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.7,.9,1.7) if i==0 else Vector3(.26,.86,.26)
		block.mesh = box
		block.position.y = .2+i*.85
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color("#e74422") if i%2==0 else Color("#ffefc2")
		block.material_override = paint
		beacon.add_child(block)
	var glow := Kit.sprite(Kit.soft(),true)
	glow.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	glow.fixed_size = true
	glow.disable_fog = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE*.076
	flash.mesh = quad
	flash.material_override = glow
	flash.position.y = 5.9
	flash.extra_cull_margin = 2000
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon.add_child(flash)
	lamp.position.y = 5.7
	lamp.light_color = Color("#ff5321")
	lamp.omni_range = 16
	beacon.add_child(lamp)


func _plume(large: bool) -> GPUParticles3D:
	var smoke := GPUParticles3D.new()
	smoke.local_coords = true
	smoke.amount = 95 if large else 38
	smoke.lifetime = 8 if large else 3
	smoke.preprocess = smoke.lifetime
	smoke.visibility_aabb = AABB(Vector3(-500,-100,-500),Vector3(1300,1800,1000))
	var motion := ParticleProcessMaterial.new()
	motion.direction = Vector3.UP
	motion.spread = 12
	motion.gravity = Vector3(6,4,0)
	motion.initial_velocity_min = 90 if large else 12
	motion.initial_velocity_max = 145 if large else 23
	motion.scale_curve = Kit.curve([[0,.19],[.6,.8],[1,1]])
	motion.scale_max = 1.5
	var tint := Color(.29,.24,.22,.52) if large else Color(.95,.93,.87,.53)
	if large:
		# Lit by the lake at the foot, then ash, thinning into the wind.
		motion.color_ramp = Kit.ramp(PackedColorArray([Color(1.6,.42,.10,.75),Color(.42,.25,.19,.62),tint,Color(.36,.32,.31,0)]),PackedFloat32Array([0,.10,.42,1]))
		motion.angle_max = 360
		motion.angular_velocity_min = -9
		motion.angular_velocity_max = 9
		motion.damping_min = 5
		motion.damping_max = 9
	else:
		motion.color_ramp = Kit.ramp(PackedColorArray([tint,tint,Color(tint,0)]))
	smoke.process_material = motion
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE*(325 if large else 22)
	puff.material = Kit.sprite(Kit.smoke(),false,true,false,1)
	smoke.draw_pass_1 = puff
	return smoke


## Glow over the lake, its light, and sparks thrown up by it.
func _fire() -> void:
	fire = Props.lamp(vents,Vector3.ZERO,Color("#ff6a1f"),1300)
	fire.omni_attenuation = .9
	fire.light_specular = 0
	halo = MeshInstance3D.new()
	halo.mesh = QuadMesh.new()
	halo.mesh.size = Vector2(2000,1100)
	var paint := Kit.sprite(Kit.soft(),true)
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	paint.proximity_fade_enabled = true
	paint.proximity_fade_distance = 350
	halo.material_override = paint
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vents.add_child(halo)
	var motion := ParticleProcessMaterial.new()
	motion.direction = Vector3.UP
	motion.spread = 24
	motion.gravity = Vector3(3,-9.8,0)
	motion.initial_velocity_min = 45
	motion.initial_velocity_max = 100
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(90,1,90)
	motion.scale_min = .4
	motion.color_ramp = Kit.ramp(PackedColorArray([Color(4,2.2,.6),Color(3,.7,.08),Color(1,.08,0,0)]))
	embers = Kit.emitter(110,9.0,motion,Kit.sprite(Kit.soft(),true),Vector2.ONE*7)
	embers.local_coords = true
	embers.visibility_aabb = AABB(Vector3(-500,-60,-500),Vector3(1000,700,1000))
	embers.emitting = true
	vents.add_child(embers)


func _switch(index: int) -> void:
	active = index
	for child in vents.get_children():
		child.queue_free()
	sources.clear()
	fire = null
	halo = null
	embers = null
	if index<0:
		flight.relief.ground.set_shader_parameter("vent",Vector3(0,-1000000,0))
		return
	var v: Array = Terrain.main().volcanoes[index]
	for i in 4:
		var angle := TAU*i/3
		var offset: Vector3 = v[3]*cos(angle)+v[4]*sin(angle)
		var d: Vector3 = v[0] if i==0 else (v[0]+offset*230/Terrain.RADIUS).normalized()
		var point := surface(d)
		var emitter := _plume(i==0)
		vents.add_child(emitter)
		sources.append([point,World.tangent(point),emitter])
	_fire()
	var mat: ShaderMaterial = flight.relief.ground
	mat.set_shader_parameter("east",v[3])
	mat.set_shader_parameter("north",v[4])
	mat.set_shader_parameter("vent_reach",v[2])
	mat.set_shader_parameter("vent_level",Terrain.main().elevation_v(v[0])+LAKE)


func update(eye: Vector3, seconds: float, world_seed: int, fog: float) -> void:
	position = Vector3.ZERO
	var world: World = flight.world
	if last_seed!=world_seed:
		last_seed = world_seed
		quiet = false
		target = surface(search_site(world_seed))
	beacon.transform = Transform3D(World.tangent(target),world.local(target))
	var distance := eye.distance_to(beacon.position)
	beacon.visible = distance<25000
	flash.scale = Vector3.ONE*lerpf(.24,1,smoothstep(30,380,distance))
	var phase := fposmod(seconds,3.8)
	var on := phase<.25 or (phase>.48 and phase<.73) or (phase>.96 and phase<1.38)
	on = on and not quiet
	flash.visible = on
	var gain := 1.0-smoothstep(18000,25000,distance)
	gain *= 1.0-fog*smoothstep(300,2200,distance)*.95
	flash.material_override.albedo_color = Color(5,.28,.05,gain)
	lamp.light_energy = 12 if on else .15
	var list := Terrain.main().volcanoes
	var nearest := -1
	var closest := 34000.0
	for i in list.size():
		var range_m := world.radial(eye).distance_to(list[i][0]*Terrain.RADIUS)
		if range_m<closest:
			nearest = i
			closest = range_m
	if active!=nearest:
		_switch(nearest)
	if active<0:
		return
	var heat := activity(seconds,active)
	var origin: PackedFloat64Array = flight.relief.anchor
	var point: PackedFloat64Array = sources[0][0]
	var mat: ShaderMaterial = flight.relief.ground
	mat.set_shader_parameter("vent",Vector3(point[0]-origin[0],point[1]-origin[1],point[2]-origin[2]))
	mat.set_shader_parameter("pulse",heat)
	var lake := world.local(point)
	var upward: Vector3 = sources[0][1].y
	var dusk: float = lerpf(.16,1.0,flight.site.darkness)
	var flicker := .92+.08*sin(seconds*2.3)*sin(seconds*1.1+2.0)
	fire.position = lake+upward*170
	fire.light_energy = (7.0+16.0*heat)*dusk*flicker
	halo.position = lake+upward*200
	# The veil belongs to the view from outside; inside it would be a white-out.
	halo.material_override.albedo_color = Color(1,.27,.045,(.17+.30*heat)*dusk*flicker*smoothstep(350,1500,eye.distance_to(lake))*(1.0-fog*.8))
	embers.transform = Transform3D(sources[0][1],lake+upward*LAKE)
	embers.amount_ratio = .28+.72*heat
	for i in sources.size():
		var plume: GPUParticles3D = sources[i][2]
		plume.transform = Transform3D(sources[i][1],world.local(sources[i][0]))
		plume.amount_ratio = .16+.84*heat if i==0 else .22+.78*activity(seconds+i*24,active)
