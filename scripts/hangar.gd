extends Node3D

const PIP = preload("res://assets/models/pip.glb")

var camera := preload("res://scripts/free_camera.gd").new()
var markers := Node3D.new()
var preview := Node3D.new()
var selected := -1
var dragging := false
var plane: Plane
var offset: Vector3
var before: Array
var history := []
var future := []
var info: Label
var status: Label
var launch: Button
var highlight := StandardMaterial3D.new()


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	add_child(markers)
	SetDressing.sky(self, true)
	SetDressing.ground(self, 80, Color("#374951"))
	for i in range(-10, 11):
		SetDressing.box(self, Vector3(.018,.006,44), Vector3(i*2,0,0), Color("#1c3038"))
		SetDressing.box(self, Vector3(44,.006,.018), Vector3(0,0,i*2), Color("#1c3038"))
	for side in [-1,1]:
		SetDressing.box(self, Vector3(.09,.01,18), Vector3(side*3,0,0), Color("#e9a646"))
		SetDressing.box(self, Vector3(.4,22,32), Vector3(side*16,10,0), Color("#425663"))
	for i in range(-5,6):
		SetDressing.box(self, Vector3(2.98,22,.3), Vector3(i*3,10,-10), Color("#304550"))
		SetDressing.box(self, Vector3(.18,22,.6), Vector3(i*3,10,-10), Color("#536d77"))
		SetDressing.box(self, Vector3(2.5,.18,.4), Vector3(i*3,5,-9.6), Color("#c4efff"))
	for x in [-4,4]:
		var light := OmniLight3D.new()
		light.position = Vector3(x,5,2)
		light.omni_range = 14
		light.light_energy = 2.4
		light.light_color = Color("#d3f6ff") if x < 0 else Color("#ffdfbb")
		add_child(light)
	var pip := PIP.instantiate() as Node3D
	pip.position = Vector3(2.1,0,.7)
	add_child(pip)
	add_child(camera)
	camera.fov = 52
	add_child(preview)
	highlight.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	highlight.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	highlight.albedo_color = Color(0.1,.95,.9,.29)
	var rows := SetDressing.console(self, Vector2(32,32))
	SetDressing.label(rows, "CHUBZ   /   WORKSHOP", 30)
	for id in ["capsule","tank","engine"]:
		SetDressing.button(rows, "+   " + Workshop.CATALOG[id].title, add_part.bind(id))
	info = SetDressing.label(rows, "", 22)
	for pair in [[["Rotate  R",rotate_part],["Delete",remove_part]],
			[["Undo",undo],["Redo",redo]],[["Save",save_design],["Load",load_design]]]:
		var line := HBoxContainer.new()
		rows.add_child(line)
		for action in pair:
			var button := SetDressing.button(line,action[0],action[1])
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status = SetDressing.label(rows, "", 20)
	launch = SetDressing.button(rows, "Go to launch pad", _launch)
	SetDressing.label(rows,"Drag to snap   /   F focus\nRMB look   /   WASD move\nQ E height   /   Shift boost\nWheel speed   /   Ctrl Z / Y",19)
	rebuild()
	focus()
	camera.position = camera.destination
	camera.rotation = camera.angles


func rebuild() -> void:
	for child in preview.get_children():
		preview.remove_child(child)
		child.queue_free()
	for entry in Workshop.layout:
		var part := Workshop.part(entry)
		var body := StaticBody3D.new()
		body.collision_layer = 2
		body.position = entry.pos
		body.rotation.y = entry.turn * PI / 2
		body.add_child(part.model.instantiate())
		var shape := CylinderShape3D.new()
		shape.height = part.height
		shape.radius = part.radius
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
		preview.add_child(body)
	build_markers()
	select_part(selected)


func select_part(index: int) -> void:
	selected = index
	for body in preview.get_children():
		for mesh in body.find_children("*","MeshInstance3D",true,false):
			mesh.material_overlay = highlight if body.get_index() == selected else null
	refresh()


