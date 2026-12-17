extends Node3D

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


func _ready() -> void:
	SetDressing.sky(self, false)
	site = get_child(0) as WorldEnvironment
	SetDressing.box(self,Vector3(550,1,550),Vector3.DOWN*.5,Color("#6d824d"))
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
	_surface(rocket)
	rocket.shattered.connect(_crash.bind(rocket))
	camera.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	_setup_portrait()
	add_child(camera)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	hud.flight = self
	canvas.add_child(hud)
	var rows := SetDressing.console(self, Vector2(24, 202))
	SetDressing.label(rows, "FLIGHT   /   STAGING", 21)

	crew = SetDressing.label(rows, "Pip · Harness snug.", 23)
	stage_info = SetDressing.label(rows,"",21)
	conditions = SetDressing.label(rows,"",20)
	ignition = SetDressing.button(rows, "Stage 1 [Space]", _manual_stage)
	ignition.disabled = rocket.fuel <= 0.0
	if ignition.disabled:
		crew.text = "Pip · Did we pack a tank?"
	SetDressing.label(rows, "W / S  Pitch     A / D  Yaw\nQ / E  Roll      Shift / Ctrl  Throttle\nT  Stability assist    L  Lights\nRMB  Orbit   C  Mode   F  Focus\nHold F  Exit on pad    N  Legs", 21)
	SetDressing.button(rows, "Return to Workshop", Navigation.leave.bind(Navigation.HALL))
	var map_layer := CanvasLayer.new()
	map_layer.layer = 10
	add_child(map_layer)
	chart.flight = self
	chart.hide()
	map_layer.add_child(chart)
	add_child(boarding)
	_follow_camera(1.0)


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


var remote_patch: MeshInstance3D
var patches := {}

func _surface(body: RigidBody3D):
	var h := world.altitude(body.position)
	var patch: StaticBody3D = patches.get(body)
	if h>220:
		if patch:
			patch.queue_free()
			patches.erase(body)
		return
	if not patch:
		patch = StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = Vector3(300,30,300)
		shape.position.y = -15
		patch.add_child(shape)
		add_child(patch)
		patches[body] = patch
	else:
		var offset := body.position-patch.position
		if offset.slide(patch.basis.y).length()<60: return
	var normal := world.radial(body.position).normalized()
	patch.transform = Transform3D(Basis(Quaternion(Vector3.UP,normal)),body.position-normal*h)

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
	for owner_body in patches.keys():
		if not is_instance_valid(owner_body):
			patches[owner_body].queue_free()
			patches.erase(owner_body)
	for body in [rocket]+detached:
		if is_instance_valid(body): _surface(body)
	for piece in debris:
		if is_instance_valid(piece):
			_surface(piece)
			piece.apply_central_force(world.gravity(piece.position)*piece.mass)
	if not launched or rocket.broken or finished:
		return
	duration += delta
	ceiling = maxf(ceiling,rocket.altitude())
	peak = maxf(peak,rocket.linear_velocity.length())
	if ceiling>1 and rocket.on_ground:
		_finish(rocket.touchdown<=9 and rocket.basis.y.dot(rocket.up())>.78 and not rocket.recovery.damaged)
		return
	throttle_command = clampf(throttle_command + delta * _axis(KEY_SHIFT, KEY_CTRL), 0.0, 1.0)
	rocket.throttle = throttle_command
	rocket.steering = Vector3(_axis(KEY_W, KEY_S), _axis(KEY_Q, KEY_E), _axis(KEY_A, KEY_D))
	if rocket.steering or _axis(KEY_SHIFT,KEY_CTRL): pilot.mode = ""
	if pilot.mode: pilot.step(self)


