extends SceneTree
var failures:=0
func _initialize():
	run.call_deferred()

func check(ok:bool,line:String):
	print("PASS " if ok else "FAIL ",line)
	failures+=int(not ok)

func key(code:Key, down:=true):
	var e:=InputEventKey.new()
	e.physical_keycode=code
	e.keycode=code
	e.pressed=down
	root.push_input(e)

func run():
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var h=current_scene
	h.tests=true
	var s=h.social
	await process_frame
	check(s.props.size()==9,"Nine tools")
	for i in 12:
		key(KEY_B)
		var mouse:=InputEventMouseMotion.new()
		mouse.relative=Vector2.from_angle(-PI/2+i*TAU/12)*180.
		root.push_input(mouse)
		check(s.hover==i,"Wheel sector "+str(i))
		key(KEY_B,false)
		if i<9 or i==11: check(h.player.action==s.Kit.move_id(i),"Gesture "+str(i))
		for j in 23: await process_frame
	for j in 60: await process_frame
	check(h.player.action==s.Kit.DANCE and h.player.buddy_cam==1. and h.player.camera.cull_mask==0xFFFFF,"Dance goes on, seen from the front")
	check(h.player.camera.global_position.distance_to(h.player.global_position)>1.2,"Dance camera pulled back")
	h.player.forced_move=Vector2(0,-1)
	for j in 40: await process_frame
	h.player.forced_move=Vector2.ZERO
	for j in 40: await process_frame
	check(h.player.action==0 and h.player.camera.position.length()<.05 and h.player.camera.cull_mask!=0xFFFFF,"A step ends the dance and restores the eyes")
	h.player.position=s.TABLE+Vector3(-1,0,1)
	key(KEY_6)
	key(KEY_Y)
	await process_frame
	check(s.held(1)==4 and s.state.crew[1].slot==5,"Scope to slot 6")
	key(KEY_Z)
	for j in 3: await process_frame
	check(h.player.camera.fov<20,"Spyglass")
	key(KEY_1)
	for j in 2: await process_frame
	check(h.player.camera.fov>60,"Normal FOV restored")
	h.player.position=s.TABLE+Vector3(1,0,1)
	key(KEY_Y)
	key(KEY_Z)
	await process_frame
	check(s.held(1)==5 and s.state.crew[1].slot==4,"Horn to slot 5")
	key(KEY_Y)
	check(s.held(1)==0 and s.props[3].visible,"Return to table")
	key(KEY_2)
	await process_frame
	await process_frame
	check(h.player.equipped==1,"Wrench")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f=current_scene
	for j in 5: await process_frame
	check(f.social.held(1)==1 and f.portrait.gear==1,"Loadout follows pilot")
	check(f.can_return_home(),"Preflight pad")
	f.rocket.position.y=25
	check(not f.can_return_home(),"Airborne while frozen")
	f.rocket.position.y=.02
	for i in 11:
		f.social.request("move",i+1)
		if i<9: check(f.portrait.action==i+1,"Seated action "+str(i))
		else: check(f.portrait.action!=i+1,"No partner or standing")
		for j in 25: await process_frame
	f.social.request("move",f.social.Kit.DANCE)
	for j in 200: await process_frame
	check(f.portrait.action==f.social.Kit.DANCE,"Pilot dances in the seat")
	print("Failures: ",failures)
	quit(int(failures>0))
