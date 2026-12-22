extends SceneTree
## v0.0.34 planet, volcano, desert and pole gallery. Needs a renderer (lavapipe is fine):
## VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json xvfb-run -a -s "-screen 0 1280x720x24" \
##   godot --path . --audio-driver Dummy --resolution 960x540 --script res://tools/world_shots.gd -- \
##   [--out <dir>] [--only p400,volcano] [--time]
## --time also prints the median frame time of each view (compare on one machine only).
## The views are fixed in planet coordinates, so two runs always compare.

const R := Terrain.RADIUS
var f
var nav: Node
var t := Terrain.main()
var cam := Camera3D.new()
var out := ProjectSettings.globalize_path("res://builds/world_shots/")
var only: PackedStringArray = []

## Planet views: [lat, lon, km above the datum, sun longitude from there, look: 0 centre .. 1 horizon, fov].
## The sun stands over the equator; "sun" is its longitude minus the viewer's.
const ORBIT := {
	"p1000": [16.0,20.0,1000.0,-38.0,0.0,50.0],
	"p400": [22.0,50.0,400.0,-42.0,.55,60.0],
	"p120": [30.0,-38.0,120.0,-48.0,.86,64.0],
	"desert120": [19.0,80.0,130.0,-55.0,.5,64.0],
	"terminator": [20.0,-50.0,500.0,-88.0,.30,60.0],
	"night": [34.0,-60.0,400.0,-158.0,.62,60.0],
	"north": [74.0,40.0,420.0,20.0,.2,60.0],
	"south": [-76.0,10.0,420.0,-10.0,.2,60.0],
	"a70": [36.0,-52.0,70.0,-45.0,.90,66.0],
	"low62": [8.0,16.0,62.0,-45.0,.35,60.0],
	"low75": [8.0,16.0,75.0,-45.0,.62,66.0],
	"a40": [36.0,-52.0,40.0,-45.0,.93,66.0],
	"a22": [36.0,-52.0,22.0,-45.0,.95,66.0],
	"a15": [36.0,-52.0,15.0,-45.0,.95,66.0],
	"b12": [36.0,-52.0,12.0,-45.0,.95,66.0],
	"b18": [36.0,-52.0,18.0,-45.0,.95,66.0],
	"b235": [36.0,-52.0,23.5,-45.0,.95,66.0],
	"b245": [36.0,-52.0,24.5,-45.0,.95,66.0],
	"b30": [36.0,-52.0,30.0,-45.0,.95,66.0],
	"glint": [2.0,-8.0,300.0,-60.0,.72,60.0],
}
## Ground views: [target dir/lat-lon, camera distance m, height over target m, bearing from the
## sun's side deg, fov, sun longitude minus the target's]. 90 puts the light across the view.
const LOCAL := {
	"volcano": ["v1",9500.0,900.0,70.0,56.0,-40.0],
	"crater": ["v1",1700.0,900.0,60.0,62.0,-40.0],
	"volcano_night": ["v1",6500.0,1500.0,70.0,56.0,-165.0],
	"crater_night": ["v1",1700.0,900.0,60.0,62.0,-165.0],
	"caldera": ["v0",1500.0,700.0,200.0,62.0,-40.0],
	"desert": [Vector2(19.0,85.4),1500.0,330.0,75.0,58.0,-68.0],
	"dunes": [Vector2(19.0,85.4),260.0,40.0,80.0,62.0,-68.0],
	"mesa": ["mesa",1500.0,60.0,0.0,58.0,-20.0],
	"polar_n": [Vector2(66.0,60.0),2600.0,420.0,75.0,58.0,0.0],
	"polar_ground": [Vector2(75.0,20.0),160.0,22.0,75.0,64.0,0.0],
	"cliffs": ["cliff",1100.0,230.0,0.0,58.0,0.0],
	"sea_ice": [Vector2(58.0,18.0),1500.0,420.0,70.0,58.0,0.0],
	"polar_s": [Vector2(-78.0,0.0),2600.0,420.0,75.0,58.0,0.0],
	"aurora": [Vector2(68.0,20.0),900.0,60.0,100.0,75.0,178.0],
	"home": [Vector2(6.0,9.0),3000.0,600.0,75.0,58.0,-40.0],
}


## Kryos: [metres above the ground, look 0 centre .. 1 limb, fov, sun longitude from there, bearing].
const Kryos := preload("res://scripts/flight/celestial_system.gd")
const KRYOS := {
	"kryos_200": [180000.0,.25,42.0,-52.0,.6],
	"kryos_orbit": [30000.0,.80,62.0,-62.0,.6],
	"kryos_15": [15000.0,.86,62.0,-50.0,.6],
	"kryos_air": [420.0,.90,60.0,-50.0,.6],
	"kryos_day": [9.0,.97,66.0,-50.0,.6],
	"kryos_dusk": [9.0,.97,66.0,-84.0,.6],
}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--only")
	if i>=0 and i+1<args.size(): only = args[i+1].split(",")
	i = args.find("--out")
	if i>=0 and i+1<args.size(): out = args[i+1].trim_suffix("/")+"/"
	DirAccess.make_dir_recursive_absolute(out)
	run.call_deferred()


