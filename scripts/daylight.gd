extends WorldEnvironment
## Applies time of day and quality settings to the sky, lights and environment.

const TIMES = [
	["456cb1","ffbc9b","ffd5ce","ffb897",14.0,-126.0,1.3,.46,.54],
	["16519d","c4e4fa","fffdf3","fff4df",51.0,32.0,1.19,.44,.0],
	["394787","ffa25b","ffb781","ffa35c",13.0,-168.0,1.52,.38,.72],
	["030722","172e52","314569","a9c5ff",29.0,42.0,.085,.127,1.0]
]
@onready var settings := get_node("/root/Navigation")
var indoor: bool = false
var hall_scale: float = 1.0
var hall_model: String = ""
var structure: Node3D
var sun := DirectionalLight3D.new()
var sky_mat := ShaderMaterial.new()
var fixtures: Array = []
var emissive: Array = []
var blend: Tween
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
	env.volumetric_fog_length = 36 if indoor else 130
	sun.directional_shadow_max_distance = (55*hall_scale) if indoor else 180
	sun.light_angular_distance = .62
	add_child(sun)
	var site := load((hall_model if hall_model != "" else "res://assets/models/hall.glb") if indoor else "res://assets/models/range.glb") as PackedScene
	structure = site.instantiate()
	if indoor and hall_model == "":
		structure.scale = Vector3.ONE*hall_scale
	add_child(structure)
	for node in structure.find_children("*","MeshInstance3D",true,false):
		for i in node.mesh.get_surface_count():
			var mat = node.get_active_material(i)
			if mat and mat.resource_name in ["Floor","Precast","Tarmac","Cladding"]:
				finish_surface(mat)
			if hall_model!="" and mat:
				if mat.resource_name in ["Safety","Steel","Navy","Grating","Alloy","Enamel"]:
					finish_surface(mat)
					mat.uv1_scale = Vector3.ONE*.4
				if mat.resource_name=="Tint":
					mat.emission_enabled = true
					mat.emission = Color("#82c8e8")
					mat.emission_energy_multiplier = .68
			if mat and mat.resource_name.begins_with("Beacon"):
				var window = mat.duplicate()
				node.set_surface_override_material(i,window)
				window.emission_enabled = true
				window.emission = Color("#9e7244") if mat.resource_name.begins_with("BeaconWindow") else Color("#ffdeab")
				emissive.append(window)
	if not indoor:
		add_child(preload("res://scripts/landscape.gd").new())
	for x in [-1,1]:
		for z in [-1,1]:
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(5*x,7,5*z)*hall_scale if indoor else Vector3(8*x,8,7*z)
			lamp.omni_range = 23*hall_scale if indoor else 23
			lamp.light_color = Color("#ceeaff") if x<0 else Color("#ffdfb6")
			add_child(lamp)
			fixtures.append(lamp)
	if not indoor:
		for i in range(1,6):
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(-8*i,5,-12*i)
			lamp.light_color = Color("#ffd299")
			lamp.omni_range = 16
			add_child(lamp)
			fixtures.append(lamp)
	if indoor:
		probe = ReflectionProbe.new()
		probe.size = Vector3(31,20,31)*hall_scale
		probe.origin_offset = Vector3.DOWN*6*hall_scale
		probe.position.y = 10*hall_scale
		probe.box_projection = true
		probe.interior = true
		add_child(probe)
	settings.changed.connect(refresh)
	refresh(true)


func refresh(instant := false) -> void:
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
	if blend:
		blend.kill()
	blend = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel()
	var time: int = settings.time_index
	var data: Array = TIMES[time]
	var seconds := 0.0 if instant else .85
	for i in 3:
		var key: String = ["zenith","horizon","cloud"][i]
		blend.tween_method(colorize.bind(key,i),colors[i],Color(data[i]),seconds)
	blend.tween_method(darken,darkness,float(time==3),seconds)
	blend.tween_property(sun,"rotation_degrees",Vector3(-data[4],data[5],0),seconds)
	blend.tween_property(sun,"light_color",Color(data[3]),seconds)
	blend.tween_property(sun,"light_energy",data[6],seconds)
	blend.tween_property(environment,"ambient_light_color",Color("#bbd4ed") if time!=3 else Color("#91b5fc"),seconds)
	blend.tween_property(environment,"ambient_light_energy",data[7]+(.16 if indoor else .0),seconds)
	blend.tween_property(environment,"fog_light_color",Color(data[1]),seconds)
	blend.tween_method(illuminate,artificial,data[8],seconds)


func illuminate(value: float) -> void:
	artificial = value
	sky_mat.set_shader_parameter("solar",sun.basis.z)
	for lamp in fixtures:
		lamp.light_energy = (1.2+value*3.2) if indoor else value*10
		lamp.visible = lamp.light_energy>.01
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
