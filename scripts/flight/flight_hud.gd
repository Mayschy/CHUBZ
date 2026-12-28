extends Node
## FlightHud builds flight overlays and presents stage, recovery and crew feedback.

signal stage_requested

var lines_book := preload("res://scripts/flight/crew_lines.gd").new()

const DOCKING := ["Ascent","Arc","Insert","Rendezvous","Window","Clear","Deorbit","Fall"]     # dock_pilot.gd
const SPECTATOR_TEXT := "No passenger module — watching the flight"

var flight: FlightSession
## Online crew portraits beside flight.portrait (see crew_panel.gd).
var crew_panel := preload("res://scripts/flight/crew_panel.gd").new()
var banner: PanelContainer
var banner_text: Label


const HINTS := [["W / S","Pitch"],["A / D","Yaw"],["Q / E","Roll"],["Shift / Ctrl","Throttle"],
	["Space","Stage"],["T","Stability"],["N","Legs"],["P","Arm chute"],["L","Lights"],["I","Cabin view"],
	["M","Map"],["RMB","Look"],["C / F","Cam / Focus"],["H / V","Readouts"],["Hold F","Exit / EVA"],
	["F1–F5","Panels"],["F6","All panels"],["O","Solar arrays"]]

var bubble: PanelContainer
var rcs_gauge: Control
var home_button: Button
var home_prompt: Button


func setup() -> void:
	_setup_portrait()
	flight.add_child(flight.camera)
	var canvas := CanvasLayer.new()
	flight.add_child(canvas)
	flight.hud.telemetry = flight.telemetry
	canvas.add_child(flight.hud)
	var hud = flight.hud
	# Crew chatter: a speech bubble above the pilot portrait.
	lines_book.flight = flight
	flight.crew = _speech(canvas,"")
	# Engines & fuel: staging readout and the big Stage button.
	flight.stage_info = _label(hud.engines.content,Vector2(92,132),Vector2(298,66),"",16)
	flight.ignition = SetDressing.button(_row(hud.engines.content,Vector2(92,200),Vector2(296,44)), "Stage 1 [Space]", stage_requested.emit)
	flight.ignition.disabled = flight.rocket.fuel <= 0.0
	if flight.rocket.rcs.fitted():
		rcs_gauge = preload("res://scripts/flight/rcs_gauge.gd").new()
		canvas.add_child(rcs_gauge)
	# Recovery & heat: parachute / hull status text.
	flight.conditions = _label(hud.recovery.content,Vector2(18,140),Vector2(370,65),"",16)
	# Controls: key caps and the way back to the workshop.
	var keys := RichTextLabel.new()
	keys.bbcode_enabled = true
	keys.fit_content = false
	keys.scroll_active = false
	keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	keys.position = Vector2(18,8)
	keys.size = Vector2(372,214)
	keys.add_theme_font_size_override("normal_font_size",16)
	keys.add_theme_font_override("normal_font",SetDressing.font("bold"))
	keys.add_theme_color_override("default_color",SetDressing.TEXT)
	keys.add_theme_constant_override("table_h_separation",10)
	keys.add_theme_constant_override("line_separation",1)
	var cells := ""
	for pair in HINTS:
		cells += "[cell][color=#ffb650]%s[/color][/cell][cell]%s[/cell]" % pair
	keys.text = "[table=4]"+cells+"[/table]"
	hud.controls.content.add_child(keys)
	# v22: the old mission plate's ways home (FlightNet hides both on guests).
	var ways := _row(hud.controls.content,Vector2(16,226),Vector2(372,46))
	for item in [["Relaunch from Pad",Navigation.leave.bind(Navigation.PAD)],["Return to Workshop",Navigation.leave.bind(Navigation.HALL)]]:
		var button := SetDressing.button(ways,item[0],item[1])
		button.add_theme_font_size_override("font_size",15)
		if item[0]=="Return to Workshop":
			home_button = button
	var home_layer := CanvasLayer.new()
	home_layer.set_meta("keep_outside",true)
	flight.add_child(home_layer)
	var home_row := HBoxContainer.new()
	home_layer.add_child(home_row)
	home_row.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	home_row.offset_left = 22
	home_row.offset_right = 322
	home_row.offset_top = -360
	home_row.offset_bottom = -306
	home_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home_prompt = SetDressing.button(home_row,"Return home",Navigation.leave.bind(Navigation.HALL))
	home_prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_prompt.hide()
	var map_layer := CanvasLayer.new()
	map_layer.layer = 10
	map_layer.set_meta("keep_outside",true)
	flight.add_child(map_layer)
	flight.chart.telemetry = flight.telemetry
	flight.chart.hide()
	map_layer.add_child(flight.chart)
	_setup_banner()


