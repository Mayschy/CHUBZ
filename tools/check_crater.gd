extends SceneTree

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:
		failures += 1


func run() -> void:
	var t := Terrain.main()
	var d := Terrain.CRATER_DIR
	check(t.biome_v(d)==Terrain.Biome.DESERT and d.distance_to(t.desert_c)<.000001,"Desert centre")
	for s in Stations.LIST:
		check(Stations.distance(s,d)>Terrain.LOCK+150,s.title)
	check(d.angle_to(Vector3.UP)*Terrain.RADIUS>Terrain.LOCK+150,"Clear of pad")
	var floor_m := t.elevation_v(d)
	var lip := t.elevation_v(d*Terrain.RADIUS+t.desert_e*Terrain.CRATER_RADIUS)
	check(floor_m>Terrain.SEA and lip-floor_m>20 and lip>t.elevation_v(d*Terrain.RADIUS+t.desert_e*155),"Dry bowl and rim")
	var workshop = root.get_node("Workshop")
	workshop.layout.clear()
	var y := 0.0
	for id in ["engine","tank","cargo","capsule"]:
		var h: float = workshop.CATALOG[id].height
		workshop.layout.append(workshop.item(id,Vector3.UP*(y+h*.5)))
		y += h
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	for i in 5: await physics_frame
	var f = current_scene
	var wreck = f.get_node("Wreck")
	check(not wreck.visible and f.cargo.crates.is_empty(),"No distant cargo on pad")
	f.rocket.global_transform = Transform3D(wreck.basis,wreck.position+ wreck.basis.x*12)
	f.rocket.reset_physics_interpolation()
	for i in 65: await physics_frame
	check(wreck.visible and wreck.smoke.emitting and wreck.get_child_count()>20,"Wreck after rebase")
	check(f.cargo.crates.size()==1,"Single salvage")
	if f.cargo.crates.size()==1:
		var crate = f.cargo.crates.values()[0]
		check(crate.kind=="W" and crate.mass==Cargo.MASS.L and absf(f.ground.agl(crate.position)-.31)<.25,"Heavy salvage on crater floor")
		f.boarding.disembark()
		var player = f.boarding.player
		player.global_position = crate.global_position+wreck.basis.x
		check(f.cargo.do_take(1,crate.net_id)=="","Pick up")
		var bay = f.cargo.bays()[0]
		player.global_position = bay.mouth_global(0)
		check(f.cargo.do_load(1,bay.row.uid,0)=="" and Cargo.contents(bay.row)[0]=="W","Load into G-01")
	print("Failures: ",failures)
	quit(int(failures>0))
