class_name StationSite
extends Node3D
## v0.0.20: the buildings of one ground station, built in code (no model file).
## Local frame: y up, the asphalt pad centred on the origin with its surface at
## y = 0 (the plateau level, Stations.level). The rocket stands on the terrain
## height field there; only the props below have their own collisions.
##
## Layout (metres): pad ±Stations.PAD, fuel pump on the west edge (PUMP),
## tank farm behind it, beacon mast on the north-east corner, sign and hut
## south of the pad.

const PUMP := Vector3(-36.0, 0, 0)          # pump stand (inside the west edge)
const NOZZLE := Vector3(-35.35, 1.05, 0)    # where the hose leaves the pump
const TANK := Vector3(-49.0, 0, 0)
const MAST := Vector3(46.0, 0, -46.0)
const MAST_HEIGHT := 16.0
const SIGN := Vector3(18.0, 0, 47.0)
const HUT := Vector3(-24.0, 0, 50.0)
const BEAM_HEIGHT := 700.0
const ASPHALT := Color("#3b3d40")
const PAINT := Color("#ecebe3")
const YELLOW := Color("#f2c230")
const ORANGE := Color("#f29a2e")
const STEEL := Color("#58697a")
const WHITE := Color("#e9eef0")
const TEAL := Color("#4fe0c8")
const RED := Color("#ff4b3a")

var station: Dictionary
## Materials the station node animates: blinking strobe, edge lights, pump screen.
var strobe: StandardMaterial3D
var glow: StandardMaterial3D
var lamps: StandardMaterial3D
var beam: StandardMaterial3D
var screen: Label3D
var pump_lamp: StandardMaterial3D
var night_lights: Array[OmniLight3D] = []
var solid: StaticBody3D
static var _grain: NoiseTexture2D


func build(info: Dictionary) -> void:
	station = info
	name = "Site_%s" % String(info.id)
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	solid = StaticBody3D.new()
	solid.name = "StationProps"
	solid.collision_layer = 1
	solid.physics_material_override = PhysicsMaterial.new()
	solid.physics_material_override.friction = .9
	add_child(solid)
	_pad()
	_lights()
	_fuel()
	_mast()
	_sign()
	_hut()


# ---------------------------------------------------------------- helpers