func _label(parent: Control, at: Vector2, area: Vector2, text: String, size: int) -> Label:
	var field := Label.new()
	field.text = text
	field.position = at
	field.size = area
	field.clip_text = true
	field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	field.add_theme_font_size_override("font_size",size)
	field.add_theme_font_override("font",SetDressing.font("bold"))
	field.add_theme_color_override("font_color",SetDressing.TEXT)
	field.add_theme_color_override("font_shadow_color",SetDressing.SHADOW)
	field.add_theme_constant_override("shadow_offset_y",2)
	field.add_theme_constant_override("line_spacing",-2)
	parent.add_child(field)
	return field


func _row(parent: Control, at: Vector2, area: Vector2) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.position = at
	row.size = area
	row.child_entered_tree.connect(func(node):
		if node is Control: node.size_flags_horizontal = Control.SIZE_EXPAND_FILL)
	parent.add_child(row)
	return row


## Speech bubble (cream plate + tail) anchored above the bottom-right portrait.
func _speech(canvas: CanvasLayer, text: String) -> Label:
	bubble = PanelContainer.new()
	bubble.name = "CrewBubble"
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := SetDressing.surface(Color("#fbf4e4f2"),18,Color("#1a2b30"),3)
	style.content_margin_left = 20
	style.content_margin_right = 20
	# Between the expanded recovery panel and the caption above the main camera.
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	style.shadow_color = Color(0,0,0,.25)
	style.shadow_size = 6
	style.shadow_offset = Vector2(0,3)
	bubble.add_theme_stylebox_override("panel",style)
	canvas.add_child(bubble)
	bubble.hide()
	bubble.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	bubble.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	bubble.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bubble.offset_right = -40
	bubble.offset_bottom = -432
	bubble.offset_left = -40
	bubble.offset_top = -432
	var line := Label.new()
	line.text = text
	line.add_theme_font_size_override("font_size",19)
	line.add_theme_font_override("font",SetDressing.font("bold"))
	line.add_theme_color_override("font_color",Color("#1d2c31"))
	bubble.add_child(line)
	var tail := Control.new()
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tail.draw.connect(func():
		var p := Vector2(tail.size.x-40,tail.size.y+5)
		tail.draw_colored_polygon(PackedVector2Array([p,p+Vector2(26,0),p+Vector2(18,14)]),Color("#fbf4e4f2"))
		tail.draw_polyline(PackedVector2Array([p+Vector2(-1,1),p+Vector2(18,14),p+Vector2(27,1)]),Color("#1a2b30"),3,true))
	bubble.add_child(tail)
	tail.set_anchors_preset(Control.PRESET_FULL_RECT)
	return line


## Online crew: [{"peer", "name", "color", "seat", "emotion"}], up to 3 shown.
## The local peer (Session.me()) keeps flight.portrait; others get small portraits.
## A list with only the local player (or never calling this) keeps the Solo look.
func set_crew(list: Array) -> void:
	crew_panel.set_crew(list)


## Emote 1..4 on the portrait of `peer` (local peer -> flight.portrait).
func emote(peer: int, index: int) -> bool:
	return crew_panel.emote(peer,index)


## Spectators keep the centre free for navigation, contracts and warp votes.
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
	banner.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	banner.offset_left = 22
	banner.offset_right = 408
	banner.offset_top = -220
	banner.offset_bottom = -220
	banner_text = Label.new()
	banner_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_text.add_theme_font_size_override("font_size",21)
	banner_text.add_theme_color_override("font_color",SetDressing.READY)
	banner.add_child(banner_text)
	banner.hide()


