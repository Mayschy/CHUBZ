extends SceneTree
## Shows a LoadingReel full screen and quits after one or more loops.
## Usage (movie maker, PNG sequence):
##   godot --path . --resolution 960x540 --fixed-fps 30 --write-movie builds/v18_animator/boot.png \
##     --script res://tools/preview_reel.gd -- boot [loops=1] [progress=animate|0..1] [warmup_s=0]
## Frames cover exactly `loops` loop lengths after `warmup_s`, so the PNGs loop seamlessly.

var reel: LoadingReel
var frames := 0
var total := 0
var animate := true
var skip := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var kind := StringName(args[0]) if args.size() > 0 else &"boot"
	var loops := int(args[1]) if args.size() > 1 else 1
	reel = LoadingReel.new()
	reel.kind = kind
	if args.size() > 2 and args[2] != "animate":
		animate = false
		reel.set_progress(float(args[2]))
	var warm := float(args[3]) if args.size() > 3 else 0.0
	var fps := Engine.physics_ticks_per_second
	if Engine.get_frames_per_second() > 0.0:
		fps = int(Engine.get_frames_per_second())
	var fixed := 30
	for i in OS.get_cmdline_args().size():
		if OS.get_cmdline_args()[i] == "--fixed-fps" and i + 1 < OS.get_cmdline_args().size():
			fixed = int(OS.get_cmdline_args()[i + 1])
	total = int(round(reel.loop_length() * loops * fixed))
	reel._t = warm
	root.add_child(reel)
	reel.size = root.get_visible_rect().size
	print("preview_reel kind=%s frames=%d" % [kind, total])


func _process(_delta: float) -> bool:
	reel.size = root.get_visible_rect().size
	if animate:
		reel.set_progress(clampf(0.15 + 0.8 * frames / maxf(1.0, total - 1.0), 0.0, 1.0))
	frames += 1
	return frames > total
