extends RefCounted
## Crash visuals for crash_debris.gd: flash, fireball, smoke column, a dust
## (or spray) cloud at the impact, sparks and embers, and smoke trails behind
## the flying pieces. Visual only: no physics, signals or counted nodes.

const Kit = preload("res://scripts/fx/water_kit.gd")


## Everything at the impact point. `fire` 0..1.3 grows with spilled
## propellant, `speed` is the impact speed, `wet` for a crash into a lake.
static func impact(host: Node3D, point: Vector3, up: Vector3, fire: float, speed: float, wet: bool) -> void:
	var root := Node3D.new()
	host.add_child(root)
	root.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,up)),point)
	var tree := host.get_tree()
	tree.create_timer(9.0,false).timeout.connect(root.queue_free)
	var hit := clampf(speed/30.0,.4,1.4)
	_flash(root,fire,hit)
	var lod := Kit.detail(point,3500.0)
	if lod<=0:
		return
	var n := Kit.density()*maxf(.35,lod)
	# Fireball: bright core that rolls up, darkens and turns into smoke.
	var ball := ParticleProcessMaterial.new()
	ball.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	ball.emission_sphere_radius = .6+.6*fire
	ball.direction = Vector3.UP
	ball.spread = 70
	ball.initial_velocity_min = 2+1.5*fire
	ball.initial_velocity_max = 3.5+3.5*fire
	ball.emission_shape_offset = Vector3.UP*(.8+.5*fire)
	ball.damping_min = 3
	ball.damping_max = 5
	ball.gravity = Vector3.UP*4.5
	ball.lifetime_randomness = .55
	ball.hue_variation_min = -.02
	ball.hue_variation_max = .03
	ball.angle_min = -180
	ball.angle_max = 180
	ball.angular_velocity_min = -40
	ball.angular_velocity_max = 40
	ball.scale_min = .8+.4*fire
	ball.scale_max = 1.3+.9*fire
	ball.scale_curve = Kit.curve([[0,.35],[.25,.9],[1,1.25]])
	ball.color_ramp = Kit.ramp(PackedColorArray([Color("#fff4c8"),Color("#ffc65e"),Color("#ff7a28"),Color("#c2481c"),Color(.23,.18,.15,.9),Color(.2,.19,.18,.55),Color(.2,.19,.18,0)]),
		PackedFloat32Array([0,.08,.2,.3,.42,.7,1]))
	var core := Kit.emitter(int((22+26*fire)*n)+6,1.6+.4*fire,ball,Kit.sprite(Kit.puff(),false,false,false,1.2),Vector2(1.8,1.8))
	root.add_child(core)
	Kit.burst(core,.95)
	# Glow layer over the fireball, additive so it reads at night.
	var glow_motion := ball.duplicate() as ParticleProcessMaterial
	glow_motion.color_ramp = Kit.ramp(PackedColorArray([Color(1,.85,.55,.9),Color(1,.5,.15,.5),Color(.6,.15,.05,0)]),PackedFloat32Array([0,.3,1]))
	var glow := Kit.emitter(int((6+8*fire)*n)+2,.8,glow_motion,Kit.sprite(Kit.puff(),true,false,false,1.2),Vector2(2.2,2.2))
	root.add_child(glow)
	Kit.burst(glow,.95)
	# Smoke column, lit by the sun, slowly drifting downwind.
	var column := ParticleProcessMaterial.new()
	column.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	column.emission_sphere_radius = 1.0+.5*fire
	column.direction = Vector3.UP
	column.spread = 25
	column.initial_velocity_min = 1.2
	column.initial_velocity_max = 3+2*fire
	column.damping_min = .4
	column.damping_max = .9
	column.gravity = Vector3(.55,1.0,.2)
	column.angle_min = -180
	column.angle_max = 180
	column.angular_velocity_min = -12
	column.angular_velocity_max = 12
	column.scale_min = 1.8
	column.scale_max = 3.2+1.2*fire
	column.scale_curve = Kit.curve([[0,.3],[.5,.8],[1,1.0]])
	var dark := Color(.16,.15,.14) if not wet else Color(.78,.8,.82)
	column.color_ramp = Kit.ramp(PackedColorArray([Color(dark,0),Color(dark,.78),Color(dark.lightened(.25),.45),Color(dark.lightened(.35),0)]),
		PackedFloat32Array([0,.08,.55,1]))
	var smoke := Kit.emitter(int((10+12*fire)*n)+3,5.5,column,Kit.sprite(Kit.puff(),false,true,false,1.5),Vector2(2.2,2.2))
	root.add_child(smoke)
	Kit.burst(smoke,.55,.15)
	# Ground dust (or lake spray) rolling outwards along the surface.
	var roll := ParticleProcessMaterial.new()
	roll.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	roll.emission_ring_axis = Vector3.UP
	roll.emission_ring_radius = 1.2
	roll.emission_ring_inner_radius = .4
	roll.emission_ring_height = .2
	roll.direction = Vector3.UP
	roll.spread = 20
	roll.initial_velocity_min = .3
	roll.initial_velocity_max = 1.5+hit
	roll.radial_velocity_min = 4*hit
	roll.radial_velocity_max = 9*hit
	roll.damping_min = 2.5
	roll.damping_max = 4
	roll.gravity = Vector3(.3,.15,0)
	roll.angle_min = -180
	roll.angle_max = 180
	roll.angular_velocity_min = -20
	roll.angular_velocity_max = 20
	roll.scale_min = 1.5
	roll.scale_max = 2.8
	roll.scale_curve = Kit.curve([[0,.35],[.4,.85],[1,1.15]])
	var soil := Color(.56,.49,.39) if not wet else Color(.94,.96,.98)
	var thick := .85 if not wet else .5
	roll.color_ramp = Kit.ramp(PackedColorArray([Color(soil,0),Color(soil,thick),Color(soil,thick*.5),Color(soil,0)]),PackedFloat32Array([0,.05,.5,1]))
	var dust := Kit.emitter(int((22+18*hit)*n)+6,4.2,roll,Kit.sprite(Kit.puff(),false,true,false,1.2),Vector2(2.4,2.4))
	root.add_child(dust)
	Kit.burst(dust,.92)
	# Thrown clods / water chunks on arcs.
	var clods := ParticleProcessMaterial.new()
	clods.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	clods.emission_sphere_radius = .8
	clods.direction = Vector3.UP
	clods.spread = 55
	clods.initial_velocity_min = 3
	clods.initial_velocity_max = 6+5*hit
	clods.gravity = Vector3.DOWN*9.8
	clods.scale_min = .4
	clods.scale_max = 1.1
	clods.angle_min = -180
	clods.angle_max = 180
	clods.color = Color(.3,.25,.2) if not wet else Kit.tinted(Color(.92,.96,1,.85))
	clods.alpha_curve = Kit.curve([[0,1],[.8,1],[1,0]])
	var chunks := Kit.emitter(int((16+16*hit)*n),1.4,clods,Kit.sprite(Kit.puff(),false,not wet),Vector2(.3,.3))
	root.add_child(chunks)
	Kit.burst(chunks,.9)
	# Sparks: hot streaks along their flight, then embers that fall slower.
	var arc := ParticleProcessMaterial.new()
	arc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	arc.emission_sphere_radius = .5
	arc.direction = Vector3.UP
	arc.spread = 80
	arc.initial_velocity_min = 6
	arc.initial_velocity_max = 12+8*hit
	arc.gravity = Vector3.DOWN*9.8
	arc.damping_min = .3
	arc.damping_max = 1.2
	arc.scale_min = .6
	arc.scale_max = 1.3
	arc.color_ramp = Kit.ramp(PackedColorArray([Color(1,.97,.85),Color(1,.78,.35),Color(1,.4,.1),Color(.7,.12,.02,0)]),PackedFloat32Array([0,.25,.65,1]))
	var sparks := Kit.emitter(int((60+70*hit)*n*(.4 if wet else 1.0))+6,1.1,arc,Kit.sprite(Kit.streak(),false,false,true),Vector2(.07,.5))
	sparks.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	sparks.randomness = .6
	root.add_child(sparks)
	Kit.burst(sparks,.92)
	if not wet:
		var drift := arc.duplicate() as ParticleProcessMaterial
		drift.initial_velocity_min = 2
		drift.initial_velocity_max = 6+3*fire
		drift.gravity = Vector3.DOWN*4.5
		drift.damping_min = 1
		drift.damping_max = 2
		drift.color_ramp = Kit.ramp(PackedColorArray([Color(1,.85,.5),Color(1,.45,.12),Color(.6,.1,0,0)]),PackedFloat32Array([0,.5,1]))
		var embers := Kit.emitter(int((14+20*fire)*n)+3,2.6,drift,Kit.sprite(Kit.dot()),Vector2(.16,.16))
		embers.randomness = .6
		root.add_child(embers)
		Kit.burst(embers,.6,.1)


