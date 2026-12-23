class_name StationSite
extends Node3D
## One ground station: its model comes from tools/build_stations.py (a different place for
## every region), this script adds the live parts: pump screen, beacon, pad lights.
## Local frame: y up, the pad centred on the origin with its surface at y = 0 (the plateau
## level, Stations.level). The rocket stands on the terrain height field there; only the
## buildings have their own collisions.

const PUMP := Vector3(-36.0, 0, 0)          # pump stand (inside the west edge)
const NOZZLE := Vector3(-35.35, 1.05, 0)    # where the hose leaves the pump
const MAST := Vector3(46.0, 0, -46.0)
const MAST_HEIGHT := 16.0
const BEAM_HEIGHT := 700.0
const NEAR := 6000.0                        # metres: farther away nothing here moves
const Props = preload("res://scripts/props.gd")
const TEAL := Color("#4fe0c8")
const RED := Color("#ff4b3a")
## Dust on the walls, what lies on the roofs, how much of it.
const COVER := {&"kettle": ["#8f8a72", "#ffffff", 0.0], &"polar": ["#dfeaf2", "#eaf4fa", .75],
	&"dune": ["#bf6f40", "#cf8450", .4], &"ridge": ["#6d6a66", "#5d5a57", .2], &"volcano": ["#4a4040", "#2c2626", .5]}

var station: Dictionary
var model: SiteModel
## Materials the station node animates: blinking strobe, edge lights, pump screen.
var strobe: StandardMaterial3D
var glow: StandardMaterial3D
var lamps: StandardMaterial3D
var beam: StandardMaterial3D
var screen: Label3D
var pump_lamp: StandardMaterial3D
var solid: StaticBody3D
static var _grain: NoiseTexture2D


func build(info: Dictionary) -> void:
	station = info
	name = "Site_%s" % String(info.id)
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	var look: Array = COVER[info.id]
	model = SiteModel.new()
	add_child(model.build(String(info.id), Color(String(look[0])), Color(String(look[1])), look[2]))
	solid = model.solid
	solid.name = "StationProps"
	_lights()
	_pump()
	_beacon()


func _mesh(mesh: Mesh, at: Vector3, mat: Material, far := 4000.0) -> MeshInstance3D:
	var node := Props.mesh(self, mesh, at, mat)
	if far > 0.0:
		node.visibility_range_end = far
		node.visibility_range_end_margin = far * .1
	return node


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


func _lights() -> void:
	var half: float = Stations.PAD
	lamps = Props.lit(Props.paint(Color("#ffcf6a")), Color("#ffcf6a"), 3.0)
	var green := Props.lit(Props.paint(Color("#5dff9a")), Color("#5dff9a"), 3.0)
	var stem := Props.tube(.12, .16, .5)
	var cap := SphereMesh.new()
	cap.radius = .22
	cap.height = .44
	cap.radial_segments = 16
	cap.rings = 8
	# Green marks the corners, amber the edges, like a real helipad.
	var spots := {stem: [], cap: [], &"corner": []}
	for k in 9:
		var t := -half + k * half / 4.0
		for spot in [Vector3(t, 0, -half - .1), Vector3(t, 0, half + .1), Vector3(-half - .1, 0, t), Vector3(half + .1, 0, t)]:
			spots[stem].append(spot + Vector3.UP * .25)
			var corner: bool = absf(spot.x) > half - .5 and absf(spot.z) > half - .5
			spots[&"corner" if corner else cap].append(spot + Vector3.UP * .55)
	_many(stem, spots[stem], Props.paint(Color("#2a3138"), .5, .4), 3000.0)
	_many(cap, spots[cap], lamps, 8000.0)
	_many(cap, spots[&"corner"], green, 8000.0)


func _many(mesh: Mesh, spots: Array, mat: Material, far: float) -> void:
	var crowd := MultiMesh.new()
	crowd.transform_format = MultiMesh.TRANSFORM_3D
	crowd.mesh = mesh
	crowd.instance_count = spots.size()
	for i in spots.size():
		crowd.set_instance_transform(i, Transform3D(Basis(), spots[i]))
	var node := MultiMeshInstance3D.new()
	node.multimesh = crowd
	node.material_override = mat
	node.visibility_range_end = far
	add_child(node)


func _pump() -> void:
	screen = Props.tag(self, "FREE\nFUEL", PUMP + Vector3(.39, 1.12, 0), 128, .0032, 0)
	screen.font = SetDressing.font("bold")
	screen.modulate = Color("#7dffcf")
	screen.rotation.y = PI / 2
	screen.double_sided = false
	screen.shaded = false
	screen.visibility_range_end = 60.0
	pump_lamp = Props.lit(Props.paint(TEAL), TEAL, 2.5)
	var bulb := SphereMesh.new()
	bulb.radius = .1
	bulb.height = .2
	_mesh(bulb, PUMP + Vector3(0, 1.84, 0), pump_lamp, 600.0)


## A lamp, a halo with a fixed screen size and a light column that cuts through fog, so
## the station can be found from the air.
func _beacon() -> void:
	strobe = Props.lit(Props.paint(RED), RED, 6.0)
	var lamp := SphereMesh.new()
	lamp.radius = .7
	lamp.height = 1.4
	_mesh(lamp, MAST + Vector3(0, MAST_HEIGHT + .2, 0), strobe, 0.0)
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


## Called every frame by the station node: strobe blink, lamps by day / night.
func animate(seconds: float, night: float) -> void:
	var on := fmod(seconds, 1.2) < .14
	strobe.emission_energy_multiplier = 14.0 if on else .6
	glow.albedo_color = Color(1, .35, .25, .95 if on else .14)
	beam.albedo_color = Color(TEAL, .32 + .3 * night)
	lamps.emission_energy_multiplier = 1.2 + 4.0 * night
	var camera := get_viewport().get_camera_3d()
	var near := camera != null and camera.global_position.distance_squared_to(global_position) < NEAR * NEAR
	model.set_process(near)
	if near:
		# Nobody is left at the pole to change the bulbs.
		var dying: bool = station.id == &"polar" and sin(seconds * 1.7) + sin(seconds * 23.0) * .7 > 1.0
		model.light(night * (.15 if dying else 1.0))
