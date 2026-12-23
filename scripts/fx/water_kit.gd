extends "res://scripts/fx/sprite_kit.gd"
## Textures, tints and a distance-based level of detail for the water and debris
## effects (splash_fx.gd, crash_debris.gd). Generated once and cached in static
## vars (no imported files).

static var _puff: ImageTexture
static var _haze: ImageTexture
static var _dot: GradientTexture2D
static var _streak: GradientTexture2D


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
	if not _dot:
		_dot = radial(Vector2i(64,64),Vector2(.3,.6),1)
	return _dot


## Thin bright line for sparks and droplets stretched along their velocity.
static func streak() -> Texture2D:
	if not _streak:
		_streak = radial(Vector2i(16,64),Vector2(.45,.55),.98)
	return _streak


## With a far fade.
static func emitter(amount: int, lifetime: float, process: ParticleProcessMaterial, material: Material, quad := Vector2.ONE, local := true) -> GPUParticles3D:
	var e := quads(amount,lifetime,process,material,quad,AABB(Vector3(-30,-10,-30),Vector3(60,50,60)))
	e.local_coords = local
	e.visibility_range_end = 2600
	e.visibility_range_end_margin = 500
	e.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return e


static func daylight() -> Color:
	return hour([Color("#f2d6c6"),Color("#ffffff"),Color("#eec4a4"),Color("#56627c")])


static func tinted(base: Color) -> Color:
	return tint(base,daylight())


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
