extends Node3D

const Telemetry = preload("res://scripts/flight/telemetry.gd")
var telemetry := Telemetry.new()
var world := preload("res://scripts/flight/world.gd").new()
var site: WorldEnvironment
var rocket: RocketBody
var camera := Camera3D.new()
var hud := preload("res://scripts/flight/instruments.gd").new()
var crew: Label
var ignition: Button
var exhaust: Node3D:
	get:
		return rocket.engines.values()[0] if not rocket.engines.is_empty() else null
var stage := 0
var detached := []
var ceiling := 0.0
var peak := 0.0
var duration := 0.0
var finished := false
var success := false
var distance := 0.0
var stage_info: Label
var conditions: Label
@export var separation_impulse := 520.0
var portrait := preload("res://scenes/pip_cam.tscn").instantiate()
var debris := []
var framing := Vector3.ZERO
var camera_target := Vector3.ZERO
var throttle_command := 0.0
var launched := false
var boarding := preload("res://scripts/flight/boarding.gd").new()
var ground := preload("res://scripts/flight/ground.gd").new()
var relief := preload("res://scripts/flight/terrain_view.gd").new()
var mission := preload("res://scripts/flight/mission_menu.gd").new()
var badge := preload("res://scripts/flight/hatch_badge.gd").new()
var airborne := false
var landings := 0
var splashes := []
var recent_splashes := []


func _ready() -> void:
	SetDressing.sky(self, false)
	site = get_child(0) as WorldEnvironment
	# The painted backdrop hills of the range model are replaced by real relief.
	for node in site.structure.find_children("*","MeshInstance3D",true,false):
		if String(node.name).get_slice("_",0) in ["Hills","Forest","Ridge","Summit"]:
			node.hide()
	ground.world = world
	add_child(ground)
	relief.world = world
	add_child(relief)
	rocket = RocketBody.new()
	rocket.position.y = 0.02
	rocket.freeze = true
	rocket.world = world
	rocket.configure(Workshop.flight_stack())
	var reference: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/orbiter.json"))
	guided_design = rocket.priority and reference.parts.size()==rocket.stack.entries.size()
	if guided_design:
		for i in rocket.stack.entries.size():
			var row: Dictionary = rocket.stack.entries[i]
			var source: Array = reference.parts[i]
			if row.id!=source[0] or row.limit!=source[6] or row.stage!=source[7] or row.stop!=source[8]:
				guided_design = false
				break
	add_child(rocket)
	rocket.reset_physics_interpolation()
	ground.track([rocket])
	rocket.shattered.connect(_crash.bind(rocket))
	camera.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	camera.far = 220000
	_setup_portrait()
	add_child(camera)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	hud.telemetry = telemetry
	canvas.add_child(hud)
	var rows := SetDressing.console(self, Vector2(24, 202))
	SetDressing.label(rows, "FLIGHT   /   STAGING", 21)

	crew = SetDressing.label(rows, "Chubz · Harness snug.", 23)
	stage_info = SetDressing.label(rows,"",21)
	conditions = SetDressing.label(rows,"",20)
	ignition = SetDressing.button(rows, "Stage 1 [Space]", _manual_stage)
	ignition.disabled = rocket.fuel <= 0.0
	if ignition.disabled:
		crew.text = "Chubz · Did we pack a tank?"
	SetDressing.label(rows, "W / S  Pitch     A / D  Yaw\nQ / E  Roll      Shift / Ctrl  Throttle\nT  Stability assist    L  Lights\nRMB  Orbit   C  Mode   F  Focus\nHold F  Exit when stopped    N  Legs", 21)
	SetDressing.button(rows, "Return to Workshop", Navigation.leave.bind(Navigation.HALL))
	var map_layer := CanvasLayer.new()
	map_layer.layer = 10
	add_child(map_layer)
	chart.telemetry = telemetry
	chart.hide()
	map_layer.add_child(chart)
	add_child(boarding)
	mission.telemetry = telemetry
	mission.relaunch_requested.connect(relaunch)
	add_child(mission)
	_sample_mission()
	badge.telemetry = telemetry
	add_child(badge)
	_follow_camera(1.0)
	relief.settle(camera.global_position)


