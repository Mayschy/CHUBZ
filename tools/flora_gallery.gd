extends SceneTree
## v0.0.22 flora: line-up of every Flora kind on a flat lawn, for look checks.
## VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1280x720x24" \
##   godot --path . --audio-driver Dummy --resolution 1280x720 --script res://tools/flora_gallery.gd -- --shot=trees

var out := ProjectSettings.globalize_path("res://builds/v22_flora/")


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	run.call_deferred()


func run() -> void:
	var shots := ["trees"]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shots = arg.get_slice("=",1).split(",")
	for shot in shots:
		await take(shot)
	quit()


func take(shot: String) -> void:
	if current_scene:
		current_scene.queue_free()
		await process_frame
	var holder := GDScript.new()
	holder.source_code = "extends Node3D\n"
	holder.reload()
	var scene := Node3D.new()
	scene.set_script(holder)
	root.add_child(scene)
	current_scene = scene
	SetDressing.sky(scene,false)
	var base := Vector3(3000,0,0)
	var lawn := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400,400)
	lawn.mesh = plane
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color("#6d824d") if shot != "desert" else Color("#d8b27a")
	if shot == "snow":
		paint.albedo_color = Color("#e8eef3")
	paint.roughness = .95
	lawn.material_override = paint
	lawn.position = base
	scene.add_child(lawn)
	var rows := {
		"trees": ["spruce","fir","broadleaf","birch","dead","pine","spruce_snow"],
		"low": ["bush","bush_berry","hummock","rock","moss"],
		"desert": ["cactus","cactus_barrel","tumbleweed","hoodoo","rock"],
		"snow": ["spruce_snow","drift","ice","rock_snow"],
	}
	var kinds: Array = rows.get(shot,rows.trees)
	if shot == "meadow":
		# Grass patches at the in-game density (one per ~7 m2), flower spots.
		kinds = ["bush","rock","hummock"]
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for kind in ["grass","flowers"]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = Flora.mesh(kind)
			var list := []
			for i in (900 if kind == "grass" else 900):
				var p := Vector3(rng.randf_range(-40,40),0,rng.randf_range(-50,14))
				var bloom := sin(p.x*.08)*cos(p.z*.07) > .35
				if (kind == "flowers") != (bloom and rng.randf() < .5):
					continue
				var k := rng.randf_range(.8,1.25)
				list.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(k,k*rng.randf_range(.8,1.3),k)),base+p))
			mm.instance_count = list.size()
			for i in list.size():
				mm.set_instance_transform(i,list[i])
				mm.set_instance_color(i,Color.WHITE*rng.randf_range(.93,1.07))
			var node := MultiMeshInstance3D.new()
			node.multimesh = mm
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			scene.add_child(node)
	var step := {"trees": 4.2, "low": 2.4, "meadow": 3.0, "desert": 3.2, "snow": 3.6}.get(shot,4.0) as float
	for i in kinds.size():
		var node := MeshInstance3D.new()
		node.mesh = Flora.mesh(kinds[i])
		node.position = base+Vector3((i-(kinds.size()-1)*.5)*step,0,0)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		scene.add_child(node)
	var cam := Camera3D.new()
	scene.add_child(cam)
	var span := kinds.size()*step
	var eye := {"trees": Vector3(0,4.2,span*.62), "low": Vector3(0,3.4,span*.62), "meadow": Vector3(0,1.7,9.0), "desert": Vector3(0,2.6,span*.6), "snow": Vector3(0,2.6,span*.62)}.get(shot,Vector3(0,3,span*.6)) as Vector3
	cam.position = base+eye
	cam.look_at(base+Vector3(0,eye.y*.45,0))
	cam.fov = 50
	cam.current = true
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+"gallery_"+shot+".png")
	print("shot ",shot)
