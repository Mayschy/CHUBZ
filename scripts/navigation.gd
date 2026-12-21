extends CanvasLayer
## Routes scenes and pause menus and applies persisted graphics and sound settings.

signal changed

const MENU := "res://scenes/menu.tscn"
const PAD := "res://scenes/launch.tscn"
const HANGAR := "res://scenes/hangar.tscn"
const HALL := "res://scenes/hall.tscn"
const BOOT := "res://scenes/boot.tscn"
const MIN_SHOW := 1.2       # s: the loading reel stays at least this long, so it never just blinks
const SETTLE_FRAMES := 3   # frames the new scene runs (and draws) under the overlay before the fade
const TIMES := ["Dawn", "Day", "Sunset", "Night"]
const RESOLUTIONS := [Vector2i(1280,720), Vector2i(1600,900), Vector2i(1920,1080), Vector2i(2560,1440), Vector2i(3840,2160)]
const LIMITS := [0,30,60,90,120,144,165,240]
const SCALES := [.5,.67,.75,.85,1.0]
const LEVELS := ["Off","Low","Medium","High"]
const PRESETS := ["Low","Medium","High","Ultra"]
const QUALITY := {
	"scale": [2,3,4,4], "msaa": [0,1,2,3], "shadows": [1,2,3,3],
	"vegetation": [1,2,3,3], "particles": [0,1,2,3],
	"ao": [false,true,true,true], "reflections": [false,false,true,true],
	"gi": [false,false,false,true], "fog": [false,false,false,true],
	"bloom": [false,true,true,true]
}

var config_path := "user://visual_test.cfg" if "--visual-test" in OS.get_cmdline_user_args() else "user://bench.cfg" if "--bench" in OS.get_cmdline_user_args() or "--bench-client" in OS.get_cmdline_user_args() else "user://graphics.cfg"

var options := {"sensitivity":1,"invert":false,"resolution":0,"fullscreen":false,"vsync":true,"fps":0}
const DAY_SECONDS := 1200.0
var time_index: int = 1
var world_seconds := 0.0
var day_offset := .25
var observer_dir := Vector3.UP
var weather_seed := randi()
var sand := preload("res://scripts/flight/sandstorms.gd").new()
var _broadcast_in := 0.0


var overlay: ColorRect
var page: String = ""
var has_session: bool = false
var last_valid: Array = []
var starter: Array = []
var choices: Dictionary = {}
var preset_picker: OptionButton
var sound := preload("res://scripts/audio.gd").new()
## Loading overlay (scripts/ui/loading_screen.gd) and the scene change it covers.
var screen: LoadingScreen
var loading_path: String = ""   # scene being loaded in the background (newest go() wins)
var _next: String = ""          # go() while the new scene settles: load this one right after
var _phase: String = ""         # "" | "load" | "settle" | "reveal"
var _generation: int = 0


func day_phase() -> float:
	return fposmod(day_offset + world_seconds/DAY_SECONDS, 1.0)


func solar_dir() -> Vector3:
	var angle := TAU*day_phase()
	return Vector3(cos(angle), sin(angle), 0.0)


func local_phase(dir: Vector3 = observer_dir) -> float:
	return fposmod(day_phase()+atan2(dir.x,dir.y)/TAU,1.0)


func is_night(dir: Vector3 = observer_dir) -> bool:
	return local_phase(dir) >= .5


func sandstorm_strength(dir: Vector3) -> float:
	return sand.strength(dir)


func sandstorm_distance(dir: Vector3) -> float:
	return sand.distance(dir)


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	# Godot already scales physics time during warp.
	world_seconds += delta
	sand.sample(weather_seed,world_seconds)
	if Session.is_host() and Session.players.size()>1:
		_broadcast_in -= delta / maxf(1.0, Engine.time_scale)
		if _broadcast_in <= 0:
			_broadcast_in = .5
			for peer in Session.players:
				if peer != 1:
					Session.world_state.rpc_id(peer,world_seconds,day_offset,weather_seed)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 90
	starter = Workshop.snapshot()
	screen = LoadingScreen.new()
	add_child(screen)
	if "--bench" in OS.get_cmdline_user_args() or "--bench-client" in OS.get_cmdline_user_args():
		add_child(preload("res://scripts/bench.gd").new())
	if "--visual-test" in OS.get_cmdline_user_args():
		var test = load("res://scripts/visual_check.gd").new()
		add_child(test)
		test.call_deferred("run")
	var file := ConfigFile.new()
	var saved := file.load(config_path) == OK
	for key in ["music","effects"]:
		var gain = file.get_value("audio",key,sound.get(key))
		if (gain is float or gain is int) and is_finite(gain):
			sound.set(key,clampf(gain,0,100))
	add_child(sound)
	_set_quality(2)
	var bounds := {"resolution":RESOLUTIONS.size(),"fps":LIMITS.size(),"scale":SCALES.size()}
	for key in options:
		var value = file.get_value("graphics",key,options[key])
		if typeof(value) != typeof(options[key]):
			continue
		if value is bool or (value >= 0 and value < bounds.get(key,4)):
			options[key] = value
	var day = file.get_value("world","time",1)
	if day is int and day in range(4):
		time_index = day
	day_offset = time_index*.25
	sand.sample(weather_seed,world_seconds)
	_apply_quality()
	if saved:
		_apply_display()


