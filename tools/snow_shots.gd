extends SceneTree
## Tracks in the snow, for looking at. Needs a renderer:
## godot --path . --resolution 1280x720 --script tools/snow_shots.gd -- --at polar --time 1 --views near,trail,wide --out /tmp/snow
## --at polar | cap (the cap away from the blizzard) | kryos. --time 0 dawn .. 3 night, fractions work.

var f
var cam := Camera3D.new()
var opt := {"at":"polar","time":"1","views":"near,trail,wide,air","out":"/tmp/snow","sun":""}
var here: Transform3D       # level frame beside the rocket: x east, y up
var planet_here: PackedFloat64Array


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(0,args.size()-1,2): opt[args[i].trim_prefix("--")] = args[i+1]
	run.call_deferred()


func ticks(n: int) -> void:
	for i in n: await physics_frame


func shot(name: String) -> void:
	for layer in f.find_children("*","CanvasLayer",true,false): layer.visible = false
	root.disable_3d = false
	for i in 5: await process_frame
	await RenderingServer.frame_post_draw
	var file := "%s/%s_%s_%s.png" % [opt.out,opt.at,name,opt.get("tag",opt.time)]
	root.get_texture().get_image().save_png(file)
	print("shot ",file)
	root.disable_3d = true      # software rendering: only the pictures are drawn


func spot(x: float, z: float, above := 0.0) -> Vector3:
	var p: Vector3 = place()*Vector3(x,0,z)
	return p-f.world.up(p)*(f.ground.agl(p)-above)


func place() -> Transform3D:
	return Transform3D(here.basis,f.world.local(planet_here))


func look(from: Vector3, at: Vector3, fov := 55.0) -> void:
	cam.fov = fov
	cam.far = 60000
	cam.near = .03
	cam.global_transform = Transform3D(Basis(),from).looking_at(at,f.world.up(from))
	cam.current = true
	f.relief.settle(from)


func land() -> void:
	var b: RocketBody = f.rocket
	f._ignite()
	f.throttle_command = 0
	b.throttle = 0
	for row in b.stack.entries: row.active = false
	var up: Vector3
	if opt.at=="kryos":
		f.switch_frame(true)
		var p := Stations.flag_point(60.0)
		up = p.normalized()
		b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,up)),f.world.local(PackedFloat64Array([p.x,p.y,p.z]))+up*3.0)
	else:
		var d := Stations.direction(Stations.by_id(&"polar"))
		if opt.at=="cap":
			var fr := Terrain._frame(62.0,24.0)
			d = fr[0]
		up = d
		var r: float = Terrain.RADIUS+Terrain.main().elevation_v(d*Terrain.RADIUS)+.4
		b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,d)),f.world.local(PackedFloat64Array([d.x*r,d.y*r,d.z*r])))
	b.linear_velocity = -up*.5
	b.incoming = b.linear_velocity
	b.residual = Vector3.ZERO
	b.reset_physics_interpolation()
	for i in 700:
		await physics_frame
		if f.boarding.can_exit(): break
	await ticks(20)


func walk(player: CharacterBody3D, from: Vector2, to: Vector2, run_ := false) -> void:
	player.global_position = spot(from.x,from.y,.03)
	face(player,to)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	await ticks(8)
	player.forced_move = Vector2.UP
	player.forced_run = run_
	for i in 900:
		await physics_frame
		face(player,to)
		var p: Vector3 = place().affine_inverse()*player.global_position
		if Vector2(p.x,p.z).distance_to(to)<.4: break
	player.forced_move = Vector2.ZERO
	player.forced_run = false
	await ticks(50)


func face(player: Node3D, to: Vector2) -> void:
	var up: Vector3 = f.world.up(player.global_position)
	var way: Vector3 = (spot(to.x,to.y)-player.global_position).slide(up)
	if way.length()<.05: return
	var parent := player.get_parent_node_3d().global_basis.orthonormalized()
	var local := parent.inverse()*way
	player.rotation.y = atan2(-local.x,-local.z)


