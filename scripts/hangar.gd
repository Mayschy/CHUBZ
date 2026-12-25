extends Node3D
## Edits rocket layouts with the free camera and provides the legacy launch workflow.

const Chubz = preload("res://scripts/chubz/chubz.gd")

var pip: Chubz
var clock := OptionButton.new()
var staging := preload("res://scripts/staging.gd").new()
var mismatch: bool = false
var camera := preload("res://scripts/free_camera.gd").new()
var markers := Node3D.new()
var preview := Node3D.new()
var selected: int = -1
var dragging: bool = false
var plane: Plane
var offset: Vector3
var before: Array
var history: Array = []
var future: Array = []
var info: Label
var status: Label
var launch: Button
var highlight := StandardMaterial3D.new()


func _process(delta: float) -> void:
	pip.animate(delta)


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	add_child(markers)
	SetDressing.sky(self, true)
	SetDressing.ground(self, 80, Color("#374951"))
	pip = Chubz.new()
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
	clock.add_theme_font_size_override("font_size",22)
	for title in ["Dawn","Day","Sunset","Night"]:
		clock.add_item("Time of Day    /    "+title)
	clock.selected = roundi(Navigation.day_phase()*4)%4
	clock.disabled = Session.is_client()
	clock.item_selected.connect(Navigation.set_time)
	Navigation.changed.connect(sync_clock)
	rows.add_child(clock)
	var side := SetDressing.console(self,Vector2(1465,32))
	side.add_child(staging)
	staging.setup(self)
	var catalog := {"Flight":["capsule","duo","passenger","dock","chute","side_chute","shield","lamp","rcs"],"Power":["engine","heavy"],
		"Tanks":["tank","wide","adapter"],"Joints":["ring","wide_ring","brace","ejector"],"Fins":["fin","wing"],"Access":["ladder","crew_rail","leg","big_leg"]}
	var picker := OptionButton.new()
	picker.add_theme_font_size_override("font_size",24)
	rows.add_child(picker)
	var choices := VBoxContainer.new()
	rows.add_child(choices)
	for category in catalog:
		picker.add_item(category)
	var show_category := func(index):
		for child in choices.get_children():
			choices.remove_child(child)
			child.queue_free()
		for id in catalog[catalog.keys()[index]]:
			SetDressing.button(choices,"+   "+Workshop.CATALOG[id].title,add_part.bind(id))
	picker.item_selected.connect(show_category)
	show_category.call(0)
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
	SetDressing.label(rows,"Drag to snap   /   F focus\nRMB look   /   WASD move\nQ E height   /   Shift boost\nL lights   /   Wheel speed   /   Ctrl Z / Y",19)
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
		body.basis = RocketPart.orientation(entry)
		var model := part.model.instantiate()
		if entry.id in ["lamp","leg","rcs"]:
			preload("res://scripts/parts/hardware.gd").cabin_bracket(model,entry,Workshop.layout)
		body.add_child(model)
		SetDressing.lights(model,part.id)
		var shape := CylinderShape3D.new()
		shape.height = part.height
		shape.radius = part.radius
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
		preview.add_child(body)
	build_markers()
	staging.draw_stages()
	select_part(selected)


func select_part(index: int) -> void:
	selected = index
	for body in preview.get_children():
		for mesh in body.find_children("*","MeshInstance3D",true,false):
			mesh.material_overlay = highlight if body.get_index() == selected else null
	refresh()


func refresh() -> void:
	update_markers()
	staging.properties()
	var mass := 0.0
	var fuel := 0.0
	var thrust := 0.0
	var liftoff := 0.0
	var moment := Vector3.ZERO
	for entry in Workshop.layout:
		var part := Workshop.part(entry)
		var wet := part.dry_mass + part.propellant
		moment += entry.pos * wet
		mass += wet
		fuel += part.propellant
		thrust += part.thrust * entry.limit / 100.0
		if entry.stage==0:
			liftoff += part.thrust*entry.limit/100.0*RocketPart.orientation(entry).y.y
	var center := moment / mass if mass > 0 else Vector3.ZERO
	var twr := liftoff / (mass * RocketForces.STANDARD_GRAVITY) if fuel else 0.0
	info.text = "%s\nMass   %.0f kg    Fuel   %.0f kg\nCoM   %.2f / %.2f / %.2f m\nTotal   %.1f kN    Pad TWR   %.2f" % [
		Workshop.part(Workshop.layout[selected]).title if selected >= 0 else "All parts",
		mass,fuel,center.x,center.y,center.z,thrust/1000,twr]
	launch.disabled = dragging or not Workshop.valid()
	status.text = "Check joints / first ignition" if launch.disabled else "Ready" if twr > 1 else "Too heavy for lift-off"
	if mismatch and dragging:
		status.text = "Diameter mismatch · use T-21"
	status.modulate = SetDressing.WARNING if launch.disabled or twr <= 1 else SetDressing.READY


func record(snapshot: Array) -> void:
	if snapshot != Workshop.snapshot():
		history.append(snapshot)
		future.clear()


func add_part(id: String) -> void:
	var old := Workshop.snapshot()
	var pos := camera.position - camera.basis.z * 4 + camera.basis.x * 1.55
	pos.y = maxf(pos.y,1)
	var added := Workshop.item(id,pos)
	if Workshop.stages<256 and Workshop.part(added).action()=="Split":
		added.stage = Workshop.stages
		Workshop.stages += 1
	Workshop.layout.append(added)
	selected = Workshop.layout.size()-1
	record(old)
	rebuild()


