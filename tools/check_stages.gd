extends SceneTree

var failures := 0
var workshop: Node


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool,label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
	else:
		print("PASS ",label)


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func run() -> void:
	workshop = root.get_node("Workshop")
	var old := '{"version":1,"parts":[["engine",0,0.5,0,0],["tank",0,1.9,0,0],["capsule",0,3.42,0,0]]}'
	check(workshop.decode(old) and workshop.valid(),"Legacy v1")
	workshop.layout[0].id = "heavy"
	workshop.layout[0].pos.y = .25
	check(not workshop.valid(),"Reject wrong diameter")
	workshop.example()
	check(workshop.valid(),"Small / Large adapter")
	change_scene_to_file("res://scenes/hangar.tscn")
	await scene_changed
	var editor := current_scene
	var demo: Array = workshop.snapshot()
	for count in [2,3,4]:
		workshop.decode(old)
		workshop.layout.append(workshop.item("fin",Vector3(1,1.9,0)))
		editor.selected = 3
		editor.rebuild()
		editor.symmetry(count)
		check(workshop.layout.size()==3+count and workshop.decode(workshop.encode()) and workshop.valid(),"Symmetry %d" % count)
	workshop.restore(demo)
	editor.selected = -1
	editor.rebuild()
	editor.select_part(0)
	editor.staging.limiter.value = 70
	check(workshop.layout[0].limit==70,"Limiter widget")
	editor.staging.drop(Vector2.ZERO,[4,"stage"],2)
	check(workshop.layout[4].stage==2,"Drag action to another stage")
	editor.undo()
	check(workshop.layout[4].stage==1,"Undo action move")
	editor._launch()
	await scene_changed
	var flight := current_scene
	flight._ignite()
	await ticks(60)
	var body: RocketBody = flight.rocket
	check(absf(body.delivered_thrust-85400)<1,"Heavy thrust at 70 percent")
	check(absf(3250-body.fuel-85400/(290*9.80665))<1.1,"Heavy mass flow")
	flight.throttle_command = .5
	await ticks(5)
	check(absf(body.delivered_thrust-42700)<1,"Throttle times limiter")
	root.get_node("Navigation").open("res://scenes/hall.tscn")   # v0.0.31 refuses a ride home in flight
	await scene_changed
	workshop.decode(old)
	workshop.stages = 2
	for side in [-1,1]:
		var rail: Dictionary = workshop.item("ejector",Vector3(.82*side,1.9,0),2 if side<0 else 0)
		rail.stage = 1
		workshop.layout.append(rail)
		workshop.layout.append(workshop.item("tank",Vector3(1.64*side,1.9,0)))
		workshop.layout.append(workshop.item("engine",Vector3(1.64*side,.5,0)))
	for side in [-1,1]:
		workshop.layout.append(workshop.item("lamp",Vector3(2.47*side,1.9,0),2 if side<0 else 0))
	workshop.toggle_lights()
	check(workshop.valid(),"Twin radial boosters")
	current_scene._launch()
	await scene_changed
	flight = current_scene
	flight._ignite()
	await ticks(45)
	check(is_equal_approx(flight.rocket.delivered_thrust,78000.0),"Three simultaneous engines")
	var fuel: float = flight.rocket.fuel
	flight.rocket.angular_velocity = Vector3.UP*.5
	flight._ignite()
	for booster in flight.detached:
		var beams = booster.find_children("*","SpotLight3D",true,false)
		check(beams.size()==1 and beams[0].visible,"Lamp follows separated booster")
	workshop.toggle_lights()
	check(not flight.detached[0].find_children("*","SpotLight3D",true,false)[0].visible,"L switches detached lamp")
	var remaining: float = flight.rocket.fuel
	for booster in flight.detached:
		remaining += booster.fuel
	check(flight.detached.size()==2 and absf(remaining-fuel)<.001,"Side separation fuel")
	check(absf(flight.detached[0].linear_velocity.z)>.7,"Inherited tangential velocity")
	await ticks(10)
	check(flight.detached[0].fuel<fuel/3,"Independent fuel consumption")
	workshop.example()
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	flight = current_scene
	flight._ignite()
	flight._ignite()
	flight._ignite()
	flight._ignite()
	body = flight.rocket
	body.position.y = 6000
	body.linear_velocity = Vector3.DOWN*2250
	body.reset_physics_interpolation()
	await ticks(27)
	print(body.recovery.heat, " ablator ",body.recovery.shield_left," speed ",body.linear_velocity)
	check(body.recovery.status=="UNSAFE TO DEPLOY" and body.recovery.inflation==0,"Unsafe deployment waits")
	check(body.recovery.heat>160 and body.recovery.shield_left<1,"High speed heating")
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		image.resize(1280,720,Image.INTERPOLATE_LANCZOS)
		DirAccess.make_dir_recursive_absolute("user://shots")
		image.save_png("user://shots/heating.png")
	var protected := simulate(1000,Vector3.UP,false)
	var exposed := simulate(1000,Vector3.DOWN,false)
	check(protected<exposed*.25,"Oriented shield protection")
	check(simulate(1000,Vector3.UP,true)>480,"Exhausted ablator allows damage")
	check(simulate(15,Vector3.UP,false)<21,"Low speed cooling")
	print("Failures ",failures)
	quit(1 if failures else 0)


func simulate(speed: float,wake: Vector3,spent: bool) -> float:
	var stack: RocketStack = workshop.flight_stack()
	var model := preload("res://scripts/flight/reentry.gd").new()
	model.wake = wake
	for i in 120:
		model._heat_step(stack,speed,1.225,7,8,1.0/60)
		if spent:
			stack.entries[7].thermal.ablator = 0.0
	var temperature: float = stack.entries[8].thermal.temperature
	print("Capsule ",temperature)
	model.free()
	return temperature
