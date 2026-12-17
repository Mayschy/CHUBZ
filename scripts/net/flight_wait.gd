extends CanvasLayer
## Fallback client screen while the host flies (v0.0.14): shown only when the
## host's rocket could not be built here. Normally clients load the pad too.

var note: Label
var back: Button


func _ready() -> void:
	name = "FlightWait"
	layer = 80
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var shade := ColorRect.new()
	shade.color = Color("#031320f2")
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var rows := VBoxContainer.new()
	rows.set_anchors_preset(Control.PRESET_CENTER)
	rows.custom_minimum_size = Vector2(760,0)
	rows.position = Vector2(-380,-170)
	rows.add_theme_constant_override("separation",18)
	shade.add_child(rows)
	var title := SetDressing.label(rows,"Waiting for the flight",48)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note = SetDressing.label(rows,"%s is at the launch pad, but this game could not build the host's rocket. You can join the next flight from the hangar." % Session.player_name(1),26)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	back = Navigation.button(rows,"Waiting for the host to return ...",_back,true)
	back.disabled = Session.host_scene != Session.HALL
	if not back.disabled:
		host_back()


func _process(_delta: float) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func host_back() -> void:
	back.disabled = false
	back.text = "Back to hangar"
	note.text = "%s is back in the hangar." % Session.player_name(1)


func _back() -> void:
	Navigation.go(Navigation.HALL)