var chart := preload("res://scripts/flight/map.gd").new()
var guided_design := false
var pilot := preload("res://scripts/flight/guidance.gd").new()
var orbit_camera := false
var angles := Vector2(.51,.21)
var aim := Vector2(.51,.21)
var zoom := 1.0

func _unhandled_input(event: InputEvent):
	if chart.visible or boarding.outside:
		return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		orbit_camera = true
		var amount: float = [.0015,.003,.005,.008][Navigation.options.sensitivity]
		aim.x -= event.relative.x*amount
		aim.y = clampf(aim.y+event.relative.y*amount*(-1 if Navigation.options.invert else 1),-1.54,1.54)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom*(.86 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.16),.32,12)

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or boarding.outside:
		return
	if event.physical_keycode==KEY_M:
		chart.visible = not chart.visible
		return
	if chart.visible and event.physical_keycode==KEY_F:
		chart.focus = not chart.focus
		chart.queue_redraw()
		return
	match event.physical_keycode:
		KEY_1,KEY_2,KEY_3,KEY_4: portrait.emote(event.physical_keycode-KEY_1+1)
		KEY_N: rocket.toggle_legs()
		KEY_G:
			if guided_design and not finished:
				pilot.toggle(self)
		KEY_X:
			pilot.mode = ""
			throttle_command = 0
		KEY_C: orbit_camera = not orbit_camera
		KEY_F:
			aim = Vector2(.51,.21)
			zoom = 1
		KEY_H: hud.agl = not hud.agl
		KEY_V: hud.surface = not hud.surface
		KEY_SPACE: _manual_stage()
		KEY_T:
			rocket.stabilization = not rocket.stabilization
		KEY_L:
			Workshop.toggle_lights()


func _physics_process(delta: float) -> void:
	var step := world.shift(rocket.position)
	if not step.is_zero_approx():
		for node in get_children():
			if node is Node3D:
				node.position -= step
				node.reset_physics_interpolation()
		for node in site.get_children():
			if node is Node3D:
				node.position -= step
		camera_target -= step
	var bodies := [rocket]+detached
	for piece in debris:
		if is_instance_valid(piece):
			bodies.append(piece)
			piece.apply_central_force(world.gravity(piece.position)*piece.mass)
			_sink(piece)
	ground.track(bodies,boarding.player if boarding.outside else null)
	for body in [rocket]+detached:
		if is_instance_valid(body) and body.splash>0:
			splash(body.global_position,body.splash,body.stack.height)
			body.splash = 0
	if not launched or rocket.broken:
		return
	duration += delta
	ceiling = maxf(ceiling,rocket.altitude())
	peak = maxf(peak,rocket.linear_velocity.length())
	var clearance := ground.agl(rocket.position)
	if not rocket.on_ground and clearance>1.0:
		if not airborne:
			airborne = true
			rocket.touchdown = 0
			portrait.landed = false
			finished = false
	if airborne and rocket.on_ground:
		airborne = false
		_finish(rocket.touchdown<=9 and rocket.basis.y.dot(rocket.up())>.78 and not rocket.recovery.damaged)
	if boarding.outside:
		rocket.throttle = 0
		rocket.steering = Vector3.ZERO
		return
	throttle_command = clampf(throttle_command + delta * _axis(KEY_SHIFT, KEY_CTRL), 0.0, 1.0)
	rocket.throttle = throttle_command
	rocket.steering = Vector3(_axis(KEY_W, KEY_S), _axis(KEY_Q, KEY_E), _axis(KEY_A, KEY_D))
	if rocket.steering or _axis(KEY_SHIFT,KEY_CTRL): pilot.mode = ""
	if pilot.mode: pilot.step(self)


