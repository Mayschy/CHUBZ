extends SceneTree
## v22 (owner: "in first person (I) the picture in the windows shakes a little,
## for everybody"). Real time, no --fixed-fps, 144 frames per second against 60
## physics ticks, like a fast monitor:
##   godot --headless --path . --script res://tools/check_cockpit_jitter.gd
## The Hopper climbs at 300 m/s with the cabin view on; every rendered frame the
## cockpit camera is sampled in planet coordinates (the ground does not move
## there) and checked for smoothness with tools/jitter.gd. Before v22 every
## floating-origin shift (each 512 m) froze the view for one tick and then
## jumped: up to 3 m at 250 m/s.

const Jitter = preload("res://tools/jitter.gd")
var failures := 0
var f: Node
var rec: Array = []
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
	if f.world.origin != last_origin:
		shifts += 1
		last_origin = f.world.origin


func run() -> void:
	Engine.max_fps = 144
	var w = root.get_node("Workshop")
	check(w.decode(FileAccess.get_file_as_string("res://data/hopper.json")), "Hopper design loads")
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
	b.global_position = Vector3(0, 3000, 0)
	b.linear_velocity = Vector3(0, 300, 0)
	b.reset_physics_interpolation()
	check(f.cockpit.enable(), "Cabin view on (I)")
	for i in 20:
		await physics_frame
	last_origin = f.world.origin
	sampling = true
	for i in 60 * 5:
		await physics_frame
	sampling = false
	var r: Dictionary = Jitter.stats(rec)
	print("  frames %d  ticks 300  origin shifts %d  rms %.2f mm  worst %.2f mm  frames over 20 mm %d  worst turn %.4f deg" % [
		r.frames, shifts, r.rms_mm, r.worst_mm, r.spikes, r.worst_deg])
	check(r.frames > 330 and shifts >= 2, "Frames outnumber ticks and the origin moves (%d frames, %d shifts)" % [r.frames, shifts])
	check(r.spikes == 0 and r.worst_mm < 20.0, "Cabin view glides past the ground: worst step off the track %.2f mm" % r.worst_mm)
	check(r.worst_deg < .05, "Cabin view turns smoothly (worst %.4f deg)" % r.worst_deg)
	print("Failures: %d" % failures)
	quit(1 if failures else 0)