func _mat(color: Color, rough := .6, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


func _glow(color: Color, energy := 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _mesh(mesh: Mesh, at: Vector3, mat: Material, far := 4000.0, parent: Node3D = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.material_override = mat
	if far > 0.0:
		node.visibility_range_end = far
		node.visibility_range_end_margin = far * .1
	(parent if parent else self).add_child(node)
	return node


func _box(size: Vector3, at: Vector3, mat: Material, collide := false, far := 4000.0) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := _mesh(mesh, at, mat, far)
	if collide:
		_collider(BoxShape3D.new(), at, Basis(), size)
	return node


func _cylinder(radius: float, height: float, at: Vector3, mat: Material, collide := false, top := -1.0, far := 4000.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top < 0.0 else top
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 20
	var node := _mesh(mesh, at, mat, far)
	if collide:
		var shape := CylinderShape3D.new()
		shape.radius = radius
		shape.height = height
		_collider(shape, at, Basis())
	return node


func _collider(shape: Shape3D, at: Vector3, basis: Basis, size := Vector3.ZERO) -> void:
	if shape is BoxShape3D:
		shape.size = size
	var holder := CollisionShape3D.new()
	holder.shape = shape
	holder.transform = Transform3D(basis, at)
	solid.add_child(holder)


func _text(text: String, at: Vector3, px: float, color: Color, yaw := 0.0, flat := false) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = SetDressing.font("bold")
	label.font_size = 128
	label.pixel_size = px
	label.modulate = color
	label.outline_size = 0
	label.position = at
	label.rotation = Vector3(-PI / 2 if flat else 0.0, yaw, 0)
	label.double_sided = false
	label.shaded = true
	label.visibility_range_end = 3000.0
	add_child(label)
	return label


static func grain() -> NoiseTexture2D:
	if _grain == null:
		_grain = NoiseTexture2D.new()
		_grain.width = 512
		_grain.height = 512
		_grain.seamless = true
		var noise := FastNoiseLite.new()
		noise.frequency = .09
		noise.fractal_octaves = 4
		_grain.noise = noise
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color("#8f8f8f"), Color.WHITE])
		_grain.color_ramp = ramp
	return _grain


# ---------------------------------------------------------------- pad


func _pad() -> void:
	var half: float = Stations.PAD
	var tar := _mat(ASPHALT, .93)
	tar.albedo_texture = grain()
	tar.uv1_triplanar = true
	tar.uv1_scale = Vector3.ONE * .35
	tar.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# The terrain is drawn 3.5 cm low here (terrain_view.gd): the slab top is
	# 1 cm above the collision surface, its skirt hides below the ground.
	_box(Vector3(half * 2, .3, half * 2), Vector3(0, -.14, 0), tar, false, 0.0)
	# Concrete apron strip around the asphalt.
	var kerb := _mat(Color("#8d8a82"), .9)
	for side in [-1, 1]:
		_box(Vector3(half * 2 + 3, .28, 1.5), Vector3(0, -.13, side * (half + .75)), kerb, false, 0.0)
		_box(Vector3(1.5, .28, half * 2), Vector3(side * (half + .75), -.13, 0), kerb, false, 0.0)
	var paint := _mat(PAINT, .7)
	var yellow := _mat(YELLOW, .65)
	var line := .022
	# Edge line and corner chevrons.
	for side in [-1, 1]:
		_box(Vector3(half * 2 - 2, .02, .45), Vector3(0, line, side * (half - 1.2)), paint, false, 0.0)
		_box(Vector3(.45, .02, half * 2 - 2), Vector3(side * (half - 1.2), line, 0), paint, false, 0.0)
	# Touchdown circle.
	var ring := TorusMesh.new()
	ring.inner_radius = 14.0
	ring.outer_radius = 15.2
	ring.rings = 96
	ring.ring_segments = 4
	var circle := _mesh(ring, Vector3(0, line, 0), yellow, 0.0)
	circle.scale = Vector3(1, .02, 1)
	var inner := TorusMesh.new()
	inner.inner_radius = 6.6
	inner.outer_radius = 7.0
	inner.rings = 64
	inner.ring_segments = 4
	_mesh(inner, Vector3(0, line, 0), paint, 0.0).scale = Vector3(1, .02, 1)
	# Big H, readable from the air (north-south bars).
	_box(Vector3(1.8, .02, 16), Vector3(-5, line + .002, 0), paint, false, 0.0)
	_box(Vector3(1.8, .02, 16), Vector3(5, line + .002, 0), paint, false, 0.0)
	_box(Vector3(8.2, .02, 1.8), Vector3(0, line + .002, 0), paint, false, 0.0)
	# Hazard stripes by the pump and painted name.
	for k in 6:
		var stripe := _box(Vector3(.6, .02, 5), Vector3(-30.0 - k * 1.2, line, 0), yellow, false)
		stripe.rotation.y = .5
	_text(String(station.title).trim_suffix(" Station").to_upper(), Vector3(0, line + .01, 24), .045, PAINT, 0.0, true)
	_text("<  FUEL", Vector3(-24, line + .01, -5), .03, YELLOW, 0.0, true)


func _lights() -> void:
	var half: float = Stations.PAD
	lamps = _glow(Color("#ffcf6a"), 3.0)
	var green := _glow(Color("#5dff9a"), 3.0)
	var post := _mat(Color("#2a3138"), .5, .4)
	var cap := SphereMesh.new()
	cap.radius = .22
	cap.height = .44
	var stem := CylinderMesh.new()
	stem.top_radius = .07
	stem.bottom_radius = .1
	stem.height = .5
	for k in 9:
		var t := -half + k * half / 4.0
		for spot in [Vector3(t, 0, -half - .1), Vector3(t, 0, half + .1), Vector3(-half - .1, 0, t), Vector3(half + .1, 0, t)]:
			_mesh(stem, spot + Vector3.UP * .25, post, 3000.0)
			# Green marks the corners, amber the edges, like a real helipad.
			var corner: bool = absf(spot.x) > half - .5 and absf(spot.z) > half - .5
			_mesh(cap, spot + Vector3.UP * .55, green if corner else lamps, 8000.0)
	for at in [Vector3(-38, 7, -6), Vector3(20, 7, 44)]:
		var lamp := OmniLight3D.new()
		lamp.position = at
		lamp.omni_range = 28
		lamp.light_color = Color("#ffd9a0")
		lamp.light_energy = 0.0
		lamp.visible = false
		add_child(lamp)
		night_lights.append(lamp)


# ---------------------------------------------------------------- fuel


func _fuel() -> void:
	var white := _mat(WHITE, .45, .15)
	var orange := _mat(ORANGE, .5, .1)
	var steel := _mat(STEEL, .4, .55)
	var dark := _mat(Color("#1d262d"), .5, .2)
	# Tank on two saddles, axis along z.
	var tank := _cylinder(1.4, 8.0, TANK + Vector3(0, 2.15, 0), white, false)
	tank.rotation.x = PI / 2
	var shell := CylinderShape3D.new()
	shell.radius = 1.4
	shell.height = 8.0
	_collider(shell, TANK + Vector3(0, 2.15, 0), Basis(Vector3.RIGHT, PI / 2))
	for z in [-3.9, 3.9]:
		var cap := SphereMesh.new()
		cap.radius = 1.4
		cap.height = 1.4
		_mesh(cap, TANK + Vector3(0, 2.15, z), white).scale = Vector3(1, 1, .55 if z > 0 else .55)
	var band := _cylinder(1.43, .5, TANK + Vector3(0, 2.15, 0), orange)
	band.rotation.x = PI / 2
	for z in [-2.6, 2.6]:
		_box(Vector3(2.4, .9, .5), TANK + Vector3(0, .45, z), steel, true)
	_text("FUEL", TANK + Vector3(1.43, 2.3, 0), .016, Color("#20303a"), PI / 2)
	_text("NO SMOKING\nNO ROCKETS", TANK + Vector3(1.43, 1.45, 0), .006, ORANGE, PI / 2)
	# Pipe from the tank to the pump.
	var pipe := _cylinder(.12, PUMP.x - TANK.x - 1.2, (TANK + PUMP) * .5 + Vector3(.6, .35, 0), steel)
	pipe.rotation.z = PI / 2
	_box(Vector3(.3, .35, .3), TANK + Vector3(1.45, .3, 0), steel)
	# Pump stand: base, body, screen, nozzle holster, hose coil, roof.
	_box(Vector3(2.0, .15, 1.6), PUMP + Vector3(0, .075, 0), _mat(Color("#9a968d"), .85), true)
	_box(Vector3(.7, 1.5, 1.0), PUMP + Vector3(0, .9, 0), orange, true)
	_box(Vector3(.72, .3, 1.02), PUMP + Vector3(0, 1.55, 0), white)
	_box(Vector3(.05, .42, .62), PUMP + Vector3(.36, 1.12, 0), dark)
	screen = _text("FREE\nFUEL", PUMP + Vector3(.39, 1.12, 0), .0032, Color("#7dffcf"), PI / 2)
	screen.shaded = false
	pump_lamp = _glow(TEAL, 2.5)
	var bulb := SphereMesh.new()
	bulb.radius = .09
	bulb.height = .18
	_mesh(bulb, PUMP + Vector3(0, 1.78, 0), pump_lamp)
	_box(Vector3(.14, .3, .16), NOZZLE + Vector3(-.02, -.1, .3), dark)
	var coil := TorusMesh.new()
	coil.inner_radius = .24
	coil.outer_radius = .32
	var hose := _mesh(coil, PUMP + Vector3(.37, .72, -.25), dark)
	hose.rotation.z = PI / 2
	for z in [-.75, .75]:
		_box(Vector3(.1, 2.6, .1), PUMP + Vector3(-.6, 1.3, z), steel, true)
	_box(Vector3(2.2, .1, 2.0), PUMP + Vector3(0, 2.65, 0), white)
	_box(Vector3(2.24, .14, .08), PUMP + Vector3(0, 2.62, 1.0), orange)
	_box(Vector3(2.24, .14, .08), PUMP + Vector3(0, 2.62, -1.0), orange)
	_text("HOLD  E", PUMP + Vector3(.39, 1.92, 0), .0034, Color("#ffcf6a"), PI / 2).shaded = false


# ---------------------------------------------------------------- beacon


func _mast() -> void:
	var red := _mat(Color("#d8432f"), .5)
	var white := _mat(WHITE, .5)
	var steel := _mat(STEEL, .4, .6)
	_box(Vector3(2.0, .3, 2.0), MAST + Vector3(0, .15, 0), _mat(Color("#8d8a82"), .9), true)
	var count := 8
	var piece := MAST_HEIGHT / count
	for k in count:
		_cylinder(.32 - k * .02, piece, MAST + Vector3(0, piece * (k + .5), 0), red if k % 2 == 0 else white, false, .3 - k * .02, 0.0)
	var pole := CylinderShape3D.new()
	pole.radius = .35
	pole.height = MAST_HEIGHT
	_collider(pole, MAST + Vector3(0, MAST_HEIGHT * .5, 0), Basis())
	for side in [-1, 1]:
		var guy := _cylinder(.025, 12.5, MAST + Vector3(side * 4.5, 6.0, 0), steel)
		guy.rotation.z = side * .62
	# Strobe: a lamp, a halo with a fixed screen size and a light column above
	# the mast that cuts through fog, so the station can be found from the air.
	strobe = _glow(RED, 6.0)
	var lamp := SphereMesh.new()
	lamp.radius = .45
	lamp.height = .9
	_mesh(lamp, MAST + Vector3(0, MAST_HEIGHT + .45, 0), strobe, 0.0)
	glow = StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	glow.fixed_size = true
	glow.disable_fog = true
	glow.no_depth_test = false
	glow.albedo_texture = _halo()
	glow.albedo_color = Color(1, .35, .25)
	var quad := QuadMesh.new()
	quad.size = Vector2(.06, .06)
	var halo := _mesh(quad, MAST + Vector3(0, MAST_HEIGHT + .45, 0), glow, 0.0)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.extra_cull_margin = 100000
	beam = StandardMaterial3D.new()
	beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.disable_fog = true
	beam.albedo_texture = _fade()
	beam.albedo_color = Color(TEAL, .5)
	var column := CylinderMesh.new()
	column.top_radius = 22.0
	column.bottom_radius = 1.2
	column.height = BEAM_HEIGHT
	column.radial_segments = 16
	column.cap_top = false
	column.cap_bottom = false
	var shaft := _mesh(column, MAST + Vector3(0, MAST_HEIGHT + BEAM_HEIGHT * .5, 0), beam, 0.0)
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shaft.extra_cull_margin = 2000


static func _halo() -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(.5, .5)
	tex.fill_to = Vector2(1, .5)
	tex.width = 64
	tex.height = 64
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, .35), Color(1, 1, 1, 0)])
	ramp.offsets = PackedFloat32Array([0, .25, 1])
	tex.gradient = ramp
	return tex


