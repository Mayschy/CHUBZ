extends SceneTree
## Regression coverage for toss/regrip, free-height rails, JSON and flight transforms.
var failures := 0
var shop: Node

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ", label)
	if not ok: failures += 1

func ticks(n: int):
	for i in n: await physics_frame

func press(hall, key):
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	hall._input(event)

func run():
	shop = root.get_node("Workshop")
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	hall.tests = true
	await ticks(30)
	var part = hall.spawn_part("tank",Vector3(.32,0,18))
	await ticks(5)
	hall.click()
	check(hall.carried==part,"Picked the tank")
	press(hall,KEY_T)
	await ticks(14)
	check(hall.toss>0 and part.get_child(0).position.y>.6 and not hall.ghost.visible,"T toss hides snap and lifts the model")
	await ticks(40)
	check(part.get_meta("tilt")==1,"T lays it on its side")
	press(hall,KEY_T)
	await ticks(55)
	check(part.get_meta("flipped") and part.get_child(0).basis.y.y<0 and hall.toss==0,"T turns upside down")
	press(hall,KEY_R)
	await ticks(55)
	check(part.get_meta("turn")==1. and part.get_meta("flipped"),"R retains inverted pose")
	var right: Vector3 = hall.hand_point(0)-hall.hand_point(1)
	check(right.dot(hall.player.camera.global_basis.x)>.12,"Gloves catch without crossing")
	press(hall,KEY_T)
	await ticks(4)
	hall.end_carry()
	check(part.get_meta("tilt")==3 and not part.get_meta("flipped") and hall.toss==0 and part.get_child(0).position.is_zero_approx(),"Release during toss leaves no residual transform")
	var tank: Dictionary = shop.layout.filter(func(row): return row.id=="tank")[0]
	tank.flipped = true
	var core: Vector3 = tank.pos
	var mount = hall.spawn_part("ejector",Vector3(4,0,10))
	var exact := 0
	for k in 24:
		var dir := Vector3.RIGHT.rotated(Vector3.UP,k*TAU/24)
		var pos := core+dir*.82+Vector3.UP*.357
		mount.global_position = hall.rocket.to_global((pos-hall.capsule().pos)*hall.K)
		var hit: Dictionary = hall.best_snap(mount)
		if hit and hit.pos.distance_to(pos)<.001 and (RocketPart.orientation(hit).x-dir).length()<.001:
			exact += 1
	check(exact==24,"All 24 directions snap at arbitrary height with outward clamp (%d)" % exact)
	for k in 8:
		var dir := Vector3.RIGHT.rotated(Vector3.UP,k*PI/4)
		var row = shop.item("brace",core+dir*.82+Vector3.UP*(.323 if k%2 else -.491),k*.5)
		row.flipped = k%2==1
		shop.layout.append(row)
	check(shop.valid(),"Eight independent holders on one tank")
	var saved: String = shop.encode()
	check(shop.decode(saved) and shop.valid() and shop.encode()==saved,"JSON v2 retains angle, height and flips")
	hall.rebuild(true)
	check(shop.layout.size()==11 and hall.tree().size()==11,"Rebuild retains every joint")
	var stack: RocketStack = shop.flight_stack()
	var model := Node3D.new()
	hall.add_child(model)
	stack.assemble(model,false)
	var inverted := 0
	for node in model.get_children():
		if node.basis.y.y<0: inverted+=1
	check(inverted==5,"Flight mesh orientations")
	shop.layout.resize(3)
	for y in [-.65,.39]:
		shop.layout.append(shop.item("brace",core+Vector3(.82,y,0)))
	check(shop.valid(),"Two distinct heights on the same rail")
	shop.layout.back().pos.y = core.y-.51
	check(not shop.valid(),"Overlapping mounts rejected")
	shop.layout.resize(3)
	var clamp = shop.item("ejector",core+Vector3(.82,.51,0))
	shop.layout.append(clamp)
	shop.layout.append(shop.item("tank",core+Vector3(1.64,.15,0)))
	check(shop.groups(shop.layout).size()==1 and shop.groups(shop.layout,[clamp.uid]).size()==2,"Offset booster connected and separated")
	shop.layout.append(shop.item("brace",core+Vector3(-.82,1.,0),2.))
	check(shop.groups(shop.layout).size()==2,"Beyond the end of the rail is disconnected")
	shop.layout.resize(3)
	var upside_engine = shop.item("engine",core+Vector3.UP*1.4)
	upside_engine.flipped = true
	var pair := [tank,upside_engine]
	check(shop.groups(pair).size()==1,"Reversed engine couples above a tank")
	var body := RocketBody.new()
	body.freeze = true
	body.configure(RocketStack.from_rows(pair,shop.CATALOG))
	hall.add_child(body)
	check(body.engines[1].basis.y.y<0 and body.engines[1].position.y>body.stack.positions[1].y,"Inverted plume points away from tank")
	print("Failures: ",failures)
	quit(1 if failures else 0)
