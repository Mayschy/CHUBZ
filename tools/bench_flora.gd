extends SceneTree
## v0.0.22 flora: time of one scatter build (worker-thread job) and instance
## counts per kind. Run before and after a vegetation change.
## godot --headless --path . --script res://tools/bench_flora.gd [-- --biome=snow]

const FloraProbe = preload("res://tools/flora_probe.gd")
const View = preload("res://scripts/flight/terrain_view.gd")


func _init() -> void:
	var spots: Array = FloraProbe.SPOTS.duplicate()
	# Open country beyond the locked zone (new biome sets apply there).
	spots.append({"name": "open_60km", "dir": FloraProbe._at(60000.0, 120.0), "cell": Vector2i(0, 0)})
	spots.append({"name": "open_90km", "dir": FloraProbe._at(90000.0, 330.0), "cell": Vector2i(0, 0)})
	var forced := -1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--biome="):
			forced = ["temperate", "snow", "desert", "alpine"].find(arg.get_slice("=", 1))
	var total_ms := 0.0
	var view := View.new()
	if forced >= 0 and "force_biome" in view.flora:
		view.flora.force_biome = forced
	for spot in spots:
		var a := FloraProbe.anchor(spot)
		var f := View.World.tangent(a)
		view.flora.scatter(a, f, spot.cell)   # warm up noise and caches
		var t0 := Time.get_ticks_usec()
		var reps := 3
		var out: Dictionary
		for i in reps:
			out = view.flora.scatter(a, f, spot.cell)
		var ms := (Time.get_ticks_usec()-t0)/1000.0/reps
		total_ms += ms
		var counts := {}
		var n := 0
		for kind in out.buffers:
			var c: int = out.buffers[kind].size()/16
			if c > 0:
				counts[kind] = c
			n += c
		print("%-10s %7.1f ms  %5d instances  %s" % [spot.name, ms, n, counts])
	print("mean scatter build %.1f ms" % (total_ms/spots.size()))
	if view.flora.has_method("grass"):
		var spot: Dictionary = spots[-1]
		var a := FloraProbe.anchor(spot)
		var f := View.World.tangent(a)
		var t0 := Time.get_ticks_usec()
		var g: Dictionary
		for i in 3:
			g = view.flora.grass(a,f,Vector2i(i*7,-i*5),1.0)
		print("grass window %.1f ms  %d patches  %d flower spots" % [(Time.get_ticks_usec()-t0)/3000.0,g.buffers.grass.size()/16,g.buffers.flowers.size()/20])
	view.free()
	quit()
