extends Node
## FlightCamera coordinates framing, mouse orbit and the camera-dependent sky.

const System = preload("res://scripts/flight/celestial_system.gd")
var flight: FlightSession
var highlands := preload("res://scripts/flight/highlands.gd").new()
var work_light: OmniLight3D
var globe_ready := false
var relief_ready := false
var weather: Node = null   # v0.0.26.1 polar storm and blizzard (scripts/flight/weather_fx.gd)


func follow(weight: float) -> void:
	var pose := flight.rocket.get_global_transform_interpolated()
	var center := pose * (Vector3.UP * flight.rocket.stack.height * .5)
	if not flight.rocket.broken:
		# Interpolate translation once. Filter only the bounded framing offset.
		var offset := flight.rocket.up()*flight.rocket.recovery.inflation*5.0
		if flight.rocket.delivered_thrust>0:
			offset -= pose.basis.y*.85
		flight.framing = flight.framing.lerp(offset,weight)
		flight.camera_target = center + flight.framing
	var up := flight.rocket.up()
	var right := Vector3.FORWARD.cross(up).normalized()
	if right.is_zero_approx(): right = Vector3.RIGHT
	var target := flight.aim if flight.orbit_camera else Vector2(.51,.21)
	flight.angles.x = lerp_angle(flight.angles.x,target.x,weight)
	flight.angles.y = lerpf(flight.angles.y,target.y,weight)
	var offset := right.cross(up).rotated(up,flight.angles.x)*cos(flight.angles.y)+up*sin(flight.angles.y)
	var desired := (maxf(8.7,flight.rocket.stack.height*1.48)+flight.rocket.recovery.inflation*15)*flight.zoom
	flight.distance = maxf(flight.rocket.stack.height*.55+1.4,lerpf(flight.distance,desired,weight))
	flight.camera.position = flight.camera_target+offset*flight.distance
	var clearance := .6-flight.ground.clearance(flight.camera.position)
	if clearance>0:
		var sideways := offset.slide(up).normalized()
		var vertical := .6-flight.ground.clearance(flight.camera_target)
		flight.camera.position = flight.camera_target+up*vertical+sideways*sqrt(maxf(1.0,flight.distance*flight.distance-vertical*vertical))
	flight.camera.look_at(flight.camera_target,up)
	var quake: float = flight.ignite_wait.shake*.0045
	if quake>0.:
		var t := Time.get_ticks_msec()*.001
		flight.camera.rotate_object_local(Vector3.UP,sin(t*53.)*quake)
		flight.camera.rotate_object_local(Vector3.RIGHT,sin(t*67.+1.)*quake)


func handle_input(event: InputEvent) -> void:
	if flight.chart.visible or flight.boarding.outside:
		return
	if flight.cockpit.active:
		flight.cockpit.handle_input(event)
		return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		flight.orbit_camera = true
		var amount: float = [.0015,.003,.005,.008][Navigation.options.sensitivity]
		flight.aim.x -= event.relative.x*amount
		flight.aim.y = clampf(flight.aim.y+event.relative.y*amount*(-1 if Navigation.options.invert else 1),-1.54,1.54)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			flight.zoom = clampf(flight.zoom*(.86 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.16),.32,12)


