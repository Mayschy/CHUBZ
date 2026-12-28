extends Node
## v0.0.26.1 polar weather, visual only (no forces, no physics changes).
## Around the polar cyclone (north pole, +Z, see horizon.gdshader) visibility
## drops; within 15 km of Polar Cap Station a blizzard leaves ~150-200 m:
## dense whitish fog that swallows the sky, gusts, wind-blown snow streaks
## and a light buffeting of the chase camera. Station beacons ignore fog.

const STORM_EDGE := Vector2(.92,.965)     # dir.z: outer edge -> full storm
const STORM_CEILING := Vector2(9000,25000) # m: storm cloud deck fades out above
const BLIZZARD_RANGE := Vector2(11000,15000) # m from Polar Cap Station: full -> none
const BLIZZARD_CEILING := Vector2(5000,9000)
const STORM_FOG := .0018    # exponential fog: visibility about 1 km
const BLIZZARD_FOG := .011  # about 150-200 m
const SNOW_COLOR := Color(.80,.84,.90)

var flight: Node
var snow: GPUParticles3D
var snow_process: ParticleProcessMaterial
var snow_material: StandardMaterial3D
var gusts := FastNoiseLite.new()
var clock: float = 0.0
var clear_fog := Color.WHITE
var mountain := 0.0
var rain: GPUParticles3D
var sandy := false
var sand := 0.0
var storm: float = 0.0      # 0..1 for checks and HUD-free debugging
var blizzard: float = 0.0
var base := 0.0             # the storm at the base on Kryos (base_storm.gd)
var polar_dir := Vector3.BACK


func _ready() -> void:
	gusts.seed = 2612
	gusts.frequency = .35
	var polar: Dictionary = Stations.by_id(&"polar")
	if not polar.is_empty():
		polar_dir = Stations.direction(polar)
	snow = GPUParticles3D.new()
	snow.name = "WeatherSnow"
	snow.top_level = true
	snow.amount = 2600
	snow.lifetime = 1.3
	snow.local_coords = false
	snow.emitting = false
	snow.amount_ratio = 0
	snow.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	snow.visibility_aabb = AABB(Vector3(-80,-60,-80),Vector3(160,120,160))
	snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	snow_process = ParticleProcessMaterial.new()
	snow_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	snow_process.emission_box_extents = Vector3(34,16,34)
	snow_process.spread = 9.0
	snow_process.initial_velocity_min = 20.0
	snow_process.initial_velocity_max = 34.0
	snow_process.scale_min = .55
	snow_process.scale_max = 1.35
	snow_process.turbulence_enabled = true
	snow_process.turbulence_noise_strength = 2.2
	snow_process.turbulence_noise_scale = 6.0
	snow_process.turbulence_influence_min = .05
	snow_process.turbulence_influence_max = .16
	snow.process_material = snow_process
	var streak := QuadMesh.new()
	streak.size = Vector2(.035,.75)
	snow_material = StandardMaterial3D.new()
	snow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	snow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	snow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	snow_material.disable_fog = false
	snow_material.albedo_color = Color(1,1,1,.5)
	# A flake right at the lens used to cross half the screen.
	snow_material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	snow_material.distance_fade_min_distance = .8
	snow_material.distance_fade_max_distance = 3.5
	streak.material = snow_material
	snow.draw_pass_1 = streak
	add_child(snow)
	rain = snow.duplicate() as GPUParticles3D
	rain.name = "Drizzle"
	rain.amount = 1400
	rain.lifetime = .95
	rain.process_material = snow_process.duplicate()
	rain.process_material.emission_box_extents = Vector3(12,9,12)
	rain.process_material.turbulence_enabled = false
	rain.process_material.initial_velocity_min = 13
	rain.process_material.initial_velocity_max = 18
	rain.draw_pass_1 = streak.duplicate()
	rain.draw_pass_1.size = Vector2(.014,.34)
	rain.draw_pass_1.material = snow_material.duplicate()
	rain.draw_pass_1.material.albedo_color = Color(.72,.84,.96,.38)
	add_child(rain)


