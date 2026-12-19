extends SceneTree
## v0.0.22: the ground within Terrain.LOCK (30 km) of the launch pad and of
## every station must not change: Hopper landings are calibrated there.
## 3000 random points (tools/terrain_baseline.json, taken before v0.0.22).
## Elevation must match to 1 cm and the biome must stay TEMPERATE.

func _init() -> void:
	var rows = JSON.parse_string(FileAccess.get_file_as_string("res://tools/terrain_baseline.json"))
	var t := Terrain.main()
	var worst := 0.0
	var bad := 0
	var biomes := 0
	for r in rows:
		var e := t.elevation(r[0],r[1],r[2])
		var d := absf(e-float(r[3]))
		worst = maxf(worst,d)
		if d > .01:
			bad += 1
		if t.biome(r[0],r[1],r[2]) != Terrain.Biome.TEMPERATE:
			biomes += 1
	print(("PASS" if bad == 0 else "FAIL") + " locked ground unchanged: %d points, worst %.4f m, %d off" % [rows.size(), worst, bad])
	print(("PASS" if biomes == 0 else "FAIL") + " locked ground stays temperate (%d other)" % biomes)
	print("Failures: %d" % (int(bad > 0) + int(biomes > 0)))
	quit(1 if bad > 0 or biomes > 0 else 0)
