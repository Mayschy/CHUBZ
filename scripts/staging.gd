extends VBoxContainer
## Edits engine, separation and recovery actions for the current Workshop layout.

var editor: Node
var feed: Button
var props: Label
var limiter: HSlider
var stop: Button
var list: VBoxContainer
var slider_start: Array = []


func setup(hangar: Node) -> void:
	editor = hangar
	custom_minimum_size.x = 354
	add_theme_constant_override("separation",10)
	props = SetDressing.label(self,"",20)
	limiter = HSlider.new()
	limiter.custom_minimum_size.y = 30
	limiter.focus_mode = Control.FOCUS_NONE
	add_child(limiter)
	limiter.drag_started.connect(func(): slider_start = Workshop.snapshot())
	limiter.value_changed.connect(change_limit)
	limiter.drag_ended.connect(finish_limit)
	stop = SetDressing.button(self,"",toggle_stop)
	SetDressing.label(self,"STAGING",27)
	SetDressing.label(self,"Drag actions between stages",18)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(365,360 if editor is HallSession else 406)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	feed = SetDressing.button(self,"",toggle_feed)
	SetDressing.button(self,"+ Add stage",add_stage)
	SetDressing.button(self,"Load recovery demo",demo)
	if not editor is HallSession:
		SetDressing.button(self,"Chubz Orbiter Mk.I",demo.bind(true))


func finish_limit(_changed: bool) -> void:
	editor.record(slider_start)
	slider_start = []


func change_limit(value: float) -> void:
	if editor.selected < 0:
		return
	var old := Workshop.snapshot()
	Workshop.layout[editor.selected].limit = int(value)
	if slider_start.is_empty():
		editor.record(old)
	editor.refresh()


func demo(orbiter := false) -> void:
	var old := Workshop.snapshot()
	if orbiter:
		if not Workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json")): return
	else:
		Workshop.example()
	editor.record(old)
	editor.selected = -1
	editor.rebuild()
	editor.focus()


func properties() -> void:
	var row: Dictionary = Workshop.layout[editor.selected] if editor.selected>=0 else {}
	var spec: RocketPart = Workshop.part(row) if row else null
	limiter.visible = spec != null and spec.thrust>0 and not spec.solid
	stop.visible = limiter.visible
	props.text = "Select a part to inspect" if not spec else "%s   /   %d kg dry\n%s" % [
		spec.title,spec.dry_mass,"Side rail" if row.id in ["lamp","solar","sunbook","drogue","fin","wing","brace","ejector"] else spec.diameter(false)+" to "+spec.diameter(true)]
	# v19: only the free-camera workshop has symmetry (in the hangar 1-4 are emotions).
	if row and row.id in ["lamp","solar","sunbook","drogue","fin","wing","brace","ejector"] and editor.has_method("symmetry"):
		props.text += "\nSymmetry   2 / 3 / 4"
	if spec and spec.solid:
		props.text += "\n42 kN   /   Solid fuel   /   Fixed thrust"
	if limiter.visible:
		limiter.set_value_no_signal(row.limit)
		props.text += "\n%.1f kN   %.2f kg/s   Isp %d s\nThrust Limiter    %d%%" % [
			spec.thrust/1000,spec.thrust/(spec.specific_impulse*9.80665),spec.specific_impulse,row.limit]
		stop.text = "Add shutdown" if row.stop<0 else "Remove shutdown"


func toggle_stop() -> void:
	var old := Workshop.snapshot()
	var row: Dictionary = Workshop.layout[editor.selected]
	if row.stop<0 and row.stage>=255:
		return
	row.stop = row.stage+1 if row.stop<0 else -1
	Workshop.stages = maxi(Workshop.stages,row.stop+1)
	commit(old)


func commit(old: Array) -> void:
	editor.record(old)
	editor.refresh()
	draw_stages()


func add_stage() -> void:
	if Workshop.stages < 256:
		var old := Workshop.snapshot()
		Workshop.stages += 1
		commit(old)


func reorder(stage: int,delta: int) -> void:
	var old := Workshop.snapshot()
	for row in Workshop.layout:
		for key in ["stage","stop"]:
			if delta==0:
				if row[key]>stage:
					row[key] -= 1
				elif row[key]==stage:
					row[key] = 0
			elif row[key]==stage:
				row[key] += delta
			elif row[key]==stage+delta:
				row[key] -= delta
	if delta==0:
		Workshop.stages -= 1
	commit(old)


func drag(_pos: Vector2,index: int,key: String) -> Variant:
	if index<0:
		return null
	var ghost := Label.new()
	ghost.text = Workshop.part(Workshop.layout[index]).title
	set_drag_preview(ghost)
	return [index,key]


func accepts(_pos: Vector2,data: Variant) -> bool:
	return data is Array and data.size()==2


func drop(_pos: Vector2,data: Variant,stage: int) -> void:
	var old := Workshop.snapshot()
	Workshop.layout[data[0]][data[1]] = stage
	commit(old)


func bind_drop(button: Control,stage: int,index := -1,key := "") -> void:
	button.set_drag_forwarding(drag.bind(index,key),accepts,drop.bind(stage))


func toggle_feed() -> void:
	var old := Workshop.snapshot()
	var enable := not Workshop.layout.any(func(row): return row.get("bottom_first",false))
	for row in Workshop.layout: row.bottom_first = enable
	commit(old)

func draw_stages() -> void:
	feed.text = "Fuel: bottom first" if Workshop.layout.any(func(row): return row.get("bottom_first",false)) else "Fuel: shared"
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for stage in Workshop.stages:
		var header := HBoxContainer.new()
		list.add_child(header)
		var title := SetDressing.label(header,"  %02d   %s" % [stage+1,"FIRST" if stage==0 else "NEXT" if stage==1 else ""],21)
		title.size_flags_horizontal = SIZE_EXPAND_FILL
		title.mouse_filter = MOUSE_FILTER_STOP
		title.modulate = Color("#84e5cf")
		bind_drop(title,stage)
		for delta in [-1,1]:
			var arrow := SetDressing.button(header," ↑ " if delta<0 else " ↓ ",reorder.bind(stage,delta))
			arrow.disabled = stage+delta<0 or stage+delta>=Workshop.stages
		var empty := true
		for i in Workshop.layout.size():
			var row: Dictionary = Workshop.layout[i]
			for key in ["stage","stop"]:
				if row[key]!=stage:
					continue
				var action := Workshop.part(row).action() if key=="stage" else "Stop"
				if action.is_empty():
					continue
				empty = false
				var icon: String = {"Start":"▶","Stop":"■","Split":"↕"}[action]
				var button := SetDressing.button(list,"%s  %s   %s  #%d" % [icon,action,Workshop.part(row).title.get_slice(" ",0),row.uid],editor.select_part.bind(i))
				bind_drop(button,stage,i,key)
		if empty and Workshop.stages>1:
			SetDressing.button(header," × ",reorder.bind(stage,0))