func refresh() -> void:
	update_markers()
	var mass := 0.0
	var fuel := 0.0
	var thrust := 0.0
	var moment := Vector3.ZERO
	for entry in Workshop.layout:
		var part := Workshop.part(entry)
		var wet := part.dry_mass + part.propellant
		moment += entry.pos * wet
		mass += wet
		fuel += part.propellant
		thrust += part.thrust
	var center := moment / mass if mass > 0 else Vector3.ZERO
	var twr := thrust / (mass * RocketForces.STANDARD_GRAVITY) if fuel else 0.0
	info.text = "%s\nMass   %.0f kg    Fuel   %.0f kg\nCoM   %.2f / %.2f / %.2f m\nThrust   %.1f kN    TWR   %.2f" % [
		Workshop.part(Workshop.layout[selected]).title if selected >= 0 else "All parts",
		mass,fuel,center.x,center.y,center.z,thrust/1000,twr]
	launch.disabled = dragging or not Workshop.valid()
	status.text = "Connect engine, tank(s), capsule" if launch.disabled else "Ready" if twr > 1 else "Too heavy for lift-off"
	status.modulate = Color("#ffc574") if launch.disabled or twr <= 1 else Color("#81ead8")


func record(snapshot: Array) -> void:
	if snapshot != Workshop.layout:
		history.append(snapshot)
		future.clear()


func add_part(id: String) -> void:
	var old := Workshop.layout.duplicate(true)
	var pos := camera.position - camera.basis.z * 4 + camera.basis.x * 1.55
	pos.y = maxf(pos.y,1)
	Workshop.layout.append(Workshop.item(id,pos))
	selected = Workshop.layout.size()-1
	record(old)
	rebuild()


func rotate_part() -> void:
	if selected >= 0:
		var old := Workshop.layout.duplicate(true)
		var entry: Dictionary = Workshop.layout[selected]
		entry.turn = (entry.turn + 1) % 4
		record(old)
		rebuild()


func remove_part() -> void:
	if selected >= 0:
		var old := Workshop.layout.duplicate(true)
		Workshop.layout.remove_at(selected)
		selected = -1
		record(old)
		rebuild()


func restore(source: Array, target: Array) -> void:
	if source.is_empty():
		return
	target.append(Workshop.layout)
	Workshop.layout = source.pop_back()
	selected = -1
	rebuild()


func undo() -> void:
	restore(history,future)


func redo() -> void:
	restore(future,history)


func save_design(path := Workshop.SAVE) -> void:
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	status.text = "Save failed"
	if file:
		file.store_string(Workshop.encode())
		file.flush()
		var result := file.get_error()
		file.close()
		if result == OK and DirAccess.rename_absolute(path + ".tmp",path) == OK:
			status.text = "Design saved"


func load_design(path := Workshop.SAVE) -> void:
	var old := Workshop.layout
	if not FileAccess.file_exists(path) or not Workshop.decode(FileAccess.get_file_as_string(path)):
		status.text = "Missing or invalid design"
		return
	record(old)
	selected = -1
	rebuild()
	focus()


func focus() -> void:
	if selected >= 0:
		var entry: Dictionary = Workshop.layout[selected]
		camera.focus(entry.pos,Workshop.part(entry).height * .8)
		return
	var bounds := AABB(Vector3.ZERO,Vector3.ZERO)
	if not Workshop.layout.is_empty():
		bounds.position = Workshop.layout[0].pos
	for entry in Workshop.layout:
		bounds = bounds.expand(entry.pos + Vector3.UP * Workshop.part(entry).height / 2)
		bounds = bounds.expand(entry.pos - Vector3.UP * Workshop.part(entry).height / 2)
	camera.focus(bounds.get_center(),maxf(2.5,bounds.size.length() * .57))


func snap(pos: Vector3, mouse: Vector2) -> Vector3:
	var moving: Dictionary = Workshop.layout[selected]
	var best := 84.0
	var result := pos
	for i in Workshop.layout.size():
		if i == selected:
			continue
		var fixed: Dictionary = Workshop.layout[i]
		for above in [true,false]:
			var lower: Dictionary = fixed if above else moving
			var upper: Dictionary = moving if above else fixed
			if lower.id == "capsule" or upper.id == "engine":
				continue
			var distance := (Workshop.part(lower).height + Workshop.part(upper).height) / 2
			var candidate: Vector3 = fixed.pos + Vector3.UP * distance * (1 if above else -1)
			if candidate.y < Workshop.part(moving).height / 2 - .001 or camera.is_position_behind(candidate):
				continue
			var gap := camera.unproject_position(candidate - offset).distance_to(mouse)
			if gap < best and free_at(candidate):
				best = gap
				result = candidate
	return result