static func local_weather(dir: Vector3, altitude: float, seconds: float, world_seed: int) -> Vector3:
	# Two neighbouring regions may have different weather. Smooth the boundaries
	# with a slowly travelling band across each five-minute interval.
	var interval := floori(seconds/300.0)
	var age := fposmod(seconds,300.0)
	var key := hash([world_seed,interval])
	var wave := sin(dir.dot(Vector3(13,17,21))+float(key%97)+age*.018)
	var fade := smoothstep(25,65,age)*(1.0-smoothstep(210,280,age))
	var strength := fade*smoothstep(-.9,.45,wave)
	var w := Terrain.main().biome_weights(dir.x,dir.y,dir.z)
	var mountain_fog := w.z*strength*(1.0-smoothstep(3900,5500,altitude))
	var mist := maxf(0,1.0-w.x-w.y-w.z)*strength*(1.0-smoothstep(1900,3300,altitude))
	return Vector3(mountain_fog,mist,mist if key%2==0 else 0.0)


func _local(eye: Vector3, dir: Vector3, altitude: float, env: Environment) -> void:
	var nav = flight.site.settings
	var conditions := local_weather(dir,altitude,nav.world_seconds,nav.weather_seed)
	mountain = conditions.x
	var mist := conditions.y
	var drizzle := conditions.z
	rain.emitting = drizzle>.03 and not flight.cockpit.active
	if rain.emitting:
		rain.amount_ratio = drizzle
		rain.global_position = eye+dir*6
		rain.process_material.direction = -dir
		rain.process_material.gravity = -dir*4
	var cover := mountain+.38*mist+.24*drizzle
	if cover>0:
		env.fog_density += .0048*mountain+.00032*mist+.00022*drizzle
		env.fog_sky_affect = lerpf(env.fog_sky_affect,.96,cover)
		env.fog_light_color = env.fog_light_color.lerp(Color(.69,.75,.81)*lerpf(1,.28,flight.site.darkness),cover)
		flight.site.sun.light_energy *= 1.0-.65*cover



## Storm and blizzard strength for a unit planet direction (north +Z) and an
## altitude above the datum. x = storm, y = blizzard, both 0..1.
static func strength(dir: Vector3, altitude: float, station: Vector3) -> Vector2:
	var s := smoothstep(STORM_EDGE.x,STORM_EDGE.y,dir.z)*(1.0-smoothstep(STORM_CEILING.x,STORM_CEILING.y,altitude))
	var far := Terrain.RADIUS*dir.angle_to(station)
	var b := (1.0-smoothstep(BLIZZARD_RANGE.x,BLIZZARD_RANGE.y,far))*(1.0-smoothstep(BLIZZARD_CEILING.x,BLIZZARD_CEILING.y,altitude))
	return Vector2(s,b)


