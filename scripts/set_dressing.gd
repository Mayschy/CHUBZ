class_name SetDressing
extends RefCounted
## Shares environment setup, scene props and UI styles across the game.

const WARNING := Color("#ffc574")
const READY := Color("#81ead8")
const BLOCKED := Color("#ff8a70")
const PROMPT := Color("#ffbc60")
const DARK_TEXT := Color("#09252b")
const PANEL_EDGE := Color("#48727c")
const FRAME_EDGE := Color("#58bcba")
const HOLD_RING := Color("#4df0df")
const SIGN_TEXT := Color("#94ffdf")
const HATCH_OPEN := Color("#5dff9a")
const PANEL_FILL := Color("#091c27e9")
const PRIMARY := Color("#167e77")
const PRIMARY_ACTIVE := Color("#289993")
const BUTTON_COLORS := {
	"normal": Color("#203d49"), "hover": Color("#296069"),
	"pressed": Color("#147a77"), "disabled": Color("#172933")
}

## UI theme hub (v0.0.15): painted-metal plates, sunken displays, lamps and
## bevelled buttons. Textures come from assets/ui (assets/ui/make_ui.py).
const UI_DIR := "res://assets/ui/"
const ORANGE := Color("#f29a2e")
const TEAL := Color("#4fe0c8")
const LAMP_GREEN := Color("#62ff9e")
const LAMP_AMBER := Color("#ffb53c")
const LAMP_RED := Color("#ff5a44")
const LAMP_BLUE := Color("#7fd8ff")
const TEXT := Color("#e8f3f0")
const ENGRAVE := Color("#a7cfcc")
const SHADOW := Color("#06121699")
const DIM := Color("#7c9396")
static var _textures := {}
static var _fonts := {}
static var _theme: Theme


static func texture(id: String) -> Texture2D:
	if not _textures.has(id):
		_textures[id] = load(UI_DIR+id+".png")
	return _textures[id]


## Nine-patch painted plate ("plate", "plate_dark", "plate_cream", "header").
static func plate(id := "plate", margin := 24.0, pad := 18.0) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = texture(id)
	style.set_texture_margin_all(margin)
	style.set_content_margin_all(pad)
	return style


## Shared read-only boxes for _draw code: "plate", "plate_dark", "header", "recess".
static func drawn(kind: String) -> StyleBox:
	if not _textures.has("box:"+kind):
		_textures["box:"+kind] = recess(0) if kind=="recess" else plate(kind,16 if kind=="header" else 24,0)
	return _textures["box:"+kind]


## Sunken glass display window.
static func recess(pad := 10.0) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = texture("recess")
	style.set_texture_margin_all(14)
	style.set_content_margin_all(pad)
	return style


## Bevelled button face; "hover" carries an 8 px glow drawn outside the rect.
static func button_face(kind: String, state: String) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = texture("btn_disabled" if state=="disabled" else "btn_%s_%s" % [kind,state])
	style.set_texture_margin_all(18)
	style.set_expand_margin_all(8)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 4
	style.content_margin_bottom = 6 if state!="pressed" else 3
	return style


## kind: "primary" (orange, dark text), "secondary" (teal metal), "go" (mint).
static func style_button(control: Button, kind := "secondary") -> void:
	for state in ["normal","hover","pressed","disabled"]:
		control.add_theme_stylebox_override(state,button_face(kind,state))
	control.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
	control.add_theme_stylebox_override("hover_pressed",button_face(kind,"pressed"))
	var ink := DARK_TEXT if kind!="secondary" else TEXT
	for key in ["font_color","font_hover_color","font_focus_color","font_pressed_color","font_hover_pressed_color"]:
		control.add_theme_color_override(key,ink)
	control.add_theme_color_override("font_disabled_color",Color("#6d8288"))
	control.add_theme_color_override("font_outline_color",Color("#ffffff40") if kind!="secondary" else Color("#04101480"))
	control.add_theme_constant_override("outline_size",2)


