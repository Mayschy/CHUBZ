extends SceneTree
## Render workshop models once to a transparent atlas. Run with the Vulkan renderer.
func _initialize():
	build.call_deferred()

func build():
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1200,900)
	viewport.transparent_bg = false
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_4X
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.5
	camera.position.z = 8.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color("#243445")
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("#dce8f8")
	camera.environment.ambient_light_energy = .52
	viewport.add_child(camera)
	for setting in [[-34,32,1.05,"fff4e1"],[-12,-53,.51,"95d3ff"],[-40,158,1.9,"7eeeff"]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(setting[0],setting[1],0)
		light.light_energy = setting[2]
		light.light_color = Color(setting[3])
		viewport.add_child(light)
	var before := "--before" in OS.get_cmdline_user_args()
	var entries := [["chute_before" if before else "chute",["chute","capsule"],Vector2(29,-35)]]
	if not before:
		entries += [["ladder",["ladder"],Vector2(17,-55)],["leg",["leg"],Vector2(15,-39)],["open",["leg"],Vector2(13,-28)],["engine",["engine","engine_cover","ring"],Vector2(12,-29)],["heavy",["heavy","heavy_cover","wide_ring"],Vector2(13,-35)]]
	for e in entries:
		var frame := Node3D.new()
		viewport.add_child(frame)
		for id in e[1]:
			var model := load("res://assets/models/"+id+".glb").instantiate() as Node3D
			frame.add_child(model)
			if id == "ring": model.position.y = -.61
			if id == "wide_ring": model.position.y = -.88
			if id == "capsule": model.position.y = -.83
			if e[0] == "open": load("res://scripts/parts/landing_leg.gd").pose(model,1.)
		frame.rotation_degrees = Vector3(e[2].x,e[2].y,0)
		var bounds := AABB()
		for mesh in frame.find_children("*","MeshInstance3D",true,false):
			var aabb: AABB = mesh.global_transform*mesh.get_aabb()
			bounds = bounds.merge(aabb) if bounds.has_volume() else aabb
		camera.size = maxf(bounds.size.x*.75,bounds.size.y)*1.15
		frame.position = -bounds.get_center()
		for i in 12: await process_frame
		await RenderingServer.frame_post_draw
		var error := viewport.get_texture().get_image().save_png("res://docs/renders/v009/hardware/"+e[0]+".png")
		if error: quit(error)
		frame.queue_free()
	quit()
