extends RefCounted
## Scene changes behind the loading screen: threaded load with the reel on
## screen, the new scene settles still covered, then the overlay fades out.

const MIN_SHOW := 1.2       # s: the loading reel stays at least this long, so it never just blinks
const SETTLE_FRAMES := 3   # frames the new scene runs (and draws) under the overlay before the fade

var host: Node              # stays in the tree across scenes (Navigation)
var screen := LoadingScreen.new()
var target: String = ""     # scene being loaded in the background (newest open() wins)
var queued: String = ""     # open() while the new scene settles: load this one right after
var phase: String = ""      # "" | "load" | "settle" | "reveal"
var generation: int = 0


## Scene change behind the loading screen. Safe to call again while loading:
## the newest target wins, nothing is changed twice.
func open(path: String, instant := false) -> void:
	if not _threaded():
		# Headless checks keep the old blocking change: their frame counts stay valid.
		host.get_tree().change_scene_to_file(path)
		return
	match phase:
		"load":
			target = path
		"settle":
			queued = path
		_:
			_transition(path, instant)


## True while a scene loads or settles under the overlay.
func loading() -> bool:
	return phase == "load" or phase == "settle"


static func kind_of(path: String) -> StringName:
	match path:
		"res://scenes/hall.tscn", "res://scenes/hangar.tscn": return &"hangar"
		"res://scenes/launch.tscn": return &"launch"
	return &"boot"


func _threaded() -> bool:
	return DisplayServer.get_name() != "headless" or OS.get_environment("CHUBZ_ASYNC_LOAD") == "1"


## Threaded load with the reel on screen, then change_scene_to_packed, then a few
## frames of the new scene (heavy _ready work, first draws) still covered, then fade out.
func _transition(path: String, instant: bool) -> void:
	generation += 1
	var mine := generation
	var tree := host.get_tree()
	var headless := DisplayServer.get_name() == "headless"
	var cut := instant or headless   # instant cover (game start: the splash is already black)
	var min_ms := 0 if headless else int(MIN_SHOW * 1000)
	var shown_at := Time.get_ticks_msec()
	target = path
	queued = ""
	while true:
		phase = "load"
		screen.cover(kind_of(target), cut)
		cut = headless
		var packed: PackedScene = null
		var have := ""          # path `packed` came from
		var requested := ""     # path of the running threaded load
		var failed := false
		while true:
			# Solo: the old scene stands still under the overlay. Online never pauses.
			if not Session.online():
				tree.paused = true
			if have != target:
				if requested == "":
					requested = target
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
					if requested == target:
						packed = resource
						have = requested
						failed = packed == null
						if failed:
							break
					requested = ""   # a retarget drops the finished scene and loads the new one
					continue
				elif status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					if requested == target and not progress.is_empty():
						screen.set_progress(.9 * float(progress[0]))
				elif requested != target:
					requested = ""   # an abandoned target failed: just load the new one
					continue
				else:
					failed = true
					break
			elif Time.get_ticks_msec() - shown_at >= min_ms and screen.covered():
				break
			await tree.process_frame
		if not failed:
			phase = "settle"
			screen.set_progress(.95)
			tree.paused = false
			failed = tree.change_scene_to_packed(packed) != OK
		if failed:
			push_error("CHUBZ: could not load %s" % target)
			tree.paused = false
			break
		await tree.scene_changed
		for i in SETTLE_FRAMES:
			await tree.process_frame
		if not headless:
			await RenderingServer.frame_post_draw
		screen.set_progress(1)
		if queued == "":
			break
		target = queued   # go() came while the new scene was settling
		queued = ""
	phase = "reveal"
	target = ""
	screen.reveal(headless)
	while screen.active() and mine == generation:
		await tree.process_frame
	if mine == generation:
		phase = ""
