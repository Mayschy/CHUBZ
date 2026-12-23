extends RefCounted
## The settings page of the pause menu: graphics, time of day and sound.
## Values live in Navigation, which applies and saves them.

var nav: CanvasLayer              # Navigation
var choices: Dictionary = {}      # option key -> OptionButton
var preset_picker: OptionButton


func _init(owner: CanvasLayer, rows: VBoxContainer) -> void:
	nav = owner
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",56)
	grid.add_theme_constant_override("v_separation",14)
	rows.add_child(grid)
	preset_picker = _choice(grid,"Preset",nav.PRESETS+["Custom"],nav._preset(),_select_preset)
	preset_picker.set_item_disabled(4,true)
	_choice(grid,"Set Time",nav.TIMES,roundi(nav.day_phase()*4)%4,nav.set_time).disabled = Session.is_client()
	var flags := ["Off","On"]
	var specs := {
		"sensitivity":["Mouse Speed",["Slow","Normal","Fast","Very fast"]],"invert":["Invert Y",flags],
		"resolution":["Resolution",["1280 × 720","1600 × 900","1920 × 1080","2560 × 1440","3840 × 2160"]],
		"fullscreen":["Display",["Windowed","Fullscreen"]],
		"vsync":["VSync",flags],"fps":["FPS Limit",["Unlimited"]+nav.LIMITS.slice(1)],
		"scale":["Render Scale",["50%","67%","75%","85%","100%"]],
		"msaa":["Anti-Aliasing",["Off","MSAA 2×","MSAA 4×","MSAA 8×"]],
		"shadows":["Shadow Quality",nav.LEVELS],"ao":["Ambient Occlusion",flags],
		"reflections":["Reflections",flags],"gi":["Global Illumination",flags],
		"fog":["Volumetric Fog",flags],"bloom":["Bloom",flags],
		"vegetation":["Vegetation Density",nav.LEVELS],"particles":["Particle Quality",nav.PRESETS]
	}
	for key in specs:
		choices[key] = _choice(grid,specs[key][0],specs[key][1],int(nav.options[key]),_change.bind(key))
	_volume(grid,"music","Music")
	_volume(grid,"effects","Effects")
	choices.resolution.disabled = nav.options.fullscreen
	var in_menu: bool = nav.get_tree().current_scene.scene_file_path == nav.MENU
	nav.button(rows,"Back",nav.resume if in_menu else nav.pause_game,true)


func _choice(parent: Container, caption: String, labels: Array, index: int, callback: Callable) -> OptionButton:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var title := SetDressing.label(row,caption,23)
	title.custom_minimum_size.x = 228
	var picker := OptionButton.new()
	picker.focus_mode = Control.FOCUS_NONE
	picker.custom_minimum_size = Vector2(220,46)
	picker.add_theme_font_size_override("font_size",22)
	picker.get_popup().add_theme_font_size_override("font_size",22)
	for value in labels:
		picker.add_item(str(value))
	picker.select(index)
	picker.item_selected.connect(callback)
	row.add_child(picker)
	return picker


func _change(index: int, key: String) -> void:
	if nav.options[key] is bool:
		nav.options[key] = index == 1
	else:
		nav.options[key] = index
	if key in nav.QUALITY:
		nav._apply_quality()
		preset_picker.select(nav._preset())
	else:
		nav._apply_display()
	choices.resolution.disabled = nav.options.fullscreen
	nav._save()
	nav.changed.emit()


func _select_preset(index: int) -> void:
	nav.apply_preset(index)
	for key in nav.QUALITY:
		choices[key].select(int(nav.options[key]))


func _volume(grid: Container, key: String, title: String) -> void:
	var row := HBoxContainer.new()
	grid.add_child(row)
	var label := SetDressing.label(row,title,23)
	label.custom_minimum_size.x = 228
	var slider := HSlider.new()
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(220,46)
	slider.value = nav.sound.get(key)
	label.text = "%s   %d%%" % [title,slider.value]
	row.add_child(slider)
	slider.value_changed.connect(func(value):
		label.text = "%s   %d%%" % [title,value]
		nav.sound.volume_changed(key,value)
		nav._save()
	)
