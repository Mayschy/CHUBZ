extends SceneTree
## v0.0.22 biome gallery. Needs a renderer (not --headless), e.g. lavapipe:
## VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1280x720x24" \
##   godot --path . --audio-driver Dummy --resolution 1280x720 --script res://tools/biome_shots.gd -- [--only desert,snow]
## Writes builds/v22_biome/*.png (not in git). Shots are set up in planet
## coordinates: latitude/longitude of a spot (map convention), then camera and
## target offsets east/north of it in metres and heights above the ground.

var f
var out := ProjectSettings.globalize_path("res://builds/v22_biome/")
var cam := Camera3D.new()
var only: PackedStringArray = []
var t := Terrain.main()
var air := -1.0
var haze := 1.0          # --haze <k>: scale the game's fog (proposals only)
var suffix := ""

## name: [lat, lon, camera [east, north, metres above ground], target [east, north, above ground], fov, time]
## Fixed shots. Others ("ice_cliffs", "alpine", "volcano", "globe") are found
## by search in run(): the camera stands on the sunny side of its subject.
## Aerial shots, as from a hopping rocket: [lat, lon, target east, target
## north (m), camera distance (m), camera height over the target (m), turn
## from the sun's bearing (deg), fov, time]. "ice_cliffs", "alpine" and
## "volcano" find their target (cliff edge, highest summit, biggest cone).
const SHOTS := {
	"desert": [19.0,86.0,-1800.0,300.0,4200.0,1300.0,75.0,58.0,1],
	"dunes": [19.0,86.0,-3000.0,1800.0,1500.0,380.0,-70.0,58.0,1],
	"sea_ice": [58.0,18.0,0.0,0.0,1500.0,520.0,70.0,58.0,1],
	"ice_cliffs": [70.5,20.0,0.0,0.0,3000.0,850.0,0.0,58.0,1],
	"alpine": [39.747,-63.905,0.0,0.0,7500.0,900.0,-40.0,58.0,1],
	"volcano": [0.0,0.0,0.0,0.0,10500.0,700.0,40.0,56.0,1],
	"hills": [14.0,30.0,0.0,0.0,4500.0,900.0,70.0,58.0,1],
	"globe": [0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,1],
}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var args := OS.get_cmdline_user_args()
	var i := args.find("--only")
	if i>=0 and i+1<args.size():
		only = args[i+1].split(",")
	var h := args.find("--haze")
	if h>=0 and h+1<args.size():
		haze = float(args[h+1])
		suffix = "_haze%s" % args[h+1]
	run.call_deferred()


func ticks(n: int) -> void:
	for k in n:
		await physics_frame


func shot(name: String) -> void:
	for layer in f.find_children("*","CanvasLayer",true,false):
		layer.visible = name.begins_with("globe")
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+name+suffix+".png")
	print("shot ",name)


## Planet point east/north of a lat/lon spot, `above` metres over the ground.
func spot(lat: float, lon: float, east: float, north: float, above: float) -> Vector3:
	var fr := Terrain._frame(lat,lon)
	var d: Vector3 = (fr[0]*Terrain.RADIUS+fr[1]*east+fr[2]*north).normalized()
	return d*(Terrain.RADIUS+maxf(t.elevation_v(d*Terrain.RADIUS),Terrain.SEA)+above)


func scene(p: Vector3) -> Vector3:
	return f.world.local(PackedFloat64Array([p.x,p.y,p.z]))


## Park the (frozen) rocket near the camera so the world origin follows.
func park(p: Vector3) -> void:
	var b: RocketBody = f.rocket
	var up := p.normalized()
	var at := up*(Terrain.RADIUS+maxf(t.elevation_v(p),Terrain.SEA)+600.0)
	b.freeze = true
	b.basis = Basis(Quaternion(Vector3.UP,up))
	b.position = scene(at)
	b.linear_velocity = Vector3.ZERO
	b.reset_physics_interpolation()


## Camera `away` metres from a ground point, on the side the sun shines
## from, `above` metres over the ground there (and never below the target).
func sunny(at: Vector3, sun: Vector3, away: float, above: float, lowest := 0.0, turn := 0.0) -> Vector3:
	var up := at.normalized()
	var flat := (sun-up*sun.dot(up)).normalized().rotated(up,deg_to_rad(turn))
	var p := (at+flat*away).normalized()*Terrain.RADIUS
	return p.normalized()*(Terrain.RADIUS+maxf(maxf(t.elevation_v(p),Terrain.SEA)+above,lowest))


## The north ice sheet's edge near a lat/lon: walk north until the ground
## jumps, stand 1.3 km in front of it on the low side.
func cliff(lat: float, lon: float) -> Array:
	var fr := Terrain._frame(lat,lon)
	for k in 40:
		var u := -6000.0+k*300.0
		var prev := INF
		for i in 120:
			var v := -6000.0+i*100.0
			var d: Vector3 = (fr[0]*Terrain.RADIUS+fr[1]*u+fr[2]*v).normalized()*Terrain.RADIUS
			var e := t.elevation_v(d)
			if prev!=INF and e-prev>25.0:
				var foot := spot(lat,lon,u,v-1300.0,35.0)
				var top := spot(lat,lon,u+250.0,v+700.0,40.0)
				print("  cliff at %.0f, %.0f m: %.0f m tall" % [u,v,t.elevation_v(top)-t.elevation_v(foot)])
				return [foot,top]
			prev = e
	return [spot(lat,lon,0,-1500,60),spot(lat,lon,0,1500,60)]