func scene(p: Vector3) -> Vector3:
	return f.world.local(PackedFloat64Array([p.x,p.y,p.z]))


## Sun above a longitude (degrees), set without saving the player's options.
func daytime(lon: float) -> void:
	nav.day_offset = fposmod(.25-lon/360.0,1.0)-nav.world_seconds/nav.DAY_SECONDS


## CPU time of this process: with a software renderer it does not depend on what else runs.
func cpu_ms() -> float:
	var text := []
	OS.execute("cat",["/proc/%d/stat" % OS.get_process_id()],text)
	var row := String(text[0]).get_slice(")",1).split(" ",false)
	return (float(row[11])+float(row[12]))*10.0 if row.size()>12 else 0.0


func view(name: String, from: Vector3, to: Vector3, fov: float) -> void:
	var up := from.normalized()
	# The frozen rocket goes with the camera: it carries the floating origin.
	f.rocket.freeze = true
	f.rocket.position = scene(from+(from-to).normalized()*300.0+up*600.0)
	f.rocket.linear_velocity = Vector3.ZERO
	f.rocket.reset_physics_interpolation()
	for k in 4: await physics_frame
	cam.fov = fov
	cam.near = .5
	cam.far = 220000
	cam.global_transform = Transform3D(Basis(),scene(from)).looking_at(scene(to),up if absf(up.dot((to-from).normalized()))<.99 else Vector3.BACK)
	cam.current = true
	f.relief.settle(cam.global_position)
	for k in 3: await process_frame
	cam.global_transform = Transform3D(Basis(),scene(from)).looking_at(scene(to),up if absf(up.dot((to-from).normalized()))<.99 else Vector3.BACK)
	f.relief.settle(cam.global_position)
	for layer in f.find_children("*","CanvasLayer",true,false):
		layer.visible = false
	for k in 5: await process_frame
	if "--time" in OS.get_cmdline_user_args():
		var ms := []
		var last := Time.get_ticks_usec()
		var cpu := cpu_ms()
		for k in 14:
			await process_frame
			ms.append((Time.get_ticks_usec()-last)*.001)
			last = Time.get_ticks_usec()
		ms.sort()
		print("time %s %.0f ms, cpu %.0f ms per frame" % [name,ms[7],(cpu_ms()-cpu)/14.0])
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+name+".png")
	print("shot ",name)


func orbit(name: String) -> void:
	var s: Array = ORBIT[name]
	var fr := Terrain._frame(s[0],s[1])
	var up: Vector3 = fr[0]
	daytime(s[1]+s[3])
	var from: Vector3 = up*(R+s[2]*1000.0)
	# Look between straight down and the limb, along the bearing away from the sun.
	var sun: Vector3 = nav.solar_dir()
	var flat := -(sun-up*sun.dot(up)).normalized()
	flat = flat.rotated(up,.7)
	var limb := asin(R/from.length())
	var a := limb*float(s[4])
	await view(name,from,from+(-up*cos(a)+flat*sin(a))*1000.0,s[5])


func local(name: String) -> void:
	var s: Array = LOCAL[name]
	var d: Vector3
	var turn: float = s[3]
	var back := Vector3.ZERO
	if s[0] is Vector2:
		d = Terrain._frame(s[0].x,s[0].y)[0]
	elif s[0]=="mesa":
		# The tallest canyon wall around the desert centre, seen from its foot.
		var best := 0.0
		for i in 60:
			for j in 60:
				var q: Vector3 = (t.desert_c*R+t.desert_e*(i-30)*700.0+t.desert_n*(j-30)*700.0).normalized()
				var e := t.elevation_v(q*R)
				for dir in [t.desert_e,-t.desert_e,t.desert_n,-t.desert_n]:
					var drop: float = e-t.elevation_v(q*R+dir*700.0)
					if drop>best and e-t.elevation_v(q*R+dir*1700.0)>drop*.9:
						best = drop
						d = q
						back = dir
	elif s[0]=="cliff":
		# Walk north until the ice sheet's edge jumps, then face the wall.
		var fr := Terrain._frame(70.5,20.0)
		d = fr[0]
		var last := INF
		for i in 200:
			var q: Vector3 = (fr[0]*R+fr[2]*(-10000.0+i*100.0)).normalized()
			var e := t.elevation_v(q*R)
			if e-last>60.0:
				d = q
				break
			last = e
		back = -fr[2]
	else:
		d = t.volcanoes[int(String(s[0]).substr(1))][0]
	daytime(rad_to_deg(atan2(d.x,d.y))+s[5])
	var sun: Vector3 = nav.solar_dir()
	if back==Vector3.ZERO:
		back = (sun-d*sun.dot(d)).normalized().rotated(d,deg_to_rad(turn))
	var level := maxf(t.elevation_v(d*R),Terrain.SEA)
	var to := d*(R+level)
	var from := (to+back*float(s[1])).normalized()
	from *= maxf(R+level+float(s[2]),R+maxf(t.elevation_v(from*R),Terrain.SEA)+12.0)
	await view(name,from,to,s[4])


