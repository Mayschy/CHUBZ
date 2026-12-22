extends SceneTree
## v0.0.14 crew portraits, spectator banner and outside avatars (headless).

var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1

func frames(count: int):
	for i in count:
		await process_frame

func run():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	await frames(3)
	var hud = f.flight_hud
	var panel = hud.crew_panel
	var me: int = root.get_node("Session").me()
	var main_frame: PanelContainer = panel.main_frame
	check(me==1 and panel.faces.is_empty() and panel.main_label.visible and not panel.main_caption.visible,"Solo: one portrait, NICK CAM caption")
	check(main_frame.offset_left==-352 and main_frame.offset_top==-352 and main_frame.offset_right==-32 and main_frame.offset_bottom==-32 and f.portrait.size==Vector2i(512,512),"Solo portrait frame unchanged")
	var solo_edge: Color = main_frame.get_theme_stylebox("panel").border_color
	hud.set_crew([{"peer": me, "name": "Pilot", "color": Color("#ffb347"), "seat": "pilot", "emotion": 0}])
	check(panel.faces.is_empty() and panel.main_label.visible and main_frame.get_theme_stylebox("panel").border_color==solo_edge,"One entry keeps the Solo look")
	var crew := [
		{"peer": me, "name": "Pilot", "color": Color("#ffb347"), "seat": "pilot", "emotion": 0},
		{"peer": 22, "name": "Rider", "color": Color("#6ad1ff"), "seat": "passenger", "emotion": 0},
		{"peer": 33, "name": "Watcher", "color": Color("#b8f27c"), "seat": "watching", "emotion": 0},
		{"peer": 44, "name": "Fourth", "color": Color.RED, "seat": "outside", "emotion": 0}]
	hud.set_crew(crew)
	await frames(2)
	check(panel.faces.size()==2 and panel.faces.has(22) and panel.faces.has(33) and not panel.faces.has(44),"Three portraits at most")
	var rider: SubViewport = panel.faces[22].view
	var watcher: SubViewport = panel.faces[33].view
	check(rider.size==Vector2i(256,256) and rider.render_target_update_mode==SubViewport.UPDATE_WHEN_VISIBLE and rider.get_child_count()>0,"Extra portraits are 256 px, update when visible")
	check(not panel.main_label.visible and panel.main_caption.visible and panel.main_caption.get_child(0).text=="PILOT" and panel.main_caption.get_child(1).text=="PILOT","Own caption: nick + seat")
	check(panel.faces[22].name.text=="RIDER" and panel.faces[22].seat.text=="PASSENGER" and panel.faces[33].seat.text=="WATCHING","Crew captions")
	check(panel.faces[22].name.get_theme_color("font_color")==Color("#6ad1ff"),"Caption in player colour")
	var rects := [main_frame.get_global_rect(),panel.faces[22].frame.get_global_rect(),panel.faces[33].frame.get_global_rect()]
	var apart: bool = rects[1].end.x<=rects[0].position.x and rects[2].end.x<=rects[1].position.x and rects[1].size.x>200
	check(apart and rects[2].position.x>1070 and rects[1].end.y==rects[0].end.y,"Portraits side by side, clear of the attitude ball")
	check(hud.emote(22,3) and rider.manual=="JOY" and watcher.manual=="" and f.portrait.manual=="","Emote reaches the right portrait")
	await create_timer(1.0).timeout
	check(rider.mood=="JOY" and watcher.mood!="JOY" and f.portrait.mood!="JOY","Emote shows on that face only (%s %s %s)" % [rider.mood,watcher.mood,f.portrait.mood])
	check(hud.emote(me,4) and f.portrait.manual=="ANGRY","Own emote goes to flight.portrait")
	crew[2].emotion = 2
	hud.set_crew(crew)
	check(watcher.manual=="SAD" and panel.faces[33].view==watcher,"Emotion field in set_crew emotes, no rebuild")
	# Telemetry reactions reach every face.
	f.telemetry.broken = true
	for i in 5:
		f.flight_hud.refresh(f.telemetry,1.0/60)
	check(rider.mood=="CRASH" and watcher.mood=="CRASH","Crew faces react to telemetry")
	f.telemetry.broken = false
	hud.set_crew(crew.slice(0,2))
	await frames(2)
	check(panel.faces.size()==1 and not is_instance_valid(watcher) or watcher.is_queued_for_deletion(),"Leaving player's portrait freed")
	hud.set_crew([crew[0]])
	await frames(2)
	check(panel.faces.is_empty() and panel.main_label.visible and not panel.main_caption.visible and main_frame.get_theme_stylebox("panel").border_color==solo_edge,"Back to Solo look")
	check(not hud.banner.visible,"Banner hidden by default")
	hud.spectator(true,"")
	check(hud.banner.visible and hud.banner_text.text==hud.SPECTATOR_TEXT,"Spectator banner on")
	hud.spectator(true,"Watching Bob fly")
	check(hud.banner_text.text=="Watching Bob fly","Spectator banner text")
	hud.spectator(false,"")
	check(not hud.banner.visible,"Spectator banner off")

	# ---- outside avatars
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var avatars = load("res://scripts/net/flight_avatars.gd").new()
	avatars.flight = f
	f.add_child(avatars)
	var world = f.world
	var base := Vector3(6,0,3)
	var speed := 2.0
	avatars.update(22,world.planet(base),.4,.1,3,true)
	await frames(1)
	var chubz: CharacterBody3D = avatars.body(22)
	check(chubz!=null and chubz.puppet and not chubz.active and chubz.collision_layer==0 and is_equal_approx(chubz.scale.x,.5),"Puppet Chubz, half size")
	check(root.get_viewport().get_camera_3d()==cam and not chubz.camera.current,"Local camera stays current")
	var layered := true
	for mesh in chubz.suit.find_children("*","MeshInstance3D",true,false):
		layered = layered and mesh.layers==1
	check(layered,"All suit meshes on layer 1")
	var tag: Label3D = chubz.get_child(chubz.get_child_count()-1)
	check(tag is Label3D and tag.billboard==BaseMaterial3D.BILLBOARD_ENABLED,"Name tag above the head")
	# Feed a walk along +x at 2 m/s for 1.2 s, then bump the floating origin mid-walk.
	var shifted := false
	var worst := 0.0
	var backwards := false
	var prev := INF
	var lag_error := 0.0
	var start: float = avatars.now()
	# Loading the puppet and its suit can take longer than the jitter buffer.
	var t0 := start
	var next_sample := start
	# Only the origin moves here: the rocket would land 3.6 km away and build its ground patch on the spot.
	f.set_physics_process(false)
	while avatars.now()-start<1.2:
		var t: float = avatars.now()-t0
		# Match FlightNet's 20 Hz. In --fixed-fps headless mode hundreds of
		# frames can otherwise evict the entire 100 ms interpolation window.
		if avatars.now() >= next_sample:
			avatars.update(22,world.planet(base+Vector3(speed*t,0,0)-Vector3(world.origin)),.4,.1,3,true)
			next_sample += .05
		if not shifted and avatars.now()-start>.6:
			world.origin += Vector3i(3000,0,-2000)
			shifted = true
		await process_frame
		var x: float = chubz.global_position.x+float(world.origin.x)
		if prev!=INF:
			worst = maxf(worst,absf(x-prev))
			backwards = backwards or x<prev-.0001
		prev = x
		if avatars.now()-start>.3:
			var expected: float = base.x+speed*(avatars.now()-t0-avatars.DELAY)
			lag_error = maxf(lag_error,absf(x-expected))
	f.set_physics_process(true)
	check(shifted and not backwards and worst<.25,"Puppet moves smoothly across an origin shift (max step %.3f m)" % worst)
	check(lag_error<.25,"Shown ~100 ms behind (max error %.3f m)" % lag_error)
	check(chubz.get_parent().global_basis.y.dot(world.up(chubz.global_position))>.9999,"Upright on the pad")
	check(chubz.velocity.length()>1.0 and chubz.emotion==3,"Walk animation and emote driven")
	# Far away on the planet: upright along local up, yaw survives the round trip.
	var far := PackedFloat64Array([2200.0,world.radius*.9,world.radius*.43])
	avatars.update(22,far,0.0,0.0,0,false)
	await frames(1)
	check(not avatars.avatars[22].frame.visible,"outside=false hides")
	avatars.update(22,far,1.1,-.2,0,true)
	await frames(2)
	var pose: Array = avatars.pose_of(world,chubz)
	var up: Vector3 = world.up(chubz.global_position)
	check(chubz.get_parent().visible and chubz.global_basis.y.normalized().dot(up)>.999,"Upright along planet up far from the pad")
	check(absf(angle_difference(pose[1],1.1))<.001 and absf(pose[2]+.2)<.001,"pose_of round trip (yaw %.3f)" % pose[1])
	var back: PackedFloat64Array = pose[0]
	check(absf(back[0]-far[0])+absf(back[1]-far[1])+absf(back[2]-far[2])<.05,"Planet position round trip")
	avatars.remove(22)
	await frames(1)
	check(avatars.body(22)==null and avatars.get_child_count()==0,"remove frees the avatar")
	print("CREW CHECKS ", "OK" if failures==0 else "FAILED %d" % failures)
	quit(failures)
