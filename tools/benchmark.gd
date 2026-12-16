extends SceneTree

func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	print("Viewport ",root.size," GPU ",RenderingServer.get_video_adapter_name())
	var workshop := root.get_node("Workshop")
	workshop.example()
	change_scene_to_file("res://scenes/hangar.tscn")
	await scene_changed
	await sample("Workshop",0)
	for cap in [30,60,120,0]:
		Engine.max_fps = cap
		change_scene_to_file("res://scenes/launch.tscn")
		await scene_changed
		current_scene._ignite()
		await sample("Flight",cap)
	quit()


func sample(label: String,cap: int) -> void:
	var start := Time.get_ticks_usec()
	var prev := start
	var frames := []
	while prev-start<14000000:
		await process_frame
		var now := Time.get_ticks_usec()
		var t := (now-start)/1000000.0
		if label=="Flight":
			var flight := current_scene
			if (t>2.6 and flight.stage==1) or (t>3.4 and flight.stage==2) or (t>3.8 and flight.stage==3):
				flight._ignite()
		if t>2:
			frames.append((now-prev)/1000.0)
		prev = now
	frames.sort()
	var count := frames.size()
	print(label," cap ",cap," N ",count," fps ",1000.0*count/frames.reduce(func(a,b):return a+b),
		" p50 ",frames[count/2]," p95 ",frames[int(count*.95)]," p99 ",frames[int(count*.99)],
		" worst ",frames.back()," over20 ",frames.filter(func(ms):return ms>20).size())