## Called by FlightCamera.update_sky() right after the clear-weather fog and light.
## fresh_light: the sun and ambient were just reset this frame (no time-of-day tween).
func apply(eye: Vector3, dir: Vector3, altitude: float, fresh_light: bool, delta: float) -> void:
	clock += delta
	var w := strength(dir,altitude,polar_dir)
	storm = w.x
	blizzard = w.y
	var env: Environment = flight.site.environment
	sand = flight.site.settings.sandstorm_strength(dir)*(1.0-smoothstep(3500,7000,altitude))
	if flight.world.icy:
		sand = 0
		storm = 0
		mountain = 0
		rain.emitting = false
		blizzard = (.055+.04*sin(clock*.17))*(1.0-smoothstep(800,2800,altitude))
		base = flight.storm.seen(eye) if flight.launched else 0.0
		blizzard = maxf(blizzard,base*.95)
	else:
		_local(eye,dir,altitude,env)
	clear_fog = env.fog_light_color
	var weather := maxf(sand,maxf(storm*.7,blizzard))
	if weather<=.001:
		snow.emitting = false
		flight.camera.h_offset = 0
		flight.camera.v_offset = 0
		return
	var gust := .78+.22*gusts.get_noise_1d(clock)+.12*gusts.get_noise_1d(clock*3.1+40)
	# Kryos has almost no air: snow flies, but hills and stars stay sharp.
	# Except when the storm is at the base (v0.0.46): then there is something to see, or nothing.
	var thick := lerpf(.18,1.35,base*base*base) if flight.world.icy else 1.0
	env.fog_density += (storm*STORM_FOG+blizzard*BLIZZARD_FOG*thick+sand*.018)*gust
	env.volumetric_fog_density += (storm*.003+blizzard*.016*thick+sand*.018)*gust
	env.fog_sky_affect = lerpf(env.fog_sky_affect,1.0,clampf(storm*.6+blizzard*thick+sand,0,1))
	var bright := clampf(clear_fog.get_luminance()*1.6,.12,1.0)
	env.fog_light_color = clear_fog.lerp(SNOW_COLOR*bright,clampf(storm*.6+blizzard*.9,0,1))
	if base>0.0:
		env.fog_light_color = env.fog_light_color.lerp(Color(.40,.47,.56)*clampf(1.0-flight.site.darkness,.25,1.0),.85*base)
		env.fog_sky_affect = maxf(env.fog_sky_affect,minf(1.0,base*1.5))
		flight.site.sun.light_energy *= 1.0-.45*base
	if sand>0:
		env.fog_light_color = clear_fog.lerp(Color(.69,.41,.23)*maxf(.38,bright),sand)
	if fresh_light:
		# Overcast: the sun dims, flat ambient light fills in.
		flight.site.sun.light_energy *= 1.0-.45*storm-.4*blizzard-.78*sand
		env.ambient_light_energy += .2*weather
	# Wind around the cyclone, spiralling in towards the pole, along the ground.
	var tangent := Vector3.BACK.cross(dir)
	if tangent.length()<.01: tangent = Vector3.RIGHT
	var poleward := (Vector3.BACK-dir*dir.z)
	if poleward.length()<.001: poleward = Vector3.UP
	var wind := (tangent.normalized()*.85+poleward.normalized()*.35-dir*.08).normalized()
	if sand>0:
		wind = Terrain.main().wind.slide(dir).normalized()
	if base>.1: wind = (flight.storm.way(dir)-dir*.06).normalized()
	var inside: bool = flight.cockpit.active or flight.home.indoors
	var flakes := clampf(storm*.3+blizzard+sand,0,1)*(0.0 if inside else 1.0)
	if sandy != (sand>0):
		sandy = sand>0
		# A tighter cloud keeps fine dust visible close to the camera.
		(snow.draw_pass_1 as QuadMesh).size = Vector2(.037,.20) if sandy else Vector2(.035,.75)
		snow_material.albedo_texture = preload("res://scripts/fx/fx_kit.gd").streak() if sandy else null
		snow_process.emission_box_extents = Vector3(12,12,12) if sandy else Vector3(34,16,34)
	snow.emitting = flakes>.02
	snow.amount_ratio = flakes
	snow.global_position = eye-wind*16.0
	snow_process.direction = wind
	snow_process.gravity = -dir*3.0
	snow_process.initial_velocity_min = 14.0+12.0*blizzard*gust
	snow_process.initial_velocity_max = 24.0+18.0*blizzard*gust
	snow_material.albedo_color = Color(.99,.74,.43,.83) if sandy else Color(bright,bright,bright,.42+.18*blizzard)
	# Buffeting: the chase camera only; the cockpit view stays steady.
	if base>0.0: gust = .5+.9*flight.storm.wind
	var shake: float = .012*base*flight.storm.wind if inside else (.05*blizzard+.012*storm+.04*sand)*(.6+.8*gust)
	flight.camera.h_offset = shake*gusts.get_noise_1d(clock*9.0+100)
	flight.camera.v_offset = shake*gusts.get_noise_1d(clock*11.0+200)
