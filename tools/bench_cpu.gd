extends SceneTree
## CPU cost of the scripts, headless: whole frames and every node that ticks.
##   godot --headless --path . --fixed-fps 60 --script res://tools/bench_cpu.gd [-- --nodes=N]
## Scenes: hall (saved rocket, loaded open bay), pad (seated), outside (Chubz by the
## lift), flight (2 km, engines on), map (the same with M open).
## FRAME: wall time of a frame (physics tick + idle), median and mean of 600.
## NODE: us per direct call of _process / _physics_process, dearest N first.

const ROUNDS := 5
const CALLS := 60
var shown := 14


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--nodes="):
			shown = int(arg.get_slice("=",1))
	run.call_deferred()


func run() -> void:
	seed(1)
	var workshop := root.get_node("Workshop")
	var design := FileAccess.get_file_as_string("res://data/hopper.json")
	workshop.decode(design)
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	current_scene.tests = true
	for i in 60: await physics_frame
	var yard: Node = current_scene.cargo
	for bay in yard.bays():
		Cargo.set_slot(bay.row,0,"S")
		yard.door_open[bay.uid()] = true
	await sample("hall")
	workshop.decode(design)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f := current_scene
	for i in 60: await physics_frame
	await sample("pad")
	f.boarding.disembark()
	for i in 60: await physics_frame
	await sample("outside")
	workshop.decode(design)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	for i in 30: await physics_frame
	f._ignite()
	f.rocket.position.y = 2000
	f.rocket.linear_velocity = Vector3(0,110,0)
	for i in 30: await physics_frame
	await sample("flight")
	f.chart.visible = true
	f.chart._opened()
	await sample("map")
	quit()


func median(values: Array) -> float:
	values.sort()
	return values[values.size()/2]


func sample(label: String) -> void:
	for i in 60: await process_frame
	var frames := []
	var last := Time.get_ticks_usec()
	var start := last
	for i in 600:
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append(float(now-last))
		last = now
	print("FRAME %-8s median %6.0f us   mean %6.0f us" % [label,median(frames),(last-start)/600.0])
	var rows := []
	for node in root.find_children("*","",true,false):
		if not node.get_script() or node.is_queued_for_deletion(): continue
		for method in ["_process","_physics_process"]:
			if not node.has_method(method): continue
			if not (node.is_processing() if method=="_process" else node.is_physics_processing()): continue
			var rounds := []
			for r in ROUNDS:
				var t := Time.get_ticks_usec()
				for i in CALLS: node.call(method,1.0/60.0)
				rounds.append(float(Time.get_ticks_usec()-t)/CALLS)
				if not is_instance_valid(node): break
			if is_instance_valid(node):
				rows.append([median(rounds),node.get_script().resource_path.trim_prefix("res://scripts/"),method])
	rows.sort_custom(func(a,b): return a[0]>b[0])
	for row in rows.slice(0,shown):
		print("NODE  %-8s %7.1f us   %s %s" % [label,row[0],row[1],row[2]])
