extends Node3D
## Presents the main menu and restores locally saved designs.

var camera: Camera3D
var elapsed: float = 0.0
var message: Label
var actions: VBoxContainer
var example_button: Button
var workshop_button: Button
var saved: Array = []
var center: Vector3 = Vector3.ZERO


func _ready() -> void:
	if "--verify-return" in OS.get_cmdline_user_args():
		Navigation.go.call_deferred(Navigation.HANGAR)
		return
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	SetDressing.sky(self,false)
	# Build the display stack separately from the player's current design.
	var current := Workshop.snapshot()
	if FileAccess.file_exists(Workshop.SAVE) and Workshop.decode(FileAccess.get_file_as_string(Workshop.SAVE)):
		saved = Workshop.snapshot()
		if not Navigation.has_session and Workshop.valid():
			Navigation.last_valid = saved.duplicate(true)
	Workshop.example()
	var stack := Workshop.flight_stack()
	Workshop.restore(current)
	var display := Node3D.new()
	add_child(display)
	stack.assemble(display,false)
	center.y = stack.height * .5
	camera = Camera3D.new()
	camera.fov = 43
	add_child(camera)
	_process(0)
	_interface()


func _process(delta: float) -> void:
	if not camera:
		return
	elapsed += delta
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
	actions = VBoxContainer.new()
	actions.position = Vector2(130,152)
	actions.custom_minimum_size.x = 420
	actions.add_theme_constant_override("separation",13)
	layer.add_child(actions)
	var title := SetDressing.label(actions,"CHUBZ",112)
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = 1.1
	font.variation_transform = Transform2D(Vector2.RIGHT,Vector2(-.14,1),Vector2.ZERO)
	title.add_theme_font_override("font",font)
	var motto := SetDressing.label(actions,"Serious physics. Silly astronauts.",24)
	motto.modulate = Color("#98e2d6")
	motto.custom_minimum_size.y = 79
	var can_continue := Navigation.has_session or not saved.is_empty()
	if can_continue:
		Navigation.button(actions,"Continue",continue_game,true)
	Navigation.button(actions,"New Rocket",new_rocket,not can_continue)
	Navigation.button(actions,"Load Rocket",load_rocket).disabled = saved.is_empty()
	Navigation.button(actions,"Launch Pad",launch_pad)
	Navigation.button(actions,"Settings",Navigation.settings)
	Navigation.button(actions,"Exit Game",get_tree().quit)
	message = SetDressing.label(actions,"",21)
	message.modulate = Color("#ffd397")
	if FileAccess.file_exists(Workshop.SAVE) and saved.is_empty():
		message.text = "Saved design could not be read."
	workshop_button = Navigation.button(actions,"Open Workshop",Navigation.go.bind(Navigation.HALL))
	example_button = Navigation.button(actions,"Launch Test Rocket",_launch_example)
	workshop_button.hide()
	example_button.hide()
	actions.modulate.a = 0
	create_tween().tween_property(actions,"modulate:a",1.,.34)


func continue_game() -> void:
	if Navigation.has_session:
		Navigation.go(Navigation.HALL)
	else:
		load_rocket()


func load_rocket() -> void:
	if not saved.is_empty():
		Workshop.restore(saved.duplicate(true))
		Navigation.go(Navigation.HALL)


func new_rocket() -> void:
	Workshop.restore(Navigation.starter.duplicate(true))
	Navigation.go(Navigation.HALL)


func launch_pad() -> void:
	if not Navigation.has_session and not saved.is_empty():
		Workshop.restore(saved.duplicate(true))
	if not Workshop.valid() and not Navigation.last_valid.is_empty():
		Workshop.restore(Navigation.last_valid.duplicate(true))
	if Workshop.valid() and (Navigation.has_session or not saved.is_empty()):
		Navigation.go(Navigation.PAD)
		return
	actions.position.y = 56
	message.text = "No launch-ready design."
	workshop_button.show()
	example_button.show()


func _launch_example() -> void:
	Workshop.example()
	Navigation.go(Navigation.PAD)
