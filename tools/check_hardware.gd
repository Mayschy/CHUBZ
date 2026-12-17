extends "res://tools/hall_shots.gd"
var errors := 0

func verify(ok: bool, label: String):
	print("PASS " if ok else "FAIL ",label)
	if not ok: errors += 1

func ticks(n: int):
	for i in n: await physics_frame

func capture(name: String):
	if DisplayServer.get_name()!="headless": await shot(name)

func _run():
	output = "res://docs/renders/v009/hardware/"
	root.size = Vector2i(1280,720)
	workshop = root.get_node("Workshop")
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	hall.tests = true
	await ticks(30)
	verify(is_equal_approx(hall.rocket.mass,1320.),"Loaded mass in kg")
	var tank = hall.spawn_part("tank",Vector3(0,0,13))
	await ticks(5)
	hall.player.forced_move = Vector2(0,-1)
	await ticks(65)
	hall.player.forced_move = Vector2.ZERO
	verify(hall.player.position.z>14.68,"Player cannot walk through a tank")
	tank.linear_velocity = Vector3.DOWN*120
	await ticks(10)
	verify(tank.position.y>=1.76,"Fast tank stays above slab")
	tank.position.y = -4
	await ticks(5)
	verify(tank.position.y>=1.76,"Recovery after forced penetration")
	view(hall,Vector3(-11,0,21),Vector3(-12,3,15))
	await capture("bay")
	hall.orders.open()
	await capture("catalog")
	hall.close_console()
	for pair in [["engine","ring"],["heavy","wide_ring"]]:
		var motor = workshop.item(pair[0],Vector3.ZERO)
		var adapter = workshop.item(pair[1],Vector3.ZERO)
		adapter.pos.y = -(workshop.part(motor).height+workshop.part(adapter).height)/2
		var rows := [motor,adapter]
		var mount := Node3D.new()
		hall.add_child(mount)
		var stack := RocketStack.from_rows(rows,workshop.CATALOG)
		stack.assemble(mount,false)
		verify(mount.get_child(0).has_node("Interstage"),pair[0]+" cover with ring")
		var groups = workshop.groups(rows,[adapter.uid])
		var after := Node3D.new()
		hall.add_child(after)
		RocketStack.from_rows(groups[0],workshop.CATALOG).assemble(after,false)
		verify(groups.size()==2 and not after.get_child(0).has_node("Interstage"),"Cover gone after separation")
		mount.queue_free()
		after.queue_free()
	for k in 4:
		var offset := Vector3.RIGHT.rotated(Vector3.UP,k*PI/2)*.94
		workshop.layout.append(workshop.item("leg",offset+Vector3.UP*1.35,float(k)))
	workshop.layout.append(workshop.item("ladder",Vector3(.765,2.32,0)))
	workshop.layout.append(workshop.item("chute",Vector3.UP*4.25))
	verify(workshop.valid(),"Gear, ladder and chute connected")
	hall.rebuild(true)
	hall.hook_goal = 11.6
	await ticks(65)
	view(hall,Vector3(7,0,8),Vector3(0,5,0))
	await capture("folded")
	hall.toggle_legs()
	await ticks(95)
	verify(hall.rig.legs.size()==4 and hall.rig.legs[0].value==1.,"Four legs deployed")
	await capture("extended")
	hall.hook_goal = 3
	await ticks(200)
	var low := INF
	for leg in hall.rig.legs:
		low = minf(low,leg.shapes[2].global_position.y-.08)
	verify(low>-.04,"Lowering the hoist protects the feet")
	hall.toggle_legs()
	await ticks(90)
	if not workshop.valid():
		quit(1)
		return
	hall._launch()
	await scene_changed
	var ship = current_scene.rocket
	ship.toggle_legs()
	await ticks(110)
	verify(ship.position.y>.5,"Deployment lifts the vehicle")
	ship.freeze = false
	await ticks(150)
	verify(not ship.broken and ship.position.y>.45 and ship.on_ground,"Physical feet support the rocket")
	current_scene._ignite()
	await ticks(100)
	verify(not ship.broken and ship.linear_velocity.y>1. and not ship.on_ground,"Liftoff from deployed legs")
	ship.toggle_legs()
	await ticks(95)
	verify(ship.stack.hardware.legs[0].value==0. and not ship.broken,"Gear retracts in flight")
	print("Failures: ",errors)
	quit(int(errors>0))
