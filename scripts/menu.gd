extends Node3D
## Presents the main menu and opens the hangar.

var camera: Camera3D
var elapsed: float = 0.0
var message: Label
var actions: VBoxContainer
var center: Vector3 = Vector3.ZERO
var tag: Label3D
var name_field: LineEdit
var solo_box: VBoxContainer
var panels: Dictionary = {}
var tabs: Dictionary = {}
var backing: Panel
var rules_box: VBoxContainer
var rules_text: Label
var rules: Dictionary = {}     # career (bool) -> its button
var slots: HBoxContainer       # the saved careers
var erase: Button
var sure := false

const LOGO := "res://assets/brand/logo.png"
const LOGO_WIDTH := 420.0


const Chubz := preload("res://scripts/chubz/chubz.gd")
const SHOW := [["IDLE",5,3.5],["JOY",3,3.5],["IDLE",0,6.0],["EXCITED",0,3.0],["LAUGH",1,3.0],["IDLE",0,5.0],["AWE",0,3.0],["JOY",14,15.3]]
var pip: Chubz
var show_at := 0.8
var show_index := -1


func _ready() -> void:
	if "--verify-return" in OS.get_cmdline_user_args():
		Navigation.go.call_deferred(Navigation.HANGAR)
		return
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	SetDressing.sky(self,false)
	# Build the display stack separately from the player's current design.
	var current := Workshop.snapshot()
	Workshop.example()
	var stack := Workshop.flight_stack()
	Workshop.restore(current)
	var display := Node3D.new()
	add_child(display)
	stack.assemble(display,false)
	# The player's Chubz waits beside the rocket with a name sign over its head.
	pip = Chubz.new()
	pip.position = Vector3(2.1,0,.7)
	add_child(pip)
	tag = Label3D.new()
	tag.text = Session.nick
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.fixed_size = true
	tag.pixel_size = .0006
	tag.font_size = 64
	tag.outline_size = 16
	tag.position.y = 2.05
	pip.add_child(tag)
	center.y = stack.height * .5
	camera = Camera3D.new()
	camera.fov = 43
	add_child(camera)
	_process(0)
	_interface()


func _process(delta: float) -> void:
	if backing and actions.get_child_count()>2:
		var top: Control = actions.get_child(2)
		var bottom := top.position.y+top.size.y
		for node in actions.get_children():
			var item := node as Control
			if item and item.visible and not (item==message and message.text==""):
				var end := item.position.y+item.size.y
				if item is VBoxContainer:
					end = item.position.y
					for inner in item.get_children():
						if inner is Control and inner.visible and not (inner is Label and inner.text==""):
							end = maxf(end,item.position.y+inner.position.y+inner.size.y)
				bottom = maxf(bottom,end)
		backing.position = actions.position+Vector2(-30,top.position.y-28)
		backing.size = Vector2(actions.size.x+60,bottom-top.position.y+56)
		backing.modulate.a = actions.modulate.a
	if not camera:
		return
	elapsed += delta
	show_at -= delta
	pip.played += delta
	if show_at<0.0:
		show_index = (show_index+1)%SHOW.size()
		show_at = SHOW[show_index][2]
		pip.mood = SHOW[show_index][0]
		pip.perform(SHOW[show_index][1])
	var eye := pip.to_local(camera.global_position)
	pip.gaze = Vector2(clampf(atan2(eye.x,eye.z),-.9,.9),clampf(eye.y/maxf(1.,eye.length()),-.4,.6))
	pip.animate(delta)
	var angle := .36 + .26 * sin(elapsed*.11)
	var direction := Vector3(sin(angle),0,cos(angle))
	var distance := center.y*3.23 + .5*sin(elapsed*.18)
	camera.position = direction*distance + Vector3.UP*(3.25 + 1.48*sin(elapsed*.14))
	camera.look_at(center + Vector3(-direction.z,0,direction.x)*distance*.238)


