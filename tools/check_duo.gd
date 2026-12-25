extends SceneTree
## The parts of v0.0.42 in use: P-02 Duo as the cockpit, S-19 on both sides, six crates in a G-06.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_duo.gd

const Landing := preload("check_landing.gd")
var failures := 0
var errors: Landing.ErrorCount
var helper: Landing
var w


func _initialize() -> void:
	errors = Landing.ErrorCount.new()
	OS.add_logger(errors)
	helper = Landing.new()
	run.call_deferred()


func check(ok: bool, text: String) -> void:
	print("PASS " if ok else "FAIL ",text)
	if not ok: failures += 1


func ticks(n: int) -> void:
	for i in n: await physics_frame


func pad() -> Node:
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	await ticks(30)
	if current_scene.faults: current_scene.faults.wait = 1e12
	return current_scene


## Parts from the ground up, on one axis.
func stack(ids: Array) -> Array:
	var rows := []
	var y := 0.
	for id in ids:
		var h: float = w.CATALOG[id].height
		rows.append(w.item(id,Vector3.UP*(y+h*.5)))
		y += h
	return rows


func run() -> void:
	w = root.get_node("Workshop")
	var home: Array = w.snapshot()
	for row in [["duo","Command",1200],["hold","Command",1600],["big_booster","Engines",1300]]:
		var p: RocketPart = w.CATALOG[row[0]]
		var o := Career.opener(row[0])
		check(p.id==StringName(row[0]) and row[0] in w.SHOP_ORDER and PartsGuide.ABOUT.has(row[0]) and PartsGuide.shelf(row[0])==row[1] and Career.price(row[0])==row[2],"%s is on sale" % p.title)
		check(not o.is_empty() and row[0] in Career.CLIENTS[o.client].opens[o.level],"%s opens at %s level %d" % [p.title,Career.CLIENTS[o.client].name,o.level])
	await boosters()
	await cabin()
	await freight()
	w.restore(home)
	check(errors.count==0,"No errors logged %s" % [errors.first])
	print("Failures: ",failures)
	helper.free()
	quit(1 if failures else 0)


func boosters() -> void:
	w.stages = 2
	w.layout = stack(["heavy","wide","wide","duo","chute"])
	var mid: float = w.layout[2].pos.y
	for side in [-1,1]:
		var rail: Dictionary = w.item("ejector",Vector3((1.05+w.CATALOG.ejector.radius)*side,mid,0),2 if side<0 else 0)
		rail.stage = 1
		w.layout.append(rail)
		w.layout.append(w.item("big_booster",Vector3((2.1+w.CATALOG.ejector.radius*2.)*side,mid,0)))
	check(w.valid(),"Duo rocket with two S-19")
	var cone: Dictionary = w.item("fairing",w.layout.back().pos+Vector3.UP*3.6)
	check(w.groups([w.layout.back(),cone]).size()==2,"Nothing stands on its nose")
	w.layout.append(w.item("capsule",Vector3(0,20,0)))
	check(not w.valid(),"One cockpit is enough")
	w.layout.pop_back()
	check(w.decode(w.encode()) and w.valid(),"Saved and loaded")
	var f = await pad()
	var b: RocketBody = f.rocket
	var mass := b.mass
	f._ignite()
	f.throttle_command = 1.
	await ticks(60)
	check(b.delivered_thrust>395000.,"Thrust %.0f kN on %.1f t" % [b.delivered_thrust/1000.,mass/1000.])
	var most := 0.
	var burnt := 0.
	for i in 60*40:
		await physics_frame
		most = maxf(most,b.proper_g)
		burnt += 1./60.
		if b.broken: break
		if b.stack.entries.filter(func(r): return r.id=="big_booster").all(func(r): return r.get("power",0.)==0.): break
	check(not b.broken and burnt>24. and burnt<32.,"Burns for %.1f s, %.1f g, now %.1f km up at %.0f m/s" % [burnt,most,b.altitude()/1000.,b.linear_velocity.length()])
	check(rad_to_deg(b.basis.y.angle_to(b.up()))<25.,"Still points up")
	f._ignite()
	await ticks(90)
	check(f.detached.size()==2 and not f.rocket.broken,"Both let go and miss the rocket")
	f.throttle_command = 0.
	b = f.rocket
	helper.teleport.call(f,[0.,1.,0.],400.,12.)
	b.recovery.toggle_arm()
	var speed := 0.
	for i in 6000:
		await physics_frame
		if b.altitude()>30.: speed = b.linear_velocity.length()
		if b.on_ground or b.broken: break
	print("chute speed %.1f, mass %.1f t" % [speed,b.mass/1000.])