func _set_quality(index: int) -> void:
	for key in QUALITY:
		options[key] = QUALITY[key][index]


func apply_preset(index: int) -> void:
	_set_quality(clampi(index,0,3))
	_apply_quality()
	_save()
	changed.emit()


func set_time(index: int) -> void:
	if Session.is_client():
		return
	time_index = clampi(index,0,3)
	day_offset = time_index*.25-world_seconds/DAY_SECONDS
	_broadcast_in = 0.0
	_save()
	changed.emit()


func _save() -> void:
	var file := ConfigFile.new()
	for key in options:
		file.set_value("graphics",key,options[key])
	file.set_value("world","time",time_index)
	file.set_value("audio","music",sound.music)
	file.set_value("audio","effects",sound.effects)
	if file.save(config_path) != OK:
		push_warning("Could not save graphics settings.")


func _apply_quality() -> void:
	var viewport := get_tree().root
	viewport.scaling_3d_scale = SCALES[options.scale]
	viewport.msaa_3d = options.msaa
	if DisplayServer.get_name() != "headless":
		RenderingServer.directional_shadow_atlas_set_size([512,1024,2048,4096][options.shadows],true)


func _apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var args := OS.get_cmdline_args()
	if not "--max-fps" in args:
		Engine.max_fps = LIMITS[options.fps]
	if not "--disable-vsync" in args:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if options.vsync else DisplayServer.VSYNC_DISABLED)
	if not "--resolution" in args:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if options.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
		if not options.fullscreen:
			var screen := DisplayServer.screen_get_usable_rect()
			var size: Vector2i = RESOLUTIONS[options.resolution].min(screen.size)
			DisplayServer.window_set_size(size)
			DisplayServer.window_set_position(screen.position + (screen.size-size)/2)


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode != KEY_ESCAPE:
		return
	var scene := get_tree().current_scene
	if loading() or not scene or scene.scene_file_path == BOOT:
		get_viewport().set_input_as_handled()   # no pause menu over a loading screen
		return
	get_viewport().set_input_as_handled()
	if page == "pause":
		resume()
	elif scene.scene_file_path == MENU:
		resume()
	else:
		pause_game()


func _clear() -> void:
	if is_instance_valid(overlay):
		overlay.hide()
		overlay.queue_free()
	choices.clear()
	page = ""


func resume() -> void:
	_clear()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func go(path: String) -> void:
	var scene := get_tree().current_scene
	# Revalidate after confirmation. The online world keeps moving behind Esc.
	if path==HALL and scene is FlightSession and not Session.is_client() and not scene.can_return_home():
		resume()
		return
	resume()
	# v22 warp (scripts/flight/warp.gd): never carried out of a flight.
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8
	has_session = true
	if Workshop.valid():
		last_valid = Workshop.snapshot()
	if path.is_empty():
		get_tree().quit()
	else:
		open(path)


## Scene change behind the loading screen. Safe to call again while loading:
## the newest target wins, nothing is changed twice.
func open(path: String, instant := false) -> void:
	if not _async():
		# Headless checks keep the old blocking change: their frame counts stay valid.
		get_tree().change_scene_to_file(path)
		return
	match _phase:
		"load":
			loading_path = path
		"settle":
			_next = path
		_:
			_transition(path, instant)


## True while a scene loads or settles under the overlay.
func loading() -> bool:
	return _phase == "load" or _phase == "settle"


static func kind_of(path: String) -> StringName:
	match path:
		HALL, HANGAR: return &"hangar"
		PAD: return &"launch"
	return &"boot"


func _async() -> bool:
	return DisplayServer.get_name() != "headless" or OS.get_environment("CHUBZ_ASYNC_LOAD") == "1"