## Bold and letter-spaced faces derived from the default font.
static func font(kind := "bold") -> Font:
	if not _fonts.has(kind):
		var face := FontVariation.new()
		face.base_font = ThemeDB.fallback_font
		match kind:
			"bold": face.variation_embolden = .55
			"heavy": face.variation_embolden = 1.1
			"caps":
				face.variation_embolden = .45
				face.spacing_glyph = 2
			"title":
				face.variation_embolden = 1.15
				face.variation_transform = Transform2D(Vector2.RIGHT,Vector2(-.14,1),Vector2.ZERO)
				face.spacing_glyph = 2
		_fonts[kind] = face
	return _fonts[kind]


## Hazard stripe accent bar.
static func stripe(height := 10.0) -> TextureRect:
	var bar := TextureRect.new()
	bar.texture = texture("stripe")
	bar.stretch_mode = TextureRect.STRETCH_TILE
	bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bar.custom_minimum_size.y = height
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.modulate = Color(1,1,1,.85)
	return bar


## Shared Theme for menus and consoles: buttons, pickers, fields, sliders, popups.
static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = ThemeDB.fallback_font
	for type in ["Button","OptionButton"]:
		for state in ["normal","hover","pressed","disabled"]:
			t.set_stylebox(state,type,button_face("secondary",state))
		t.set_stylebox("focus",type,StyleBoxEmpty.new())
		t.set_stylebox("hover_pressed",type,button_face("secondary","pressed"))
		t.set_color("font_color",type,TEXT)
		t.set_color("font_hover_color",type,Color.WHITE)
		t.set_color("font_pressed_color",type,TEXT)
		t.set_color("font_focus_color",type,TEXT)
		t.set_color("font_disabled_color",type,Color("#6d8288"))
	var field := recess(12)
	field.content_margin_left = 16
	t.set_stylebox("normal","LineEdit",field)
	t.set_stylebox("focus","LineEdit",StyleBoxEmpty.new())
	t.set_stylebox("read_only","LineEdit",recess(12))
	t.set_color("font_color","LineEdit",Color("#ffd28a"))
	t.set_color("caret_color","LineEdit",ORANGE)
	t.set_color("font_placeholder_color","LineEdit",Color("#6f8c90"))
	t.set_color("selection_color","LineEdit",Color("#2b8c84"))
	var track := recess(0)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	track.set_texture_margin_all(8)
	t.set_stylebox("slider","HSlider",track)
	var fill := surface(Color("#3cc7b2"),5)
	fill.content_margin_top = 5
	fill.content_margin_bottom = 5
	t.set_stylebox("grabber_area","HSlider",fill)
	t.set_stylebox("grabber_area_highlight","HSlider",surface(Color("#6fe7cf"),5))
	t.set_icon("grabber","HSlider",texture("knob"))
	t.set_icon("grabber_highlight","HSlider",texture("knob"))
	var popup := plate("plate_dark",24,12)
	t.set_stylebox("panel","PopupMenu",popup)
	t.set_stylebox("hover","PopupMenu",surface(Color("#2b8c84"),6))
	t.set_color("font_color","PopupMenu",TEXT)
	t.set_color("font_hover_color","PopupMenu",Color.WHITE)
	t.set_color("font_disabled_color","PopupMenu",Color("#5b7175"))
	t.set_constant("v_separation","PopupMenu",8)
	t.set_color("font_color","Label",TEXT)
	t.set_color("font_shadow_color","Label",SHADOW)
	t.set_constant("shadow_offset_y","Label",2)
	t.set_constant("shadow_offset_x","Label",0)
	_theme = t
	return t


## Draws a glowing indicator lamp (lens + halo) centred at `at`.
static func draw_lamp(canvas: CanvasItem, at: Vector2, radius: float, tint: Color, on: bool) -> void:
	if on:
		var halo := radius*3.4
		canvas.draw_texture_rect(texture("glow"),Rect2(at-Vector2(halo,halo),Vector2(halo,halo)*2),false,Color(tint,.55))
	var lens := Color(tint.lerp(Color.WHITE,.12),1) if on else Color(tint.darkened(.72),1).lerp(Color("#2a3438"),.55)
	canvas.draw_texture_rect(texture("lamp"),Rect2(at-Vector2(radius,radius),Vector2(radius,radius)*2),false,lens)


