extends SceneTree

func _init():
	run.call_deferred()

func run():
	var nav = root.get_node("Navigation")
	nav._set_quality(2)
	nav._apply_quality()
	nav.time_index = 1
	print(root.size," High ",RenderingServer.get_video_adapter_name())
	for sample in [["Pad",0,0,0],["Climb",2000,110,0],["Upper",35000,500,450],
			["Orbit",89000,0,1506],["Map",89000,0,1506],["Entry",49000,-185,1400]]:
		var workshop = root.get_node("Workshop")
		workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json"))
		change_scene_to_file(nav.PAD)
		await scene_changed
		var f := current_scene
		if sample[1]>0:
			f._ignite()
			if sample[0]!="Climb":
				f._ignite()
			if sample[1]>40000: f.throttle_command = 0
			if sample[0]=="Entry": f._ignite()
			for scrap in f.detached: scrap.queue_free()
			f.detached.clear()
			var b: RocketBody = f.rocket
			b.position.y = sample[1]
			var velocity := Vector3(sample[3],sample[2],0)
			b.rotation.z = -atan2(velocity.x,velocity.y)+(PI if sample[0]=="Entry" else 0)
			b.linear_velocity = velocity
			if sample[0]=="Entry":
				for part in b.stack.entries:
					part.thermal = b.recovery._material(part.id)
					if part.id=="shield": part.thermal.temperature = 270.0
			f.chart.visible = sample[0]=="Map"
			f.orbit_camera = true
			f.aim = Vector2(.51,.68)
		var frames := []
		var start := Time.get_ticks_usec()
		var prev := start
		while prev-start<12000000:
			await process_frame
			var now := Time.get_ticks_usec()
			if now-start>2000000: frames.append((now-prev)*.001)
			prev = now
		frames.sort()
		var n := frames.size()
		print("%s %.1f FPS P99 %.2f worst %.2f over %d height %.1f heat %.1f broken %s"%[
			sample[0],n*1000/frames.reduce(func(a,b):return a+b),frames[int(n*.99)],frames.back(),
			frames.filter(func(ms): return ms>16.667).size(),f.rocket.altitude(),f.rocket.recovery.heat,f.rocket.broken])
	quit()
