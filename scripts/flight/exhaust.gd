extends Node3D
## Scales plume, steam and ground dust with actual engine power and clearance.

@onready var settings := get_node("/root/Navigation")
var power: float = 0.0
var flame := ShaderMaterial.new()
var glow := OmniLight3D.new()
var jet: GPUParticles3D
var steam: GPUParticles3D


func _ready() -> void:
	var plume := MeshInstance3D.new()
	var shape := CylinderMesh.new()
	shape.height = 3
	shape.top_radius = 1
	shape.bottom_radius = 1
	shape.rings = 42
	shape.cap_bottom = false
	shape.cap_top = false
	plume.mesh = shape
	flame.shader = preload("res://scripts/flight/plume.gdshader")
	plume.material_override = flame
	plume.extra_cull_margin = 3
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plume)
	glow.light_color = Color("#ff9433")
	glow.omni_range = 5
	glow.light_energy = 0
	glow.position.y = -.19
	add_child(glow)
	jet = particles(false)
	steam = particles(true)


func particles(dust: bool) -> GPUParticles3D:
	var emitter := GPUParticles3D.new()
	emitter.amount = 94 if dust else 58
	emitter.lifetime = 1.55 if dust else .26
	emitter.emitting = false
	emitter.visibility_aabb = AABB(Vector3(-10,-8,-10),Vector3(20,18,20))
	emitter.local_coords = not dust
	emitter.top_level = dust
	var motion := ParticleProcessMaterial.new()
	motion.direction = Vector3.UP if dust else Vector3.DOWN
	motion.spread = 86 if dust else 10
	motion.gravity = Vector3.UP * 1.2 if dust else Vector3.ZERO
	motion.initial_velocity_min = 1 if dust else 7
	motion.initial_velocity_max = 4 if dust else 13
	motion.scale_min = .7 if dust else .08
	motion.scale_max = 2.15 if dust else .32
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.colors = PackedColorArray([Color("#cccac475") if dust else Color("#ffb34cb0"),Color(1,.82,.59,0)])
	motion.color_ramp = ramp
	emitter.process_material = motion
	var quad := QuadMesh.new()
	var paint := StandardMaterial3D.new()
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	paint.vertex_color_use_as_albedo = true
	paint.albedo_color = Color(1,1,1,.53) if dust else Color(1,.46,.12,.19)
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0)])
	fade.fill = GradientTexture2D.FILL_RADIAL
	fade.fill_from = Vector2(.5,.5)
	fade.fill_to = Vector2(.5,1)
	paint.albedo_texture = fade
	quad.material = paint
	emitter.draw_pass_1 = quad
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(emitter)
	return emitter


func drive(thrust: float, delta: float) -> void:
	power = move_toward(power,thrust,delta*5)
	flame.set_shader_parameter("power",power)
	glow.light_energy = power*(14 if settings.time_index==3 else 7)
	jet.emitting = power > .02
	var quality: float = .28+.24*settings.options.particles
	jet.amount_ratio = power*quality
	jet.speed_scale = .42 + power*.58
	var body := get_parent() as RocketBody
	var h := body.world.altitude(global_position)-body.shaper.elevation_v(body.world.radial(global_position)) if body else global_position.y
	var up := body.up() if body else Vector3.UP
	steam.global_position = global_position-up*(h-.1)
	steam.emitting = power > .05 and h < 3 and global_basis.y.dot(up) > .6
	steam.amount_ratio = quality * power * clampf(1-h/3,0,1)