## Threaded load with the reel on screen, then change_scene_to_packed, then a few
## frames of the new scene (heavy _ready work, first draws) still covered, then fade out.
func _transition(path: String, instant: bool) -> void:
	_generation += 1
	var generation := _generation
	var tree := get_tree()
	var headless := DisplayServer.get_name() == "headless"
	var cut := instant or headless   # instant cover (game start: the splash is already black)
	var min_ms := 0 if headless else int(MIN_SHOW * 1000)
	var shown_at := Time.get_ticks_msec()
	loading_path = path
	_next = ""
	while true:
		_phase = "load"
		screen.cover(kind_of(loading_path), cut)
		cut = headless
		var packed: PackedScene = null
		var have := ""          # path `packed` came from
		var requested := ""     # path of the running threaded load
		var failed := false
		while true:
			# Solo: the old scene stands still under the overlay. Online never pauses.
			if not Session.online():
				tree.paused = true
			if have != loading_path:
				if requested == "":
					requested = loading_path
					packed = null
					have = ""
					if screen.kind != kind_of(requested):
						screen.cover(kind_of(requested), true)
					if ResourceLoader.load_threaded_request(requested) != OK:
						failed = true
						break
				var progress := []
				var status := ResourceLoader.load_threaded_get_status(requested, progress)
				if status == ResourceLoader.THREAD_LOAD_LOADED:
					var resource := ResourceLoader.load_threaded_get(requested) as PackedScene
					if requested == loading_path:
						packed = resource
						have = requested
						failed = packed == null
						if failed:
							break
					requested = ""   # a retarget drops the finished scene and loads the new one
					continue
				elif status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					if requested == loading_path and not progress.is_empty():
						screen.set_progress(.9 * float(progress[0]))
				elif requested != loading_path:
					requested = ""   # an abandoned target failed: just load the new one
					continue
				else:
					failed = true
					break
			elif Time.get_ticks_msec() - shown_at >= min_ms and screen.covered():
				break
			await tree.process_frame
		if not failed:
			_phase = "settle"
			screen.set_progress(.95)
			tree.paused = false
			failed = tree.change_scene_to_packed(packed) != OK
		if failed:
			push_error("CHUBZ: could not load %s" % loading_path)
			tree.paused = false
			break
		await tree.scene_changed
		for i in SETTLE_FRAMES:
			await tree.process_frame
		if not headless:
			await RenderingServer.frame_post_draw
		screen.set_progress(1)
		if _next == "":
			break
		loading_path = _next   # go() came while the new scene was settling
		_next = ""
	_phase = "reveal"
	loading_path = ""
	screen.reveal(headless)
	while screen.active() and generation == _generation:
		await tree.process_frame
	if generation == _generation:
		_phase = ""


func leave(path: String) -> void:
	var scene := get_tree().current_scene
	if path==HALL and scene is FlightSession and not scene.can_return_home():
		return
	if scene.scene_file_path == PAD and scene.launched and not scene.finished:
		var rows := _panel("confirm","End this flight?")
		SetDressing.label(rows,"Flight progress will be lost. Your rocket stays in the workshop.",22)
		button(rows,"End Flight",go.bind(path),true)
		button(rows,"Cancel",pause_game)
	else:
		go(path)


func _panel(id: String, title: String) -> VBoxContainer:
	_clear()
	page = id
	# Online play never pauses the world: the host's Esc must not freeze everyone.
	get_tree().paused = not Session.online()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	overlay = ColorRect.new()
	overlay.color = Color("#03151dc0")
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := PanelContainer.new()
	card.theme = SetDressing.theme()
	center.add_child(card)
	var style := SetDressing.plate("plate_dark",24,40)
	style.content_margin_top = 30
	card.add_theme_stylebox_override("panel",style)
	var rows := VBoxContainer.new()
	rows.custom_minimum_size.x = 408
	rows.add_theme_constant_override("separation",16)
	card.add_child(rows)
	var heading := SetDressing.label(rows,title,38)
	heading.add_theme_font_override("font",SetDressing.font("heavy"))
	heading.add_theme_color_override("font_color",SetDressing.ORANGE)
	heading.add_theme_color_override("font_outline_color",Color("#0a1a1f"))
	heading.add_theme_constant_override("outline_size",6)
	rows.add_child(SetDressing.stripe(9))
	overlay.modulate.a = 0
	create_tween().tween_property(overlay,"modulate:a",1.,.15)
	return rows


