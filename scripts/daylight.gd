extends WorldEnvironment
## Applies time of day and quality settings to the sky, lights and environment.

# Zenith, horizon, cloud, sunlight, sun energy, ambient energy, fixtures.
const Props = preload("res://scripts/props.gd")
const TIMES = [
	["456cb1","ffbc9b","ffd5ce","ffb897",1.3,.46,.54],
	["16519d","c4e4fa","fffdf3","fff4df",1.19,.44,.0],
	["394787","ffa25b","ffb781","ffa35c",1.52,.38,.72],
	["030722","172e52","314569","a9c5ff",.085,.127,1.0]
]
@onready var settings := get_node("/root/Navigation")
var indoor: bool = false
var hall_scale: float = 1.0
var hall_model: String = ""
var structure: Node3D
var port: SiteModel
var sun := DirectionalLight3D.new()
var sky_mat := ShaderMaterial.new()
var fixtures: Array = []
var emissive: Array = []
var flight_view := false
var colors := [Color.BLACK,Color.BLACK,Color.BLACK]
var darkness: float = 0.0
var artificial: float = 0.0
static var aggregate: NoiseTexture2D
var probe: ReflectionProbe
static var clouds: NoiseTexture2D


func _ready() -> void:
	environment = Environment.new()
	var env := environment
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky_mat.shader = preload("res://scripts/horizon.gdshader")
	if clouds == null:
		clouds = NoiseTexture2D.new()
		var noise := FastNoiseLite.new()
		noise.frequency = .012
		noise.fractal_octaves = 6
		clouds.noise = noise
		clouds.seamless = true
	sky_mat.set_shader_parameter("weather",clouds)
	env.sky.sky_material = sky_mat
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = .79 if indoor else .90
	env.ambient_light_sky_contribution = .12
	env.fog_enabled = true
	env.fog_density = .001 if indoor else .0024
	env.fog_sky_affect = .03
	env.glow_intensity = .32
	env.glow_bloom = .02
	env.ssao_radius = .65
	env.ssao_intensity = 1.45
	env.ssil_intensity = .56
	env.volumetric_fog_density = .004 if indoor else .00065
	env.volumetric_fog_length = 36 if indoor and hall_model=="" else 130
	sun.directional_shadow_max_distance = (150 if hall_model!="" else 55*hall_scale) if indoor else 180
	sun.light_angular_distance = .62
	if hall_model!="":      # near splits missed the roof and lit the floor
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.light_angular_distance = .15
		sun.shadow_bias = .16
		sun.shadow_normal_bias = 3.2
	add_child(sun)
	if hall_model != "":
		port = SiteModel.new()
		structure = port.build(hall_model,Color("#5b646b"))
	else:
		structure = load("res://assets/models/hall.glb" if indoor else "res://assets/models/backdrop.glb").instantiate()
		if indoor: structure.scale = Vector3.ONE*hall_scale
	add_child(structure)
	for node in structure.find_children("*","MeshInstance3D",true,false):
		if hall_model != "": break
		for i in node.mesh.get_surface_count():
			var mat = node.get_active_material(i)
			if mat and mat.resource_name in ["Floor","Precast","Tarmac","Cladding"]:
				finish_surface(mat)
			if mat and mat.resource_name.begins_with("Beacon"):
				var window = mat.duplicate()
				node.set_surface_override_material(i,window)
				window.emission_enabled = true
				window.emission = Color("#9e7244") if mat.resource_name.begins_with("BeaconWindow") else Color("#ffdeab")
				emissive.append(window)
	if not indoor:
		port = SiteModel.new()
		structure.add_child(port.build("port"))
		add_child(preload("res://scripts/landscape.gd").new())
	if indoor:
		if hall_model == "":
			for x in [-1,1]:
				for z in [-1,1]:
					fixtures.append(Props.lamp(self,Vector3(5*x,7,5*z)*hall_scale,Color("#ceeaff") if x<0 else Color("#ffdfb6"),23*hall_scale))
		var room := Vector3(92,74,92) if hall_model!="" else Vector3(31,20,31)*hall_scale
		probe = ReflectionProbe.new()
		probe.size = room
		probe.position.y = room.y*.5
		probe.origin_offset = Vector3.DOWN*room.y*.3
		probe.box_projection = true
		probe.interior = true
		add_child(probe)
	settings.changed.connect(refresh)
	refresh()


