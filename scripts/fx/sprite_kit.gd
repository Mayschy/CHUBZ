extends RefCounted
## Base of the effect kits (fx_kit.gd, water_kit.gd): particle quality, radial
## dots, ramps, curves, sprite materials and emitters. The kits add their own
## textures, light palettes and emitter bounds.


## Particle quality 0..3 from the graphics options (2 when unavailable).
static func quality() -> int:
	var loop := Engine.get_main_loop() as SceneTree
	var nav: Node = loop.root.get_node_or_null("Navigation") if loop else null
	if nav and nav.get("options") is Dictionary:
		return clampi(int(nav.options.get("particles",2)),0,3)
	return 2


## Radial gradient: `mid` is the offset and alpha of the middle stop, `reach` the
## end of the vertical radius.
static func radial(size: Vector2i, mid: Vector2, reach: float) -> GradientTexture2D:
	var t := GradientTexture2D.new()
	t.width = size.x
	t.height = size.y
	t.gradient = Gradient.new()
	t.gradient.offsets = PackedFloat32Array([0,mid.x,1])
	t.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,mid.y),Color(1,1,1,0)])
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(.5,.5)
	t.fill_to = Vector2(.5,reach)
	return t


static func ramp(colors: PackedColorArray, offsets := PackedFloat32Array()) -> GradientTexture1D:
	var t := GradientTexture1D.new()
	t.gradient = Gradient.new()
	if offsets.is_empty():
		for i in colors.size():
			offsets.append(float(i)/maxf(1,colors.size()-1))
	t.gradient.offsets = offsets
	t.gradient.colors = colors
	return t


## Curve through (t, value) pairs, values 0..1.
static func curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	for p in points:
		c.add_point(Vector2(p[0],p[1]))
	var t := CurveTexture.new()
	t.curve = c
	return t


## Camera-facing sprite material for particles. `additive` for fire and
## sparks, `lit` for smoke that should take the sun and night light, `blend_depth`
## (metres) fades the sprite where it cuts into the ground or the hull.
static func sprite(tex: Texture2D, additive := false, lit := false, align := false, blend_depth := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if align else BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if lit else BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if lit:
		m.roughness = 1.0
		m.metallic_specular = 0.0
		m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	m.disable_receive_shadows = true
	if blend_depth>0:
		m.proximity_fade_enabled = true
		m.proximity_fade_distance = blend_depth
	return m


## A GPUParticles3D with a quad draw pass and no shadows.
static func quads(amount: int, lifetime: float, process: ParticleProcessMaterial, material: Material, quad: Vector2, bounds: AABB) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.amount = maxi(1,amount)
	e.lifetime = lifetime
	e.emitting = false
	e.process_material = process
	var mesh := QuadMesh.new()
	mesh.size = quad
	mesh.material = material
	e.draw_pass_1 = mesh
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = bounds
	return e


## Fire-and-forget one-shot, optionally after a delay; frees itself when done.
static func burst(e: GPUParticles3D, explosiveness := .9, delay := 0.0) -> void:
	e.one_shot = true
	e.explosiveness = explosiveness
	e.finished.connect(e.queue_free)
	if delay<=0:
		e.emitting = true
	else:
		# Bound to the emitter itself so the connection dies with it.
		e.get_tree().create_timer(delay,false).timeout.connect(e.set.bind("emitting",true))


## Tint from four stops: dawn, day, dusk, night. Unlit smoke and spray sit right
## at any hour without paying for per-light passes on big sprites.
static func hour(palette: Array) -> Color:
	var loop := Engine.get_main_loop() as SceneTree
	var nav: Node = loop.root.get_node_or_null("Navigation") if loop else null
	var phase: float = nav.local_phase()*4.0 if nav else 1.0
	var i := floori(phase)%4
	return palette[i].lerp(palette[(i+1)%4], smoothstep(0,1,phase-i))


static func tint(base: Color, light: Color) -> Color:
	return Color(base.r*light.r,base.g*light.g,base.b*light.b,base.a)
