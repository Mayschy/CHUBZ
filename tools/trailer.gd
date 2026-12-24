extends SceneTree
## Films the shots of the trailer, one scene per run, as numbered JPEGs:
##   godot --path . --audio-driver Dummy --resolution 1920x816 --fixed-fps 30 \
##     --script res://tools/trailer.gd -- OUT_DIR scene [every_nth_frame]
const R := Terrain.RADIUS
const DT := 1./30.
const Chubz := preload("res://scripts/chubz/chubz.gd")
const Kit := preload("res://scripts/social/kit.gd")
const System := preload("res://scripts/flight/celestial_system.gd")
const RAINBOW := ["b8ff5a","5ff2ff","ff7ac8"]
var out := ""
var step := 1
var f
var r
var nav
var cam := Camera3D.new()
var shots := 0
var rng := RandomNumberGenerator.new()
var hum := FastNoiseLite.new()

class Runner extends Node:
	var job := Callable()
	func _process(_dt): if job.is_valid(): job.call()

func _initialize(): run.call_deferred()

func run():
	var args := OS.get_cmdline_user_args()
	out = args[0].trim_suffix("/")+"/"
	if args.size()>2 and args[2].is_valid_int(): step = int(args[2])
	nav = root.get_node("Navigation")
	nav.weather_seed = 275
	seed(7)
	hum.frequency = .9
	root.msaa_3d = Viewport.MSAA_4X
	RenderingServer.render_loop_enabled = false
	RenderingServer.directional_shadow_atlas_set_size(4096,true)
	var frame := Vector2i(1920,816)
	# The game keeps 16:9; the film is wider.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	if "--gpu" in args:
		root.scaling_3d_scale = 1.3
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS,true)
		DisplayServer.window_set_size(frame)
		DisplayServer.window_set_position(DisplayServer.screen_get_position()+Vector2i(0,60))
		root.size = frame
	for name in args[1].split(","):
		shots = 0
		DirAccess.make_dir_recursive_absolute(out+name)
		await call(name)
		print("scene ",name," ",shots)
	quit()

# ------------------------------------------------------------------- helpers
func ease(a:float,b:float,u:float) -> float: return smoothstep(a,b,u)
func shake(t:float,k:float) -> Vector3:
	return Vector3(hum.get_noise_1d(t*31.),hum.get_noise_1d(t*31.+400.),hum.get_noise_1d(t*31.+900.))*k

## Runs `seconds` of film; `each` gets (t, 0..1) before every frame.
func film(seconds:float,each:Callable,source:Viewport=null):
	var n := roundi(seconds/DT)
	# After the physics ticks of the frame, so the camera never trails a fast ship.
	var runner := Runner.new()
	runner.process_priority = 1000
	root.add_child(runner)
	# Sky and haze follow the camera one frame later: let them catch up first.
	runner.job = each.bind(0.,0.)
	if not live: for k in 4: await process_frame
	for i in n:
		runner.job = each.bind(i*DT,float(i)/maxi(1,n-1))
		var wanted := i%step==0
		if wanted: RenderingServer.render_loop_enabled = true
		if source: source.render_target_update_mode = SubViewport.UPDATE_ONCE
		await process_frame
		if wanted:
			await RenderingServer.frame_post_draw
			var view:Viewport = source if source else root
			view.get_texture().get_image().save_jpg(out+"%s/%04d.jpg"%[_scene,shots],.96)
			RenderingServer.render_loop_enabled = false
		shots += 1
	runner.free()
var _scene := ""
var live := false             # physics runs on: no warm-up frames to spare