## The map's globe view (baked sheets), from the pilot's seat.
func globe() -> void:
	f.boarding.enter_seat(f.boarding.hatches()[0].uid,"pilot")
	await ticks(5)
	cam.current = false
	f.chart.show()
	for k in 60:
		await process_frame
	await shot("globe")
	f.chart.flat = true
	f.chart.refresh()
	for k in 10:
		await process_frame
	await shot("globe_flat")
	f.chart.hide()


func frame(name: String, from: Vector3, to: Vector3, fov: float, time: int) -> void:
	root.get_node("Navigation").set_time(time)
	park(from)
	await ticks(4)
	var a := scene(from)
	var b := scene(to)
	cam.fov = fov
	cam.near = .5
	cam.far = 120000
	cam.global_transform = Transform3D(Basis(),a).looking_at(b,from.normalized())
	cam.current = true
	# Thin the fog with the camera height, like the flight camera does.
	air = exp(-(from.length()-Terrain.RADIUS)/4500.0)
	f.relief.settle(cam.global_position)
	await ticks(30)
	f.relief.settle(cam.global_position)
	await ticks(6)
	if "--debug" in OS.get_cmdline_user_args():
		var rel = f.relief
		print("  relief lowest %d builds %d visible %s anchor %s" % [rel.lowest,rel.builds,rel.visible,rel.anchor])
		var m: ArrayMesh = rel.levels[rel.lowest].mesh
		if m:
			var arr := m.surface_get_arrays(0)
			print("  fog ",f.site.environment.fog_density," vol ",f.site.environment.volumetric_fog_enabled," ",f.site.environment.volumetric_fog_density)
			var lo := 1.0
			var sun_lo := 1.0
			var sun_hi := -1.0
			var up: Vector3 = from.normalized()
			var sun: Vector3 = f.site.sun.global_basis.z
			for nn in arr[Mesh.ARRAY_NORMAL]:
				lo = minf(lo,nn.dot(up))
				sun_lo = minf(sun_lo,nn.dot(sun))
				sun_hi = maxf(sun_hi,nn.dot(sun))
			print("  normals min up %.3f  sun %.3f..%.3f  sun elev %.1f  energy %.2f" % [lo,sun_lo,sun_hi,rad_to_deg(asin(sun.dot(up))),f.site.sun.light_energy])
			print("  colours ",arr[Mesh.ARRAY_COLOR][0]," ",arr[Mesh.ARRAY_COLOR][500]," cam ",cam.global_position," relief pos ",rel.global_position)
	await shot(name)


func run() -> void:
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	await ticks(10)
	f.add_child(cam)
	RenderingServer.frame_pre_draw.connect(func():
		if "--nofog" in OS.get_cmdline_user_args():
			f.site.environment.fog_enabled = false
			f.site.environment.volumetric_fog_enabled = false
		if "--novol" in OS.get_cmdline_user_args():
			f.site.environment.volumetric_fog_enabled = false
		if air>=0.0 and is_instance_valid(f):
			f.site.environment.fog_density = .00034*air*haze
			f.site.environment.volumetric_fog_density = .00065*air*haze)
	f._ignite()
	f.throttle_command = 0
	f.rocket.throttle = 0
	for row in f.rocket.stack.entries:
		row.active = false
	# Vegetation belongs to the FLORA pass (biome-aware scatter): leave it out
	# here so the ground itself is judged (--trees keeps it).
	if not "--trees" in OS.get_cmdline_user_args():
		for kind in f.relief.scatter:
			f.relief.scatter[kind].visible = false
	f.mission.hide()
	for name in SHOTS:
		if not only.is_empty() and not only.has(name):
			continue
		var s: Array = SHOTS[name]
		var from: Vector3
		var to: Vector3
		if name=="globe":
			await globe()
			continue
		root.get_node("Navigation").set_time(s[8])
		var sun: Vector3 = f.site.sun.global_basis.z
		var target: Vector3
		var turn: float = s[6]
		if name=="volcano":
			target = t.volcanoes[0][0]*Terrain.RADIUS
		elif name=="alpine":
			target = Terrain._frame(s[0],s[1])[0]*Terrain.RADIUS
		elif name=="ice_cliffs":
			var pair := cliff(s[0],s[1])
			target = pair[1]
			# Look at the wall from the low side, whatever the sun does.
			var up: Vector3 = target.normalized()
			var back: Vector3 = (pair[0]-target)
			back = (back-up*back.dot(up)).normalized()
			var flat: Vector3 = (sun-up*sun.dot(up)).normalized()
			turn = rad_to_deg(flat.signed_angle_to(back,up))
		else:
			target = spot(s[0],s[1],s[2],s[3],0.0)
		var ground := maxf(t.elevation_v(target),Terrain.SEA)
		to = target.normalized()*(Terrain.RADIUS+ground)
		from = sunny(to,sun,s[4],0.0,ground+float(s[5]),turn)
		print(name," camera %.0f m above ground, biome %s" % [from.length()-Terrain.RADIUS-t.elevation_v(from),Terrain.Biome.keys()[t.biome_v(from)]])
		await frame(name,from,to,s[7],s[8])
	quit()
