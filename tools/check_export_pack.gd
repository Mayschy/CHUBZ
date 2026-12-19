extends SceneTree
## Run against an exported pack (tools/export_check.sh):
##   godot --headless --main-pack CHUBZ.pck --script /abs/tools/check_export_pack.gd -- --refs refs.txt
## Loads every resource in the pack (scenes are instantiated and freed) and checks
## that every literal res:// path the sources mention resolves inside the pack.
## Catches files referenced only by strings, missing ext_resources and broken uids.

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func fail(text: String) -> void:
	push_error(text)
	print("FAIL ", text)
	failures += 1


func walk(dir: String, out: Array) -> void:
	var access := DirAccess.open(dir)
	if not access:
		fail("Cannot list %s" % dir)
		return
	for sub in access.get_directories():
		if not sub.begins_with("."):
			walk(dir.path_join(sub), out)
	for file in access.get_files():
		# Packs list imported and converted files by their .import / .remap stubs.
		file = file.trim_suffix(".remap").trim_suffix(".import")
		if file.get_extension() in ["tscn", "scn", "tres", "res", "glb", "png", "webp", "gdshader", "gd", "ico", "json"]:
			var path := dir.path_join(file)
			if not path in out:
				out.append(path)


func run() -> void:
	var files := []
	walk("res://", files)
	var scenes := 0
	for path: String in files:
		if path.get_extension() in ["json", "ico"]:
			if not FileAccess.file_exists(path):
				fail("Raw file missing: %s" % path)
			continue
		var resource := ResourceLoader.load(path)
		if resource == null:
			fail("Does not load: %s" % path)
			continue
		if resource is PackedScene:
			if not resource.can_instantiate():
				fail("Cannot instantiate: %s" % path)
				continue
			var node: Node = resource.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
			if node == null:
				fail("Instantiate returned null: %s" % path)
			else:
				scenes += 1
				node.free()
		elif resource is Shader and resource.code.strip_edges() == "":
			fail("Empty shader: %s" % path)
	print("Pack resources loaded: %d (scenes instantiated: %d)" % [files.size(), scenes])
	var args := OS.get_cmdline_user_args()
	var i := args.find("--refs")
	var refs := 0
	if i >= 0 and i + 1 < args.size():
		var text := FileAccess.get_file_as_string(args[i + 1])
		for line in text.split("\n", false):
			var path := line.strip_edges()
			if path == "" or path.contains("%"):
				continue
			refs += 1
			if path.ends_with("/"):
				if not DirAccess.dir_exists_absolute(path):
					fail("Referenced folder missing: %s" % path)
			elif not ResourceLoader.exists(path) and not FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path):
				fail("Referenced path missing: %s" % path)
	print("Source res:// references checked: %d" % refs)
	print("CHUBZ PACK ", "FAIL" if failures else "PASS")
	quit(1 if failures else 0)
