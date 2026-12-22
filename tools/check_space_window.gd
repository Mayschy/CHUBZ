extends SceneTree
## v0.0.30.6 (owner: "the view from the window shakes when you fly in space").
## Real time, 144 frames per second against 60 physics ticks:
##   godot --headless --path . --script res://tools/check_space_window.gd
##   DESIGN=kryos_express (default hopper), SPEED (m/s, default 1450), ALT (m, default 120000)
## Orbit-like coast at 1450 m/s with the cabin view on (11 floating-origin
## shifts in 4 s). Checked every rendered frame:
##  - the cabin camera in planet coordinates (tools/jitter.gd), as in check_cockpit_jitter;
##  - the rocket's own hull as the engine draws it, in camera space: it must not
##    move. Before v0.0.30.6 every shift froze the drawn hull for one tick and it
##    jumped up to 24 m against the window (launch.gd _rebase());
##  - the observer the sky shader draws the planet from: before, it used last
##    frame's eye, up to 520 m off right after a shift (cockpit_view.gd priority).

const Jitter = preload("res://tools/jitter.gd")
var failures := 0
var f: Node
var rec: Array = []
var hull: Array = []
var sky: Array = []
var clock := 0.0
var sampling := false
var shifts := 0
var last_origin := Vector3i.ZERO


class Late extends Node:
	var tick: Callable
	func _ready() -> void:
		process_priority = 1 << 20
	func _process(delta: float) -> void:
		tick.call(delta)


func check(ok: bool, text: String) -> void:
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + text)


func _init() -> void:
	run.call_deferred()


func sample(delta: float) -> void:
	if not sampling:
		return
	clock += delta
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	rec.append([clock, f.world.planet(cam.global_position), -cam.global_basis.z])
	var drawn: Transform3D = f.rocket.get_global_transform_interpolated()
	hull.append(cam.global_transform.affine_inverse() * (drawn * Vector3(0, -6, 0)))
	var observer: Vector3 = f.site.sky_mat.get_shader_parameter("observer")
	var eye: Vector3 = f.world.radial(cam.global_position) / f.world.radius
	sky.append((observer - eye).length() * f.world.radius)
	if f.world.origin != last_origin:
		shifts += 1
		last_origin = f.world.origin


func env(name: String, fallback: float) -> float:
	var text := OS.get_environment(name)
	return float(text) if text != "" else fallback


func run() -> void:
	Engine.max_fps = 144
	var w = root.get_node("Workshop")
	var design := OS.get_environment("DESIGN")
	if design == "":
		design = "hopper"
	check(w.decode(FileAccess.get_file_as_string("res://data/%s.json" % design)), "%s design loads" % design)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	var late := Late.new()
	late.tick = sample
	root.add_child(late)
	for i in 20:
		await physics_frame
	var b = f.rocket
	b.freeze = false
	f.launched = true
	b.global_position = Vector3(0, env("ALT", 120000.0), 0)
	b.linear_velocity = Vector3(env("SPEED", 1450.0), 0, 0)
	b.reset_physics_interpolation()
	check(f.cockpit.enable(), "Cabin view on (I)")
	for i in 30:
		await physics_frame
	last_origin = f.world.origin
	sampling = true
	for i in 60 * 4:
		await physics_frame
	sampling = false
	var r: Dictionary = Jitter.stats(rec)
	print("  frames %d  origin shifts %d  camera rms %.2f mm  worst %.2f mm" % [r.frames, shifts, r.rms_mm, r.worst_mm])
	check(r.frames > 400 and shifts >= 5, "Frames outnumber ticks and the origin moves (%d frames, %d shifts)" % [r.frames, shifts])
	check(r.spikes == 0 and r.worst_mm < 20.0, "Cabin camera glides: worst step off the track %.2f mm" % r.worst_mm)
	var worst := 0.0
	for k in range(1, hull.size()):
		worst = maxf(worst, (hull[k] - hull[k - 1]).length())
	check(worst < .005, "Own hull stays still in the window: worst frame step %.1f mm" % (worst * 1000.0))
	var off := 0.0
	for s in sky:
		off = maxf(off, s)
	check(off < 1.0, "Sky draws the planet from this frame's eye: worst %.2f m off" % off)
	print("Failures: %d" % failures)
	quit(1 if failures else 0)
