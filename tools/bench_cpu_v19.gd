extends SceneTree
## CPU cost of the v0.0.18-19 systems, headless (no GPU here: script time only).
##   godot --headless --path . --script res://tools/bench_cpu_v19.gd
## Prints microseconds per call (median of several rounds) for:
##   reel.<kind>   LoadingReel._draw + _process at 1920x1080
##   yard.process / yard.physics   CargoYard in the hall, player at a loaded bay
##   bay.process   one CargoBay (doors open, two crates in the beam) / closed
##   jet.idle / jet.burn   Jetpack._process outside on the pad
## Also runs from an exported pack: --main-pack CHUBZ.pck --script /abs/tools/bench_cpu_v19.gd

const ROUNDS := 5

var results := {}


func _initialize() -> void:
	run.call_deferred()


func median(values: Array) -> float:
	values.sort()
	return values[values.size() / 2]


## Median over ROUNDS of the mean time of `count` calls.
func time_calls(label: String, count: int, call: Callable) -> void:
	var rounds := []
	for r in ROUNDS:
		var t0 := Time.get_ticks_usec()
		for i in count:
			call.call()
		rounds.append(float(Time.get_ticks_usec() - t0) / count)
	results[label] = median(rounds)
	print("BENCH %-16s %8.1f us/call" % [label, results[label]])


func run() -> void:
	var workshop := root.get_node("Workshop")
	await reels()
	# ---- hall: the cargo corner (2 bays, 4 crates) plus a loaded bay in front of the player
	var rows := []
	var y := 0.0
	for id in ["engine", "tank", "cargo", "capsule"]:
		var h: float = workshop.CATALOG[id].height
		rows.append(workshop.item(id, Vector3.UP * (y + h / 2)))
		y += h
	workshop.layout = rows
	workshop.stages = 1
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall := current_scene
	hall.tests = true
	for i in 60:
		await physics_frame
	var yard: Node = hall.cargo
	var bays: Array = yard.bays()
	for bay in bays:
		Cargo.set_slot(bay.row, 0, "S")
		Cargo.set_slot(bay.row, 1, "L")
		yard.door_open[bay.uid()] = true
	# Stand in front of the first pallet bay, facing it.
	var bay: CargoBay = bays[bays.size() - 1]
	var out: Vector3 = bay.forward().slide(Vector3.UP).normalized()
	var feet: Vector3 = bay.mouth_global(0) + out * 1.6 * bay.scale_factor()
	feet.y = .35
	hall.player.global_position = feet
	hall.player.global_rotation = Vector3(0, atan2(out.x, out.z), 0)
	for i in 90:
		await process_frame
	print("bays ", bays.size(), " crates ", yard.crates.size(), " open ", bay.open, " focus ", yard.focus.get("action", ""))
	var dt := 1.0 / 60.0
	time_calls("yard.process", 400, yard._process.bind(dt))
	time_calls("yard.physics", 400, yard._physics_process.bind(dt))
	time_calls("yard.bays", 400, yard.bays)
	time_calls("bay.open", 400, bay._process.bind(dt))
	for b in bays:
		yard.door_open.erase(b.uid())
		b.want_open = false
	for i in 120:
		await process_frame
	time_calls("bay.closed", 400, bay._process.bind(dt))
	# Whole frames, headless and uncapped: wall time between frames.
	var frame := []
	var last := Time.get_ticks_usec()
	for i in 240:
		await process_frame
		var now := Time.get_ticks_usec()
		frame.append(float(now - last))
		last = now
	results["hall.frame"] = median(frame)
	print("BENCH %-16s %8.1f us/frame (whole hall, headless)" % ["hall.frame", results["hall.frame"]])
	# ---- pad: Chubz outside with the jetpack
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var pad := current_scene
	for i in 8:
		await physics_frame
	pad.boarding.disembark()
	var p: CharacterBody3D = pad.boarding.player
	for i in 60:
		await physics_frame
	var pack: Node = p.jetpack
	time_calls("jet.idle", 1000, pack._process.bind(dt))
	pack.burning = true
	pack.power = .6
	time_calls("jet.burn", 1000, pack._process.bind(dt))
	pack.burning = false
	print("BENCH done")
	quit()


class TimedReel extends LoadingReel:
	var spent: Array = []

	func _draw() -> void:
		var t0 := Time.get_ticks_usec()
		super._draw()
		spent.append(Time.get_ticks_usec() - t0)


func reels() -> void:
	for kind in [&"boot", &"hangar", &"launch"]:
		var reel := TimedReel.new()
		reel.kind = kind
		root.add_child(reel)
		reel.size = Vector2(1920, 1080)
		reel.set_progress(.4)
		reel.set_caption("Loading")
		# The reel loops every ~4 s: sample 6 s of animation at 60 fps.
		for i in 360:
			pass
			await process_frame
		var draws: Array = reel.spent.slice(5)
		var total := 0.0
		for v in draws:
			total += v
		draws.sort()
		results["reel." + kind] = total / maxf(draws.size(), 1)
		print("BENCH %-16s %8.1f us/draw (p95 %d, %d draws)" % ["reel." + kind, results["reel." + kind], draws[int(draws.size() * .95)] if draws.size() else 0, draws.size()])
		reel.queue_free()
		await process_frame
