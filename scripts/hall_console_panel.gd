extends Node
## Builds the assembly console, handles design persistence and reports launch readiness.

signal capture_requested

var hall: HallSession
var display: Label3D
var console_ui: Array = []
var save_path := Workshop.SAVE


func build_console_model() -> void:
	var desk := preload("res://assets/models/dispatch.glb").instantiate()
	desk.position = hall.CONSOLE
	desk.rotation.y = -PI/2
	hall.add_child(desk)
	hall.legend(desk,Vector3(0,2.32,.137),"ASSEMBLY   /   01",.205)
	display = hall.legend(desk,Vector3(0,2.01,.137),"",.123)
	hall.legend(desk,Vector3(0,1.71,.137),"[ E ]    STAGES    /    LAUNCH",.104,SetDressing.PROMPT)


func near_console() -> bool:
	return Vector2(hall.player.position.x - hall.CONSOLE.x,hall.player.position.z - hall.CONSOLE.z).length() < 4.5


func build_console_ui() -> void:
	var left := SetDressing.console(hall,Vector2(32,32))
	var heading := SetDressing.label(left,"CHUBZ   /   ASSEMBLY CONSOLE",30)
	heading.add_theme_font_override("font",SetDressing.font("heavy"))
	heading.add_theme_color_override("font_color",SetDressing.ORANGE)
	left.add_child(SetDressing.stripe(8))
	hall.info = SetDressing.label(left,"",22)
	hall.info.add_theme_font_override("font",SetDressing.font("bold"))
	hall.info.add_theme_stylebox_override("normal",SetDressing.recess(14))
	hall.info.add_theme_color_override("font_color",Color("#ffd28a"))
	hall.status = SetDressing.label(left,"",20)
	hall.launch = SetDressing.button(left,"Go to launch pad",_launch)
	for pair in [[["Crane  ▲  2 m",hall.crane.move_crane.bind(2.0)],["Crane  ▼  2 m",hall.crane.move_crane.bind(-2.0)]],
			[["Save",save_design],["Load",load_design]],[["Dismantle all",dismantle_all],["Close  (Esc)",close_console]]]:
		var line := HBoxContainer.new()
		left.add_child(line)
		for action in pair:
			var button := SetDressing.button(line,action[0],action[1])
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := SetDressing.console(hall,Vector2(1465,32))
	right.add_child(hall.staging)
	hall.staging.setup(hall)
	for rows in [left,right]:
		console_ui.append(rows.get_parent().get_parent())
	for canvas in console_ui:
		canvas.visible = false
	refresh()


func open_console() -> void:
	hall.console_open = true
	hall.player.active = false
	if hall.carried:
		hall.grip.end_carry()
	hall.grip.end_tow()
	hall.assembly.stop_hold()
	for canvas in console_ui:
		canvas.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	refresh()


func close_console() -> void:
	hall.orders.hide_ui()
	hall.console_open = false
	for canvas in console_ui:
		canvas.visible = false
	capture_requested.emit()


func refresh() -> void:
	if not hall.info:
		return
	hall.staging.properties()
	var mass := 0.0
	var fuel := 0.0
	var thrust := 0.0
	var liftoff := 0.0
	var moment := Vector3.ZERO
	for entry in Workshop.layout:
		var part := Workshop.part(entry)
		var wet := part.dry_mass + part.propellant + Cargo.row_mass(entry)
		moment += entry.pos * wet
		mass += wet
		fuel += part.propellant
		thrust += part.thrust * entry.limit / 100.0
		if entry.stage == 0:
			liftoff += part.thrust * entry.limit / 100.0 * (-1 if entry.get("flipped",false) else 1)
	var twr := liftoff / (mass * RocketForces.STANDARD_GRAVITY) if fuel else 0.0
	display.text = "%02d PARTS      %d kg      TWR %.2f" % [Workshop.layout.size(),mass,twr]
	hall.info.text = "%s\nMass   %.0f kg    Fuel   %.0f kg\nTotal   %.1f kN    Pad TWR   %.2f\nParts on crane   %d    Hook   %.1f m" % [
		Workshop.part(Workshop.layout[hall.selected]).title if hall.selected >= 0 and hall.selected < Workshop.layout.size() else "All parts",
		mass,fuel,thrust/1000,twr,Workshop.layout.size(),hall.hook_y]
	hall.launch.disabled = not Workshop.valid()
	hall.status.text = "Needs capsule, engine, tank, all joined" if hall.launch.disabled else "Ready" if twr > 1 else "Too heavy for lift-off"
	hall.status.modulate = SetDressing.WARNING if hall.launch.disabled or twr <= 1 else SetDressing.READY


func _launch() -> void:
	if Workshop.valid():
		Navigation.go(Navigation.PAD)


func dismantle_all() -> void:
	var cap := hall.assembly.capsule()
	for row in Workshop.layout:
		var world := hall.rocket.global_transform * hall.assembly.local_of(row) if not cap.is_empty() else Vector3.ZERO
		var body := hall.assembly.spawn_part(String(row.id),Vector3(world.x + randf_range(-1,1),0,world.z + randf_range(-1,1)))
		body.global_position = Vector3(clampf(world.x,-30,30),maxf(world.y,1.0) + .5,clampf(world.z,-30,30))
	Workshop.layout = []
	Workshop.stages = 1
	hall.selected = -1
	hall.assembly.rebuild()
	hall.status.text = "Everything is back on the floor"


func save_design(path := "") -> void:
	path = path if path != "" else save_path
	var file := FileAccess.open(path + ".tmp",FileAccess.WRITE)
	hall.status.text = "Save failed"
	if file:
		file.store_string(Workshop.encode())
		file.flush()
		var result := file.get_error()
		file.close()
		if result == OK and DirAccess.rename_absolute(path + ".tmp",path) == OK:
			hall.status.text = "Design saved"


func load_design(path := "") -> void:
	path = path if path != "" else save_path
	if not FileAccess.file_exists(path) or not Workshop.decode(FileAccess.get_file_as_string(path)):
		hall.status.text = "Missing or invalid design"
		return
	hall.selected = -1
	hall.assembly.rebuild(true)
	hall.status.text = "Design loaded"
