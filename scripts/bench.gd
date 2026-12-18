extends Node
## In-game performance benchmark, also in the exported EXE.
##   CHUBZ.exe -- --bench [--bench-presets 2,3] [--bench-out D:/path] [--bench-players 2] [--bench-tag name]
##   CHUBZ.exe -- --join 127.0.0.1 --bench-client --bench-out D:/path   (coop: the friend's frames)
## Graphics settings go to user://bench.cfg, never to the player's graphics.cfg.

const SCENES := {"hall": "res://scenes/hall.tscn", "pad": "res://scenes/launch.tscn"}

var out_dir: String = "user://bench"
var presets: Array = [2, 3]
var players: int = 1
var tag: String = "solo"
var report: Array = []
var lines: Array = []
var phase: String = ""
var frames: Array = []          # [ms, cpu_process_ms, physics_ms, gpu_ms, draw_calls, primitives]
var spikes: Array = []
var started: int = 0
var client: bool = false
var viewport_rid: RID


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	var value := func(flag: String, fallback: String) -> String:
		var i := args.find(flag)
		return args[i+1] if i >= 0 and i+1 < args.size() else fallback
	out_dir = value.call("--bench-out", out_dir)
	players = int(value.call("--bench-players", "1"))
	tag = value.call("--bench-tag", "coop-host" if players > 1 else "solo")
	presets = Array(value.call("--bench-presets", "2,3").split(",")).map(func(p): return int(p))
	client = "--bench-client" in args
	if client:
		tag = value.call("--bench-tag", "coop-client")
	viewport_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport_rid, true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	run.call_deferred()


func say(text: String) -> void:
	print("BENCH ", text)
	lines.append(text)


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


# ---------------------------------------------------------------- sampling


func begin(name: String) -> void:
	phase = name
	frames = []
	spikes = []
	started = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	if phase == "":
		return
	var now := Time.get_ticks_usec()
	var ms: float = (now - _last) / 1000.0 if _last > 0 else 16.7
	_last = now
	var row := [ms, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)]
	frames.append(row)
var _last: int = 0


func finish(preset: int) -> Dictionary:
	var name := phase
	phase = ""
	var times: Array = frames.slice(min(10, frames.size() / 10)).map(func(r): return r[0])   # drop the first frames (scene load)
	if times.is_empty():
		return {}
	var sorted := times.duplicate()
	sorted.sort()
	var total: float = times.reduce(func(a, b): return a + b, 0.0)
	var median: float = sorted[sorted.size() / 2]
	var p99: float = sorted[mini(sorted.size() - 1, int(sorted.size() * .99))]
	var worst: Array = frames.slice(0).map(func(r): return r)
	worst.sort_custom(func(a, b): return a[0] > b[0])
	var col := func(i: int) -> float:
		return frames.map(func(r): return r[i]).reduce(func(a, b): return a + b, 0.0) / frames.size()
	var peak := func(i: int) -> float:
		return frames.map(func(r): return r[i]).max()
	var result := {"tag": tag, "preset": Navigation.PRESETS[preset] if preset >= 0 else "-", "scene": name,
		"frames": times.size(), "avg_fps": 1000.0 * times.size() / total, "median_ms": median,
		"p99_ms": p99, "low1_fps": 1000.0 / p99, "max_ms": sorted.back(),
		"spikes_33ms": times.filter(func(t): return t > 33.3).size(),
		"cpu_process_ms": col.call(1), "physics_ms": col.call(2), "gpu_ms": col.call(3),
		"gpu_ms_max": peak.call(3), "draw_calls": col.call(4), "draw_calls_max": peak.call(4),
		"primitives": col.call(5), "worst5": worst.slice(0, 5).map(func(r): return "%.1fms cpu %.1f phys %.1f gpu %.1f dc %d" % [r[0], r[1], r[2], r[3], r[4]])}
	report.append(result)
	say("%-10s %-6s %-14s avg %6.1f fps  1%%low %6.1f  max %6.1f ms  spikes>33ms %d  cpu %.1f phys %.1f gpu %.1f(max %.1f) ms  dc %d(max %d)  tris %dk" % [
		tag, result.preset, name, result.avg_fps, result.low1_fps, result.max_ms, result.spikes_33ms,
		result.cpu_process_ms, result.physics_ms, result.gpu_ms, result.gpu_ms_max, result.draw_calls, result.draw_calls_max, result.primitives / 1000])
	return result