func _process(delta: float) -> void:
	_follow_camera(1.0 - exp(-10.0 * delta))
	rocket.write_telemetry(telemetry,launched)
	telemetry.altitude_agl = telemetry.altitude_asl-ground.elevation_at(rocket.position)
	telemetry.throttle = throttle_command
	telemetry.orbit = preload("res://scripts/flight/orbit.gd").solve(telemetry.radial,telemetry.velocity)
	_sample_mission()
	hud.update_panel(delta)
	var eye := get_viewport().get_camera_3d()
	relief.follow(eye.global_position if eye else camera.global_position)
	if site and "sky_mat" in site:
		var observer := world.radial(camera.position)/world.radius
		var altitude := maxf(0,world.altitude(camera.position))
		var blend := smoothstep(0,world.top,altitude)
		var air := exp(-altitude/4500)*(1-blend)
		var light: Vector3 = site.sun.basis.z
		if Navigation.time_index==3: light.y = -absf(light.y)
		var horizon := -sqrt(maxf(0,1-1/maxf(1,observer.length_squared())))
		var lit := smoothstep(horizon-.025,horizon+.025,light.dot(hud.up))
		site.sky_mat.set_shader_parameter("observer",observer)
		site.sky_mat.set_shader_parameter("solar",light)
		site.sky_mat.set_shader_parameter("space",blend)
		site.environment.fog_sky_affect = .03*(1-blend)
		site.environment.fog_density = .00034*air
		site.environment.volumetric_fog_density = .00065*air
		if not site.blend or not site.blend.is_running():
			var preset: Array = site.TIMES[Navigation.time_index]
			site.environment.ambient_light_energy = lerpf(preset[7],.075,blend)
			site.sun.light_energy = lerpf(preset[6],1.45*lit,blend)
			site.sun.light_color = Color(preset[3]).lerp(Color.WHITE,blend)
			if Navigation.time_index==3:
				site.sun.rotation_degrees.x = lerpf(-preset[4],preset[4],blend)
	var recovery = rocket.recovery
	conditions.text = recovery.status
	if recovery.heat>90 or recovery.has_shield:
		conditions.text += "\nTemperature %.0f °C   Heat load %.0f%%" % [recovery.heat,recovery.heat_load*100]
		if recovery.has_shield:
			conditions.text += "\nAblator %.0f%%" % (recovery.shield_left*100)
		if recovery.warning:
			conditions.text += "\n"+recovery.warning
	stage_info.text = "Stage %d / %d    Engines %d\n%s" % [stage,Workshop.stages,rocket.active_count(),remaining()]
	if guided_design and (stage==0 or pilot.mode or (stage==2 and rocket.altitude()>world.top)): stage_info.text += "\nG   "+(pilot.mode if pilot.mode else "Guidance")+"     X   Cut"
	ignition.disabled = boarding.outside or stage>=Workshop.stages or rocket.broken
	ignition.text = "Stage %d [Space]" % (stage+1) if stage<Workshop.stages else "Sequence complete"
	portrait.stable = hud.orbit.get("pe",-1)>world.top
	portrait.react(telemetry,delta)
	if rocket.broken:
		crew.text = "Chubz · Vehicle lost."
		return
	if launched:
		if rocket.wet>.02:
			crew.text = "Chubz · We float! Mostly."
		elif finished and rocket.on_ground:
			crew.text = "Chubz · Back on solid ground." if success else "Chubz · That was a rough one."
		elif recovery.inflation > 0:
			crew.text = "Chubz · Nice and slow."
		elif portrait.stable:
			crew.text = "Chubz · Look! A whole planet."
		elif rocket.fuel <= 0.0:
			crew.text = "Chubz · It got very quiet."
		elif rocket.angular_velocity.length() > 0.85:
			crew.text = "Chubz · Which way was up?"
		elif rocket.delivered_thrust > rocket.mass * 17:
			crew.text = "Chubz · My cheeks are vibrating."
		else:
			crew.text = "Chubz · Flight systems nominal. Probably."