func update_sky() -> void:
	var eye := get_viewport().get_camera_3d()
	flight.relief.follow(eye.global_position if eye else flight.camera.global_position)
	if flight.site and "sky_mat" in flight.site:
		if not globe_ready and DisplayServer.get_name()!="headless":
			var globe := preload("res://scripts/fx/globe_bake.gd").poll()
			if globe:
				flight.site.sky_mat.set_shader_parameter(&"planet_map",globe)
				flight.site.sky_mat.set_shader_parameter(&"polar_map",preload("res://scripts/fx/globe_bake.gd").poles)
				flight.site.sky_mat.set_shader_parameter(&"map_ready",true)
				globe_ready = true
		if globe_ready and not relief_ready:
			# Heights, slopes and clouds follow the colours, possibly a few frames later.
			var sheets := preload("res://scripts/fx/globe_bake.gd").extras()
			if not sheets.is_empty():
				relief_ready = true
				var keys := ["relief_map","polar_relief","cloud_map","deep_map","kryos_map"]
				for i in keys.size():
					flight.site.sky_mat.set_shader_parameter(keys[i],sheets[i])
				flight.site.sky_mat.set_shader_parameter(&"relief_ready",sheets[0]!=null and sheets[1]!=null and sheets[2]!=null)
				flight.site.sky_mat.set_shader_parameter(&"deep_ready",sheets[3]!=null and sheets[4]!=null)
				flight.relief.ground.set_shader_parameter(&"kryos_map",sheets[4])
				var vents := PackedVector3Array()
				for v in Terrain.main().volcanoes: vents.append(v[0])
				flight.site.sky_mat.set_shader_parameter(&"vents",vents)
		var origin: Vector3 = eye.global_position if eye else flight.camera.global_position
		var observer := flight.world.radial(origin)/flight.world.radius
		var altitude := maxf(0,flight.world.altitude(origin))
		var blend := smoothstep(0,flight.world.top,altitude)
		var air := exp(-altitude/4500)*(1-blend)
		var up := observer.normalized()
		flight.site.flight_view = true
		flight.site.apply_day(up)
		var light := Navigation.solar_dir()
		if not work_light:
			work_light = OmniLight3D.new()
			work_light.light_color = Color("#ffdaae")
			work_light.omni_range = 21
			work_light.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
			add_child(work_light)
		# The drawn pose: from the pose of the tick it hung up to 20 m beside a fast rocket and blinked.
		work_light.global_position = flight.rocket.get_global_transform_interpolated()*Vector3(2,3,1)
		work_light.light_energy = 5.0*flight.site.artificial*(1.0-blend)
		work_light.visible = work_light.light_energy>.01 and not flight.rocket.broken
		var horizon := -sqrt(maxf(0,1-1/maxf(1,observer.length_squared())))
		var lit := smoothstep(horizon-.025,horizon+.025,light.dot(up))
		var kryos := System.position(System.KRYOS, Navigation.world_seconds)
		var radius := float(System.KRYOS.get_meta("radius"))
		flight.site.sky_mat.set_shader_parameter(&"icy",flight.world.icy)
		if flight.world.icy:
			kryos = -kryos
			radius = Terrain.RADIUS
		flight.site.sky_mat.set_shader_parameter(&"kryos",Vector4(kryos.x,kryos.y,kryos.z,radius)/flight.world.radius)
		flight.site.sky_mat.set_shader_parameter(&"observer",observer)
		flight.site.sky_mat.set_shader_parameter(&"solar",light)
		flight.site.sky_mat.set_shader_parameter(&"space",blend)
		flight.site.environment.fog_sky_affect = .03*(1-blend)
		flight.site.environment.fog_density = .00014*air   # v0.0.22: lighter, far mountains and deserts stay readable
		flight.site.environment.volumetric_fog_density = .00030*air
		var env: Environment = flight.site.environment
		var sun: DirectionalLight3D = flight.site.sun
		env.ambient_light_energy = lerpf(env.ambient_light_energy,.075,blend)
		sun.light_energy = lerpf(sun.light_energy,1.45,blend)*lit
		sun.light_color = sun.light_color.lerp(Color.WHITE,blend)
		var beam := sun.light_color.srgb_to_linear()*sun.light_energy
		var fill := env.ambient_light_color.srgb_to_linear()*env.ambient_light_energy
		flight.site.sky_mat.set_shader_parameter(&"beam",Vector3(beam.r,beam.g,beam.b))
		flight.site.sky_mat.set_shader_parameter(&"fill",Vector3(fill.r,fill.g,fill.b))
		if flight.relief.visible:
			# The mesh takes on the haze of the globe before it fades into it (10-24 km).
			var height := light.dot(up)
			var haze := Vector3(.004,.012,.035).lerp(Vector3(.19,.5,1),smoothstep(-.16,.32,height))
			var strength := .8*smoothstep(5000,17000,altitude)
			if flight.world.icy:
				# Frost haze: the ground surfaces out of it during the descent.
				haze = Vector3(.006,.014,.032).lerp(Vector3(.34,.47,.64),smoothstep(-.12,.75,height))
				strength = smoothstep(1800,11000,altitude)
			flight.relief.ground.set_shader_parameter(&"murk",.66 if flight.world.icy else .05)
			flight.relief.ground.set_shader_parameter(&"air",Vector4(haze.x,haze.y,haze.z,strength))
			flight.relief.ground.set_shader_parameter(&"solar",light)
		for i in 2:
			var fronts := Navigation.sand.fronts
			flight.site.sky_mat.set_shader_parameter("dust%d"%i,fronts[i] if not flight.world.icy and i<fronts.size() else Vector4.ZERO)
		if flight.world.icy:
			flight.site.sky_mat.set_shader_parameter(&"space",.68+.32*blend)
			env.ambient_light_energy = .29-.15*blend
			sun.light_color = sun.light_color.lerp(Color("#eef5ff"),.85)
			env.fog_light_color = Color("#99bad6")
			env.fog_density = .000055*air
			env.volumetric_fog_density = .000045*air
		if not weather:
			weather = preload("res://scripts/flight/weather_fx.gd").new()
			weather.flight = flight
			add_child(weather)
			highlands.flight = flight
			add_child(highlands)
		weather.apply(origin,up,altitude,true,get_process_delta_time())
		if flight.world.icy: return
		highlands.update(origin,Navigation.world_seconds,Navigation.weather_seed,weather.mountain)