func _interface() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var shade := TextureRect.new()
	var fade := GradientTexture2D.new()
	fade.width = 512
	fade.height = 1
	fade.gradient = Gradient.new()
	fade.gradient.offsets = PackedFloat32Array([0,.27,.62])
	fade.gradient.colors = PackedColorArray([Color("#031320fa"),Color("#0a2335cb"),Color("#10283b00")])
	shade.texture = fade
	layer.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backing = Panel.new()
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate := SetDressing.plate("plate_dark",24,0)
	plate.modulate_color = Color(1,1,1,.93)
	backing.add_theme_stylebox_override("panel",plate)
	layer.add_child(backing)
	actions = VBoxContainer.new()
	actions.theme = SetDressing.theme()
	actions.position = Vector2(130,96)
	actions.custom_minimum_size.x = 420
	actions.add_theme_constant_override("separation",13)
	layer.add_child(actions)
	_title()
	var motto := SetDressing.label(actions,"Serious physics. Silly astronauts.",24)
	motto.add_theme_font_override("font",SetDressing.font("bold"))
	motto.add_theme_color_override("font_color",Color("#98f0e0"))
	motto.add_theme_color_override("font_outline_color",Color("#0a1a1f"))
	motto.add_theme_constant_override("outline_size",6)
	motto.custom_minimum_size.y = 62
	_name_row()
	_mode_row()
	_rules_row()
	solo_box = VBoxContainer.new()
	solo_box.add_theme_constant_override("separation",13)
	actions.add_child(solo_box)
	for mode in ["host","join"]:
		var panel = preload("res://scripts/net/lobby.gd").new(mode)
		panel.hide()
		actions.add_child(panel)
		panels[mode] = panel
	Navigation.button(solo_box,"Play",play,true)
	Navigation.button(solo_box,"Settings",Navigation.settings)
	Navigation.button(solo_box,"Exit Game",get_tree().quit)
	message = SetDressing.label(actions,"",21)
	message.modulate = Color("#ffd397")
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if Session.last_message != "":
		message.text = Session.last_message
		Session.last_message = ""
	show_mode("solo")
	if Session.is_host():
		show_mode("host")
	elif Session.is_client():
		show_mode("join")
	actions.modulate.a = 0
	create_tween().tween_property(actions,"modulate:a",1.,.34)


## Logo picture (assets/brand/logo.png, any ~1200x450 art) where the title text was;
## the old text title stays as a fallback if the picture is missing.
func _title() -> void:
	var art: Texture2D = load(LOGO) if ResourceLoader.exists(LOGO) else null
	if art and art.get_width() > 0 and art.get_height() > 0:
		var logo := TextureRect.new()
		logo.name = "Logo"
		logo.texture = art
		# Shown at ~40% size: mipmaps keep the downscaled outline smooth (the import has none).
		var image := art.get_image()
		if image and not image.is_compressed() and not image.has_mipmaps() and image.generate_mipmaps() == OK:
			logo.texture = ImageTexture.create_from_image(image)
			logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Fills the column width (420), height from the picture's aspect, within the old title's room.
		logo.custom_minimum_size = Vector2(LOGO_WIDTH,clampf(LOGO_WIDTH*art.get_height()/art.get_width(),110,210))
		actions.add_child(logo)
		return
	var title := SetDressing.label(actions,"CHUBZ",112)
	title.add_theme_font_override("font",SetDressing.font("title"))
	title.add_theme_color_override("font_color",SetDressing.ORANGE)
	title.add_theme_color_override("font_outline_color",Color("#10262d"))
	title.add_theme_constant_override("outline_size",22)
	title.add_theme_color_override("font_shadow_color",Color("#4fe0c8b0"))
	title.add_theme_constant_override("shadow_offset_x",7)
	title.add_theme_constant_override("shadow_offset_y",7)


func _name_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",10)
	actions.add_child(row)
	name_field = LineEdit.new()
	name_field.text = Session.nick
	name_field.max_length = 16
	name_field.placeholder_text = "Your name"
	name_field.custom_minimum_size = Vector2(300,56)
	name_field.add_theme_font_size_override("font_size",26)
	name_field.add_theme_font_override("font",SetDressing.font("bold"))
	name_field.text_changed.connect(_name_typed)
	name_field.text_submitted.connect(func(_t): _save_name())
	row.add_child(name_field)
	var ok := Navigation.button(row,"OK",_save_name)
	ok.custom_minimum_size.x = 110
	ok.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	ok.custom_minimum_size.y = 56