## Vertical fade for the light column (UV y runs top to bottom on the side).
static func _fade() -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.fill_from = Vector2(0, 1)
	tex.fill_to = Vector2(0, 0)
	tex.width = 4
	tex.height = 64
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 1, 1, .55), Color(1, 1, 1, .18), Color(1, 1, 1, 0)])
	ramp.offsets = PackedFloat32Array([0, .3, 1])
	tex.gradient = ramp
	return tex


# ---------------------------------------------------------------- sign and hut


func _sign() -> void:
	var steel := _mat(STEEL, .4, .5)
	var board := _mat(Color("#123c4a"), .55)
	var trim := _mat(ORANGE, .5)
	for x in [-3.6, 3.6]:
		_box(Vector3(.22, 4.2, .22), SIGN + Vector3(x, 2.1, 0), steel, true)
	_box(Vector3(8.2, 2.3, .2), SIGN + Vector3(0, 3.3, 0), board, true)
	_box(Vector3(8.4, .16, .24), SIGN + Vector3(0, 4.5, 0), trim)
	_box(Vector3(8.4, .16, .24), SIGN + Vector3(0, 2.1, 0), trim)
	var title: String = String(station.get("title", "Station")).to_upper()
	for face in [-1, 1]:
		var z: float = .11 * face
		var yaw: float = 0.0 if face < 0 else PI
		_text(title, SIGN + Vector3(0, 3.65, -z), .0058, Color("#f4f1e6"), yaw).shaded = false
		_text("FREE FUEL  ·  ELEV %d m  ·  PLEASE WIPE YOUR BOOTS" % int(station.get("level", 0)),
			SIGN + Vector3(0, 2.75, -z), .0024, Color("#ffcf6a"), yaw).shaded = false