static func _flash(root: Node3D, fire: float, hit: float) -> void:
	var lamp := OmniLight3D.new()
	root.add_child(lamp)
	lamp.position = Vector3.UP*1.5
	lamp.light_color = Color("#ffb566")
	lamp.light_energy = 10+8*fire
	lamp.omni_range = 18+14*fire
	lamp.shadow_enabled = false
	var fade := root.create_tween()
	fade.tween_property(lamp,"light_energy",2.0+2*fire,.25)
	fade.tween_property(lamp,"light_energy",0.0,.9)
	fade.tween_callback(lamp.queue_free)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var paint := Kit.sprite(Kit.dot(),true,false,false,2.5)
	paint.vertex_color_use_as_albedo = false
	paint.albedo_color = Color(1,.86,.6,1)
	quad.material = paint
	var flare := MeshInstance3D.new()
	flare.mesh = quad
	flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flare.position = Vector3.UP*1.2
	var span := (3.0+2.5*fire)*(.7+.3*hit)
	flare.scale = Vector3.ONE*span*.5
	root.add_child(flare)
	var pop := root.create_tween().set_parallel()
	pop.tween_property(flare,"scale",Vector3.ONE*span*1.6,.4).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	pop.tween_property(paint,"albedo_color:a",0.0,.4).set_ease(Tween.EASE_IN)
	pop.chain().tween_callback(flare.queue_free)