func _sample_mission() -> void:
	telemetry.finished = finished
	telemetry.broken = rocket.broken
	telemetry.success = success
	telemetry.landings = landings
	telemetry.duration = duration
	telemetry.ceiling = ceiling
	telemetry.peak = peak
	telemetry.outside = boarding.outside
	telemetry.exit_state = boarding.exit_state()
	telemetry.holding = boarding.holding
	telemetry.hold_fraction = clampf(boarding.hold/boarding.HOLD,0,1)
	telemetry.flash = boarding.flash
	telemetry.near_hatch = boarding.outside and boarding.near_hatch()
	telemetry.map_visible = chart.visible
	telemetry.menu_open = mission.open


func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))


func remaining() -> String:
	var pending := []
	for row in rocket.stack.entries:
		var action := Workshop.part(row).action()
		if action and row.stage>=stage:
			pending.append("%d %s" % [row.stage+1,action])
		if row.stop>=stage:
			pending.append("%d Stop" % (row.stop+1))
	pending.sort_custom(func(a,b): return a.naturalnocasecmp_to(b)<0)
	if pending.is_empty():
		return "No actions left"
	return "%d left   %s" % [pending.size()," · ".join(pending.slice(0,3))]


func _manual_stage():
	pilot.mode = ""
	_ignite()


func _ignite() -> void:
	if boarding.outside or rocket.broken or stage>=Workshop.stages:
		return
	if not launched:
		launched = true
		throttle_command = 1.0
		rocket.throttle = 1.0
		rocket.freeze = false
	var cuts := []
	var arm := false
	for row in rocket.stack.entries:
		if row.stop==stage:
			row.active = false
		if row.stage!=stage:
			continue
		match Workshop.part(row).action():
			"Start": row.active = true
			"Split": cuts.append(row.uid)
			"Arm": arm = true
	stage += 1
	if cuts:
		separate(cuts)
	if arm:
		rocket.recovery.arm()


func separate(cuts: Array) -> void:
	var old := rocket
	var groups := Workshop.groups(old.stack.entries,cuts)
	if groups.size()<2:
		return
	var fraction := old.fuel/old.stack.fuel_capacity if old.stack.fuel_capacity>0 else 0.0
	var bodies := []
	var former_neighbors := old.get_collision_exceptions()
	var previous_center := old.transform*old.center_of_mass
	var old_frame := old.get_global_transform_interpolated()*(Vector3.UP*old.stack.height*.5)+framing
	old.collision_layer = 0
	old.collision_mask = 0
	old.hide()
	for rows in groups:
		if old.priority:
			rows.sort_custom(func(a,b): return a.pos.y<b.pos.y)
		var body := RocketBody.new()
		var stack := RocketStack.from_rows(rows,Workshop.CATALOG)
		body.world = world
		body.configure(stack)
		if not body.priority: body.fuel = stack.fuel_capacity*fraction
		body._update_mass()
		body.transform = old.transform.translated_local(stack.origin-old.stack.origin)
		body.controlled = stack.parts.has(RocketStack.CAPSULE)
		body.stabilization = old.stabilization
		body.throttle = old.throttle
		body.angular_velocity = old.angular_velocity
		var arm := body.transform*body.center_of_mass-previous_center
		body.linear_velocity = old.linear_velocity+old.angular_velocity.cross(arm)
		body.incoming = body.linear_velocity
		body.incoming_spin = body.angular_velocity
		body.shattered.connect(_crash.bind(body))
		add_child(body)
		body.reset_physics_interpolation()
		bodies.append(body)
		for neighbor in former_neighbors:
			if is_instance_valid(neighbor):
				body.add_collision_exception_with(neighbor)
				neighbor.add_collision_exception_with(body)
				get_tree().create_timer(.45,false).timeout.connect(restore_contact.bind(body,neighbor))
		if body.controlled:
			rocket = body
			framing = old_frame-body.transform*(Vector3.UP*stack.height*.5)
			body.recovery.chute_state = old.recovery.chute_state
			body.recovery.inflation = old.recovery.inflation
		else:
			detached.append(body)
	for i in bodies.size():
		var body: RocketBody = bodies[i]
		for j in i:
			var other: RocketBody = bodies[j]
			body.add_collision_exception_with(other)
			other.add_collision_exception_with(body)
			get_tree().create_timer(.45,false).timeout.connect(restore_contact.bind(body,other))
		if body==rocket:
			continue
		var delta_pos := body.stack.origin-rocket.stack.origin
		var radial := Vector3(delta_pos.x,0,delta_pos.z)
		var axis := radial.normalized() if radial.length()>.1 else Vector3.DOWN
		var impulse := old.basis*axis*separation_impulse
		body.apply_central_impulse(impulse)
		rocket.apply_central_impulse(-impulse)
	old.queue_free()
	portrait.separation = 1.5