func flight(craft:String,name:String):
	_scene = name
	var data:Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json"%craft))
	if craft=="kryos_vista":
		# An untouched factory Vista would be upgraded to the Express.
		for k in data.parts.size():
			if data.parts[k][0]=="ladder":
				data.parts.remove_at(k)
				break
	if not root.get_node("Workshop").decode(JSON.stringify(data)): print("NO CRAFT ",craft)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	for k in 8: await physics_frame
	r = f.rocket
	if cam.get_parent(): cam.get_parent().remove_child(cam)
	f.add_child(cam)
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.near = .05
	cam.far = 260000
	cam.make_current()
	for k in (400 if DisplayServer.get_name()!="headless" else 1):
		if f.camera_rig.globe_ready and f.camera_rig.relief_ready: break
		await process_frame
	hide_ui()
	if "--gpu" in OS.get_cmdline_user_args():
		root.size = Vector2i(1920,816)
		root.scaling_3d_scale = 1.3
		root.msaa_3d = Viewport.MSAA_4X

func hide_ui():
	for layer in root.find_children("*","CanvasLayer",true,false): layer.hide()

func daytime(lon:float): nav.day_offset = fposmod(.25-lon/360.,1.)-nav.world_seconds/nav.DAY_SECONDS
func here(p:Vector3) -> Vector3: return f.world.local(PackedFloat64Array([p.x,p.y,p.z]))
func look(from:Vector3,to:Vector3,up:=Vector3.UP,fov:=50.,roll:=0.):
	cam.fov = fov
	cam.global_transform = Transform3D(Basis(),from).looking_at(to,up)
	if roll: cam.global_basis = cam.global_basis*Basis(Vector3.BACK,roll)

## Freeze the ship at a planet-frame point; the floating origin follows it.
func hold(at:Vector3,basis:=Basis(),settle:=8):
	r.freeze = true
	r.linear_velocity = Vector3.ZERO
	r.angular_velocity = Vector3.ZERO
	r.position = here(at)
	r.basis = basis
	r.reset_physics_interpolation()
	for k in settle:
		r.on_ground = false
		await physics_frame
	f.set_physics_process(false)

func pose(p:Vector3,b:Basis):
	r.position = p
	r.basis = b
	r.reset_physics_interpolation()

func burn(throttle:float):
	for row in r.stack.entries:
		if row.has("power") or Workshop_part(row).thrust>0: row.power = throttle

func Workshop_part(row): return root.get_node("Workshop").part(row)

## Drop the lower stage and keep the upper one as the ship.
func upper():
	f._ignite()
	for k in 6: await physics_frame
	f._ignite()
	for k in 6: await physics_frame
	r = f.rocket
	for b in f.detached:
		if is_instance_valid(b): b.hide()
	f.throttle_command = 0
	r.throttle = 0
	for row in r.stack.entries: row.active = false
	hide_ui()

func buddy(parent:Node3D,colour:int,mood:="IDLE") -> Node3D:
	var c := Chubz.new()
	parent.add_child(c)
	c.accent = Color(RAINBOW[colour])
	c.mood = mood
	c.clock = colour*2.3
	return c

## Inside a ship the lamps only reach the cabin layer.
func lit(c:Node3D):
	for m in c.find_children("*","GeometryInstance3D",true,false): m.layers = 1|f.cockpit.INTERIOR_LAYER

# -------------------------------------------------------------------- scenes
func dawn():
	await flight("orbiter","dawn")
	r.hide()
	var fr := Terrain._frame(14.,-44.)
	var up:Vector3 = fr[0]
	daytime(-44.+146.)
	await hold(up*(R+210000.))
	await film(3.9,func(t:float,u:float):
		daytime(-44.+149.3-6.2*u)
		var sun:Vector3 = nav.solar_dir()
		var flat := (sun-up*sun.dot(up)).normalized()
		var from:Vector3 = up*(R+210000.)
		var limb := asin(R/from.length())
		var a := limb+.05+.05*u
		look(here(from),here(from+(-up*cos(a)+flat*sin(a))*1000.),up,50.-5.*u,.10-.06*u))