func free_at(pos: Vector3) -> bool:
	var moving := Workshop.part(Workshop.layout[selected])
	for i in Workshop.layout.size():
		if i == selected:
			continue
		var entry: Dictionary = Workshop.layout[i]
		var other := Workshop.part(entry)
		var delta: Vector3 = pos - entry.pos
		if absf(delta.y) < (moving.height + other.height)/2 - .001 and Vector2(delta.x,delta.z).length() < moving.radius + other.radius:
			return false
	return true


func _input(event: InputEvent) -> void:
	if camera.looking:
		camera.handle(event)
		get_viewport().set_input_as_handled()
	elif dragging:
		if event is InputEventMouseMotion:
			var hit = plane.intersects_ray(camera.project_ray_origin(event.position),camera.project_ray_normal(event.position))
			if hit != null:
				var pos: Vector3 = hit + offset
				pos.y = maxf(pos.y,Workshop.part(Workshop.layout[selected]).height / 2)
				pos = snap(pos,event.position)
				Workshop.layout[selected].pos = pos
				preview.get_child(selected).position = pos
				refresh()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			finish_drag(false)
		elif event is InputEventKey and event.keycode == KEY_ESCAPE:
			finish_drag(true)
		get_viewport().set_input_as_handled()


func finish_drag(cancel: bool) -> void:
	dragging = false
	camera.set_process(true)
	if cancel:
		Workshop.layout = before
		rebuild()
	else:
		record(before)
		refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and dragging:
		finish_drag(true)


func _unhandled_input(event: InputEvent) -> void:
	camera.handle(event)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var origin := camera.project_ray_origin(event.position)
		var ray := PhysicsRayQueryParameters3D.create(origin, origin + camera.project_ray_normal(event.position)*500,2)
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		select_part(-1 if hit.is_empty() else hit.collider.get_index())
		if selected >= 0:
			plane = Plane(camera.basis.z,hit.position)
			offset = Workshop.layout[selected].pos - hit.position
			before = Workshop.layout.duplicate(true)
			dragging = true
			camera.set_process(false)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F: focus()
			KEY_DELETE: remove_part()
			KEY_R: rotate_part()
			KEY_Z:
				if event.ctrl_pressed: undo()
			KEY_Y:
				if event.ctrl_pressed: redo()


func _launch() -> void:
	if Workshop.valid() and not dragging:
		get_tree().change_scene_to_file("res://scenes/launch.tscn")


func build_markers() -> void:
	for marker in markers.get_children():
		markers.remove_child(marker)
		marker.queue_free()
	for entry in Workshop.layout:
		for top in [false,true]:
			var marker := MeshInstance3D.new()
			marker.mesh = SphereMesh.new()
			var paint := StandardMaterial3D.new()
			paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			paint.no_depth_test = true
			paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			paint.render_priority = 10
			marker.material_override = paint
			marker.visible = entry.id != ("capsule" if top else "engine")
			markers.add_child(marker)


func update_markers() -> void:
	markers.visible = selected >= 0
	if not markers.visible:
		return
	var moving: Dictionary = Workshop.layout[selected]
	for marker in markers.get_children():
		if not marker.visible:
			continue
		var index: int = marker.get_index() / 2
		var top: bool = marker.get_index() % 2 == 1
		var fixed: Dictionary = Workshop.layout[index]
		marker.position = fixed.pos + Vector3.UP * Workshop.part(fixed).attachment_y(top)
		var target: Vector3 = marker.position - Vector3.UP * Workshop.part(moving).attachment_y(not top)
		var compatible: bool = index != selected and moving.id != ("engine" if top else "capsule")
		compatible = compatible and target.y >= Workshop.part(moving).height / 2 - .001 and free_at(target)
		var proximity := 0.0
		var tint := Color("#a5bdc9") if index == selected else Color("#76808c")
		if compatible:
			proximity = 1.0 - smoothstep(.001,.42,target.distance_to(moving.pos))
			tint = Color("#38ee85").lerp(Color("#ddff96"),proximity)
		tint.a = .93
		marker.material_override.albedo_color = tint
		var size := clampf(camera.position.distance_to(marker.position)*.017,.05,.22)
		marker.scale = Vector3.ONE * size * (1.0 + proximity*.68)
