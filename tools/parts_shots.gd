extends SceneTree
## Contact sheet of part models: godot --path . --script tools/parts_shots.gd -- <out.png> <part> ...
const CELL := Vector2i(480,480)
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ids := args.slice(1)
	var view := SubViewport.new()
	view.size = CELL
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	var stage := Node3D.new()
	view.add_child(stage)
	SetDressing.sky(stage,true)
	var cam := Camera3D.new()
	cam.fov = 30
	stage.add_child(cam)
	var columns := mini(4,ids.size())
	var img := Image.create_empty(CELL.x*columns,CELL.y*ceili(ids.size()/float(columns)),false,Image.FORMAT_RGBA8)
	for i in ids.size():
		var model: Node3D = load("res://assets/models/"+ids[i]+".glb").instantiate()
		stage.add_child(model)
		var box := AABB()
		for m in model.find_children("*","MeshInstance3D",true,false):
			var b: AABB = m.global_transform*m.get_aabb()
			box = b if box.size==Vector3.ZERO else box.merge(b)
		var c := box.get_center()
		cam.position = c+Vector3(.55,.32,1).normalized()*box.size.length()*1.75
		cam.look_at(c)
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await process_frame
		await RenderingServer.frame_post_draw
		var shot := view.get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		img.blit_rect(shot,Rect2i(Vector2i.ZERO,CELL),Vector2i(i%columns,i/columns)*CELL)
		model.queue_free()
	img.save_png(args[0])
	print("shot ",args[0])
	quit()