func crew(name:String,mood:Callable,seconds:float,camera:Callable,window:Dictionary):
	_scene = name
	var view = load("res://scenes/pip_cam.tscn").instantiate()
	view.size = Vector2i(root.size)
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	var t = load("res://scripts/flight/telemetry.gd").new()
	t.up = nav.solar_dir()*(1. if not window.get("night",false) else -1.)
	t.basis = Basis()
	t.air_top = 70000.
	t.mass = 1.
	for key in window:
		if key!="night": t.set(key,window[key])
	var eye := Camera3D.new()
	view.get_child(0).add_child(eye)
	eye.current = true
	for k in 30:
		view._window(t,DT)
		mood.call(view,-1.)
		view.animate(DT)
	await film(seconds,func(time:float,u:float):
		view._window(t,DT)
		mood.call(view,time)
		view.animate(DT)
		camera.call(eye,time,u),view)
	view.queue_free()

func wake():
	# The lights come on, the Chubz opens its eyes and beams.
	var lamps := []
	await crew("wake",func(view,t:float):
		if lamps.is_empty():
			for l in view.find_children("*","OmniLight3D",true,false): lamps.append([l,l.light_energy])
		for k in lamps.size(): lamps[k][0].light_energy = lamps[k][1]*(.10+.90*smoothstep(.45+.12*k,.62+.12*k,t))
		view.mood = "IDLE" if t<.75 else "AWE" if t<1.5 else "EXCITED",
		2.7,func(eye:Camera3D,t:float,u:float):
			eye.fov = 21.-2.5*u
			eye.position = Vector3(-.26+.20*u,1.18+.03*u,2.55-.10*u)
			eye.look_at(Vector3(-.05,1.22,0)),
		{"altitude_asl":80.,"altitude_agl":3.,"night":true})

func nerves():
	await crew("nerves",func(view,t:float): view.mood = "NERVOUS" if t<.75 else "SCARED",
		2.0,func(eye:Camera3D,t:float,u:float):
			eye.fov = 20.-5.*u
			eye.position = Vector3(.10-.06*u,1.16,2.5)
			eye.look_at(Vector3(.02,1.25,0)+shake(t,.012+.05*u*u))
			eye.rotation.z += .035,
		{"altitude_asl":80.,"altitude_agl":3.,"night":true})

func inferno():
	await crew("inferno",func(view,t:float): view.mood = "SCARED",
		1.0,func(eye:Camera3D,t:float,u:float):
			eye.fov = 18.5-1.5*u
			eye.position = Vector3(-.04+.05*u,1.16,2.5)
			eye.look_at(Vector3(-.10,1.23,0)+shake(t,.05))
			eye.rotation.z -= .035,
		{"altitude_asl":22000.,"altitude_agl":22000.,"flux":95.})

func engines():
	await flight("kryos_express","engines")
	daytime(68.)
	for k in 5: await process_frame
	var base:Vector3 = r.global_position
	await film(2.1,func(t:float,u:float):
		hide_ui()
		var a := .75-.35*u
		look(base+Vector3(sin(a)*(4.6-.5*u),.42+.12*u,cos(a)*(4.6-.5*u)),base+Vector3(0,1.35+.25*u,0),Vector3.UP,50.))

func liftoff():
	await flight("kryos_express","liftoff")
	daytime(60.)
	var base:Vector3 = r.global_position
	f.pilot.toggle(f)
	for k in 22: await physics_frame
	await film(2.7,func(t:float,u:float):
		hide_ui()
		var h:float = r.get_global_transform_interpolated().origin.y-base.y
		look(base+Vector3(9.5,1.1,12.5)+shake(t,.16*(1.-.6*u)),base+Vector3(0,4.5+h*.92,0),Vector3.UP,62.,.03))

func climb():
	await flight("kryos_express","climb")
	daytime(62.)
	f.pilot.toggle(f)
	while r.altitude()<14500.: await physics_frame
	await film(2.1,func(t:float,u:float):
		hide_ui()
		var p:Transform3D = r.get_global_transform_interpolated()
		var a := .4+1.25*u
		var up:Vector3 = f.world.up(p.origin)
		look(p.origin+Vector3(sin(a)*(27-6*u),30.-26.*u,cos(a)*(27-6*u))*1.15+shake(t,.12),p.origin+up*(8.+3.*u)+shake(t+9,.1),up,56.,-.12+.2*u))