## Engraved caption: light text with a dark lower edge, as if cut into paint.
static func engrave(canvas: CanvasItem, at: Vector2, text: String, size := 15, tint := ENGRAVE, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var face := font("caps")
	canvas.draw_string(face,at+Vector2(0,1.5),text,align,width,size,Color(0,0,0,.55))
	canvas.draw_string(face,at,text,align,width,size,tint)


static func surface(fill: Color, radius: int, edge := Color.BLACK, width := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	if width > 0:
		style.border_color = edge
		style.set_border_width_all(width)
	return style


static func sky(parent: Node3D, indoor: bool, hall_scale := 1.0, hall_model := "") -> Node:
	if not parent.get_viewport() is SubViewport and parent.get_script()!=null:
		var site := preload("res://scripts/daylight.gd").new()
		site.indoor = indoor
		site.hall_scale = hall_scale
		site.hall_model = hall_model
		parent.add_child(site)
		if not indoor and parent.scene_file_path.ends_with("menu.tscn"):
			box(parent,Vector3(4000,1,4000),Vector3.DOWN*.5,Color("#6d824d"))
		return site
	var environment := Environment.new()
	var atmosphere := ProceduralSkyMaterial.new()
	atmosphere.sky_top_color = Color("#132f48") if indoor else Color("#2677b3")
	atmosphere.sky_horizon_color = Color("#a6c8cb")
	var dome := Sky.new()
	dome.sky_material = atmosphere
	environment.background_mode = Environment.BG_SKY
	environment.sky = dome
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#b6d5e8")
	environment.ambient_light_energy = 0.46
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_color = Color("#fff1d6")
	sun.light_energy = 0.72 if indoor else 1.25
	sun.shadow_enabled = true
	parent.add_child(sun)
	return world


static func box(parent: Node3D, dimensions: Vector3, origin: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	var panel := MeshInstance3D.new()
	panel.mesh = mesh
	panel.position = origin
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = 0.44
	paint.metallic = 0.21
	panel.material_override = paint
	parent.add_child(panel)


static func ground(parent: Node3D, width: float, color: Color) -> void:
	var size := Vector3(width, 1, width)
	var origin := Vector3.DOWN * 0.5
	box(parent, size, origin, color)
	var body := StaticBody3D.new()
	body.position = origin
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	parent.add_child(body)


static func console(parent: Node3D, offset: Vector2) -> VBoxContainer:
	var canvas := CanvasLayer.new()
	parent.add_child(canvas)
	var panel := PanelContainer.new()
	panel.position = offset
	panel.theme = theme()
	var style := plate("plate",24,24)
	style.content_margin_top = 22
	style.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", style)
	canvas.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 13)
	rows.add_theme_font_size_override("font_size", 23)
	panel.add_child(rows)
	return rows


static func label(rows: BoxContainer, title: String, size: int) -> Label:
	var field := Label.new()
	field.text = title
	field.add_theme_font_size_override("font_size", size)
	rows.add_child(field)
	return field


static func button(rows: BoxContainer, title: String, action: Callable) -> Button:
	var control := Button.new()
	control.focus_mode = Control.FOCUS_NONE
	control.text = title
	control.add_theme_font_size_override("font_size", 23)
	control.custom_minimum_size.y = 43
	style_button(control,"primary" if title.begins_with("Go to") or title.begins_with("Stage ") else "secondary")
	control.pressed.connect(action)
	rows.add_child(control)
	return control


static func lights(model: Node,id: StringName) -> void:
	if not id in ["capsule","lamp"]:
		return
	var assembly := preload("res://scripts/worklight.gd").new()
	if id=="lamp":
		assembly.mount(Vector3(.155,0,0),Vector3(1,-.42,0))
	else:
		for side in [-1,1]:
			assembly.mount(Vector3(side*.252,-.241,.652),Vector3(side*.25,-.65,1))
	model.add_child(assembly)
