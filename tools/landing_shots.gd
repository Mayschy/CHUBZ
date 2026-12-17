extends SceneTree
var f
## Gallery for v0.0.11. Needs a rendering driver (not --headless):
## godot --path . --script res://tools/landing_shots.gd
var out := ProjectSettings.globalize_path("res://docs/renders/v011/")

func _init():
	DirAccess.make_dir_recursive_absolute(out)
	if "--splash" in OS.get_cmdline_user_args():
		splash_run.call_deferred()
	else:
		run.call_deferred()

func ticks(n):
	for i in n: await physics_frame

func shot(name):
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+name+".png")
	print("shot ",name)

func find_spot(lo: float, hi: float, from_km: float) -> Vector3:
	var t := Terrain.main()
	for k in 4000:
		var a := (from_km*1000.0+k*37.0)/Terrain.RADIUS
		var b := k*.61
		var d := Vector3(sin(a)*cos(b),cos(a),sin(a)*sin(b))*Terrain.RADIUS
		var e := t.elevation_v(d)
		if e>lo and e<hi:
			var east := d.cross(Vector3.UP).normalized()*6
			var north := d.cross(east).normalized()*6
			var slope := absf(t.elevation_v(d+east)-e)+absf(t.elevation_v(d+north)-e)
			if lo<0 or slope<.2: return d
	return Vector3.ZERO

func place(planet: Vector3, above: float):
	var b: RocketBody = f.rocket
	var up := planet.normalized()
	var e := Terrain.main().elevation_v(planet)
	var p := up*(Terrain.RADIUS+e+above)
	var local := p-Vector3(f.world.origin)-Vector3.UP*Terrain.RADIUS
	b.basis = Basis(Quaternion(Vector3.UP,up))
	b.position = local
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	b.reset_physics_interpolation()

func run():
	var workshop = root.get_node("Workshop")
	for y in [1.18,2.22]:
		workshop.layout.append(workshop.item("ladder",Vector3(.765,y,0)))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	workshop.layout.pop_back()
	workshop.layout.pop_back()
	f = current_scene
	await ticks(30)
	await shot("01_pad")
	var hill := find_spot(380,700,9)
	f._ignite()
	f.throttle_command = 0
	f.rocket.throttle = 0
	for row in f.rocket.stack.entries: row.active = false
	place(hill,180)
	f.rocket.freeze = true
	await ticks(10)
	f.relief.settle(f.camera.global_position)
	await ticks(5)
	f.zoom = 3
	await ticks(40)
	await shot("02_hills_air")
	f.zoom = 1
	place(hill,.6)
	f.rocket.freeze = false
	f.rocket.linear_velocity = -f.rocket.up()*1.0
	for i in 400:
		await physics_frame
		if f.boarding.can_exit(): break
	print("landed finished=",f.finished," ok=",f.success," agl=",f.ground.agl(f.rocket.position)," exit=",f.boarding.exit_state())
	await ticks(20)
	await shot("03_landed")
	f.boarding.disembark()
	await ticks(30)
	var pip = f.boarding.player
	pip.look_x = .35
	pip.head.rotation.x = pip.look_x
	await ticks(10)
	await shot("04_outside")
	f.boarding.place_player()
	pip.forced_move = Vector2(0,-1)
	for i in 900:
		await physics_frame
		if f.boarding.near_hatch(): break
	pip.forced_move = Vector2.ZERO
	print("near hatch ",f.boarding.near_hatch(), " climbing ",pip.climbing)
	await ticks(10)
	await shot("05_hatch")
	f.boarding.board()
	f.mission.toggle()
	await ticks(5)
	await shot("06_menu")
	f.mission.toggle()
	var lake := find_spot(-60,Terrain.SEA-15,6)
	print("lake ",lake, " e=",Terrain.main().elevation_v(lake))
	place(lake,0)
	var up: Vector3 = f.rocket.up()
	f.rocket.position += up*(Terrain.SEA+12)
	f.rocket.linear_velocity = -up*9
	await ticks(5)
	f.relief.settle(f.camera.global_position)
	for i in 300:
		await physics_frame
		if f.splashes.size()>0: break
	await ticks(18)
	await shot("07_lake_entry")
	await ticks(240)
	print("floating wet=",f.rocket.wet," alt=",f.rocket.altitude()," broken=",f.rocket.broken," exit=",f.boarding.exit_state())
	await shot("08_float")
	await splash_run()


func splash_run():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	await ticks(10)
	f._ignite()
	f.throttle_command = 0
	f.rocket.throttle = 0
	for row in f.rocket.stack.entries: row.active = false
	var lake := find_spot(-60,Terrain.SEA-15,6)
	place(lake,0)
	var up: Vector3 = f.rocket.up()
	f.rocket.position += up*(Terrain.SEA-Terrain.main().elevation_v(lake)+5)
	f.rocket.freeze = true
	for i in 90:
		await physics_frame
		await process_frame
	f.relief.settle(f.camera.global_position)
	await ticks(10)
	f.rocket.freeze = false
	f.rocket.linear_velocity = -up*3
	for i in 300:
		await physics_frame
		if f.splashes.size()>0: break
	await ticks(10)
	await shot("09_splash_a")
	await ticks(150)
	await shot("10_splash_b")
	quit()
