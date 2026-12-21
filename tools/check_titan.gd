extends SceneTree
## Run with --headless --fixed-fps 60, or with a renderer and -- --shots.
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ",label)
	failures += int(not ok)

func shot(title: String):
	if "--shots" not in OS.get_cmdline_user_args(): return
	for i in 12: await process_frame
	await RenderingServer.frame_post_draw
	var folder := "res://docs/renders/v023/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	check(root.get_texture().get_image().save_png(folder+title+".png")==OK,title)

func run():
	var w := root.get_node("Workshop")
	w.layout = []
	var y := 0.0
	for id in ["quad","titan","titan_ring","taper","lounge","collar","capsule"]:
		var part: RocketPart = w.CATALOG[id]
		w.layout.append(w.item(id, Vector3.UP*(y+part.height*.5)))
		y += part.height
	check(w.valid(),"Three socket sizes form a connected rocket")
	check(w.CATALOG.titan_ring.action()=="Split" and w.groups(w.layout,[w.layout[2].uid]).size()==2,"D-3 separates the stack")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 8: await physics_frame
	var seats: Array = f.boarding.hatches()
	check(seats.size()==3 and seats[1].uid!=seats[2].uid and seats[1].index==seats[2].index,"Two separate seats on the same module")
	check(f.exhaust.companions.size()==3 and f.exhaust._bell!=null,"Four jets and gimbal")
	if "--shots" in OS.get_cmdline_user_args():
		for node in f.get_children():
			if node is CanvasLayer: node.hide()
		f.station.ui.hide()
	for i in [1,2]:
		f.boarding.taken = {seats[3-i].uid:42}
		f.boarding.enter_seat(seats[i].uid,"passenger")
		var v = f.cockpit
		if not v.active: v.enable()
		v.look_at_angles(0,-.165)
		check(v.active and v.kind=="lounge" and v.opposite.visible and v.camera.is_position_in_frustum(v.opposite.global_position),"Facing occupied seat %d" % (3-i))
		if i==1:
			await shot("vista")
			v.look_at_angles(.81,-.04)
			await shot("portholes")
		f.boarding.taken.clear()
		await process_frame
		await process_frame
		check(not v.opposite.visible,"No phantom occupant")
	f.cockpit.disable()
	f.launched=true
	f.rocket.position=Vector3.ZERO
	f.rocket.linear_velocity=Vector3.ZERO
	f.rocket.angular_velocity=Vector3.ZERO
	f.rocket.on_ground=false
	check(not f.can_return_home(),"Airborne over home")
	f.rocket.on_ground=true
	check(not f.can_return_home(),"Wait for stable ground contact")
	f.home_rest=1.
	f.rocket.linear_velocity=Vector3.RIGHT
	check(not f.can_return_home(),"Still moving")
	f.rocket.linear_velocity=Vector3.ZERO
	f.rocket.delivered_thrust=3.
	check(not f.can_return_home(),"Engine running")
	f.rocket.delivered_thrust=0.
	f.rocket.rotation.z=1.
	check(not f.can_return_home(),"Tipped rocket")
	f.rocket.rotation=Vector3.ZERO
	for metres in [1400,1401,0]:
		f.world.origin=Vector3i(metres,0,0)
		f.flight_hud.refresh(f.telemetry,.016)
		check(f.can_return_home()==(metres<=1400) and f.flight_hud.home_prompt.visible==(metres<=1400),"Home range at %d m" % metres)
		if metres>1400:
			root.get_node("Navigation").leave("res://scenes/hall.tscn")
			check(current_scene==f and not paused,"Out-of-range navigation blocked")
	print("Failures: ",failures)
	quit(int(failures>0))
