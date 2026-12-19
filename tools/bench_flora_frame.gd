extends SceneTree
## v0.0.22 flora: headless frame time (CPU side) of the launch scene,
## standing at the pad and skimming the land at 30 m (scatter and grass
## rebuilds on the worker, buffer uploads on the main thread).
## godot --headless --path . --script res://tools/bench_flora_frame.gd

var f


func _init() -> void:
	run.call_deferred()


func run() -> void:
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	for i in 60:
		await process_frame
	var pad := await measure(300,Callable())
	print("pad    mean %.2f ms  p95 %.2f ms  max %.2f ms" % pad)
	var b: RocketBody = f.rocket
	b.freeze = true
	var start := Vector3(0,1,0).rotated(Vector3.RIGHT,45000.0/Terrain.RADIUS)
	var builds0: int = f.relief.builds
	var skim := func(i: int) -> void:
		var dir := start.rotated(Vector3.FORWARD,i*3.0/Terrain.RADIUS)
		var e := Terrain.main().elevation_v(dir*Terrain.RADIUS)
		b.position = dir*(Terrain.RADIUS+maxf(e,Terrain.SEA)+30.0)-Vector3(f.world.origin)-Vector3.UP*Terrain.RADIUS
		b.basis = Basis(Quaternion(Vector3.UP,dir))
	skim.call(0)
	for i in 30:
		await process_frame
	var fly := await measure(600,skim)
	print("skim   mean %.2f ms  p95 %.2f ms  max %.2f ms" % fly)
	var counts := {}
	for node in f.relief.get_children():
		if node is MultiMeshInstance3D and node.multimesh.instance_count > 0:
			counts[String(node.name).trim_prefix("Flora_")] = node.multimesh.instance_count
	print("relief builds during skim %d, instances now %s" % [f.relief.builds-builds0,counts])
	quit()


func measure(frames: int, step: Callable) -> Array:
	var times := []
	var last := Time.get_ticks_usec()
	for i in frames:
		if step.is_valid():
			step.call(i)
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now-last)/1000.0)
		last = now
	times.sort()
	var total := 0.0
	for t in times:
		total += t
	return [total/frames,times[int(frames*.95)],times[-1]]