func restore_contact(a,b) -> void:
	if is_instance_valid(a) and is_instance_valid(b):
		a.remove_collision_exception_with(b)
		b.remove_collision_exception_with(a)


## Touchdown no longer ends the flight. It records the result, cuts the throttle
## once and offers the optional mission menu. Chubz can step out, walk around,
## climb back in and take off again; every new touchdown updates the record.
func _finish(ok: bool) -> void:
	chart.hide()
	landings += 1
	success = ok
	finished = true
	portrait.landed = ok
	pilot.mode = ""
	throttle_command = 0
	rocket.throttle = 0
	rocket.steering = Vector3.ZERO
	if ok and rocket.wet<=0:
		var dust := preload("res://scripts/flight/exhaust.gd").new()
		add_child(dust)
		dust.steam.global_position = rocket.global_position
		dust.steam.one_shot = true
		dust.steam.explosiveness = .85
		dust.steam.emitting = true
		get_tree().create_timer(2,false).timeout.connect(dust.queue_free)
	_sample_mission()
	mission.report("SPLASHDOWN" if ok and rocket.wet>0 else "SAFE LANDING" if ok else "HARD LANDING")


func relaunch() -> void:
	get_tree().reload_current_scene()


func _return_to_hangar() -> void:
	get_tree().change_scene_to_file(Navigation.HALL)


func _follow_camera(weight: float) -> void:
	var pose := rocket.get_global_transform_interpolated()
	var center := pose * (Vector3.UP * rocket.stack.height * .5)
	if not rocket.broken:
		# Interpolate translation once. Filter only the bounded framing offset.
		var offset := rocket.up()*rocket.recovery.inflation*5.0
		if rocket.delivered_thrust>0:
			offset -= pose.basis.y*.85
		framing = framing.lerp(offset,weight)
		camera_target = center + framing
	var up := rocket.up()
	var right := Vector3.FORWARD.cross(up).normalized()
	if right.is_zero_approx(): right = Vector3.RIGHT
	var target := aim if orbit_camera else Vector2(.51,.21)
	angles.x = lerp_angle(angles.x,target.x,weight)
	angles.y = lerpf(angles.y,target.y,weight)
	var offset := right.cross(up).rotated(up,angles.x)*cos(angles.y)+up*sin(angles.y)
	var desired := (maxf(8.7,rocket.stack.height*1.48)+rocket.recovery.inflation*15)*zoom
	distance = maxf(rocket.stack.height*.55+1.4,lerpf(distance,desired,weight))
	camera.position = camera_target+offset*distance
	var clearance := .6-ground.clearance(camera.position)
	if clearance>0:
		var sideways := offset.slide(up).normalized()
		var vertical := .6-ground.clearance(camera_target)
		camera.position = camera_target+up*vertical+sideways*sqrt(maxf(1.0,distance*distance-vertical*vertical))
	camera.look_at(camera_target,up)