func volcano():
	await flight("orbiter","volcano")
	r.hide()
	var t := Terrain.main()
	var d:Vector3 = t.volcanoes[1][0]
	daytime(rad_to_deg(atan2(d.x,d.y))-79.)
	var sun:Vector3 = nav.solar_dir()
	var back := (sun-d*sun.dot(d)).normalized().rotated(d,deg_to_rad(65.))
	var side := back.cross(d).normalized()
	var level := t.elevation_v(d*R)
	await hold((d*(R+level)+back*1500.+d*900.))
	f.relief.settle(here(d*(R+level)+back*1200.+d*700.))
	await film(2.7,func(time:float,u:float):
		hide_ui()
		var from:Vector3 = d*(R+level+980.-560.*u)+back*(2300.-1750.*u)+side*(420.-560.*u)
		look(here(from),here(d*(R+level-60.)-back*250.*u),d,58.,.16-.26*u))

func lava():
	await flight("orbiter","lava")
	r.hide()
	var t := Terrain.main()
	var d:Vector3 = t.volcanoes[1][0]
	daytime(rad_to_deg(atan2(d.x,d.y))-165.)
	var sun:Vector3 = nav.solar_dir()
	var back := (sun-d*sun.dot(d)).normalized().rotated(d,deg_to_rad(70.))
	var side := back.cross(d).normalized()
	var level := t.elevation_v(d*R)
	await hold(d*(R+level+1500.)+back*3000.)
	f.relief.settle(here(d*(R+level+1200.)+back*4000.))
	await film(1.5,func(time:float,u:float):
		hide_ui()
		look(here(d*(R+level+1250.-200.*u)+back*(5200.-900.*u)+side*(900.-1500.*u)),here(d*(R+level-250.)),d,50.))

func stage():
	await flight("kryos_express","stage")
	daytime(40.)
	f.pilot.toggle(f)
	while r.altitude()<20000.: await physics_frame
	var before:float = r.fuel
	for k in 60: await physics_frame
	var rate:float = before-r.fuel
	while r.fuel>9550.+rate*.75: await physics_frame
	var first = r
	await film(2.3,func(t:float,u:float):
		hide_ui()
		r = f.rocket
		var p:Transform3D = r.get_global_transform_interpolated()
		var up:Vector3 = f.world.up(p.origin)
		var part:Vector3 = p.origin
		look(part+Vector3(21.,13.-4.*u,24.)+shake(t,.08),part+up*(8.-7.*smoothstep(.2,.7,u)),up,54.,-.12))

func cabin(craft:String,name:String,uid:int,kind:String,height:float):
	await flight(craft,name)
	await upper()
	var fr := Terrain._frame(20.,30.)
	var up:Vector3 = fr[0]
	daytime(30.-38.)
	# Lie on the side: the planet fills the windows on one side of the room.
	await hold(up*(R+height),Basis(Quaternion(Vector3.UP,up))*Basis(Vector3.BACK,-PI*.5))
	if uid<0:
		for hatch in f.boarding.hatches():
			if hatch.body==r and r.stack.parts[hatch.index].id=="lounge": uid = hatch.uid
	f.boarding.enter_seat(uid,kind)
	for k in 4: await process_frame
	if not f.cockpit.active: f.cockpit.enable()
	cam.cull_mask = f.cockpit.camera.cull_mask   # not the hull's own panes
	for k in 4: await process_frame
	hide_ui()

func dance():
	await cabin("kryos_express","dance",8,"passenger",150000.)
	var room:Node3D = f.cockpit.interior
	var crew_list := []
	for i in 2:
		var c := buddy(room,i,"JOY")
		c.scale = Vector3.ONE*.42
		c.action = Kit.DANCE
		crew_list.append(c)
		lit(c)
	f.cabin.beat.view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await film(1.8,func(t:float,u:float):
		hide_ui()
		for i in 2:
			var c = crew_list[i]
			c.played = 1.9+t
			c.position = Vector3(-.10+.62*i,-1.15+.10*sin(t*1.3+i*2.)+.12*i,-.42+.80*i)
			c.rotation = Vector3(.10*sin(t*.9+i),-1.2+.35*i+.25*sin(t*.8+i*3.),.14*sin(t*1.1+i*1.7))
			c.animate(DT)
		var a := -.55+.5*u
		cam.reparent(room,false) if cam.get_parent()!=room else null
		cam.fov = 66.-4.*u
		cam.position = Vector3(-.92,-.62+.12*u,sin(a)*.75)
		cam.look_at(room.global_transform*Vector3(.75,-.50,.10-.05*u),room.global_basis.y)
		cam.make_current())