## A box with the size of the Puffin, along a curve.
func drive(car: Node3D, curve: Callable, t0: float, t1: float, speed: float, pressed := true) -> void:
	var t := t0
	while t<t1:
		var a: Vector2 = curve.call(t)
		var b: Vector2 = curve.call(t+.01)
		t += .01*speed/60.0/maxf(a.distance_to(b),.0001)
		var p := spot(a.x,a.y,.02)
		var q := spot(b.x,b.y,.02)
		car.global_transform = Transform3D(Basis.looking_at(q-p,f.world.up(p)),p)
		if car.has_method("follow"): car.follow(speed)
		f.tracks.trail(100,car.global_transform,1.2,pressed)
		await physics_frame


## The real thing at speed, seen from outside.
func ride() -> void:
	var P = f.puffins
	P.keys = false
	var from := spot(-60,6,.25)
	var v = P.spawn(Transform3D(Basis.looking_at(spot(0,6,.25)-from,f.world.up(from)),from))
	await ticks(5)
	P.stand(f.boarding.player,v.global_transform*Vector3(-1.2,.3,0),-v.global_basis.z)
	await ticks(15)
	P.request("board",[v.id])
	await ticks(5)
	print("riding ",P.riding," surface ",v.surface)
	v.gas = 1.0
	var clock := 0.0
	var views := {"side":[Vector3(-5.5,1.5,-.6),1.9],"rear":[Vector3(1.6,1.9,6.0),2.3],"boost":[Vector3(-3.4,1.2,4.6),3.1],"skid":[Vector3(-4.6,2.0,-4.2),4.2],"far":[Vector3(-62,16,30),4.6]}
	for name in views:
		if not name in opt.views.split(","): continue
		while clock<views[name][1]:
			clock += 1.0/60
			v.boost = clock>2.4 and clock<3.3
			v.wide = clock>3.4
			v.steer = 0.0 if clock<3.4 else 1.0
			var near: bool = clock>views[name][1]-1.1
			root.disable_3d = not near
			root.scaling_3d_scale = .12
			await physics_frame
			var at: Vector3 = v.global_position
			var out: Vector3 = at+v.global_basis.orthonormalized()*views[name][0]
			var low: float = f.ground.agl(out)
			if low<.35: out += f.world.up(out)*(.35-low)
			cam.fov = 50 if name!="far" else 30
			cam.far = 60000
			cam.near = .05
			cam.global_transform = Transform3D(Basis(),out).looking_at(at+f.world.up(at)*.45,f.world.up(at))
			cam.current = true
			f.relief.follow(out)
		root.scaling_3d_scale = 1.0
		print(name," speed ",v.speed," slip ",v.slip," surface ",v.surface," marks ",f.tracks.count()," ",f.tracks.chunks.size())
		await shot(name)


## The same picture with and without the marks in the ground shader.
func bench(name: String) -> void:
	root.disable_3d = false
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	var took := {}
	for round_ in 3:
		for levels in [4,0]:
			f.tracks.set_process(false)
			f.relief.ground.set_shader_parameter("press_levels",levels)
			for i in 6:
				await process_frame
				await RenderingServer.frame_post_draw
				if i>2: took[levels] = took.get(levels,[])+[RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())]
	for levels in took: took[levels].sort()
	print("bench ",name,"  with marks %.1f ms, without %.1f ms (median, software renderer)" % [took[4][took[4].size()/2],took[0][took[0].size()/2]])
	f.tracks.set_process(true)
	f.relief.ground.set_shader_parameter("press_levels",4)
	root.disable_3d = true