func _process(delta: float) -> void:
	_follow_camera(1.0 - exp(-10.0 * delta))
	hud.update_panel(delta)
	if site and "sky_mat" in site:
		var observer := world.radial(camera.position)/world.radius
		var altitude := maxf(0,world.altitude(camera.position))
		if not remote_patch:
			remote_patch = MeshInstance3D.new()
			remote_patch.mesh = PlaneMesh.new()
			remote_patch.mesh.size = Vector2(2600,2600)
			var ground := StandardMaterial3D.new()
			ground.albedo_color = Color("#727f49")
			site.finish_surface(ground)
			ground.metallic = 0
			remote_patch.material_override = ground
			remote_patch.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
			add_child(remote_patch)
		remote_patch.visible = altitude<1200 and Vector3(world.origin).length()>2200
		if remote_patch.visible:
			remote_patch.transform = Transform3D(Basis(Quaternion(Vector3.UP,hud.up)),rocket.position-hud.up*hud.height)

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
		site.environment.fog_density = .0024*air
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
	ignition.disabled = boarding.outside or stage>=Workshop.stages or finished or rocket.broken
	ignition.text = "Stage %d [Space]" % (stage+1) if stage<Workshop.stages else "Sequence complete"
	portrait.stable = hud.orbit.get("pe",-1)>world.top
	portrait.react(rocket,launched,delta)
	if rocket.broken:
		crew.text = "Pip · Vehicle lost."
		return
	if launched:
		if finished:
			crew.text = "Pip · Back on solid ground." if success else "Pip · That was a rough one."
		elif recovery.inflation > 0:
			crew.text = "Pip · Nice and slow."
		elif portrait.stable:
			crew.text = "Pip · Look! A whole planet."
		elif rocket.fuel <= 0.0:
			crew.text = "Pip · It got very quiet."
		elif rocket.angular_velocity.length() > 0.85:
			crew.text = "Pip · Which way was up?"
		elif rocket.delivered_thrust > rocket.mass * 17:
			crew.text = "Pip · My cheeks are vibrating."
		else:
			crew.text = "Pip · Flight systems nominal. Probably."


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
	if boarding.outside or rocket.broken or finished or stage>=Workshop.stages:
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


func _finish(ok: bool) -> void:
	if finished:
		return
	chart.hide()
	finished = true
	success = ok
	portrait.landed = ok
	throttle_command = 0
	rocket.throttle = 0
	rocket.steering = Vector3.ZERO
	for row in rocket.stack.entries:
		row.active = false
	if ok:
		var dust := preload("res://scripts/flight/exhaust.gd").new()
		add_child(dust)
		dust.steam.global_position = rocket.global_position
		dust.steam.one_shot = true
		dust.steam.explosiveness = .85
		dust.steam.emitting = true
		get_tree().create_timer(2,false).timeout.connect(dust.queue_free)
	var summary := SetDressing.console(self,Vector2(700,300))
	SetDressing.label(summary,"Mission Successful" if ok else "Mission Failed",37)
	SetDressing.label(summary,"SAFE LANDING" if ok else "CRASH LANDING",25)
	SetDressing.label(summary,"Peak altitude   %.1f m\nPeak speed   %.1f m/s\nFlight time   %.1f s\nCrew   %s" % [
		ceiling,peak,duration,"Safe" if ok else "Rescue needed"],24)
	SetDressing.button(summary,"Relaunch",get_tree().reload_current_scene)
	SetDressing.button(summary,"Return to Workshop",_return_to_hangar)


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
	var clearance := .6-world.altitude(camera.position)
	if clearance>0:
		var sideways := offset.slide(up).normalized()
		var vertical := .6-world.altitude(camera_target)
		camera.position = camera_target+up*vertical+sideways*sqrt(maxf(0,distance*distance-vertical*vertical))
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
	label.text = "PIP CAM"
	label.add_theme_constant_override("outline_size",6)
	label.add_theme_color_override("font_outline_color",Color("#102530"))
	label.add_theme_font_size_override("font_size",22)


func _crash(body: RocketBody) -> void:
	if body==rocket:
		_finish(false)
		ignition.disabled = true
		throttle_command = 0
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
