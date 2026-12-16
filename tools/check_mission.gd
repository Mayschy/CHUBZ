extends SceneTree

func _init():
	run.call_deferred()

var captured := {}
var capture := "--gallery" in OS.get_cmdline_user_args()

func shot(id: String):
	if not capture or captured.has(id): return
	captured[id] = true
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.resize(1280,720,Image.INTERPOLATE_LANCZOS)
	image.save_png("res://docs/renders/v006/"+id+".png")

func run():
	var nav = root.get_node("Navigation")
	nav._set_quality(2)
	nav._apply_quality()
	nav.time_index = 1
	var workshop = root.get_node("Workshop")
	if not workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json")) or not workshop.valid():
		print("Invalid orbiter")
		quit(1)
		return
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f := current_scene
	if capture:
		for i in 30: await process_frame
		await shot("pad")
		f.orbit_camera = true
		f.aim = Vector2(-.9,.45)
		for i in 10: await process_frame
		await shot("camera")
		f.aim = Vector2(.51,.21)
	f.pilot.toggle(f)
	var last := ""
	var stable := false
	var since := 0
	var max_heat := 0.0
	for i in 120000:
		await physics_frame
		var b: RocketBody = f.rocket
		if capture:
			if f.duration>70 and f.duration<290 and not captured.has(RocketForces.layer(b.altitude()).replace(" ","-")):
				shot(RocketForces.layer(b.altitude()).replace(" ","-"))
			if f.duration>140 and f.duration<145: shot("pitch")
			if f.duration>235 and f.duration<245: f.aim = Vector2(.64,.94)
			if f.duration>255 and f.duration<260: shot("planet")
			if last=="Orbit":
				if since>80: shot("orbit")
				if since>200:
					f.chart.angles = Vector2(.31,.27)
					f.chart.show()
				if since>260: shot("map")
				if since>450:
					f.chart.hide()
					if "--map-only" in OS.get_cmdline_user_args():
						quit()
						return
			if last=="Retro":
				f.aim = Vector2(.7,.48)
				f.zoom = .74
			if b.altitude()<6000 and f.duration>600: f.zoom = 1
			if last=="Entry" and b.recovery.heat>270: shot("entry")
			if b.recovery.inflation>=1 and b.altitude()<300: shot("chute")
		max_heat = maxf(max_heat,b.recovery.heat)
		if i%1800==0 or last!=f.pilot.mode or f.finished or b.broken:
			last = f.pilot.mode
			print("%.1f %s h %.1f v %.1f vr %.1f f %.1f pitch %.1f T %.1f Ap %s Pe %s"%[f.duration,last,b.altitude(),b.linear_velocity.length(),b.linear_velocity.dot(b.up()),b.fuel,rad_to_deg(asin(clampf(b.basis.y.dot(b.up()),-1,1))),b.recovery.heat,f.hud.orbit.get("Ap",""),f.hud.orbit.get("Pe","")])
		if last=="Orbit":
			since += 1
			if since>600:
				stable = f.hud.orbit.pe>b.world.top
				f.pilot.toggle(f)
		if f.finished or b.broken: break
	if capture:
		for i in 5: await process_frame
		await shot("landing")
	print("stable ",stable," touchdown ",f.rocket.touchdown," success ",f.success," peak heat ",max_heat)
	quit(int(not (stable and f.success)))