## Smoke (and, from fuelled pieces, fire) streaming behind a flying piece.
## World-space particles so the trail stays where the piece has been.
static func trail(piece: Node3D, up: Vector3, fire: float, index: int, wet: bool) -> void:
	var lod := Kit.detail(piece.global_position,2500.0)
	if lod<=0 or Kit.quality()==0 and index%2==1:
		return
	var n := Kit.density()*maxf(.4,lod)
	var tree := piece.get_tree()
	var smoke_motion := ParticleProcessMaterial.new()
	smoke_motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	smoke_motion.emission_sphere_radius = .35
	smoke_motion.direction = up
	smoke_motion.spread = 40
	smoke_motion.initial_velocity_min = .2
	smoke_motion.initial_velocity_max = .9
	smoke_motion.damping_min = .5
	smoke_motion.damping_max = 1.2
	smoke_motion.gravity = up*.9+Vector3(.35,0,.1)
	smoke_motion.angle_min = -180
	smoke_motion.angle_max = 180
	smoke_motion.angular_velocity_min = -25
	smoke_motion.angular_velocity_max = 25
	smoke_motion.scale_min = .6
	smoke_motion.scale_max = 1.1
	smoke_motion.scale_curve = Kit.curve([[0,.3],[1,1.0]])
	var tone := Color(.2,.19,.18) if not wet else Color(.85,.87,.9)
	smoke_motion.color_ramp = Kit.ramp(PackedColorArray([Color(tone,0),Color(tone,.62),Color(tone.lightened(.3),0)]),PackedFloat32Array([0,.1,1]))
	var smoke := Kit.emitter(int(36*n)+6,2.2,smoke_motion,Kit.sprite(Kit.puff(),false,true),Vector2(1.5,1.5),false)
	smoke.visibility_aabb = AABB(Vector3(-60,-60,-60),Vector3(120,120,120))
	piece.add_child(smoke)
	smoke.emitting = true
	var stop_after := randf_range(2.5,4.5) if not wet else 1.2
	tree.create_timer(stop_after,false).timeout.connect(smoke.set.bind("emitting",false))
	if wet or fire<.25 or index%2==1:
		return
	var flame_motion := smoke_motion.duplicate() as ParticleProcessMaterial
	flame_motion.emission_sphere_radius = .3
	flame_motion.initial_velocity_max = .6
	flame_motion.gravity = up*2.0
	flame_motion.scale_curve = Kit.curve([[0,1],[1,.3]])
	flame_motion.color_ramp = Kit.ramp(PackedColorArray([Color(1,.92,.6,.95),Color(1,.55,.15,.7),Color(.5,.12,.03,0)]),PackedFloat32Array([0,.4,1]))
	var flame := Kit.emitter(int(24*n)+4,.45,flame_motion,Kit.sprite(Kit.puff(),true),Vector2(1.0,1.0),false)
	flame.visibility_aabb = AABB(Vector3(-40,-40,-40),Vector3(80,80,80))
	piece.add_child(flame)
	flame.emitting = true
	tree.create_timer(randf_range(1.2,2.4)*minf(1.0,fire+.3),false).timeout.connect(flame.set.bind("emitting",false))