func arcade():
	await cabin("kryos_express","arcade",8,"passenger",150000.)
	var room:Node3D = f.cockpit.interior
	var beat = f.cabin.beat
	beat.store = ""
	beat.ask("join")
	var game:Dictionary = beat.playing()
	for k in beat.charts[game.uid].size():
		if beat.charts[game.uid][k][0]<49.: game.crew[1].seen[k] = 2
	game.born = beat.clock-(8.+50.)*beat.BEAT
	game.score = 14200
	game.combo = 52
	var c := buddy(room,0,"JOY")
	c.scale = Vector3.ONE*.42
	c.action = Kit.DANCE
	lit(c)
	cam.get_parent().remove_child(cam)
	room.add_child(cam)
	await film(1.4,func(t:float,u:float):
		hide_ui()
		var row:Array = beat.charts[game.uid]
		for k in row.size():
			if not game.crew[1].seen.has(k) and beat.beat(game)>=row[k][0]-.03: beat.press(row[k][1])
		c.played = 3.8+t
		c.position = Vector3(.52,-.72+.05*sin(t*2.),.36-.04*u)
		c.rotation = Vector3(0,PI*.5+.35,.08*sin(t*2.))
		c.animate(DT)
		cam.fov = 58.
		cam.position = Vector3(-.28+.30*u,-.22+.08*u,-.42+.16*u)
		cam.look_at(room.global_transform*Vector3(1.232,-.07,.06),room.global_basis.y)
		cam.make_current())

func vista():
	await cabin("kryos_vista","vista",8,"passenger",130000.)
	var room:Node3D = f.cockpit.interior
	var c := buddy(room,2,"AWE")
	c.scale = Vector3.ONE*.36
	c.seated = true
	c.position = Vector3(0,-.335,.533)
	c.rotation.y = PI
	lit(c)
	cam.get_parent().remove_child(cam)
	room.add_child(cam)
	await film(1.5,func(t:float,u:float):
		hide_ui()
		c.gaze = Vector2(.7,.1)
		c.animate(DT)
		cam.fov = 72.-6.*u
		cam.position = Vector3(-.36+.22*u,.13,-.50+.05*u)
		cam.look_at(room.global_transform*Vector3(.30,-.02,.62),room.global_basis.y)
		cam.make_current())

func cockpit():
	# The pilot's place while the ship shakes on the way up.
	await flight("kryos_express","cockpit")
	daytime(30.)
	f.pilot.toggle(f)
	while r.altitude()<26000.: await physics_frame
	if not f.cockpit.active: f.cockpit.enable()
	cam.cull_mask = f.cockpit.camera.cull_mask
	await process_frame
	var room:Node3D = f.cockpit.interior
	cam.get_parent().remove_child(cam)
	room.add_child(cam)
	await film(1.5,func(t:float,u:float):
		hide_ui()
		cam.fov = 58.
		cam.position = Vector3(.05,.15,-.16)+shake(t,.006)
		cam.look_at(room.global_transform*(Vector3(-.05+.12*u,.06,.60)+shake(t+5,.014)),room.global_basis.y)
		cam.make_current())

func aurora():
	await flight("kryos_express","aurora")
	await upper()
	var fr := Terrain._frame(10.,40.)
	var up:Vector3 = fr[0]
	daytime(40.-62.)
	var nose:Vector3 = (fr[1]*.86+up*.5).normalized()
	var b := Basis(Quaternion(Vector3.UP,nose))
	await hold(up*(R+190000.),b)
	var start:Vector3 = r.position
	var side := nose.cross(up).normalized()
	await film(2.3,func(t:float,u:float):
		hide_ui()
		burn(0. if t<.30 else 1.)
		var go := maxf(0,t-.75)
		pose(start+nose*(go*go*3.2),b)
		look(start-nose*(8.2)+side*(6.2-.8*u)+up*(1.6)+shake(t,.05*float(t>.7)),start+nose*(2.4+go*go*2.6)-up*.4,up,62.,.12))

