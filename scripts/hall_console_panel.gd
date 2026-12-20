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
			[["Save",save_design],["Load",load_design]],[["Load Hopper (test)",load_design.bind("res://data/hopper.json")],["Dismantle all",dismantle_all]],
			[["Close  (Esc)",close_console]]]:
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
	var centre := Vector3.ZERO
	if not cap.is_empty():
		centre = hall.rocket.global_position * Vector3(1,0,1)
	# v19: every part on the floor around the crane. They used to spawn where they
	# hung: the axis-locked parts stood as a tower as tall as the rocket (37 m for
	# the Orbiter), out of reach even from the stair.
	var placed := []
	for row in Workshop.layout:
		var part := Workshop.part(row)
		var spot := floor_spot(part.radius * hall.K,part.height * hall.K,placed,centre)
		placed.append([spot,part.radius * hall.K])
		var body := hall.assembly.spawn_part(String(row.id),spot)
		body.global_position = spot + Vector3(0,part.height * hall.K / 2 + .05,0)
		if hall.cargo: hall.cargo.spill(row,spot + Vector3(part.radius * hall.K + .6,0,0))   # v21: crates out of a loaded G-01
	Workshop.layout = []
	Workshop.stages = 1
	hall.selected = -1
	hall.assembly.rebuild()
	hall.status.text = "Everything is back on the floor"


## A free patch of floor for a part (radius, height in world metres) on a spiral
## around `centre`: clear of the hall's solids, the stair, loose parts and crates.
func floor_spot(radius: float,height: float,placed: Array,centre: Vector3) -> Vector3:
	var space := hall.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius + .2
	shape.height = height
	query.shape = shape
	query.collision_mask = hall.FLOOR_LAYER | hall.FREE_LAYER | hall.GANTRY_LAYER | hall.RAIL_LAYER
	for i in 600:
		var r := 1.7 * sqrt(float(i))
		var spot := centre + Vector3(cos(i * 2.39996) * r,0,sin(i * 2.39996) * r)
		if absf(spot.x) > hall.INNER - radius - .5 or absf(spot.z) > hall.INNER - radius - .5:
			continue
		var free := true
		for other in placed:
			if Vector2(spot.x - other[0].x,spot.z - other[0].z).length() < radius + other[1] + .4:
				free = false
				break
		if not free:
			continue
		query.transform = Transform3D(Basis(),spot + Vector3(0,height / 2 + .1,0))
		if space.intersect_shape(query,1).is_empty():
			return spot
	return centre + Vector3(randf_range(-6,6),0,randf_range(-6,6))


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
	if path == "res://data/hopper.json":
		path = Contracts.hopper_design()
	if not FileAccess.file_exists(path) or not Workshop.decode(FileAccess.get_file_as_string(path)):
		hall.status.text = "Missing or invalid design"
		return
	hall.selected = -1
	hall.assembly.rebuild(true)
	hall.status.text = "Design loaded"