func rotate_part() -> void:
	if selected >= 0:
		var old := Workshop.snapshot()
		var entry: Dictionary = Workshop.layout[selected]
		entry.turn = fposmod(entry.turn+1,4)
		record(old)
		rebuild()


func remove_part() -> void:
	if selected >= 0:
		var old := Workshop.snapshot()
		Workshop.layout.remove_at(selected)
		selected = -1
		record(old)
		rebuild()


func restore(source: Array, target: Array) -> void:
	if source.is_empty():
		return
	target.append(Workshop.snapshot())
	Workshop.restore(source.pop_back())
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
	var old := Workshop.snapshot()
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
	mismatch = false
	for fixed in Workshop.ports(Workshop.layout,moving.uid):
		if fixed.uid==moving.uid or fixed.occupied:
			continue
		for port in Workshop.part(moving).sockets(moving):
			if fixed.dir.dot(port.dir)>-.999:
				continue
			var candidate: Vector3 = moving.pos+RocketPart.align(fixed,port,pos-moving.pos)
			if candidate.y < Workshop.part(moving).height/2-.001 or camera.is_position_behind(candidate):
				continue
			var gap := camera.unproject_position(candidate-offset).distance_to(mouse)
			if gap>=best:
				continue
			if fixed["size"]!=port["size"]:
				mismatch = true
			elif RocketPart.compatible(fixed,port) and free_at(candidate):
				best = gap
				result = candidate
	mismatch = mismatch and best==84.0
	return result


func free_at(pos: Vector3) -> bool:
	var moving: Dictionary = Workshop.layout[selected].duplicate()
	moving.pos = pos
	for i in Workshop.layout.size():
		if i!=selected and Workshop.overlap(moving,Workshop.layout[i]):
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
		Workshop.restore(before)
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
			before = Workshop.snapshot()
			dragging = true
			camera.set_process(false)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_L: Workshop.toggle_lights()
			KEY_F: focus()
			KEY_2,KEY_3,KEY_4: symmetry(event.physical_keycode-KEY_0)
			KEY_DELETE: remove_part()
			KEY_R: rotate_part()
			KEY_Z:
				if event.ctrl_pressed: undo()
			KEY_Y:
				if event.ctrl_pressed: redo()


func _launch() -> void:
	if Workshop.valid() and not dragging:
		Navigation.go(Navigation.PAD)


func build_markers() -> void:
	for marker in markers.get_children():
		markers.remove_child(marker)
		marker.queue_free()
	for socket in Workshop.ports(Workshop.layout):
		var marker := MeshInstance3D.new()
		marker.mesh = SphereMesh.new()
		var paint := StandardMaterial3D.new()
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint.no_depth_test = true
		paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		paint.render_priority = 10
		marker.material_override = paint
		markers.add_child(marker)


func update_markers() -> void:
	markers.visible = selected >= 0
	if not markers.visible:
		return
	var moving: Dictionary = Workshop.layout[selected]
	var own := Workshop.part(moving).sockets(moving)
	var sockets := Workshop.ports(Workshop.layout,moving.uid)
	if markers.get_child_count()<sockets.size(): build_markers()
	for i in range(sockets.size(),markers.get_child_count()):
		markers.get_child(i).visible = false
	for i in sockets.size():
		var marker := markers.get_child(i) as MeshInstance3D
		var socket: Dictionary = sockets[i]
		marker.position = socket.pos
		marker.visible = socket.kind!="mount" or int(socket.name)%3==0 or socket.occupied
		var tint := Color("#9eaab7")
		var proximity := 0.0
		if socket.uid!=moving.uid and not socket.occupied:
			tint = Color("#ff6658")
			for port in own:
				if not RocketPart.compatible(socket,port):
					continue
				var target: Vector3 = moving.pos+RocketPart.align(socket,port,Vector3.ZERO)
				if target.y<Workshop.part(moving).height/2-.001 or not free_at(target):
					continue
				marker.visible = true
				if socket.kind=="mount": marker.position.y = target.y
				proximity = 1.0-smoothstep(.001,.42,target.distance_to(moving.pos))
				tint = Color("#36cd76").lerp(Color("#a6ff97"),proximity)
				break
		tint.a = .93
		marker.material_override.albedo_color = tint
		var size := clampf(camera.position.distance_to(marker.position)*.017,.05,.22)
		marker.scale = Vector3.ONE*size*(1+proximity*.68)

func symmetry(count: int) -> void:
	if selected<0:
		return
	var moving: Dictionary = Workshop.layout[selected]
	if moving.id not in ["lamp","rcs","fin","wing","brace","ejector"]:
		return
	var axis := Vector3.RIGHT.rotated(Vector3.UP,moving.turn*PI/2)
	for host in Workshop.layout:
		if host.id not in ["wide","tank"]:
			continue
		var arm := axis*(Workshop.part(host).radius+Workshop.part(moving).radius)
		if moving.pos.distance_to(host.pos+arm)>.001:
			continue
		var old := Workshop.snapshot()
		for n in range(1,count):
			var pos: Vector3 = host.pos+arm.rotated(Vector3.UP,n*TAU/count)
			if not free_at(pos):
				Workshop.restore(old)
				status.text = "Symmetry blocked"
				return
			var copy := Workshop.item(moving.id,pos,fposmod(moving.turn+4.0*n/count,4))
			copy.stage = moving.stage
			Workshop.layout.append(copy)
		record(old)
		rebuild()
		return
	status.text = "Attach to a tank first"


func sync_clock() -> void:
	clock.selected = roundi(Navigation.day_phase()*4)%4
	clock.disabled = Session.is_client()
