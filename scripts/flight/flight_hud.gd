extends Node
## FlightHud builds flight overlays and presents stage, recovery and crew feedback.

signal stage_requested

const SPECTATOR_TEXT := "No passenger module — watching the flight"

var flight: FlightSession
## Online crew portraits beside flight.portrait (see crew_panel.gd).
var crew_panel := preload("res://scripts/flight/crew_panel.gd").new()
var banner: PanelContainer
var banner_text: Label


func setup() -> void:
	_setup_portrait()
	flight.add_child(flight.camera)
	var canvas := CanvasLayer.new()
	flight.add_child(canvas)
	flight.hud.telemetry = flight.telemetry
	canvas.add_child(flight.hud)
	var rows := SetDressing.console(flight, Vector2(24, 202))
	SetDressing.label(rows, "FLIGHT   /   STAGING", 21)

	flight.crew = SetDressing.label(rows, Session.say("Harness snug."), 23)
	flight.stage_info = SetDressing.label(rows,"",21)
	flight.conditions = SetDressing.label(rows,"",20)
	flight.ignition = SetDressing.button(rows, "Stage 1 [Space]", stage_requested.emit)
	flight.ignition.disabled = flight.rocket.fuel <= 0.0
	if flight.ignition.disabled:
		flight.crew.text = Session.say("Did we pack a tank?")
	SetDressing.label(rows, "W / S  Pitch     A / D  Yaw\nQ / E  Roll      Shift / Ctrl  Throttle\nT  Stability assist    L  Lights\nRMB  Orbit   C  Mode   F  Focus\nHold F  Exit when stopped    N  Legs", 21)
	SetDressing.button(rows, "Return to Workshop", Navigation.leave.bind(Navigation.HALL))
	var map_layer := CanvasLayer.new()
	map_layer.layer = 10
	flight.add_child(map_layer)
	flight.chart.telemetry = flight.telemetry
	flight.chart.hide()
	map_layer.add_child(flight.chart)
	_setup_banner()


## Online crew: [{"peer", "name", "color", "seat", "emotion"}], up to 3 shown.
## The local peer (Session.me()) keeps flight.portrait; others get small portraits.
## A list with only the local player (or never calling this) keeps the Solo look.
func set_crew(list: Array) -> void:
	crew_panel.set_crew(list)


## Emote 1..4 on the portrait of `peer` (local peer -> flight.portrait).
func emote(peer: int, index: int) -> bool:
	return crew_panel.emote(peer,index)


## Top-centre banner for a player who has no seat and only watches the flight.
func spectator(on: bool, text := "") -> void:
	banner_text.text = text if text else SPECTATOR_TEXT
	banner.visible = on


func _setup_banner() -> void:
	var layer := CanvasLayer.new()
	layer.name = "SpectatorBanner"
	add_child(layer)
	banner = PanelContainer.new()
	var style := SetDressing.surface(SetDressing.PANEL_FILL,13,SetDressing.PANEL_EDGE,1)
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	banner.add_theme_stylebox_override("panel",style)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(banner)
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.offset_top = 28
	banner_text = Label.new()
	banner_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_text.add_theme_font_size_override("font_size",26)
	banner_text.add_theme_color_override("font_color",SetDressing.READY)
	banner.add_child(banner_text)
	banner.hide()


func refresh(t: FlightSession.Telemetry, delta: float) -> void:
	flight.conditions.text = t.status
	if t.heat>90 or t.has_shield:
		flight.conditions.text += "\nTemperature %.0f °C   Heat load %.0f%%" % [t.heat,t.heat_load*100]
		if t.has_shield:
			flight.conditions.text += "\nAblator %.0f%%" % (t.shield_left*100)
		if t.warning:
			flight.conditions.text += "\n"+t.warning
	flight.stage_info.text = "Stage %d / %d    Engines %d\n%s" % [flight.stage,Workshop.stages,t.active_engines,flight.staging.remaining()]
	if flight.guided_design and (flight.stage==0 or flight.pilot.mode or (flight.stage==2 and t.altitude_asl>t.air_top)): flight.stage_info.text += "\nG   "+(flight.pilot.mode if flight.pilot.mode else "Guidance")+"     X   Cut"
	flight.ignition.disabled = t.outside or flight.stage>=Workshop.stages or t.broken
	flight.ignition.text = "Stage %d [Space]" % (flight.stage+1) if flight.stage<Workshop.stages else "Sequence complete"
	flight.portrait.stable = t.orbit.get("pe",-1)>t.air_top
	flight.portrait.react(t,delta)
	crew_panel.react(t,delta)
	if t.broken:
		flight.crew.text = Session.say("Vehicle lost.")
		return
	if t.launched:
		if t.afloat:
			flight.crew.text = Session.say("We float! Mostly.")
		elif t.finished and t.on_ground:
			flight.crew.text = Session.say("Back on solid ground.") if t.success else Session.say("That was a rough one.")
		elif t.inflation > 0:
			flight.crew.text = Session.say("Nice and slow.")
		elif flight.portrait.stable:
			flight.crew.text = Session.say("Look! A whole planet.")
		elif t.fuel <= 0.0:
			flight.crew.text = Session.say("It got very quiet.")
		elif t.spin > 0.85:
			flight.crew.text = Session.say("Which way was up?")
		elif t.thrust > t.mass * 17:
			flight.crew.text = Session.say("My cheeks are vibrating.")
		else:
			flight.crew.text = Session.say("Flight systems nominal. Probably.")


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
	border.border_color = SetDressing.FRAME_EDGE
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
	label.text = "%s CAM" % Session.nick.to_upper()
	label.add_theme_constant_override("outline_size",6)
	label.add_theme_color_override("font_outline_color",Color("#102530"))
	label.add_theme_font_size_override("font_size",22)
	crew_panel.flight = flight
	crew_panel.layer = layer
	crew_panel.main_frame = frame
	crew_panel.main_label = label
	add_child(crew_panel)
	crew_panel.build_main_caption()
