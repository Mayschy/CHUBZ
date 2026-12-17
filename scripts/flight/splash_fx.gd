extends Node
## SplashFx merges nearby impacts and plays spray, foam and sound.

var flight: FlightSession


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
	var spray := GPUParticles3D.new()
	spray.amount = int(40+60*power*(.5+.25*Navigation.options.particles))
	spray.lifetime = 1.5+power*.5
	spray.one_shot = true
	spray.explosiveness = .9
	spray.visibility_aabb = AABB(Vector3(-20,-2,-20),Vector3(40,30,40))
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	motion.emission_ring_axis = Vector3.UP
	motion.emission_ring_radius = clampf(size*.22,.4,2.2)
	motion.emission_ring_inner_radius = motion.emission_ring_radius*.6
	motion.emission_ring_height = .1
	motion.direction = Vector3.UP
	motion.spread = 24
	motion.initial_velocity_min = 2.5*power+1
	motion.initial_velocity_max = 7.5*power+2
	motion.gravity = Vector3.DOWN*9.8
	motion.radial_accel_min = 1.2
	motion.radial_accel_max = 3.4
	motion.scale_min = .35
	motion.scale_max = 1.1+power*.5
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.colors = PackedColorArray([Color("#f4fbffa8"),Color("#cfe6ee00")])
	motion.color_ramp = fade
	spray.process_material = motion
	var drop := QuadMesh.new()
	drop.size = Vector2(.38,.38)
	var paint := StandardMaterial3D.new()
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	paint.vertex_color_use_as_albedo = true
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var soft := GradientTexture2D.new()
	soft.gradient = Gradient.new()
	soft.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0)])
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(.5,.5)
	soft.fill_to = Vector2(.5,1)
	paint.albedo_texture = soft
	drop.material = paint
	spray.draw_pass_1 = drop
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(spray)
	spray.emitting = true
	# Two foam rings run outward and fade.
	for k in 2:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = .93
		torus.outer_radius = 1.0
		torus.rings = 36
		torus.ring_segments = 4
		ring.mesh = torus
		var foam := StandardMaterial3D.new()
		foam.albedo_color = Color(.93,.97,1,.5)
		foam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		foam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.material_override = foam
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var start := clampf(size*.25,.5,2.5)*(1+k*.5)
		ring.scale = Vector3(start,.05,start)
		root.add_child(ring)
		var grow := create_tween().set_parallel()
		var reach := start+(4+5*power)*(1.4-k*.4)
		grow.tween_property(ring,"scale",Vector3(reach,.05,reach),2.4+k).set_delay(k*.25).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		grow.tween_property(foam,"albedo_color:a",0.0,2.4+k).set_delay(k*.25)
	Navigation.sound.splash(power)
	flight.splashes.append(now)
	get_tree().create_timer(4.5,false).timeout.connect(root.queue_free)
