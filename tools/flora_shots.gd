extends SceneTree
## v0.0.22 flora: in-game views of the vegetation (launch scene, real terrain).
## Needs a rendering driver (lavapipe is fine, ~2 min a frame):
## VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1280x720x24" \
##   godot --path . --audio-driver Dummy --resolution 1280x720 --script res://tools/flora_shots.gd -- --shot=forest,meadow,desert,snow,alpine
## Desert, snow and alpine force the biome (Terrain.biome() may still be a
## stub) and, for desert and snow, paint the ground flat for the picture only.

var f
var plain: Material
var cam := Camera3D.new()
var out := ProjectSettings.globalize_path("res://builds/v22_flora/")


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	run.call_deferred()


func ticks(n: int) -> void:
	for i in n:
		await physics_frame


func shot(name: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out+name+".png")
	print("shot ",name)


func run() -> void:
	var shots := ["forest","meadow"]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shots = Array(arg.get_slice("=",1).split(","))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	await ticks(20)
	plain = f.relief.levels[0].material_override
	for node in f.find_children("*","CanvasLayer",true,false):
		node.visible = false
	cam.far = 40000
	cam.fov = 62
	f.add_child(cam)
	cam.current = true
	for name in shots:
		match name:
			"forest":
				# From the grass by the pad out into the trees; keep the
				# first 10 m in front of the lens free of trunks.
				var land: Node = f.find_children("*","Node3D",true,false).filter(func(n): return "poses" in n)[0]
				var target := Vector3(52,4.5,118)
				for x in [8.0,4.0,12.0,0.0,16.0,20.0]:
					cam.position = Vector3(x,1.9,26)
					var clear := true
					for t: Transform3D in land.poses.trunks:
						var d := Vector3(t.origin.x,1.9,t.origin.z)-cam.position
						var ahead := (target-cam.position).normalized()
						if d.length() < 11.0 and d.normalized().dot(ahead) > .6:
							clear = false
					if clear:
						break
				cam.look_at(target)
				await settle()
				await shot("flora_forest")
			"meadow":
				await visit(find_spot(30,180,46,true),Terrain.Biome.TEMPERATE,null,1.3,"flowers",7.0,.1)
				await shot("flora_meadow")
			"desert":
				await visit(find_spot(30,250,52,false),Terrain.Biome.DESERT,Color("#d9b27c"),1.8,"cactus",12.0,1.6)
				await shot("flora_desert")
			"snow":
				await visit(find_spot(30,250,58,false),Terrain.Biome.SNOW,Color("#eef3f7"),1.8,"spruce_snow",15.0,2.6)
				await shot("flora_snow")
			"alpine":
				await visit(find_spot(500,800,64,false),Terrain.Biome.ALPINE,null,1.8,"pine",13.0,2.0)
				await shot("flora_alpine")
	quit()


func settle() -> void:
	for i in 3:
		f.relief.follow(cam.global_position)
		await ticks(2)
	f.relief.settle(cam.global_position)
	await ticks(4)


## Spot at `km` or beyond, outside the locked zone, elevation in [lo, hi] and
## gentle; with `bloom`, where the grass layer would put flower spots.
func find_spot(lo: float, hi: float, km: float, bloom: bool) -> Vector3:
	var t := Terrain.main()
	var noise := FastNoiseLite.new()
	noise.seed = 4127
	noise.frequency = 1.0/70.0
	for k in 20000:
		var a := (km*1000.0+k*11.0)/Terrain.RADIUS
		var b := k*.37
		var d := Vector3(sin(a)*cos(b),cos(a),sin(a)*sin(b))*Terrain.RADIUS
		if Terrain.locked(d.x,d.y,d.z) > 0.0:
			continue
		var e := t.elevation_v(d)
		if e < lo or e > hi:
			continue
		var east := d.cross(Vector3.UP).normalized()*6
		var north := d.cross(east).normalized()*6
		if absf(t.elevation_v(d+east)-e)+absf(t.elevation_v(d+north)-e) > .5:
			continue
		if bloom and noise.get_noise_3d(d.x,d.y,d.z)*1.6 < .75:
			continue
		return d
	return Vector3(0,1,0).rotated(Vector3.RIGHT,km*1000.0/Terrain.RADIUS)*Terrain.RADIUS


func visit(spot: Vector3, biome: int, ground, eye: float, hero: String, reach: float, aim: float) -> void:
	print("spot ",spot.normalized()," elevation ",Terrain.main().elevation_v(spot)," km ",Terrain.pad_distance(spot.x,spot.y,spot.z)/1000.0)
	var b: RocketBody = f.rocket
	var up := spot.normalized()
	var e := Terrain.main().elevation_v(spot)
	b.freeze = true
	b.visible = false
	b.basis = Basis(Quaternion(Vector3.UP,up))
	b.position = up*(Terrain.RADIUS+e+2.0)-Vector3(f.world.origin)-Vector3.UP*Terrain.RADIUS
	b.reset_physics_interpolation()
	await ticks(10)
	f.relief.flora.force_biome = biome
	f.relief.grass_cell = Vector2i(1<<30,0)
	f.relief.scatter_cell = Vector2i(1<<30,0)
	for level in f.relief.levels:
		if ground == null:
			level.material_override = plain
		else:
			var paint := StandardMaterial3D.new()
			paint.albedo_color = ground
			paint.roughness = .95
			var tex := NoiseTexture2D.new()
			tex.noise = FastNoiseLite.new()
			tex.noise.frequency = .02
			tex.seamless = true
			tex.color_ramp = Gradient.new()
			tex.color_ramp.set_color(0,Color(.9,.9,.9))
			tex.color_ramp.set_color(1,Color(1.05,1.05,1.05))
			paint.albedo_texture = tex
			paint.uv1_triplanar = true
			paint.uv1_world_triplanar = true
			paint.uv1_scale = Vector3.ONE*.02
			level.material_override = paint
	# Camera: eye height above the ground, looking along the local east.
	var p: Vector3 = f.world.local(PackedFloat64Array([spot.x/spot.length()*(Terrain.RADIUS+e+eye),spot.y/spot.length()*(Terrain.RADIUS+e+eye),spot.z/spot.length()*(Terrain.RADIUS+e+eye)]))
	var east := up.cross(Vector3.FORWARD).normalized()
	var ahead := east.rotated(up,.6)
	cam.position = p
	cam.look_at(p+ahead*10.0,up)
	await settle()
	# Frame the nearest `hero` model from `reach` metres, the camera on the
	# side it already looks from.
	var batch: MultiMesh = f.relief.scatter[hero].multimesh
	var best := Vector3.INF
	for i in batch.instance_count:
		var at: Vector3 = f.relief.global_transform*batch.get_instance_transform(i).origin
		if at.distance_to(p) < best.distance_to(p):
			best = at
	if best == Vector3.INF:
		print("no ",hero," near the spot")
		return
	var back := (p-best)
	back -= up*back.dot(up)
	var from := best+back.normalized()*reach
	var w: PackedFloat64Array = f.world.planet(from)
	var dir := Vector3(w[0],w[1],w[2]).normalized()
	var floor_e := Terrain.main().elevation_v(dir*Terrain.RADIUS)
	var k := Terrain.RADIUS+floor_e+eye
	cam.position = f.world.local(PackedFloat64Array([dir.x*k,dir.y*k,dir.z*k]))
	cam.look_at(best+up*aim,up)
	await settle()
	print("framed ",hero," at ",best.distance_to(cam.position)," m")
