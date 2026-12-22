extends SceneTree
## The crew camera in several situations: -- <out dir>
const CASES := [["pad","IDLE",{"altitude_asl":80.,"altitude_agl":3.}],["climb","EXCITED",{"altitude_asl":3500.,"altitude_agl":3400.,"thrust":1.}],
	["space","AWE",{"altitude_asl":95000.,"altitude_agl":95000.}],["entry","SCARED",{"altitude_asl":22000.,"altitude_agl":22000.,"flux":80.}]]
func _initialize(): run.call_deferred()
func run():
	var out: String = OS.get_cmdline_user_args()[0]
	var sheet := Image.create_empty(1024,1024,false,Image.FORMAT_RGBA8)
	for i in CASES.size():
		var view = load("res://scenes/pip_cam.tscn").instantiate()
		view.size = Vector2i(512,512)
		view.msaa_3d = Viewport.MSAA_4X
		root.add_child(view)
		var t = load("res://scripts/flight/telemetry.gd").new()
		t.up = root.get_node("Navigation").solar_dir()
		t.basis = Basis()
		t.air_top = 70000.
		t.mass = 1.
		for key in CASES[i][2]: t.set(key,CASES[i][2][key])
		for k in 40: view._window(t,.016)
		view.mood = CASES[i][1]
		for k in 30: view.animate(.016)
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await process_frame
		await RenderingServer.frame_post_draw
		var shot: Image = view.get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(shot,Rect2i(0,0,512,512),Vector2i(i%2,i/2)*512)
		view.queue_free()
	sheet.save_png(out+"/crew_cam.png")
	print("shot crew_cam")
	quit()
