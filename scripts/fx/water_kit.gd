extends RefCounted
## Shared pieces for the water and debris effects (splash_fx.gd, crash_debris.gd):
## procedural sprite textures, ramps, curves, particle materials, the particle
## quality setting and a distance-based level of detail. Everything is
## generated once and cached in static vars (no imported files).

static var _puff: ImageTexture
static var _haze: ImageTexture
static var _dot: GradientTexture2D
static var _streak: GradientTexture2D


## Particle quality 0..3 from the graphics options (2 when unavailable).
static func quality() -> int:
	var loop := Engine.get_main_loop() as SceneTree
	var nav: Node = loop.root.get_node_or_null("Navigation") if loop else null
	if nav and nav.get("options") is Dictionary:
		return clampi(int(nav.options.get("particles",2)),0,3)
	return 2


## Count multiplier for the particle quality setting.
static func density() -> float:
	return [.35,.6,1.0,1.4][quality()]


## 1 near the active camera, falling to 0 at `far` metres (0 = skip the effect).
static func detail(point: Vector3, far := 2600.0) -> float:
	var loop := Engine.get_main_loop() as SceneTree
	var view := loop.root.get_viewport().get_camera_3d() if loop else null
	if view==null:
		return 1.0
	var d := view.global_position.distance_to(point)
	return clampf(1.0-(d-150.0)/(far-150.0),0.0,1.0)


## Soft, cloudy puff: radial falloff broken up by fractal noise.
static func puff() -> Texture2D:
	if _puff:
		return _puff
	var n := 128
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = 1307
	noise.frequency = .045
	noise.fractal_octaves = 4
	var field := noise.get_image(n,n,false,false,true)
	var img := Image.create(n,n,false,Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var p := Vector2(x+.5,y+.5)/n*2.0-Vector2.ONE
			var r := p.length()
			var cloud := field.get_pixel(x,y).r
			var edge := 1.0-smoothstep(.15+.25*cloud,1.0,r)
			var a := clampf(edge*edge*(.5+.9*cloud)*1.25,0,1)
			var shade := .74+.26*cloud
			img.set_pixel(x,y,Color(shade,shade,shade,a*a*(3.0-2.0*a)))
	img.generate_mipmaps()
	_puff = ImageTexture.create_from_image(img)
	return _puff


## Very soft cloud for mist and steam: smooth falloff, faint inner texture.
static func haze() -> Texture2D:
	if _haze:
		return _haze
	var n := 96
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = 4411
	noise.frequency = .05
	noise.fractal_octaves = 3
	var field := noise.get_image(n,n,false,false,true)
	var img := Image.create(n,n,false,Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var p := Vector2(x+.5,y+.5)/n*2.0-Vector2.ONE
			var fall := clampf(1.0-p.length(),0,1)
			var cloud := field.get_pixel(x,y).r
			img.set_pixel(x,y,Color(1,1,1,clampf(fall*fall*(.55+.7*cloud),0,1)))
	img.generate_mipmaps()
	_haze = ImageTexture.create_from_image(img)
	return _haze


## Plain radial gradient dot.
static func dot() -> Texture2D:
	if _dot:
		return _dot
	_dot = GradientTexture2D.new()
	_dot.width = 64
	_dot.height = 64
	_dot.gradient = Gradient.new()
	_dot.gradient.offsets = PackedFloat32Array([0,.3,1])
	_dot.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,.6),Color(1,1,1,0)])
	_dot.fill = GradientTexture2D.FILL_RADIAL
	_dot.fill_from = Vector2(.5,.5)
	_dot.fill_to = Vector2(.5,1)
	return _dot


## Thin bright line for sparks and droplets stretched along their velocity.
static func streak() -> Texture2D:
	if _streak:
		return _streak
	_streak = GradientTexture2D.new()
	_streak.width = 16
	_streak.height = 64
	_streak.gradient = Gradient.new()
	_streak.gradient.offsets = PackedFloat32Array([0,.45,1])
	_streak.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,.55),Color(1,1,1,0)])
	_streak.fill = GradientTexture2D.FILL_RADIAL
	_streak.fill_from = Vector2(.5,.5)
	_streak.fill_to = Vector2(.5,.98)
	return _streak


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
## sparks, `lit` for smoke and spray that should take the sun.
## `soft` > 0 fades the sprite where it meets the ground or water (metres).
static func sprite(tex: Texture2D, additive := false, lit := false, align := false, soft := 0.0) -> StandardMaterial3D:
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
	if soft>0:
		m.proximity_fade_enabled = true
		m.proximity_fade_distance = soft
	return m


## A GPUParticles3D with a quad draw pass, no shadows and a far fade.
static func emitter(amount: int, lifetime: float, process: ParticleProcessMaterial, material: Material, quad := Vector2.ONE, local := true) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.amount = maxi(1,amount)
	e.lifetime = lifetime
	e.emitting = false
	e.local_coords = local
	e.process_material = process
	var mesh := QuadMesh.new()
	mesh.size = quad
	mesh.material = material
	e.draw_pass_1 = mesh
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = AABB(Vector3(-30,-10,-30),Vector3(60,50,60))
	e.visibility_range_end = 2600
	e.visibility_range_end_margin = 500
	e.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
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


## Light tint for unlit spray and fire glow so it sits right at dawn, day,
## dusk and night without paying for per-light passes on big sprites.
static func daylight() -> Color:
	var loop := Engine.get_main_loop() as SceneTree
	var nav: Node = loop.root.get_node_or_null("Navigation") if loop else null
	var phase: float = nav.local_phase()*4.0 if nav else 1.0
	var i := floori(phase)%4
	var palette := [Color("#f2d6c6"),Color("#ffffff"),Color("#eec4a4"),Color("#56627c")]
	return palette[i].lerp(palette[(i+1)%4], smoothstep(0,1,phase-i))


static func tinted(base: Color) -> Color:
	var light := daylight()
	return Color(base.r*light.r,base.g*light.g,base.b*light.b,base.a)


## Flat overlay quad on the water: ShaderMaterial, no shadows, far fade.
static func sheet(shader: Shader, extent: float) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(extent,extent)*2.0
	var m := MeshInstance3D.new()
	m.mesh = plane
	var paint := ShaderMaterial.new()
	paint.shader = shader
	# Under every other transparent effect: the sheet writes no depth, so a
	# crown or spray sorted before it would be painted over.
	paint.render_priority = -8
	m.material_override = paint
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visibility_range_end = 2600
	m.visibility_range_end_margin = 500
	m.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return m