func _setup_portrait() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var frame := PanelContainer.new()
	layer.add_child(frame)
	frame.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	frame.offset_left = -352
	frame.offset_top = -352
	frame.offset_right = -32
	frame.offset_bottom = -32
	var border := StyleBoxFlat.new()
	border.border_color = Color("#58bcba")
	border.set_border_width_all(3)
	frame.add_theme_stylebox_override("panel",border)
	var view := TextureRect.new()
	frame.add_child(view)
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	portrait.size = Vector2i(512,512)
	portrait.msaa_3d = Viewport.MSAA_4X
	add_child(portrait)
	view.texture = portrait.get_texture()
	portrait.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	var label := Label.new()
	layer.add_child(label)
	label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	label.position = Vector2(1570,693)
	label.text = "CHUBZ CAM"
	label.add_theme_constant_override("outline_size",6)
	label.add_theme_color_override("font_outline_color",Color("#102530"))
	label.add_theme_font_size_override("font_size",22)


func _crash(body: RocketBody) -> void:
	if not is_inside_tree():
		return
	if body==rocket:
		finished = true
		success = false
		portrait.landed = false
		chart.hide()
		ignition.disabled = true
		throttle_command = 0
		_sample_mission()
		mission.report("VEHICLE LOST")
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0
	body.hide()
	var stack := body.stack
	for i in stack.parts.size():
		var part := stack.parts[i]
		var piece := RigidBody3D.new()
		piece.physics_material_override = PhysicsMaterial.new()
		piece.physics_material_override.friction = .12
		piece.physics_material_override.bounce = .13
		piece.gravity_scale = 0
		var propellant: float = stack.entries[i].remaining if body.priority else part.propellant*body.fuel/maxf(1,stack.fuel_capacity)
		piece.mass = part.dry_mass+propellant
		var model := part.model.instantiate() as Node3D
		model.basis = RocketPart.orientation(stack.entries[i])
		piece.add_child(model)
		SetDressing.lights(model,part.id)
		var shape := CylinderShape3D.new()
		shape.radius = part.radius
		shape.height = part.height
		var collision := CollisionShape3D.new()
		collision.shape = shape
		piece.add_child(collision)
		var arm := body.basis * (stack.positions[i]-body.center_of_mass)
		piece.transform = body.transform.translated_local(stack.positions[i])
		piece.linear_velocity = body.incoming + body.incoming_spin.cross(arm)
		piece.angular_velocity = body.incoming_spin
		piece.continuous_cd = true
		add_child(piece)
		piece.reset_physics_interpolation()
		var kick := clampf(body.impact_speed * .22,2.0,6.0)
		var direction := body.basis.x * (1 if i%2 else -1)
		piece.linear_velocity += direction * kick
		piece.angular_velocity += direction.cross(Vector3.UP) * kick * .55
		debris.append(piece)
		get_tree().create_timer(15,false).timeout.connect(piece.queue_free)
	var source := preload("res://scripts/flight/exhaust.gd").new()
	add_child(source)
	var burst := source.particles(true)
	burst.reparent(self)
	source.queue_free()
	if body!=rocket:
		detached.erase(body)
		body.queue_free()
	burst.global_position = body.impact_point
	burst.one_shot = true
	burst.explosiveness = .94
	burst.finished.connect(burst.queue_free)
	burst.emitting = true
	var flash := OmniLight3D.new()
	add_child(flash)
	flash.position = body.impact_point + Vector3.UP
	flash.light_color = Color("#ffb566")
	flash.light_energy = 12
	var fade := create_tween()
	fade.tween_property(flash,"light_energy",0,.28)
	fade.tween_callback(flash.queue_free)


