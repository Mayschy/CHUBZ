extends Node
## Builds the assembly console, handles design persistence and reports launch readiness.

signal capture_requested

const Hatch = preload("res://scripts/flight/eva_hatch.gd")

var hall: HallSession
var display: Label3D
var console_ui: Array = []
var save_path := Workshop.SAVE


func build_console_model() -> void:
	var desk := SiteModel.new().build("console",Color("#5b646b"))
	desk.position = hall.CONSOLE
	desk.rotation.y = -PI/2
	hall.add_child(desk)
	hall.legend(desk,Vector3(0,2.42,.115),"ASSEMBLY  01",.24)
	display = hall.legend(desk,Vector3(0,2.02,.115),"",.15)
	hall.legend(desk,Vector3(0,1.6,.115),"[ E ]   STAGES  ·  LAUNCH",.13,SetDressing.PROMPT)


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
	hall.status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hall.status.custom_minimum_size.x = 560
	hall.launch = SetDressing.button(left,"Go to launch pad",_launch)
	for pair in [[["Crane  ▲  2 m",hall.crane.move_crane.bind(2.0)],["Crane  ▼  2 m",hall.crane.move_crane.bind(-2.0)]],
			[["Save rocket",begin_save],["Dismantle all",dismantle_all]],
			[["Close  (Esc)",close_console]]]:
		var line := HBoxContainer.new()
		left.add_child(line)
		for action in pair:
			var button := SetDressing.button(line,action[0],action[1])
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := SetDressing.console(hall,Vector2(1465,32))
	var tabs := HBoxContainer.new()
	right.add_child(tabs)
	for caption in ["Stages","Saved Rockets"]:
		var tab := SetDressing.button(tabs,caption,show_library.bind(caption=="Saved Rockets"))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.add_theme_font_size_override("font_size",19)
		tab_buttons.append(tab)
	right.add_child(hall.staging)
	hall.staging.setup(hall)
	build_library(right)
	show_library(false)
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
	rocket_name.release_focus()
	confirm.hide()
	hall.orders.hide_ui()
	hall.contracts.hide_ui()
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
	for kg in RocketStack.chair_loads(Workshop.layout).values(): mass += kg
	for entry in Workshop.layout:
		var part := Workshop.part(entry)
		mass += Cargo.wet_mass(part,entry)
		fuel += part.propellant
		thrust += part.thrust * entry.limit / 100.0
		if entry.stage == 0:
			liftoff += part.thrust * entry.limit / 100.0 * RocketPart.orientation(entry).y.y
	var twr := liftoff / (mass * RocketForces.STANDARD_GRAVITY) if fuel else 0.0
	display.text = "%02d PARTS      %d kg      TWR %.2f" % [Workshop.layout.size(),mass,twr]
	hall.info.text = "%s\nMass   %.0f kg    Fuel   %.0f kg\nTotal   %.1f kN    Pad TWR   %.2f\nParts on crane   %d    Hook   %.1f m" % [
		Workshop.part(Workshop.layout[hall.selected]).title if hall.selected >= 0 and hall.selected < Workshop.layout.size() else "All parts",
		mass,fuel,thrust/1000,twr,Workshop.layout.size(),hall.hook_y]
	var no := Career.refusal()
	hall.launch.disabled = not Workshop.valid() or no!=""
	hall.launch.text = "Go to launch pad"+("   ·   "+Career.cash(Career.cost(Workshop.layout)) if Career.on() else "")
	hall.status.text = "Needs capsule, engine, tank, all joined" if not Workshop.valid() else no if no!="" else "Ready" if twr > 1 else "Too heavy for lift-off"
	if Career.on():
		hall.status.text += "\nBalance %s" % Career.cash(Career.money())
		if no.begins_with("Short"): hall.status.text += "\n"+dearest()
	var shut := Hatch.warnings(Workshop.layout)
	if shut: hall.status.text += "\n"+"\n".join(shut)
	hall.status.modulate = SetDressing.WARNING if hall.launch.disabled or twr <= 1 or shut else SetDressing.READY