func tether():
	await eva_shot("tether",func(eva,p,axis:Vector3,t:float,u:float):
		eva.move(p,DT,Vector3(.06,.05,.22) if t<1.2 else Vector3.ZERO)
		var at:Vector3 = p.position+eva.BELT
		var a := 1.05-.55*u
		p.rotation = Vector3(.62+.10*sin(t*.9),PI+a+.15,.16*sin(t*.7))
		var away := 1.7+1.5*u
		aim_eva(eva,at+Vector3(sin(a)*away,away*(.80+.12*u),cos(a)*away),at+Vector3(-.15*u,.05,-.35*u),56.),3.6,[Vector3(1.2,.6,4.0)],false)

func orbiting():
	await eva_shot("orbiting",func(eva,p,axis:Vector3,t:float,u:float):
		eva.move(p,DT,Vector3(.30,.12,.22))
		p.rotation.y += DT*.6
		aim_eva(eva,axis+Vector3(6.9-1.6*u,5.9-.9*u,-6.6-.6*u),axis+Vector3(1.0,-1.9,-1.0),58.),1.9,[Vector3(4,0,1),Vector3(2.8,-1,-2.6),Vector3(-1.6,-2.2,-3.2)],true)

func aim_eva(eva,from:Vector3,at:Vector3,fov:float):
	cam.fov = fov
	cam.look_at_from_position(eva.rail.to_global(from),eva.rail.to_global(at),eva.rail.global_basis.y)
	cam.make_current()

func eva_shot(name:String,each:Callable,seconds:float,route:Array,around:bool):
	await flight("kryos_express",name)
	daytime(58.)
	var b = f.boarding
	var eva = b.eva
	f.launched = true
	r.freeze = true
	r.on_ground = false
	r.position = Vector3.UP*150000
	r.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+150000))
	r.throttle = 0
	for i in 5: await physics_frame
	b.enter_seat(b.hatches()[1].uid,"passenger")      # framed for the Horizon's hatch
	b.disembark()
	var p = b.player
	eva.key(b,KEY_E)
	var h = eva.cable.hull
	var axis := Vector3(h.heart.x,0,h.heart.y)
	b.set_physics_process(false)
	b.set_process(false)
	f.set_physics_process(false)
	for goal in [Vector3(1.2,.6,4.0)]+route:
		var g:Vector3 = goal if goal==Vector3(1.2,.6,4.0) else axis+goal
		for i in 1800:
			var way:Vector3 = g-p.position-eva.BELT
			if way.length()<.5: break
			p.jetpack.fuel = 1.
			p.jetpack.locked = false
			eva.move(p,1./60.,((way.limit_length(1.)*minf(3.,way.length()*.8+.4))-eva.drift).limit_length(1.))
	for i in 90: eva.move(p,1./60.,Vector3.ZERO)
	p.suit.mood = "AWE"
	await film(seconds,func(t:float,u:float):
		hide_ui()
		p.jetpack.fuel = 1.
		each.call(eva,p,axis,t,u))

func kryos_side(sun:float) -> Array:
	if not f.world.icy: f.switch_frame(true)
	var side := Vector3(-.75,-.62,.22).normalized()
	daytime(rad_to_deg(atan2(side.x,side.y))+sun)
	return [side,side.cross(Vector3.BACK).normalized()]

