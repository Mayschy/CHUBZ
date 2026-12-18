class_name LoadingScreen
extends CanvasLayer
## Full-screen loading overlay above every game layer (HUD, pause menu, FlightWait).
## Navigation drives it: cover() fades in through black and starts a fresh LoadingReel,
## reveal() fades the reel to black and then the black away, showing the new scene.
## Works while the tree is paused. Pure visuals: it never changes scenes itself.
## No awaits on tweens here (a killed tween never emits `finished`): callers poll covered().

const FADE_IN := .22       # seconds: game -> black -> reel
const FADE_OUT := .4       # seconds: reel -> black -> game
const CAPTIONS := {&"boot": "Waking up the crew ...", &"hangar": "Opening the hangar ...", &"launch": "Rolling out to the pad ..."}

var reel: LoadingReel
var black: ColorRect
var root: Control
var kind: StringName = &""
var _tween: Tween
var _covered := false


func _ready() -> void:
	name = "LoadingScreen"
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.name = "Root"
	root.mouse_filter = Control.MOUSE_FILTER_STOP     # no clicks reach the scene underneath
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Black veil over the reel: the cut goes game -> black -> reel -> black -> game.
	black = ColorRect.new()
	black.name = "Black"
	black.color = Color.BLACK
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(black)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_set_hidden()


## True while any part of the overlay is on screen.
func active() -> bool:
	return visible


## True once the screen is fully black/reel (safe to swap scenes underneath).
func covered() -> bool:
	return visible and _covered


func _set_hidden() -> void:
	visible = false
	_covered = false
	root.modulate.a = 0
	black.modulate.a = 1
	if reel:
		reel.queue_free()
		reel = null
	kind = &""


func _kill() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = null


func _fresh_reel(which: StringName) -> void:
	if reel and kind == which:
		return
	if reel:
		reel.queue_free()
	kind = which
	reel = LoadingReel.new()
	reel.name = "Reel"
	reel.kind = which            # before add_child: the reel may read it in _ready
	reel.set_caption(CAPTIONS.get(which, "Loading ..."))
	reel.set_progress(0)
	root.add_child(reel)
	root.move_child(reel, 0)     # under the black veil
	reel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Shows the reel of `which`. `instant` skips the fades (headless tests, game start).
## Calling it again during a reveal brings the reel back from wherever the fade is.
func cover(which: StringName, instant := false) -> void:
	_kill()
	var shown := visible and root.modulate.a > .01
	visible = true
	_fresh_reel(which)
	if instant:
		root.modulate.a = 1
		black.modulate.a = 0
		_covered = true
		return
	if not shown:
		root.modulate.a = 0
		black.modulate.a = 1
	_covered = false
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_property(root, "modulate:a", 1., FADE_IN * (1. - root.modulate.a) + .001)
	_tween.tween_callback(func(): _covered = true)
	_tween.tween_property(black, "modulate:a", 0., FADE_IN * black.modulate.a + .001)


func set_progress(value: float) -> void:
	if reel:
		reel.set_progress(value)


func set_caption(text: String) -> void:
	if reel:
		reel.set_caption(text)


## Fades the reel out through black and hides the overlay.
func reveal(instant := false) -> void:
	_kill()
	if instant or not visible:
		_set_hidden()
		return
	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_property(black, "modulate:a", 1., FADE_OUT * .4 * (1. - black.modulate.a) + .001)
	_tween.tween_callback(func(): _covered = false)
	_tween.tween_property(root, "modulate:a", 0., FADE_OUT * .6)
	_tween.tween_callback(_set_hidden)