func cabin() -> void:
	w.stages = 1
	w.layout = stack(["heavy","wide","duo","chute"])
	check(w.valid(),"Small Duo")
	var f = await pad()
	var b: RocketBody = f.rocket
	var hatches: Array = f.boarding.hatches()
	check(hatches.size()==2 and hatches[0].kind=="pilot" and hatches[1].kind=="passenger","Two hatches: %s" % [hatches.map(func(h): return h.kind)])
	var Hatch = load("res://scripts/flight/eva_hatch.gd")
	var row: Dictionary = b.stack.entries.filter(func(r): return r.id=="duo")[0]
	check(Hatch.outward(row,hatches[0].uid).dot(Hatch.outward(row,hatches[1].uid))<-.99,"on opposite sides")
	check(f.cockpit.enable() and is_instance_valid(f.cockpit.interior),"The pilot sees a cabin")
	f.boarding.disembark()
	await ticks(90)
	check(f.boarding.outside,"Out")
	f._ignite()
	await ticks(5)
	f = await pad()
	b = f.rocket
	f._ignite()
	f.throttle_command = 0.
	helper.teleport.call(f,[0.,1.,0.],500.,12.)
	b.recovery.toggle_arm()
	var speed := 0.
	for i in 6000:
		await physics_frame
		b.throttle = 0
		if b.altitude()>30.: speed = b.linear_velocity.length()
		if b.on_ground or b.broken: break
	check(b.on_ground and not b.broken,"Down whole under one parachute, %.1f m/s, %.1f t" % [speed,b.mass/1000.])


func freight() -> void:
	check(w.decode(FileAccess.get_file_as_string("res://data/freighter.json")) and w.valid() and w.stages==1,"Freighter")
	var f = await pad()
	check(f.hopper and f.pilot!=null and f.guided_design,"It knows the way (G)")
	var yard = f.cargo
	var bay: CargoBay = yard.bays()[0]
	check(yard.bays().size()==1 and bay.slots.size()==6,"One hold, six cells")
	check(bay.doors.size()==2,"Two doors")
	var apart := INF
	for i in 6:
		for j in i: apart = minf(apart,bay.slots[i].distance_to(bay.slots[j]))
	check(apart>=.62 and bay.slots.all(func(s): return Vector2(s.x,s.z).length()+.31<1.55 and absf(s.y)+.31<1.4),"Crates have room: %.2f m apart" % apart)
	f.boarding.disembark()
	await ticks(60)
	var player: CharacterBody3D = f.boarding.player
	var stay := func(): player.global_position = bay.to_global(Vector3(0,-.5,2.3)); player.velocity = Vector3.ZERO
	stay.call()
	yard.real_aim = false
	check(yard.do_doors(root.get_node("Session").me(),bay.uid())=="","The doors open")
	for i in 60:
		stay.call()
		await physics_frame
	check(bay.open>.9,"wide")
	var me: int = root.get_node("Session").me()
	var before: float = f.rocket.mass
	for i in 6:
		var crate = yard.spawn(["L","S","L","anvil","eggs","L"][i],Transform3D(Basis(),player.global_position+Vector3.UP))
		crate.hold(me)
		stay.call()
		var focus: Dictionary = yard.aim.find_focus(player)
		var why: String = yard.do_load(me,bay.uid(),focus.get("slot",-1))
		if focus.get("action","")!="load" or why!="": check(false,"Crate %d: %s %s" % [i,focus.get("action",""),why])
		for k in 40:
			stay.call()
			await physics_frame
	check(Cargo.loaded(f.rocket.stack.entries)==6 and absf(f.rocket.mass-before-(80*3+30+240+60))<1.,"Six crates aboard, %.0f kg heavier" % (f.rocket.mass-before))
	check(bay.shown.all(func(s): return s!=null),"All six are shown")
	var seventh = yard.spawn("S",Transform3D(Basis(),player.global_position+Vector3.UP))
	seventh.hold(me)
	check(yard.do_load(me,bay.uid(),0).contains("is full"),"The seventh stays outside")
	yard.remove(seventh)
	stay.call()
	check(yard.do_unload(me,bay.uid(),bay.full_slot(player.global_position))=="" and Cargo.loaded(f.rocket.stack.entries)==5,"and one comes out again")
	await ticks(40)
	check(w.encode().length()>0,"Saved")
