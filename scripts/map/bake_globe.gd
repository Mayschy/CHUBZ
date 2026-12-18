extends SceneTree
## Regenerates the shipped map sheets after a terrain change:
##   godot --headless --path . --script res://scripts/map/bake_globe.gd
## Writes res://assets/map/chubterra_{globe,poles}_<terrain key>.webp, then run an
## editor import (lossy, mipmaps: copy the params of the previous .import files).

const GlobeBake = preload("res://scripts/fx/globe_bake.gd")

func _init() -> void:
	var failed := false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/map"))
	for id in ["globe","poles"]:
		var start := Time.get_ticks_msec()
		var image: Image = GlobeBake.bake_image(id)
		var path: String = GlobeBake.shipped_path(id)
		var err := image.save_webp(ProjectSettings.globalize_path(path),true,.88)
		print("Map %s %dx%d baked in %d ms -> %s (%s)" % [id,image.get_width(),image.get_height(),Time.get_ticks_msec()-start,path,error_string(err)])
		failed = failed or err!=OK
	quit(int(failed))
