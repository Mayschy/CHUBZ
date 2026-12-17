extends CanvasLayer
## Optional mission menu. A small tab appears after the first touchdown, a
## splashdown or a crash. Tab (or a click) unfolds the result and the ways home;
## ignoring it is fine: the flight keeps going.

const Telemetry = preload("res://scripts/flight/telemetry.gd")
var telemetry: Telemetry
signal relaunch_requested
var tab: Button
var card: PanelContainer
var heading: Label
var verdict: Label
var stats: Label
var outcome := ""
var open := false
var glow := 0.0


func _ready() -> void:
	layer = 6
	set_meta("keep_outside",true)
	var corner := VBoxContainer.new()
	# Centred under the altitude tape, clear of the side panels.
	corner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	corner.offset_left = -215
	corner.offset_right = 215
	corner.offset_top = 128
	corner.alignment = BoxContainer.ALIGNMENT_BEGIN
	corner.add_theme_constant_override("separation",10)
	add_child(corner)
	tab = Button.new()
	tab.focus_mode = Control.FOCUS_NONE
	tab.alignment = HORIZONTAL_ALIGNMENT_LEFT
	tab.add_theme_font_size_override("font_size",22)
	tab.custom_minimum_size.y = 46
	for state in ["normal","hover","pressed"]:
		var face := StyleBoxFlat.new()
		face.set_corner_radius_all(10)
		face.bg_color = Color("#0b2733e6") if state=="normal" else Color("#17505a")
		face.border_color = Color("#58bcba")
		face.set_border_width_all(2)
		face.content_margin_left = 16
		face.content_margin_right = 16
		tab.add_theme_stylebox_override(state,face)
	tab.pressed.connect(toggle)
	corner.add_child(tab)
	card = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#091c27ee")
	style.set_corner_radius_all(13)
	style.border_color = Color("#48727c")
	style.set_border_width_all(1)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 16
	style.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel",style)
	corner.add_child(card)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation",11)
	card.add_child(rows)
	heading = SetDressing.label(rows,"",31)
	verdict = SetDressing.label(rows,"",22)
	stats = SetDressing.label(rows,"",21)
	SetDressing.button(rows,"Relaunch from pad",_relaunch)
	SetDressing.button(rows,"Return to hangar",_hangar)
	SetDressing.button(rows,"Keep exploring  [Tab]",toggle)
	card.hide()
	visible = false


func report(text: String) -> void:
	outcome = text
	glow = 3.0
	visible = true
	refresh()


func refresh() -> void:
	if not telemetry:
		return
	var lost: bool = telemetry.broken
	var mark := "▾" if open else "▸"
	tab.text = "%s  MISSION   %s   [Tab]" % [mark,outcome]
	heading.text = "Mission Failed" if lost else "Mission Successful" if telemetry.success else "Rough Arrival"
	if lost and telemetry.outside:
		verdict.text = "The vehicle is gone. Chubz watched it from outside."
	elif lost:
		verdict.text = "The vehicle is gone. Chubz is fine, just embarrassed."
	elif telemetry.outside:
		verdict.text = "Chubz is outside. Climb back in to fly again."
	else:
		verdict.text = "You can step out (hold F), refuel your nerve\nand take off again from here."
	stats.text = "Touchdowns   %d\nPeak altitude   %.1f m\nPeak speed   %.1f m/s\nFlight time   %.1f s" % [
		telemetry.landings,telemetry.ceiling,telemetry.peak,telemetry.duration]


func toggle() -> void:
	if not visible:
		return
	open = not open
	card.visible = open
	if open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif telemetry.outside:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode==KEY_TAB and visible:
		toggle()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible:
		return
	glow = maxf(0,glow-delta)
	tab.modulate = Color.WHITE.lerp(Color("#9dffd9"),.5+.5*sin(glow*7)) if glow>0 else Color.WHITE
	if open:
		refresh()


func _relaunch() -> void:
	relaunch_requested.emit()


func _hangar() -> void:
	Navigation.go(Navigation.HALL)
