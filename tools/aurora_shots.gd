extends SceneTree
## The E-40 plume at three heights. Needs a renderer:
##   godot --path . --audio-driver Dummy --resolution 960x540 --script res://tools/aurora_shots.gd -- OUT_DIR [prefix] [only,names]
var out := "user://"
var prefix := ""
var only := ""
var cam := Camera3D.new()
var f
var r


func _initialize():
	run.call_deferred()


func shot(name: String, from: Vector3, at: Vector3, fov := 50.0) -> void:
	cam.fov = fov
	cam.look_at_from_position(r.to_global(from),r.to_global(at),r.global_basis.y)
	cam.make_current()
	RenderingServer.render_loop_enabled = true
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(prefix+name+".png"))
	RenderingServer.render_loop_enabled = false
	print("shot %s  altitude %.1f  plume to ground %.1f" % [name,r.altitude(),r.engines.values()[0].clearance])


func burn(throttle: float, seconds: float) -> void:
	var push: float = throttle*RocketForces.aurora_limit(r.altitude())
	for row in r.stack.entries: row.power = push if row.id=="aurora" else 0.0
	for i in r.engines:
		for tick in maxi(1,roundi(seconds*60)): r.engines[i].drive(push,1./60. if seconds>0 else 0.)


func run():
	RenderingServer.render_loop_enabled = false
	var args := OS.get_cmdline_user_args()
	if args.size()>0: out = args[0]
	if args.size()>1: prefix = args[1]
	if args.size()>2: only = args[2]
	var w = root.get_node("Workshop")
	# The upper stage of the Express, standing on its Aurora.
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	data.parts = data.parts.filter(func(p): return p[2]>8.4)
	for p in data.parts:
		p[2] -= 8.12
		p[7] = 0
	data.stages = 1
	if not w.decode(JSON.stringify(data)): print("no craft"); quit(1); return
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	for i in 8: await physics_frame
	r = f.rocket
	f.launched = true
	r.freeze = true
	r.set_process(false)
	root.add_child(cam)
	cam.far = 300000
	for layer in root.find_children("*","CanvasLayer",true,false): layer.hide()
	var side := Vector3(8.5,-1.2,8.5)
	var aim := Vector3(0,-2.6,0)
	for level in [["pad",0.],["30km",30000.],["vac",120000.]]:
		if only and not Array(only.split(",")).any(func(o): return o.begins_with(level[0])): continue
		if level[1]>0: r.position += r.up()*(level[1]-r.altitude())
		r.reset_physics_interpolation()
		f.set_physics_process(true)
		for i in 4: await physics_frame
		f.set_physics_process(false)
		if level[1]==0:
			# The pad clamps would pull it back down.
			paused = true
			r.position.y += 7.0
			r.reset_physics_interpolation()
		burn(1.,2.)
		if level[1]==0: side.y = -3.6
		else: side.y = -1.2
		await shot(level[0]+"_100",side,aim)
		if level[0]!="30km": await shot(level[0]+"_100_below",Vector3(3.6,-4.4,3.2),Vector3(0,-.6,0),60.)
		burn(.3,2.)
		await shot(level[0]+"_30",side,aim)
		if level[1]==0:
			r.position.y -= 5.2
			r.reset_physics_interpolation()
			burn(1.,.2)
			await shot("pad_100_low",Vector3(8.5,2,8.5),Vector3(0,-1,0))
			r.position.y += 5.2
			r.reset_physics_interpolation()
		burn(0.,1.)
		if level[0]!="30km":
			for step in [["spool",.3],["flash1",.15],["flash2",.1],["flash3",.15]]:
				burn(1.,step[1])
				await shot(level[0]+"_"+step[0],side*.9,aim)
				if step[0]=="spool": await shot(level[0]+"_spool_below",Vector3(2.4,-3.4,2.2),Vector3(0,-.4,0),60.)
			burn(0.,1.)
		paused = false
	quit()