## Loose debris sinks slowly through lakes and throws a small splash on entry.
func _sink(piece: RigidBody3D) -> void:
	var height := world.altitude(piece.position)
	var flooded := height<Terrain.SEA and ground.elevation_at(piece.position)<Terrain.SEA
	var was: bool = piece.get_meta("wet",false)
	if flooded:
		var up := world.up(piece.position)
		if not was and -piece.linear_velocity.dot(up)>3:
			splash(piece.global_position,-piece.linear_velocity.dot(up)*.6,1.2)
		piece.apply_central_force(up*piece.mass*world.gravity(piece.position).length()*.72-piece.linear_velocity*piece.mass*1.6)
	piece.set_meta("wet",flooded)


## Spray, a foam ring and a slap on the water surface. Strength is the entry
## speed in m/s, size the hull length; both only scale the effect.
func splash(point: Vector3, strength: float, size := 4.0) -> void:
	var up := world.up(point)
	var surface := point-up*(world.altitude(point)-Terrain.SEA-.05)
	# Debris arriving together shares one splash.
	var now := Time.get_ticks_msec()
	for recent in recent_splashes:
		if now-recent[0]<450 and recent[1].distance_to(surface)<6.0:
			return
	recent_splashes = recent_splashes.filter(func(r): return now-r[0]<450)
	recent_splashes.append([now,surface])
	var power := clampf(strength/14.0,.25,1.6)
	var root := Node3D.new()
	add_child(root)
	root.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,up)),surface)
	var spray := GPUParticles3D.new()
	spray.amount = int(40+60*power*(.5+.25*Navigation.options.particles))
	spray.lifetime = 1.5+power*.5
	spray.one_shot = true
	spray.explosiveness = .9
	spray.visibility_aabb = AABB(Vector3(-20,-2,-20),Vector3(40,30,40))
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	motion.emission_ring_axis = Vector3.UP
	motion.emission_ring_radius = clampf(size*.22,.4,2.2)
	motion.emission_ring_inner_radius = motion.emission_ring_radius*.6
	motion.emission_ring_height = .1
	motion.direction = Vector3.UP
	motion.spread = 24
	motion.initial_velocity_min = 2.5*power+1
	motion.initial_velocity_max = 7.5*power+2
	motion.gravity = Vector3.DOWN*9.8
	motion.radial_accel_min = 1.2
	motion.radial_accel_max = 3.4
	motion.scale_min = .35
	motion.scale_max = 1.1+power*.5
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.colors = PackedColorArray([Color("#f4fbffa8"),Color("#cfe6ee00")])
	motion.color_ramp = fade
	spray.process_material = motion
	var drop := QuadMesh.new()
	drop.size = Vector2(.38,.38)
	var paint := StandardMaterial3D.new()
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	paint.vertex_color_use_as_albedo = true
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var soft := GradientTexture2D.new()
	soft.gradient = Gradient.new()
	soft.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0)])
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(.5,.5)
	soft.fill_to = Vector2(.5,1)
	paint.albedo_texture = soft
	drop.material = paint
	spray.draw_pass_1 = drop
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(spray)
	spray.emitting = true
	# Two foam rings run outward and fade.
	for k in 2:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = .93
		torus.outer_radius = 1.0
		torus.rings = 36
		torus.ring_segments = 4
		ring.mesh = torus
		var foam := StandardMaterial3D.new()
		foam.albedo_color = Color(.93,.97,1,.5)
		foam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		foam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring.material_override = foam
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var start := clampf(size*.25,.5,2.5)*(1+k*.5)
		ring.scale = Vector3(start,.05,start)
		root.add_child(ring)
		var grow := create_tween().set_parallel()
		var reach := start+(4+5*power)*(1.4-k*.4)
		grow.tween_property(ring,"scale",Vector3(reach,.05,reach),2.4+k).set_delay(k*.25).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		grow.tween_property(foam,"albedo_color:a",0.0,2.4+k).set_delay(k*.25)
	Navigation.sound.splash(power)
	splashes.append(now)
	get_tree().create_timer(4.5,false).timeout.connect(root.queue_free)
