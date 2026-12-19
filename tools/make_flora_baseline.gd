extends SceneTree
## v0.0.22 flora: records where vegetation stands inside the locked zone
## (Terrain.locked > 0: 30 km around the pad and every station) and around the
## launch site (scripts/landscape.gd). tools/check_flora.gd compares against it.
## The file was written BEFORE the v22 flora pass from the old primitive
## scatter; regenerate it only if placement is meant to change (it is not).
## godot --headless --path . --script res://tools/make_flora_baseline.gd

const FloraProbe = preload("res://tools/flora_probe.gd")


func _init() -> void:
	var data := {"scatter": [], "landscape": FloraProbe.landscape_rows()}
	for spot in FloraProbe.SPOTS:
		data.scatter.append(FloraProbe.scatter_rows(spot))
	var file := FileAccess.open("res://tools/flora_baseline.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "", false))
	file.close()
	for s in data.scatter:
		print("%s: %d objects %s" % [s.name, s.count, s.hash.substr(0, 12)])
	for k in data.landscape:
		print("landscape %s: %d %s" % [k, data.landscape[k].count, data.landscape[k].hash.substr(0, 12)])
	quit()
