extends Node
## FlightHud builds flight overlays and presents stage, recovery and crew feedback.

var flight: FlightSession


func setup() -> void:
	_setup_portrait()
	flight.add_child(flight.camera)
	var canvas := CanvasLayer.new()
	flight.add_child(canvas)
	flight.hud.telemetry = flight.telemetry
	canvas.add_child(flight.hud)
	var rows := SetDressing.console(flight, Vector2(24, 202))
	SetDressing.label(rows, "FLIGHT   /   STAGING", 21)

	flight.crew = SetDressing.label(rows, "Chubz · Harness snug.", 23)
	flight.stage_info = SetDressing.label(rows,"",21)
	flight.conditions = SetDressing.label(rows,"",20)
	flight.ignition = SetDressing.button(rows, "Stage 1 [Space]", flight._manual_stage)
	flight.ignition.disabled = flight.rocket.fuel <= 0.0
	if flight.ignition.disabled:
		flight.crew.text = "Chubz · Did we pack a tank?"
	SetDressing.label(rows, "W / S  Pitch     A / D  Yaw\nQ / E  Roll      Shift / Ctrl  Throttle\nT  Stability assist    L  Lights\nRMB  Orbit   C  Mode   F  Focus\nHold F  Exit when stopped    N  Legs", 21)
	SetDressing.button(rows, "Return to Workshop", Navigation.leave.bind(Navigation.HALL))
	var map_layer := CanvasLayer.new()
	map_layer.layer = 10
	flight.add_child(map_layer)
	flight.chart.telemetry = flight.telemetry
	flight.chart.hide()
	map_layer.add_child(flight.chart)
	flight.add_child(flight.boarding)
	flight.mission.telemetry = flight.telemetry
	flight.mission.relaunch_requested.connect(flight.relaunch)
	flight.add_child(flight.mission)
	flight._sample_mission()
	flight.badge.telemetry = flight.telemetry
	flight.add_child(flight.badge)


func refresh(delta: float) -> void:
	var recovery = flight.rocket.recovery
	flight.conditions.text = recovery.status
	if recovery.heat>90 or recovery.has_shield:
		flight.conditions.text += "\nTemperature %.0f °C   Heat load %.0f%%" % [recovery.heat,recovery.heat_load*100]
		if recovery.has_shield:
			flight.conditions.text += "\nAblator %.0f%%" % (recovery.shield_left*100)
		if recovery.warning:
			flight.conditions.text += "\n"+recovery.warning
	flight.stage_info.text = "Stage %d / %d    Engines %d\n%s" % [flight.stage,Workshop.stages,flight.rocket.active_count(),flight.remaining()]
	if flight.guided_design and (flight.stage==0 or flight.pilot.mode or (flight.stage==2 and flight.rocket.altitude()>flight.world.top)): flight.stage_info.text += "\nG   "+(flight.pilot.mode if flight.pilot.mode else "Guidance")+"     X   Cut"
	flight.ignition.disabled = flight.boarding.outside or flight.stage>=Workshop.stages or flight.rocket.broken
	flight.ignition.text = "Stage %d [Space]" % (flight.stage+1) if flight.stage<Workshop.stages else "Sequence complete"
	flight.portrait.stable = flight.hud.orbit.get("pe",-1)>flight.world.top
	flight.portrait.react(flight.telemetry,delta)
	if flight.rocket.broken:
		flight.crew.text = "Chubz · Vehicle lost."
		return
	if flight.launched:
		if flight.rocket.wet>.02:
			flight.crew.text = "Chubz · We float! Mostly."
		elif flight.finished and flight.rocket.on_ground:
			flight.crew.text = "Chubz · Back on solid ground." if flight.success else "Chubz · That was a rough one."
		elif recovery.inflation > 0:
			flight.crew.text = "Chubz · Nice and slow."
		elif flight.portrait.stable:
			flight.crew.text = "Chubz · Look! A whole planet."
		elif flight.rocket.fuel <= 0.0:
			flight.crew.text = "Chubz · It got very quiet."
		elif flight.rocket.angular_velocity.length() > 0.85:
			flight.crew.text = "Chubz · Which way was up?"
		elif flight.rocket.delivered_thrust > flight.rocket.mass * 17:
			flight.crew.text = "Chubz · My cheeks are vibrating."
		else:
			flight.crew.text = "Chubz · Flight systems nominal. Probably."


func _setup_portrait() -> void:
	var layer := CanvasLayer.new()
	flight.add_child(layer)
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
	flight.portrait.size = Vector2i(512,512)
	flight.portrait.msaa_3d = Viewport.MSAA_4X
	flight.add_child(flight.portrait)
	view.texture = flight.portrait.get_texture()
	flight.portrait.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	var label := Label.new()
	layer.add_child(label)
	label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	label.position = Vector2(1570,693)
	label.text = "CHUBZ CAM"
	label.add_theme_constant_override("outline_size",6)
	label.add_theme_color_override("font_outline_color",Color("#102530"))
	label.add_theme_font_size_override("font_size",22)