func _name_typed(text: String) -> void:
	tag.text = text.strip_edges() if text.strip_edges() != "" else "?"
	tag.modulate = Color.WHITE if Session.valid_name(text) else Color("#ff9a80")


func _save_name() -> void:
	if Session.set_nick(name_field.text):
		name_field.text = Session.nick
		message.text = "Name saved: %s" % Session.nick
	else:
		message.text = "A name is 2-16 letters, digits, spaces, - or _."
	_name_typed(name_field.text)


func _mode_row() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	actions.add_child(row)
	for mode in ["solo","host","join"]:
		var tab := Navigation.button(row,mode.capitalize(),show_mode.bind(mode),mode == "solo")
		tab.custom_minimum_size.y = 50
		tabs[mode] = tab


## Career or creative: for Solo and for the host. Guests get the host's choice.
func _rules_row() -> void:
	rules_box = VBoxContainer.new()
	rules_box.add_theme_constant_override("separation",7)
	actions.add_child(rules_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	rules_box.add_child(row)
	for career in [true,false]:
		var button := Navigation.button(row,"Career" if career else "Creative",_choose.bind(career))
		button.custom_minimum_size.y = 50
		rules[career] = button
	rules_text = SetDressing.label(rules_box,"",18)
	rules_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_text.custom_minimum_size = Vector2(420,48)
	rules_text.modulate = Color("#98e2d6")
	slots = HBoxContainer.new()
	slots.add_theme_constant_override("separation",8)
	rules_box.add_child(slots)
	for n in range(1,Contracts.SLOTS+1):
		var item := Navigation.button(slots,"",_slot.bind(n))
		item.custom_minimum_size.y = 62
		item.add_theme_font_size_override("font_size",16)
		item.clip_text = true          # three equal cards
	erase = Navigation.button(rules_box,"",_erase)
	erase.custom_minimum_size.y = 36
	erase.add_theme_font_size_override("font_size",17)
	_choose(Session.career)


func _choose(career: bool) -> void:
	if not Session.is_client(): Session.set_career(career)
	for key in rules: SetDressing.style_button(rules[key],"go" if key==career else "secondary")
	rules_text.text = "Fly contracts, earn parts, fix what breaks. Saved as you go; the host keeps the career of the crew." if career else "The sandbox: every part, nothing ever breaks."
	_show_slots()


func _slot(n: int) -> void:
	Session.set_slot(n)
	_show_slots()


## The first press asks, the second one erases.
func _erase() -> void:
	if not sure:
		_show_slots(true)
		return
	Contracts.erase_slot(Contracts.slot)
	_show_slots()


func _show_slots(ask := false) -> void:
	sure = ask
	slots.visible = Session.career and not Session.is_client()
	for n in range(1,Contracts.SLOTS+1):
		var item: Button = slots.get_child(n-1)
		var had := Contracts.peek(n)
		item.text = "Career %d\n%s" % [n,"New" if had.is_empty() else "%s  ·  %d done" % [Career.cash(had.money),had.jobs]]
		SetDressing.style_button(item,"go" if n==Contracts.slot else "secondary")
	erase.visible = slots.visible and not Contracts.peek(Contracts.slot).is_empty()
	erase.text = "Erase it for good? Press again" if ask else "Erase career %d" % Contracts.slot


## Solo keeps the original menu; Host and Join open the online lobby panels.
func show_mode(mode: String) -> void:
	solo_box.visible = mode == "solo"
	rules_box.visible = mode != "join"
	for key in panels:
		panels[key].visible = key == mode
	for key in tabs:
		SetDressing.style_button(tabs[key],"go" if key == mode else "secondary")


func play() -> void:
	if not Navigation.has_session:
		Workshop.restore(Navigation.starter.duplicate(true))
	Navigation.go(Navigation.HALL)