func run() -> void:
	nav = root.get_node("Navigation")
	nav.weather_seed = 275
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	for k in 5: await physics_frame
	f.add_child(cam)
	f._ignite()
	f.throttle_command = 0
	f.rocket.throttle = 0
	for row in f.rocket.stack.entries: row.active = false
	f.rocket.hide()
	for k in 400:
		if f.camera_rig.globe_ready and f.camera_rig.get("relief_ready")!=false: break
		await process_frame
	print("globe ",f.camera_rig.globe_ready)
	for name in ORBIT:
		if only.is_empty() or only.has(name): await orbit(name)
	for name in LOCAL:
		if only.is_empty() or only.has(name): await local(name)
	# Away from the planet, the sun behind the camera: [look (planet frame), fov].
	var sky := {
		"space": [Vector3(-.2,.95,-.45),64.0],
		"milky": [Vector3(.80,.58,.02),64.0],
		"milky_far": [Vector3(-.80,-.58,-.02),64.0],
		"nebula_teal": [Vector3(-.62,.30,.72),50.0],
		"nebula_rose": [Vector3(.30,-.86,-.42),50.0],
		"nebula_amber": [Vector3(.55,.18,-.82),50.0],
	}
	for name in sky:
		if only.is_empty() or only.has(name):
			var look: Vector3 = sky[name][0].normalized()
			daytime(rad_to_deg(atan2(-look.x,-look.y)))
			await view(name,look*(R+400000.0),look*(R+500000.0)+Vector3(0,0,1),sky[name][1])
	for name in ["night_sky","night_low"]:
		if only.is_empty() or only.has(name):
			var spot := Vector3(.80,.58,.10).normalized()
			daytime(rad_to_deg(atan2(-spot.x,-spot.y)))
			var tall := spot*(R+maxf(t.elevation_v(spot*R),Terrain.SEA)+30.0)
			var flat := spot.cross(Vector3.BACK).normalized()
			await view(name,tall,tall+(flat+spot*(.75 if name=="night_sky" else .28))*1000.0,70.0)
	# Kryos from Chubterra's side, then in its own frame.
	if only.has("kryos_far"):
		var moon: Vector3 = Kryos.position(preload("res://data/kryos.tres"),nav.world_seconds)
		daytime(rad_to_deg(atan2(-moon.x,-moon.y))+62.0)
		var from: Vector3 = moon.normalized()*(R+300000.0)
		await view("kryos_far",from,from+moon,12.0)
	for name in KRYOS:
		if not only.has(name): continue
		if not f.world.icy: f.switch_frame(true)
		var k: Array = KRYOS[name]
		var body: float = f.world.radius
		var side := Vector3(-.75,-.62,.22).normalized()
		daytime(rad_to_deg(atan2(side.x,side.y))+k[3])
		var ahead := side.cross(Vector3.BACK).normalized().rotated(side,k[4])
		var from: Vector3 = side*(body+k[0]+(Terrain.frost(side) if k[0]<1000.0 else 0.0))
		var limb := asin(body/from.length())*float(k[1])
		await view(name,from,from+(ahead*sin(limb)-side*cos(limb))*1000.0,k[2])
	if only.has("kryos_cliff"):
		if not f.world.icy: f.switch_frame(true)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var best := 0.0
		var top := Vector3.UP
		var down := Vector3.RIGHT
		for i in 6000:
			var q := Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized()
			var way := q.cross(Vector3(rng.randfn(),rng.randfn(),rng.randfn())).normalized()
			var drop := Terrain.frost(q)-Terrain.frost(q+way*.006)
			if drop>best:
				best = drop
				top = q
				down = way
		daytime(rad_to_deg(atan2(top.x,top.y))-48.0)
		var foot := (top+down*.014).normalized()
		await view("kryos_cliff",foot*(f.world.radius+Terrain.frost(foot)+40.0),top*(f.world.radius+Terrain.frost(top)-60.0),58.0)
	if only.has("kryos_home"):
		# Chubterra as it hangs over Kryos.
		if not f.world.icy: f.switch_frame(true)
		var home: Vector3 = -Kryos.position(preload("res://data/kryos.tres"),nav.world_seconds).normalized()
		var from: Vector3 = (home+Vector3(0,0,1.2)).normalized()*(f.world.radius+20000.0)
		daytime(rad_to_deg(atan2(-home.x,-home.y))+70.0)
		await view("kryos_home",from,from+home*1000.0,34.0)
	if only.has("map"):
		f.boarding.enter_seat(f.boarding.hatches()[0].uid,"pilot")
		await physics_frame
		for layer in f.find_children("*","CanvasLayer",true,false): layer.visible = true
		f.chart.show()
		for k in 30: await process_frame
		root.get_texture().get_image().save_png(out+"map.png")
	quit()
