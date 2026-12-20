extends RefCounted
## Shared building blocks for flight effects: procedural sprite textures,
## ramps, curves, particle materials and the particle quality setting.
## Everything is generated once and cached in static vars (no imported files).

static var _smoke: ImageTexture
static var _soft: GradientTexture2D
static var _streak: GradientTexture2D


## Particle quality 0..3 from the graphics options (2 when unavailable).
static func quality() -> int:
	var loop := Engine.get_main_loop() as SceneTree
	var nav: Node = loop.root.get_node_or_null("Navigation") if loop else null
	if nav and nav.get("options") is Dictionary:
		return clampi(int(nav.options.get("particles",2)),0,3)
	return 2


## Soft, cloudy puff: radial falloff broken up by fractal noise.
static func smoke() -> Texture2D:
	if _smoke:
		return _smoke
	var n := 128
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = 1307
	noise.frequency = .03
	noise.fractal_octaves = 3
	var img := Image.create(n,n,false,Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var p := Vector2(x+.5,y+.5)/n*2.0-Vector2.ONE
			var r := p.length()
			var cloud := noise.get_noise_2d(x,y)*.5+.5
			var edge := 1.0-smoothstep(.35+.25*cloud,1.0,r)
			var a := clampf(edge*(.45+.85*cloud),0,1)
			# Lit from above: bright tops, greyer bellies.
			var shade := (.8+.2*cloud)*lerpf(1.06,.74,smoothstep(-.6,.8,p.y))
			img.set_pixel(x,y,Color(shade,shade,shade,a*a*(3.0-2.0*a)))
	img.generate_mipmaps()
	_smoke = ImageTexture.create_from_image(img)
	return _smoke


## Plain radial gradient dot.
static func soft() -> Texture2D:
	if _soft:
		return _soft
	_soft = GradientTexture2D.new()
	_soft.width = 64
	_soft.height = 64
	_soft.gradient = Gradient.new()
	_soft.gradient.offsets = PackedFloat32Array([0,.35,1])
	_soft.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,.55),Color(1,1,1,0)])
	_soft.fill = GradientTexture2D.FILL_RADIAL
	_soft.fill_from = Vector2(.5,.5)
	_soft.fill_to = Vector2(.5,1)
	return _soft


## Thin bright line for sparks and droplets stretched along their velocity.
static func streak() -> Texture2D:
	if _streak:
		return _streak
	_streak = GradientTexture2D.new()
	_streak.width = 16
	_streak.height = 64
	_streak.gradient = Gradient.new()
	_streak.gradient.offsets = PackedFloat32Array([0,.4,1])
	_streak.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,.6),Color(1,1,1,0)])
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
static func emitter(amount: int, lifetime: float, process: ParticleProcessMaterial, material: Material, quad := Vector2.ONE) -> GPUParticles3D:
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
	e.visibility_aabb = AABB(Vector3(-30,-30,-30),Vector3(60,60,60))
	return e


## Fire-and-forget one-shot: frees itself when done.
static func burst(e: GPUParticles3D, explosiveness := .9) -> void:
	e.one_shot = true
	e.explosiveness = explosiveness
	e.finished.connect(e.queue_free)
	e.emitting = true


## Light tint for unlit smoke and spray so it sits right at dawn, day, dusk
## and night without paying for per-light passes on big sprites.
static func daylight() -> Color:
	var loop := Engine.get_main_loop() as SceneTree
	var nav: Node = loop.root.get_node_or_null("Navigation") if loop else null
	var phase: float = nav.local_phase()*4.0 if nav else 1.0
	var i := floori(phase)%4
	var palette := [Color("#f2d2c0"),Color("#ffffff"),Color("#eec09c"),Color("#4a5670")]
	return palette[i].lerp(palette[(i+1)%4], smoothstep(0,1,phase-i))


static func tinted(base: Color) -> Color:
	var light := daylight()
	return Color(base.r*light.r,base.g*light.g,base.b*light.b,base.a)