func _hut() -> void:
	var wall := _mat(Color("#c9b58f"), .85)
	var roof := _mat(Color("#7a3b2c"), .7)
	var glass := _glow(Color("#ffd99a"), .6)
	_box(Vector3(6.0, 3.0, 4.0), HUT + Vector3(0, 1.5, 0), wall, true)
	var top := _box(Vector3(6.6, .25, 2.5), HUT + Vector3(0, 3.4, -1.0), roof)
	top.rotation.x = .45
	var back := _box(Vector3(6.6, .25, 2.5), HUT + Vector3(0, 3.4, 1.0), roof)
	back.rotation.x = -.45
	_box(Vector3(1.2, .8, .05), HUT + Vector3(-1.4, 1.8, -2.01), glass)
	_box(Vector3(1.2, .8, .05), HUT + Vector3(1.4, 1.8, -2.01), glass)
	_box(Vector3(.9, 2.0, .05), HUT + Vector3(0, 1.0, -2.01), _mat(Color("#2f4a57"), .6))
	_text(String(station.id).to_upper()+"\nOFFICE", HUT + Vector3(0, 2.6, -2.04), .0026, Color("#20303a"), PI)
	# A kettle-shaped chimney, because of course.
	_cylinder(.35, .6, HUT + Vector3(2.0, 3.9, .6), _mat(Color("#b8c2c8"), .3, .7))
	# Windsock.
	_cylinder(.06, 6.0, HUT + Vector3(-5.0, 3.0, 0), _mat(STEEL, .4, .5), true)
	var sock := _cylinder(.35, 1.8, HUT + Vector3(-4.1, 5.7, 0), _mat(ORANGE, .6), false, .15)
	sock.rotation.z = PI / 2 - .25


## Called every frame by the station node: strobe blink, lamps by day / night.
func animate(seconds: float, night: float) -> void:
	var on := fmod(seconds, 1.2) < .14
	strobe.emission_energy_multiplier = 14.0 if on else .6
	glow.albedo_color = Color(1, .35, .25, .95 if on else .14)
	beam.albedo_color = Color(TEAL, .32 + .3 * night)
	lamps.emission_energy_multiplier = 1.2 + 4.0 * night
	for lamp in night_lights:
		lamp.light_energy = 3.0 * night
		lamp.visible = night > .05
