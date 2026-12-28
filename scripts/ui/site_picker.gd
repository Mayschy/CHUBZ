extends GridContainer
## The six places on Kryos where the base may stand, on the contracts terminal (v0.0.45). The host
## picks one before the flight, the autopilot of every Kryos rocket lands there.

const Desk := preload("res://scripts/ui/desk_kit.gd")
signal said(text: String)
var buttons := {}
var states := {}


func _init(width := 988.0) -> void:
	columns = 3
	add_theme_constant_override("h_separation",8)
	add_theme_constant_override("v_separation",8)
	for row in KryosRegions.LIST:
		var button := Desk.button(self,"",20,"list")
		button.toggle_mode = true
		button.custom_minimum_size = Vector2((width-16.0)/3.0,72)
		button.pressed.connect(_pick.bind(row.id))
		buttons[row.id] = button
		for line in [[row.title,20,Desk.WARM,"bold",3],["+  "+row.good,14,Color("#7fe3b0"),"",29],["−  "+row.bad,14,Color("#ffb08a"),"",48]]:
			Desk.text(button,line[0],line[1],line[2],line[3]).position = Vector2(14,line[4])
		var state := Desk.text(button,"",14,Desk.AMBER,"bold")
		state.position = Vector2((width-16.0)/3.0-112,6)
		state.size.x = 100
		state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		states[row.id] = state


func _pick(id: StringName) -> void:
	var why := Contracts.choose_site(id)
	refresh()
	said.emit(why if why!="" else "The base will stand at %s. The autopilot lands there." % KryosBase.site().title)


func refresh() -> void:
	var now := StringName(Contracts.base().site)
	for id in buttons:
		buttons[id].set_pressed_no_signal(id==now)
		buttons[id].disabled = Session.is_client()
		states[id].text = "BASE" if id==now else ""
