extends "res://scripts/fx/sprite_kit.gd"
## Textures and tints of the engine and re-entry effects. Generated once and
## cached in static vars (no imported files).

static var _smoke: ImageTexture
static var _soft: GradientTexture2D
static var _streak: GradientTexture2D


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
	if not _soft:
		_soft = radial(Vector2i(64,64),Vector2(.35,.55),1)
	return _soft


## Thin bright line for sparks and droplets stretched along their velocity.
static func streak() -> Texture2D:
	if not _streak:
		_streak = radial(Vector2i(16,64),Vector2(.4,.6),.98)
	return _streak


static func emitter(amount: int, lifetime: float, process: ParticleProcessMaterial, material: Material, quad := Vector2.ONE) -> GPUParticles3D:
	return quads(amount,lifetime,process,material,quad,AABB(Vector3(-30,-30,-30),Vector3(60,60,60)))


static func daylight() -> Color:
	return hour([Color("#f2d2c0"),Color("#ffffff"),Color("#eec09c"),Color("#4a5670")])


static func tinted(base: Color) -> Color:
	return tint(base,daylight())