func button(parent: Container, title: String, action: Callable, primary := false) -> Button:
	var item := Button.new()
	item.text = title
	item.custom_minimum_size.y = 63
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.add_theme_font_size_override("font_size",26)
	item.add_theme_font_override("font",SetDressing.font("bold"))
	SetDressing.style_button(item,"primary" if primary else "secondary")
	item.pressed.connect(action)
	parent.add_child(item)
	return item


func pause_game() -> void:
	var scene := get_tree().current_scene
	var workshop := scene.scene_file_path == HANGAR
	var hall := scene.scene_file_path == HALL
	if hall:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		scene.player.active = false
		if scene.carried:
			scene.end_carry()
		scene.stop_hold()
		scene.end_tow()
	if workshop:
		scene.camera.release_mouse()
		if scene.dragging:
			scene.finish_drag(true)
	var rows := _panel("pause","Paused")
	button(rows,"Resume",resume,true)
	if Session.is_client():
		pass                    # the host decides where everyone goes
	elif workshop or hall:
		button(rows,"Go to Launch Pad",go.bind(PAD)).disabled = not Workshop.valid()
	else:
		# v22: the ways home of the old mission plate (Relaunch / Return), host and Solo.
		button(rows,"Relaunch from Pad",leave.bind(PAD))
		if scene.can_return_home():
			button(rows,"Return to Workshop",leave.bind(HALL))
	button(rows,"Settings",settings)
	button(rows,"Main Menu",leave.bind(MENU))
	button(rows,"Exit Game",leave.bind(""))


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
	if options[key] is bool:
		options[key] = index == 1
	else:
		options[key] = index
	if key in QUALITY:
		_apply_quality()
		preset_picker.select(_preset())
	else:
		_apply_display()
	choices.resolution.disabled = options.fullscreen
	_save()
	changed.emit()


func _preset() -> int:
	for i in PRESETS.size():
		var matches := true
		for key in QUALITY:
			if options[key] != QUALITY[key][i]:
				matches = false
				break
		if matches:
			return i
	return 4


func _select_preset(index: int) -> void:
	apply_preset(index)
	for key in QUALITY:
		choices[key].select(int(options[key]))


func _volume(grid: Container, key: String, title: String) -> void:
	var row := HBoxContainer.new()
	grid.add_child(row)
	var label := SetDressing.label(row,title,23)
	label.custom_minimum_size.x = 228
	var slider := HSlider.new()
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(220,46)
	slider.value = sound.get(key)
	label.text = "%s   %d%%" % [title,slider.value]
	row.add_child(slider)
	slider.value_changed.connect(func(value):
		label.text = "%s   %d%%" % [title,value]
		sound.volume_changed(key,value)
		_save()
	)


func settings() -> void:
	var rows := _panel("settings","Settings")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",56)
	grid.add_theme_constant_override("v_separation",14)
	rows.add_child(grid)
	preset_picker = _choice(grid,"Preset",PRESETS+["Custom"],_preset(),_select_preset)
	preset_picker.set_item_disabled(4,true)
	_choice(grid,"Set Time",TIMES,roundi(day_phase()*4)%4,set_time).disabled = Session.is_client()
	var flags := ["Off","On"]
	var specs := {
		"sensitivity":["Mouse Speed",["Slow","Normal","Fast","Very fast"]],"invert":["Invert Y",flags],
		"resolution":["Resolution",["1280 × 720","1600 × 900","1920 × 1080","2560 × 1440","3840 × 2160"]],
		"fullscreen":["Display",["Windowed","Fullscreen"]],
		"vsync":["VSync",flags],"fps":["FPS Limit",["Unlimited"]+LIMITS.slice(1)],
		"scale":["Render Scale",["50%","67%","75%","85%","100%"]],
		"msaa":["Anti-Aliasing",["Off","MSAA 2×","MSAA 4×","MSAA 8×"]],
		"shadows":["Shadow Quality",LEVELS],"ao":["Ambient Occlusion",flags],
		"reflections":["Reflections",flags],"gi":["Global Illumination",flags],
		"fog":["Volumetric Fog",flags],"bloom":["Bloom",flags],
		"vegetation":["Vegetation Density",LEVELS],"particles":["Particle Quality",PRESETS]
	}
	for key in specs:
		choices[key] = _choice(grid,specs[key][0],specs[key][1],int(options[key]),_change.bind(key))
	_volume(grid,"music","Music")
	_volume(grid,"effects","Effects")
	choices.resolution.disabled = options.fullscreen
	var in_menu := get_tree().current_scene.scene_file_path == MENU
	button(rows,"Back",resume if in_menu else pause_game,true)
