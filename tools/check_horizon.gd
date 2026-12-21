extends SceneTree
var failures:=0
func _initialize():
	run.call_deferred()

func check(ok:bool,what:String):
	print("PASS " if ok else "FAIL ",what)
	failures+=int(not ok)

func run():
	var w=root.get_node("Workshop")
	check(w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json")) and w.valid() and Cargo.loaded(w.layout)==0,"Connected, empty Express")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f=current_scene
	var b=f.rocket
	var cabin=f.cabin
	f.boarding.enter_seat(8,"passenger")
	for j in 4: await physics_frame
	cabin.change(1,true)
	check(not cabin.walking(),"Cannot unstrap on pad")
	f.world.origin=Vector3i(0,69999,0)
	cabin.change(1,true)
	check(not cabin.walking(),"Under 70 km")
	f.world.origin=Vector3i(0,71000,0)
	f.launched=true
	f.warp.factor=2
	cabin.change(1,true)
	check(not cabin.walking(),"Cannot leave seat in warp")
	f.warp.factor=1
	cabin.change(1,true)
	check(cabin.walking() and f.cockpit.kind=="horizon" and f.cockpit.active,"Horizon walk")
	if not cabin.walking():
		quit(1)
		return
	var p=cabin.walkers[1].body
	check(p.get_world_3d()!=b.get_world_3d(),"Independent physics")
	check(f.warp.blocker(2)!="" and not f.boarding.can_exit(),"No warp or EVA")
	for j in 10: await physics_frame
	p.velocity=Vector3(0,1.3,0)
	for j in 30: await physics_frame
	check(p.position.y> -1.12,"Zero-g float "+str(p.position))
	for j in 60:
		b.specific_force=Vector3(-10,0,0)
		await physics_frame
	check(p.position.x>.65 and p.position.x<1.23,"Lateral load and wall collision "+str(p.position))
	for j in 60:
		b.specific_force=Vector3.UP*12
		await physics_frame
	check(p.position.y<-.9 and p.position.y>=-1.58,"Acceleration presses down "+str(p.position))
	f.world.origin=Vector3i(0,69990,0)
	for j in 4: await physics_frame
	check(not cabin.walking() and cabin.rooms.is_empty(),"Automatic strap in on descent")
	print("Failures: ",failures)
	quit(int(failures>0))