func run() -> void:
	var nav = root.get_node("Navigation")
	nav.set_time(float(opt.time))
	var workshop = root.get_node("Workshop")
	var rows := []
	var y := 0.0
	for id in ["engine","tank","capsule"]:
		var h: float = workshop.CATALOG[id].height
		rows.append(workshop.item(id,Vector3.UP*(y+h/2)))
		y += h
	workshop.layout = rows
	workshop.stages = 1
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	root.disable_3d = true
	await ticks(5)
	print("loaded ",Time.get_ticks_msec())
	f.add_child(cam)
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	await land()
	var b: RocketBody = f.rocket
	f.mission.hide()
	print("landed ",f.success," exit ",f.boarding.exit_state()," origin ",f.world.origin)
	f.boarding.disembark()
	await ticks(20)
	var player: CharacterBody3D = f.boarding.player
	var up: Vector3 = f.world.up(b.global_position)
	planet_here = f.world.planet(b.global_position)
	here = Transform3D(f.world.tangent(planet_here),Vector3.ZERO)
	if opt.at=="polar": planet_here = f.world.planet(place()*Vector3(70,0,30))
	nav.set_time(float(opt.time))
	if opt.has("puffin"):
		await ride()
		quit()
		return
	var suit = player.suit
	suit.set_layers(1,1)
	var car := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.1,.4,2.3)
	car.mesh = box
	car.position.y = .3
	var hull := Node3D.new()
	hull.add_child(car)
	f.add_child(hull)
	hull.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if opt.has("lamp"):
		var lamp := SpotLight3D.new()
		lamp.light_color = Color("#ffe2b0")
		lamp.light_energy = 5.0
		lamp.spot_range = 22.0
		lamp.spot_angle = 34.0
		lamp.shadow_enabled = true
		f.add_child(lamp)
		lamp.global_transform = Transform3D(Basis(),spot(1.0,10.8,.75)).looking_at(spot(7.0,8.0),f.world.up(spot(1,10.8)))
	var bend := func(t: float): return Vector2(-6+t*30,4.0+5.0*sin(t*3.2)-t*1.5)
	await drive(hull,bend,0.0,1.4,9.0)
	await walk(player,Vector2(2,9.6),Vector2(8,8.8))
	await walk(player,Vector2(8,8.8),Vector2(13,4),true)
	if "burst" in opt.views.split(","):
		# The moment of landing.
		var here_: Vector3 = place().affine_inverse()*player.global_position
		root.disable_3d = false
		root.scaling_3d_scale = .12
		look(spot(here_.x+1.4,here_.z+2.2,.6),spot(here_.x,here_.z,.3),45)
		player.forced_jump = true
		var up_once := false
		for i in 400:
			await physics_frame
			if not player.is_on_floor(): up_once = true
			player.forced_jump = not up_once
			if up_once and player.is_on_floor(): break
		await ticks(9)
		root.scaling_3d_scale = 1.0
		await shot("burst")
		player.velocity = Vector3.ZERO
	# A jump, then a few steps on.
	player.forced_jump = true
	await ticks(3)
	player.forced_jump = false
	await ticks(260 if opt.at=="kryos" else 80)
	print(Time.get_ticks_msec()," marks ",f.tracks.count()," chunks ",f.tracks.chunks.size()," painted ",f.tracks.painted)
	var p: Vector3 = place().affine_inverse()*player.global_position
	for name in opt.views.split(","):
		if name=="burst": continue
		match name:
			"near": look(spot(2.6,10.6,.8),spot(6.0,8.9),55)
			"feet": look(spot(4.6,10.1,.6),spot(5.3,9.15),40)
			"land": look(spot(p.x+1.2,p.z+1.7,.8),spot(p.x,p.z),45)
			"trail": look(spot(2.0,12.5,1.3),spot(8.0,7.0),60)
			"wide": look(spot(-6,22,6),spot(12,3),55)
			"air": look(spot(-10,60,45),spot(12,0),50)
		await ticks(6)
		await shot(name)
		if opt.has("bench"): await bench(name)
	quit()