## Where the money sits: the three dearest kinds on the crane.
func dearest() -> String:
	var sums := {}
	for row in Workshop.layout: sums[row.id] = int(sums.get(row.id,0))+Career.price(row.id)
	var ids := sums.keys()
	ids.sort_custom(func(a,b): return sums[a]>sums[b])
	return "Dearest: "+", ".join(ids.slice(0,3).map(func(id): return "%s %s" % [Workshop.CATALOG[id].title,Career.cash(sums[id])]))


func _launch() -> void:
	if Workshop.valid() and Career.refusal()=="":
		Navigation.go(Navigation.PAD)


func dismantle_all() -> void:
	var cap := hall.assembly.capsule()
	var centre := Vector3.ZERO
	if not cap.is_empty():
		centre = hall.rocket.global_position * Vector3(1,0,1)
	# v19: every part on the floor around the crane. They used to spawn where they
	# hung: the axis-locked parts stood as a tower as tall as the rocket (37 m for
	# the Orbiter), out of reach even from the lift.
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
## around `centre`: clear of the hall's solids, the lift, loose parts and crates.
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


func save_design(path := "", title := "") -> bool:
	path = path if path != "" else save_path
	var file := FileAccess.open(path + ".tmp",FileAccess.WRITE)
	hall.status.text = "Save failed"
	if file:
		var raw := Workshop.encode()
		if title!="":
			var design: Dictionary = JSON.parse_string(raw)
			design.title = title
			raw = JSON.stringify(design,"",true,true)
		file.store_string(raw)
		file.flush()
		var result := file.get_error()
		file.close()
		if result == OK and DirAccess.rename_absolute(path + ".tmp",path) == OK:
			hall.status.text = "Design saved"
			return true
	return false


func load_design(path := "") -> void:
	path = path if path != "" else save_path
	if not FileAccess.file_exists(path) or not Workshop.decode(FileAccess.get_file_as_string(path)):
		hall.status.text = "Missing or invalid design"
		return
	hall.selected = -1
	hall.assembly.rebuild(true)
	hall.status.text = "Design loaded"


const STORE := "user://rockets"
const BUILT_INS := {
	"Chubz Orbiter Mk.I":"res://data/orbiter.json",
	"Hopper":"res://data/hopper.json",
	"Hopper XL":"res://data/hopper_xl.json",
	"Sherpa":"res://data/sherpa.json",
	"Husky":"res://data/husky.json",
	"Colossus":"res://data/colossus.json",
	"Freighter":"res://data/freighter.json",
	"Courier":"res://data/courier.json",
	"Dune Express":"res://data/dune.json",
	"Kryos Express":"res://data/kryos_express.json",
	"Volcano Express":"res://data/volcano.json",
	"Polar Express":"res://data/polar.json",
}
var library := VBoxContainer.new()
var rocket_name := LineEdit.new()
var saved_list := VBoxContainer.new()
var tab_buttons: Array[Button] = []
var confirm := ConfirmationDialog.new()
var pending := Callable()


