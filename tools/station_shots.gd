extends SceneTree
## v0.0.20 station gallery. Needs a renderer (not --headless), e.g. lavapipe:
## VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1280x720x24" \
##   godot --path . --audio-driver Dummy --resolution 1280x720 --script res://tools/station_shots.gd -- [--only refuel,complete,beacon]
## Writes builds/v20_station/*.png (not in git).

var f
var out := ProjectSettings.globalize_path("res://builds/v20_station/")
var cam := Camera3D.new()
var only: PackedStringArray = []


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var args := OS.get_cmdline_user_args()
	var i := args.find("--only")
	if i >= 0 and i + 1 < args.size():
		only = args[i + 1].split(",")
	run.call_deferred()


func ticks(n: int) -> void:
	for i in n:
		await physics_frame


func wanted(name: String) -> bool:
	return only.is_empty() or only.has(name)


func shot(name: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + name + ".png")
	print("shot ", name)


func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


## Camera in the station's local frame (pad centre, y up).
func look(from: Vector3, at: Vector3, fov := 62.0) -> void:
	var site: Node3D = f.station.sites[0].node
	var a: Vector3 = site.to_global(from)
	var b: Vector3 = site.to_global(at)
	cam.fov = fov
	cam.far = 60000
	cam.global_transform = Transform3D(Basis(), a).looking_at(b, site.global_basis.y)
	cam.current = true
	f.relief.settle(cam.global_position)


func run() -> void:
	var workshop = root.get_node("Workshop")
	var nav = root.get_node("Navigation")
	nav.set_time(1)
	Contracts.reset()
	Contracts.accept(&"supply_kettle")
	var rows := []
	var y := 0.0
	for id in ["engine", "tank", "cargo", "capsule"]:
		var h: float = workshop.CATALOG[id].height
		rows.append(workshop.item(id, Vector3.UP * (y + h / 2)))
		y += h
	workshop.layout = rows
	workshop.stages = 1
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	await ticks(10)
	f.add_child(cam)
	# Land on Kettle Flats.
	var b: RocketBody = f.rocket
	f._ignite()
	f.throttle_command = 0
	b.throttle = 0
	for row in b.stack.entries:
		row.active = false
	var s: Dictionary = Stations.by_id(&"kettle")
	var d := Stations.direction(s)
	var r: float = Terrain.RADIUS + float(s.level) + .4
	var origin: Vector3i = f.world.origin
	b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, d)), Vector3(d.x * r - origin.x, d.y * r - Terrain.RADIUS - origin.y, d.z * r - origin.z))
	b.linear_velocity = -d * .5
	b.residual = Vector3.ZERO
	b.reset_physics_interpolation()
	for i in 600:
		await physics_frame
		if f.boarding.can_exit():
			break
	await ticks(30)
	print("landed ", f.finished, " ", f.success, " site ", f.station.site_at(b.global_position))
	f.mission.hide()
	f.boarding.disembark()
	await ticks(20)
	var player: CharacterBody3D = f.boarding.player
	var site: Node3D = f.station.sites[0].node
	if wanted("refuel"):
		b.fuel = b.liquid_capacity() * .15
		player.global_position = site.to_global(StationSite.PUMP + Vector3(1.3, .05, .4))
		player.look_at(site.to_global(StationSite.PUMP + Vector3(0, .9, 0)), site.global_basis.y)
		player.rotate_object_local(Vector3.UP, PI)
		player.reset_physics_interpolation()
		await ticks(10)
		key(KEY_E, true)
		await ticks(150)
		look(Vector3(-46, 5.0, 17), Vector3(-20, 1.0, -2), 62)
		await ticks(8)
		await shot("station")
		look(Vector3(60, 46, 75), Vector3(-8, 0, -4), 58)
		await ticks(8)
		await shot("station_wide")
		key(KEY_E, false)
		await ticks(10)
	if wanted("complete"):
		var yard = f.cargo
		for pair in [["L", Vector3(4, 1, 8)], ["S", Vector3(6.5, 1, 7)]]:
			yard.spawn(pair[0], Transform3D(site.global_basis.rotated(site.global_basis.y, .4), site.to_global(pair[1])))
		player.global_position = site.to_global(Vector3(8, .05, 10))
		player.reset_physics_interpolation()
		for i in 240:
			await physics_frame
			if f.station.completions > 0:
				break
		await ticks(20)
		look(Vector3(18, 6, 24), Vector3(2, 1, 4), 60)
		await ticks(6)
		await shot("complete")
	if wanted("map"):
		f.station.banner_left = 0.0
		f.station.banner.hide()
		f.boarding.enter_seat(f.boarding.hatches()[0].uid, "pilot")
		await ticks(5)
		f.chart.show()
		for i in 40:
			await process_frame
		await shot("map_globe")
		f.chart.flat = true
		f.chart.refresh()
		for i in 10:
			await process_frame
		await shot("map_flat")
		f.chart.hide()
	if wanted("beacon"):
		f.station.banner_left = 0.0
		f.station.banner.hide()
		look(Vector3(-2400, 700, 1800), Vector3(0, 40, 0), 50)
		# The flight camera rig thins the fog with the height of the flight
		# camera (still on the ground here): do the same for this camera.
		var air := exp(-700.0 / 4500.0)
		RenderingServer.frame_pre_draw.connect(func():
			f.site.environment.fog_density = .00034 * air
			f.site.environment.volumetric_fog_density = .00065 * air)
		await ticks(20)
		await shot("beacon_day")
		nav.set_time(3)
		await ticks(30)
		await shot("beacon_night")
	quit()
