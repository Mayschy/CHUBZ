extends CanvasLayer
## Routes scenes and pause menus and applies persisted graphics and sound settings.

signal changed

const SettingsPage := preload("res://scripts/ui/settings_page.gd")
const MENU := "res://scenes/menu.tscn"
const PAD := "res://scenes/launch.tscn"
const HANGAR := "res://scenes/hangar.tscn"
const HALL := "res://scenes/hall.tscn"
const BOOT := "res://scenes/boot.tscn"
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
var page_controls: RefCounted     # the open settings page
var sound := preload("res://scripts/audio.gd").new()
var loader := preload("res://scripts/ui/scene_loader.gd").new()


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
	loader.host = self
	add_child(loader.screen)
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
	page_controls = null
	page = ""


func resume() -> void:
	_clear()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Host and Solo, from the hangar: the next flight begins in the dome on Kryos, beside the rocket left there.
func wake() -> void:
	if not KryosBase.can_wake(): return
	to_bed = true
	go(PAD)


var to_bed := false


func go(path: String) -> void:
	var scene := get_tree().current_scene
	if scene is FlightSession and not Session.is_client():
		scene.yard.save()
		scene.home.keep_ship()
	if not Session.is_client():
		KryosBase.waking = to_bed and path==PAD
		to_bed = false
	# Revalidate after confirmation. The online world keeps moving behind Esc.
	if path==HALL and scene is FlightSession and not Session.is_client() and not Career.on() and not scene.can_return_home():
		resume()
		return
	resume()
	path = Career.leave(scene,path)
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


## Scene change behind the loading screen (scripts/ui/scene_loader.gd).
func open(path: String, instant := false) -> void:
	loader.open(path, instant)


## True while a scene loads or settles under the overlay.
func loading() -> bool:
	return loader.loading()


func leave(path: String) -> void:
	var scene := get_tree().current_scene
	if path==HALL and scene is FlightSession and not Career.on() and not scene.can_return_home():
		return
	# Cargo or a passenger collected for a contract is lost with the flight.
	var aboard: bool = Career.on() and scene.scene_file_path==PAD and scene.launched and Contracts.active() and not scene.jobs.run.is_empty() and Contracts.current().get("from",&"home")!=&"home" and scene.jobs.collected()
	if scene.scene_file_path == PAD and scene.launched and (not scene.finished or aboard):
		var rows := _panel("confirm","End this flight?")
		SetDressing.label(rows,"Flight progress will be lost. Your rocket stays in the workshop.",22)
		if Career.on(): SetDressing.label(rows,"You get back %s of %s. Parts standing on the ground return more." % [Career.cash(Career.open_refund(scene.standing())),Career.cash(int(Career.bill().get("total",0)))],22)
		if aboard: SetDressing.label(rows,"The contract is not finished: what you collected is still with the rocket. Unload it at the goal first.",22)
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
		button(rows,"Go to Launch Pad",go.bind(PAD)).disabled = not Workshop.valid() or Career.refusal()!=""
		if KryosBase.can_wake(): button(rows,"Wake up at the Base on Kryos",wake)
	else:
		# v22: the ways home of the old mission plate (Relaunch / Return), host and Solo.
		button(rows,"Relaunch from Pad",leave.bind(PAD))
		if scene.can_return_home() or Career.on():
			button(rows,"Return to Workshop"+("   ·   refund "+Career.cash(Career.open_refund(scene.standing())) if Career.on() else ""),leave.bind(HALL))
	button(rows,"Settings",settings)
	button(rows,"Main Menu",leave.bind(MENU))
	button(rows,"Exit Game",leave.bind(""))


## Index of the preset the options match, PRESETS.size() for a custom mix.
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


func settings() -> void:
	page_controls = SettingsPage.new(self,_panel("settings","Settings"))