func fog():
	# The foggy moon grows behind the ship.
	await flight("kryos_express","fog")
	await upper()
	var k := kryos_side(-52.)
	var side:Vector3 = k[0]
	var east:Vector3 = k[1]
	var body:float = f.world.radius
	var away := (side+east*.10).normalized()
	var b := Basis(Quaternion(Vector3.UP,(away*.35-east*.94).normalized()))
	await hold(away*(body+118000.),b)
	var start:Vector3 = r.position
	await film(2.7,func(t:float,u:float):
		hide_ui()
		burn(.55)
		pose(start-away*t*14.+east*t*4.,b*Basis(Vector3.UP,t*.05))
		var from:Vector3 = start+away*(30.-6.*u)+east*(9.-5.*u)+Vector3(0,0,6.)
		look(from,start-away*60.+east*(1.-4.*u),Vector3.BACK,52.,.10-.12*u))

func ice():
	# A few metres over the frozen lakes, past the crystals.
	await flight("kryos_express","ice")
	await upper()
	var k := kryos_side(-57.)
	var side:Vector3 = k[0]
	var ahead:Vector3 = (k[1] as Vector3).rotated(side,.6)
	var right := ahead.cross(side).normalized()
	var body:float = f.world.radius
	await hold(side*(body+Terrain.frost(side)+60.))
	f.relief.settle(here(side*(body+Terrain.frost(side)+4.)))
	await film(1.6,func(t:float,u:float):
		hide_ui()
		var d := (side*body+ahead*(150.*u-10.)+right*(8.*sin(u*2.2)-9.)).normalized()
		var from := d*(body+Terrain.frost(d)+1.5+5.*u*u)
		burn(.8)
		pose(here(side*(body+Terrain.frost(side)+46.-26.*u)+ahead*215.-right*22.),Basis(Quaternion(Vector3.UP,side)))
		look(here(from),here(from+ahead*100.-side*(5.-3.*u)),side,60.,.13*sin(u*3.4)-.05))

func flat_ice() -> Vector3:
	# Level ground with something to look at behind it.
	return Vector3.UP

func touchdown():
	home_sky(17.)
	await flight("kryos_express","touchdown")
	await upper()
	if not f.world.icy: f.switch_frame(true)
	f.world.origin = Vector3i.ZERO
	r = f.rocket
	r.toggle_legs()
	r.stack.hardware.step(2.)
	daytime(52.)
	var low:float = r.stack.hardware.lowest_y()
	var ground:float = Terrain.frost(Vector3.UP)
	r.freeze = true
	r.position = Vector3.UP*(26.-low)
	r.linear_velocity = Vector3.ZERO
	r.reset_physics_interpolation()
	for i in 20: await physics_frame
	f.set_physics_process(false)
	var base := on_ground(Vector3.ZERO)
	var from := on_ground(Vector3(21.,0,5.5))+Vector3.UP*1.1
	f.relief.settle(from)
	await film(2.7,func(t:float,u:float):
		hide_ui()
		var h := maxf(.02,15.*pow(1.-minf(1.,t/2.0),1.75))
		pose(base+Vector3.UP*(h-low),Basis(Vector3.UP,.5))
		burn(.85 if t<2.0 else 0.)
		look(from+Vector3(-2.4*u,.1*u,-1.4*u)+shake(t,.07*float(t<2.0)),base+Vector3(0,5.2+h*.55,0),Vector3.UP,58.))

## Kryos where Chubterra hangs `high` degrees over the landing site, towards -X.
func home_sky(high:float):
	var body = System.KRYOS
	var phase:float = 90.+high-float(body.get_meta("phase"))
	nav.world_seconds = fposmod(phase,360.)/360.*System.period(body)

func landed_ship():
	if not f.world.icy: f.switch_frame(true)
	f.world.origin = Vector3i.ZERO
	r = f.rocket
	r.toggle_legs()
	r.stack.hardware.step(2.)
	r.freeze = true
	r.position = Vector3.UP*(1.-r.stack.hardware.lowest_y())
	r.linear_velocity = Vector3.ZERO
	r.reset_physics_interpolation()
	for i in 20: await physics_frame
	f.set_physics_process(false)
	stand = on_ground(Vector3.ZERO)-Vector3.UP*r.stack.hardware.lowest_y()
	pose(stand,Basis(Vector3.UP,.5))
	burn(0.)
	for k in 45: await process_frame