func build_library(right: VBoxContainer) -> void:
	right.add_child(library)
	library.custom_minimum_size.x = 365
	library.add_theme_constant_override("separation",10)
	var line := HBoxContainer.new()
	library.add_child(line)
	rocket_name.placeholder_text = "Rocket name"
	rocket_name.max_length = 32
	rocket_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rocket_name.text_submitted.connect(save_named)
	line.add_child(rocket_name)
	SetDressing.button(line,"Save",func(): save_named(rocket_name.text))
	SetDressing.label(library,"FLEET   /   BUILT-IN",18).modulate = SetDressing.ORANGE
	for title in BUILT_INS:
		var ship := SetDressing.button(library,title,load_design.bind(BUILT_INS[title]))
		if Career.on():
			var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(BUILT_INS[title])).parts
			var shut := Career.locked_in(rows)
			ship.disabled = not shut.is_empty()
			ship.text = "%s   ·   %s" % [title,Career.cash(Career.cost(rows)) if shut.is_empty() else "%d parts closed" % shut.size()]
			ship.tooltip_text = "" if shut.is_empty() else "Closed: "+", ".join(shut.map(func(id): return Workshop.CATALOG[id].title))
	SetDressing.label(library,"MY ROCKETS",18).modulate = SetDressing.ORANGE
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(365,300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	library.add_child(scroll)
	saved_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	saved_list.add_theme_constant_override("separation",12)
	scroll.add_child(saved_list)
	hall.add_child(confirm)
	confirm.title = "Saved Rockets"
	confirm.confirmed.connect(func():
		if pending.is_valid(): pending.call())


func begin_save() -> void:
	show_library(true)
	rocket_name.grab_focus()
	rocket_name.select_all()


func show_library(on: bool) -> void:
	hall.staging.visible = not on
	library.visible = on
	for i in tab_buttons.size():
		SetDressing.style_button(tab_buttons[i],"primary" if i==int(on) else "secondary")
	if on: refresh_library()


func designs() -> Dictionary:
	var result := {}
	if FileAccess.file_exists(save_path):
		result["Previous save"] = save_path
	if DirAccess.dir_exists_absolute(STORE):
		for file in DirAccess.get_files_at(STORE):
			if file.get_extension()!="json": continue
			var path := STORE.path_join(file)
			var data = JSON.parse_string(FileAccess.get_file_as_string(path))
			if data is Dictionary and data.get("title") is String:
				result[data.title] = path
	return result


func refresh_library() -> void:
	for child in saved_list.get_children():
		saved_list.remove_child(child)
		child.queue_free()
	var entries := designs()
	if entries.is_empty():
		SetDressing.label(saved_list,"No saved rockets yet",18)
	for title in entries:
		var path: String = entries[title]
		var caption := SetDressing.label(saved_list,title,20)
		caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		caption.tooltip_text = title
		var actions := HBoxContainer.new()
		saved_list.add_child(actions)
		for action in ["Load","Overwrite","Delete"]:
			var button := SetDressing.button(actions,action,choose.bind(action,title,path))
			button.add_theme_font_size_override("font_size",16)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func choose(action: String, title: String, path: String) -> void:
	if action=="Load":
		load_design(path)
		rocket_name.text = title
		return
	if action=="Overwrite" and Workshop.layout.is_empty():
		hall.status.text = "Nothing on the crane"
		return
	confirm.dialog_text = "%s “%s”?" % [action,title]
	confirm.ok_button_text = action
	pending = change_saved.bind(action,title,path)
	confirm.popup_centered()


func change_saved(action: String, title: String, path: String) -> void:
	if action=="Delete":
		if DirAccess.remove_absolute(path)!=OK:
			hall.status.text = "Could not delete rocket"
			return
		if rocket_name.text==title: rocket_name.clear()
		hall.status.text = "Rocket deleted"
	else:
		if not save_design(path,title): return
		rocket_name.text = title
	refresh_library()


func save_named(raw: String) -> void:
	var title := raw.strip_edges()
	if title.is_empty() or Workshop.layout.is_empty():
		hall.status.text = "Enter a name and build a rocket"
		return
	var entries := designs()
	for existing in entries:
		if title.nocasecmp_to(existing)==0:
			choose("Overwrite",existing,entries[existing])
			return
	if title=="Previous save" or BUILT_INS.has(title):
		hall.status.text = "Choose a different name"
		return
	if DirAccess.make_dir_recursive_absolute(STORE)!=OK:
		hall.status.text = "Could not create save folder"
		return
	# Names are metadata, never file paths.
	var path := STORE.path_join("%s-%s.json" % [Time.get_ticks_usec(),randi()])
	change_saved("Save",title,path)