func refresh() -> void:
	var opts: Dictionary = settings.options
	environment.ssao_enabled = opts.ao
	environment.ssil_enabled = opts.gi
	environment.ssr_enabled = opts.reflections
	if probe:
		probe.visible = opts.reflections
	environment.volumetric_fog_enabled = opts.fog
	environment.glow_enabled = opts.bloom
	sun.shadow_enabled = opts.shadows>0
	sun.shadow_blur = .65+.22*opts.shadows
	for batch in get_tree().get_nodes_in_group("foliage"):
		if batch is MultiMeshInstance3D and batch.multimesh:
			batch.multimesh.visible_instance_count = int(batch.multimesh.instance_count*opts.vegetation/3.0)
	apply_day(Vector3.UP)


func _process(_delta: float) -> void:
	if not flight_view:
		apply_day(Vector3.UP)


func apply_day(up: Vector3) -> void:
	settings.observer_dir = up
	var position: float = settings.local_phase(up)*4.0
	var i := floori(position)%4
	var a: Array = TIMES[i]
	var b: Array = TIMES[(i+1)%4]
	var t := smoothstep(0,1,position-i)
	for j in 3:
		colorize(Color(a[j]).lerp(Color(b[j]),t),["zenith","horizon","cloud"][j],j)
	darken(lerpf(float(i==3),float(i==2),t))
	var solar: Vector3 = settings.solar_dir()
	sun.basis = Basis.looking_at(-solar,Vector3.BACK)
	sun.light_color = Color(a[3]).lerp(Color(b[3]),t)
	sun.light_energy = lerpf(a[4],b[4],t)*(1.5 if hall_model!="" else 1.)
	environment.ambient_light_color = Color("#bbd4ed").lerp(Color("#91b5fc"),darkness)
	environment.ambient_light_energy = lerpf(a[5],b[5],t)+(.16 if indoor else .0)+.27*darkness
	environment.fog_light_color = colors[1]
	if hall_model!="":      # white walls and lamps: the sky outside only tints it
		environment.ambient_light_color = Color("#d8d6d0").lerp(Color("#8fa6cf"),darkness*.7)
		environment.ambient_light_energy *= .62
		environment.fog_light_color = Color("#a9adad").lerp(Color("#1c2836"),darkness)
	illuminate(lerpf(a[6],b[6],t))


func illuminate(value: float) -> void:
	artificial = value
	sky_mat.set_shader_parameter("solar",sun.basis.z)
	for lamp in fixtures:
		lamp.light_energy = 1.2+value*3.2
		lamp.visible = lamp.light_energy>.01
	if port: port.light(value,.55 if hall_model!="" else 0.)
	for mat in emissive:
		mat.emission_energy_multiplier = (.82 if indoor else .04)+value*2.7

func colorize(color: Color,key: String,index: int) -> void:
	colors[index] = color
	sky_mat.set_shader_parameter(key,color)


func darken(amount: float) -> void:
	darkness = amount
	sky_mat.set_shader_parameter("night",amount)

func finish_surface(mat: StandardMaterial3D) -> void:
	if not aggregate:
		aggregate = NoiseTexture2D.new()
		aggregate.width = 1024
		aggregate.height = 1024
		var field := FastNoiseLite.new()
		field.frequency = .18
		field.fractal_octaves = 4
		aggregate.noise = field
		aggregate.seamless = true
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color("#aaa7a1"),Color.WHITE])
		aggregate.color_ramp = ramp
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE*.15
	mat.albedo_texture = aggregate
	mat.roughness_texture = aggregate
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