var stand := Vector3.ZERO

func on_ground(p:Vector3) -> Vector3:
	return p-Vector3.UP*f.ground.agl(p)

func steps():
	# First steps: one Chubz strides past the camera with the flag.
	home_sky(15.)
	await flight("kryos_express","steps")
	await upper()
	await landed_ship()
	daytime(47.)
	f.relief.settle(on_ground(Vector3(6,0,14))+Vector3.UP*2.)
	var c := buddy(f,0,"JOY")
	c.scale = Vector3.ONE*.55
	var flag := Kit.prop(2,Color("ff993b"))
	c.hands[1].add_child(flag)
	flag.position = Vector3(0,-.15,0)
	c.equipped = true
	await film(1.5,func(t:float,u:float):
		hide_ui()
		burn(0.)
		pose(stand,Basis(Vector3.UP,.5))
		var p := Vector3(4.2+2.5*t,0,1.2+.5*t)
		c.global_position = on_ground(p)+Vector3.UP*.34*absf(sin(t*2.9))
		c.rotation.y = atan2(2.5,.5)
		c.stride = 1.
		c.phase += DT*7.
		c.animate(DT)
		flag.basis = c.hands[1].basis.orthonormalized().inverse()
		for i in range(2,14): flag.get_child(i).position.z = .055*sin(i*.62-t*5.)
		var eye := on_ground(Vector3(10.8,0,3.4-.5*u))+Vector3.UP*(.30+.10*u)
		look(eye,c.global_position+Vector3.UP*(.72+.5*(1.-u)),Vector3.UP,54.))

func finale():
	# Three friends dance under the home planet, the camera leaves them small.
	home_sky(19.)
	await flight("kryos_express","finale")
	await upper()
	await landed_ship()
	daytime(38.)
	f.relief.settle(on_ground(Vector3(6,0,14))+Vector3.UP*4.)
	var list := []
	for i in 3:
		var c := buddy(f,i,"JOY")
		c.scale = Vector3.ONE*.55
		c.action = Kit.DANCE
		list.append(c)
	await film(4.3,func(t:float,u:float):
		hide_ui()
		for i in 3:
			var c = list[i]
			c.played = fmod(1.+t,Kit.DANCE_TIME-.1)
			c.global_position = on_ground(Vector3(8.0-.45*absf(i-1),0,-1.6+1.15*i))
			c.rotation.y = PI*.5-.1
			c.animate(DT)
		burn(0.)
		pose(stand,Basis(Vector3.UP,.5))
		var w := u*u*(3.-2.*u)
		var eye := on_ground(Vector3(11.2+15.*w,0,.3+2.4*w))+Vector3.UP*(.60+2.3*w)
		look(eye,on_ground(Vector3(5.-5.*w,0,-.3))+Vector3.UP*(1.1+4.6*w),Vector3.UP,48.+7.*w))

func crash():
	# Not every landing is a good one.
	await flight("hopper","crash")
	daytime(45.)
	f.launched = true
	f._ignite()
	f.throttle_command = 0
	r.throttle = 0
	for row in r.stack.entries: row.active = false
	r.freeze = true
	for k in 4: await physics_frame
	var spot := Vector3(9,0,11)
	r.position = spot+Vector3(-11,33,-7)
	r.basis = Basis(Vector3(.3,0,-1).normalized(),1.0)
	r.reset_physics_interpolation()
	for k in 3: await physics_frame
	r.freeze = false
	r.linear_velocity = Vector3(16,-38,10)
	r.angular_velocity = Vector3(.4,1.,-2.2)
	live = true
	var last := [r.global_position]
	await film(1.7,func(t:float,u:float):
		hide_ui()
		if is_instance_valid(r) and not r.broken: last[0] = r.get_global_transform_interpolated().origin
		var hit := maxf(0,t-.75)
		look(spot+Vector3(4.5,1.5,14.5)+shake(t,.35*float(hit>0)*exp(-hit*2.5)),last[0]*Vector3(1,.92,1)+Vector3.UP*2.,Vector3.UP,64.))
	live = false