# ---------------------------------------------------------------- scenario


func run() -> void:
	await wait(1.0)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	say("GPU %s | %s | API %s | CPU %s x%d | OS %s | window %s | build %s" % [
		RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(),
		RenderingServer.get_video_adapter_api_version(), OS.get_processor_name(), OS.get_processor_count(),
		OS.get_name(), DisplayServer.window_get_size(), Session.GAME_VERSION])
	if client:
		await client_run()
		return
	if players > 1:
		say("waiting for %d players ..." % players)
		var deadline := Time.get_ticks_msec() + 90000
		while Session.players.size() < players and Time.get_ticks_msec() < deadline:
			await wait(.5)
		say("players: %s" % str(Session.players.values().map(func(p): return p.name)))
	for preset in presets:
		Navigation.apply_preset(preset)
		await hall_run(preset)
		await flight_run(preset)
	write()
	if Session.online():
		Session.leave("", false)
		await wait(1.0)
	get_tree().quit()


func go(path: String) -> void:
	Navigation.go(path)
	await get_tree().scene_changed
	await wait(2.0)


func hall_run(preset: int) -> void:
	await go(SCENES.hall)
	var hall := get_tree().current_scene
	hall.tests = true
	var player = hall.player
	player.forced_move = Vector2(0, -1)
	begin("hangar_walk")
	var t := 0.0
	while t < 8.0:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		player.rotation.y += dt * .7
	player.forced_move = Vector2.ZERO
	finish(preset)
	# Carry a heavy part around (physics + grip).
	for body in hall.free_parts.get_children():
		if body.get_meta("id") == "tank":
			player.global_position = body.global_position + Vector3(0, -body.global_position.y + .2, 2.4)
			await get_tree().physics_frame
			hall.begin_carry(body, body.global_position)
			break
	begin("hangar_carry")
	player.forced_move = Vector2(0, 1)
	await wait(4.0)
	player.forced_move = Vector2.ZERO
	hall.end_carry()
	finish(preset)


func flight_run(preset: int) -> void:
	Workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json"))
	await go(SCENES.pad)
	var flight := get_tree().current_scene
	begin("pad_idle")
	await wait(4.0)
	finish(preset)
	flight._ignite()
	if flight.guided_design:
		flight.pilot.toggle(flight)
	begin("liftoff")
	await wait(8.0)
	finish(preset)
	begin("ascent")
	await wait(12.0)
	finish(preset)
	flight.cockpit.toggle()
	begin("cabin_view")
	await wait(6.0)
	finish(preset)
	flight.cockpit.toggle()
	flight.chart.visible = true
	begin("map_open")
	await wait(5.0)
	finish(preset)
	flight.chart.visible = false
	begin("high_ascent")
	await wait(12.0)
	finish(preset)


## The friend's game: follows the host and samples every scene it is in.
func client_run() -> void:
	var last := ""
	var sections := 0
	while Session.online() or last == "":
		var scene := get_tree().current_scene
		var path := scene.scene_file_path.get_file().get_basename() if scene else "none"
		if path != last:
			if phase != "":
				finish(-1)
			begin("%s_%d" % [path, sections])
			sections += 1
			last = path
		await get_tree().process_frame
		if not Session.online() and Time.get_ticks_msec() > 120000:
			break
	if phase != "":
		finish(-1)
	write()
	get_tree().quit()


func write() -> void:
	var dir := out_dir
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var base := "%s/bench_%s_%s" % [dir, tag, stamp]
	var file := FileAccess.open(base + ".txt", FileAccess.WRITE)
	if file:
		file.store_string("\n".join(lines) + "\n")
		file.close()
	file = FileAccess.open(base + ".json", FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	say("written %s.txt" % base)
