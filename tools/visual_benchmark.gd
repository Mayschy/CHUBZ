extends SceneTree

func _initialize():
	call_deferred("run")


func run():
	var nav = root.get_node("Navigation")
	print(root.size,RenderingServer.get_video_adapter_name())
	var workshop = root.get_node("Workshop")
	workshop.example()
	for preset in [2,3]:
		nav._set_quality(preset)
		nav._apply_quality()
		for hour in [1,2,3]:
			nav.time_index = hour
			for path in [nav.HANGAR,nav.PAD]:
				change_scene_to_file(path)
				await scene_changed
				if path==nav.PAD:
					current_scene._ignite()
				var start = Time.get_ticks_usec()
				var prev = start
				var frames = []
				while prev-start<12000000:
					await process_frame
					var now = Time.get_ticks_usec()
					var t = (now-start)/1000000.0
					if path==nav.PAD:
						var stage = current_scene.stage
						if (stage==1 and t>2.6) or (stage==2 and t>3.4) or (stage==3 and t>3.9):
							current_scene._ignite()
					if t>2:
						frames.append((now-prev)/1000.0)
					prev = now
				frames.sort()
				var n = frames.size()
				var worst = frames.slice(int(n*.99))
				print("%s %s %s %.1f %.1f %.2f %.2f %.2f %.2f %d %d %d"%[
					nav.PRESETS[preset],nav.TIMES[hour],current_scene.name,rate(frames),rate(worst),
					1000/rate(frames),frames[int(n*.95)],frames[int(n*.99)],frames.back(),
					frames.filter(func(ms):return ms>16.667).size(),RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)/1048576,get_node_count()])
	quit()


func rate(frames):
	return frames.size()*1000.0/frames.reduce(func(a,b):return a+b,0.0)