func refresh(t: FlightSession.Telemetry, delta: float) -> void:
	home_button.visible = flight.can_return_home()
	home_prompt.visible = home_button.visible and flight.launched and not flight.chart.visible
	home_prompt.text = "Esc   Return home" if flight.boarding.outside else "Return home"
	var vehicle: Dictionary = flight.hud.vehicle
	vehicle.legs = not flight.rocket.stack.hardware.legs.is_empty()
	vehicle.legs_down = vehicle.legs and flight.rocket.gear_down
	vehicle.lights = Workshop.lights
	vehicle.engines = flight.rocket.engines.size()
	vehicle.stage = flight.stage
	vehicle.stages = Workshop.stages
	flight.hud.portraits = crew_panel.row_width()
	_place_boarding_label()
	if rcs_gauge:
		rcs_gauge.visible = t.nitrogen>=0 and not t.map_visible
		if rcs_gauge.visible:
			var ball: Control = flight.hud.attitude
			rcs_gauge.position = Vector2(maxf(14,ball.position.x-rcs_gauge.size.x-14),flight.hud.size.y-14-rcs_gauge.size.y).round()
			rcs_gauge.refresh(t.nitrogen,flight.sliding() and (not flight.net or flight.net.local_pilot()),delta)
	# Temperature and remaining ablator are already on the gauge above.
	var lines := PackedStringArray()
	if t.chute_state=="Drogue": lines.append("DROGUE OPEN")
	elif t.status: lines.append(t.status)
	if t.heat>90 or t.has_shield: lines.append("Heat load   %.0f%%" % (t.heat_load*100))
	if t.warning and t.warning!=t.status: lines.append(t.warning)
	flight.conditions.text = "\n".join(lines)
	# One assignment: every change of a label lays its text out again.
	var info := "Stage %d / %d    Engines %d\n" % [flight.stage,Workshop.stages,t.active_engines]
	if flight.express == &"kryos":
		var system = preload("res://scripts/flight/celestial_system.gd")
		var k: Vector3 = system.position(system.KRYOS,Navigation.world_seconds)
		var home := flight.world.icy
		var distance := t.radial.distance_to(-k if home else k) - (300000.0 if home else 75000.0)
		var destination := "Chubterra" if home else "Kryos"
		var hint: String = flight.pilot.status
		if flight.pilot.mode:
			hint = String(flight.pilot.mode).replace("Flag approach","To "+KryosBase.place())+"    X  Cut"
		if flight.pilot.mode=="Kryos orbit":
			hint = "Kryos orbit    X  Hold"
		if flight.faults and flight.faults.engine_out(): hint = "Engine offline"
		info += "%s   %.1f km\nG   %s"%[destination,distance*.001,hint]
	else:
		info += flight.staging.remaining()
		if flight.orbital.docked() or flight.orbital.busy():
			var o = flight.orbital
			if o.docked(): info += "\nG   %s\nHold Shift   Undock" % (flight.pilot.status if flight.pilot.mode else "Home on autopilot" if flight.hopper else "")
			elif o.state==o.PULLED: info += "\nThe station pulls you in"+("" if o.line else "\nA line to an orange ring: 4x faster")
			else: info += "\nClear of the station soon"
		elif flight.hopper and flight.pilot.mode in DOCKING:
			info += "\nG   "+flight.pilot.status+"     X   Cut"
		elif flight.hopper:
			var hop_text: String = flight.pilot.status if flight.pilot.status else "Hop autopilot"
			info += "\nG   "+(("HOP " + flight.pilot.mode.to_upper()) if flight.pilot.mode else hop_text)+"     X   Cut"
		elif flight.guided_design and (flight.stage==0 or flight.pilot.mode or (flight.stage==2 and t.altitude_asl>t.air_top)):
			info += "\nG   "+(flight.pilot.mode if flight.pilot.mode else "Guidance")+"     X   Cut"
	flight.stage_info.text = info
	flight.ignition.disabled = flight.eva_busy() or t.outside or flight.stage>=Workshop.stages or t.broken
	flight.ignition.text = "Stage %d [Space]" % (flight.stage+1) if flight.stage<Workshop.stages else "Sequence complete"
	flight.portrait.stable = t.orbit.get("pe",-1)>t.air_top
	flight.portrait.react(t,delta)
	crew_panel.react(t,delta)
	var line: String = lines_book.watch(t,delta)
	flight.crew.text = Session.say(line) if line else ""
	bubble.visible = line!=""


## Painted monitor bezel laid over a live portrait (16 px outside the frame border).
static func monitor_frame() -> Panel:
	var bezel := Panel.new()
	bezel.name = "Bezel"
	bezel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxTexture.new()
	style.texture = SetDressing.texture("monitor")
	style.set_texture_margin_all(22)
	style.set_expand_margin_all(19)
	bezel.add_theme_stylebox_override("panel",style)
	return bezel


## boarding.gd's bottom prompt: in its own place while walking outside (the
## panels are hidden then); inside, lifted into the free strip above the hatch
## badge so it never covers the attitude panel.
func _place_boarding_label() -> void:
	var access = flight.get("boarding")
	if not access or not access.get("label"):
		return
	var prompt: Label = access.label
	var view := prompt.get_viewport_rect().size
	var area := Rect2(24,view.y-126,view.x-48,108)
	if not access.outside:
		# The ball moves left for a crew of three. Follow it even as F5 folds.
		var ball: Control = flight.hud.attitude
		area = Rect2(ball.position.x+12,ball.position.y-176,ball.size.x-24,102)
	if prompt.get_rect()!=area:
		prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		prompt.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		prompt.add_theme_font_size_override("font_size",21)
		prompt.position = area.position
		prompt.size = area.size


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
	border.bg_color = Color("#0b1a1f")
	border.set_content_margin_all(3)
	var view := TextureRect.new()
	frame.add_child(view)
	frame.add_child(monitor_frame())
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
	label.offset_left = -352
	label.offset_right = -32
	label.offset_top = -408
	label.offset_bottom = -372
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	label.text = "%s CAM" % Session.nick.to_upper()
	label.add_theme_font_override("font",SetDressing.font("caps"))
	label.add_theme_constant_override("outline_size",6)
	label.add_theme_color_override("font_outline_color",Color("#102530"))
	label.add_theme_font_size_override("font_size",22)
	crew_panel.flight = flight
	crew_panel.layer = layer
	crew_panel.main_frame = frame
	crew_panel.main_label = label
	add_child(crew_panel)
	crew_panel.build_main_caption()
