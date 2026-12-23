extends RefCounted
## Windows of the hall terminals: one flat dark sheet, warm type, an orange accent.

const SHEET := Color("#101d26")
const CARD := Color("#182b37")
const CARD_HOVER := Color("#213a48")
const LINE := Color("#2b4350")
const WARM := Color("#e9e4d6")
const MUTED := Color("#93a8ae")
const ORANGE := Color("#f08a45")
const AMBER := Color("#ffb03a")
const TEAL := Color("#57c9bb")


static func box(fill: Color, edge := Color.TRANSPARENT, width := 0, radius := 6, pad := 0) -> StyleBoxFlat:
	var style := SetDressing.surface(fill,radius,edge,width)
	style.set_content_margin_all(pad)
	return style


static func text(parent: Node, caption: String, size: int, tint := WARM, face := "") -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",tint)
	label.add_theme_constant_override("shadow_offset_y",0)
	if face!="": label.add_theme_font_override("font",SetDressing.font(face))
	parent.add_child(label)
	return label


static func button(parent: Node, caption: String, size := 22, kind := "plain") -> Button:
	var control := Button.new()
	control.text = caption
	control.focus_mode = Control.FOCUS_NONE
	control.add_theme_font_size_override("font_size",size)
	paint_button(control,kind)
	parent.add_child(control)
	return control


## plain: quiet; go: the one action of the window; list: a row that can stay pressed.
static func paint_button(control: Button, kind: String) -> void:
	var looks := {
		"plain": [CARD,CARD_HOVER,Color("#0c161d"),WARM],
		"go": [Color("#d96a2a"),Color("#f07f3b"),Color("#a94f1c"),Color("#1b120c")],
		"list": [Color.TRANSPARENT,CARD,CARD_HOVER,WARM],
	}
	var look: Array = looks[kind]
	control.add_theme_stylebox_override("normal",box(look[0],LINE if kind=="plain" else Color.TRANSPARENT,1 if kind=="plain" else 0,6,12))
	control.add_theme_stylebox_override("hover",box(look[1],TEAL if kind=="plain" else Color.TRANSPARENT,1 if kind=="plain" else 0,6,12))
	var pressed := box(look[2],Color.TRANSPARENT,0,6,12)
	if kind=="list":
		pressed.border_color = ORANGE
		pressed.border_width_left = 5
	control.add_theme_stylebox_override("pressed",pressed)
	control.add_theme_stylebox_override("hover_pressed",pressed)
	control.add_theme_stylebox_override("disabled",box(Color("#15232c"),LINE,1,6,12))
	control.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
	for key in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		control.add_theme_color_override(key,look[3])
	control.add_theme_color_override("font_disabled_color",Color("#5d7179"))


## Shade, sheet and heading of a window on `layer`. Returns the column for its contents;
## `tools` in the header is where the caller may put something left of Close.
static func window(layer: CanvasLayer, size: Vector2, number: String, title: String, close: Callable) -> VBoxContainer:
	var shade := ColorRect.new()
	shade.color = Color("#04090dc4")
	layer.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = size
	var skin := box(SHEET,LINE,1,10)
	skin.border_width_top = 5
	skin.border_color = Color("#d96a2a")
	skin.content_margin_left = 34
	skin.content_margin_right = 34
	skin.content_margin_top = 22
	skin.content_margin_bottom = 26
	panel.add_theme_stylebox_override("panel",skin)
	center.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation",18)
	panel.add_child(rows)
	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation",18)
	rows.add_child(header)
	text(header,number,34,ORANGE,"heavy")
	text(header,title,34,WARM,"heavy").size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button(header,"  Close   Esc  ",20).pressed.connect(close)
	return rows


static func gap(size: float) -> Control:
	var control := Control.new()
	control.custom_minimum_size = Vector2(size,size)
	return control


## The player puts everything down and turns to the terminal.
static func sit(hall: HallSession) -> void:
	if hall.carried: hall.end_carry()
	hall.stop_hold()
	hall.end_tow()
	hall.console_open = true
	hall.player.active = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
