extends SceneTree
## Pad: biome music until the engine starts, then the launch track at once. A landing burn keeps the biome.
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)

func run():
	root.get_node("Workshop").decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	var sound = root.get_node("Navigation").sound
	for i in 300: await process_frame
	check(sound.jukebox.track=="forest" and not sound.liftoff,"Biome music on the pad (%s)" % sound.jukebox.track)
	f._manual_stage()
	var ticks := 0
	while f.rocket.delivered_thrust<=0 and ticks<330:      # 3 s on the clamps first
		ticks += 1
		await physics_frame
	for i in 6: await process_frame
	check(sound.jukebox.zone=="ascent" and sound.jukebox.track in ["liftoff","ascent"],"Engine start brings the launch track (%s)" % sound.jukebox.track)
	for i in 180: await process_frame
	check(sound.jukebox.deck_gain[sound.jukebox.track]>.95,"It is at full level within three seconds")
	check(f.rocket.altitude()<6000 and sound.liftoff,"Still low, track holds")
	# The same rules on a fake flight: burn out and fall, then a landing burn.
	var code := GDScript.new()
	code.source_code = "extends Node\nvar world\nvar launched := true\nvar rocket\nvar telemetry\n"
	code.reload()
	var scene: Node = code.new()
	var hull := GDScript.new()
	hull.source_code = "extends RefCounted\nvar delivered_thrust := 0.\nvar broken := false\nvar on_ground := false\nvar high := 900.\nfunc altitude(): return high\n"
	hull.reload()
	scene.world = f.world
	scene.rocket = hull.new()
	scene.telemetry = {"velocity":Vector3(0,-40,0),"up":Vector3.UP}
	check(not sound.lifting(scene),"Falling with a dead engine returns the biome")
	scene.rocket.delivered_thrust = 9000.
	check(not sound.lifting(scene),"A landing burn does not start it")
	scene.telemetry.velocity = Vector3.ZERO
	check(not sound.lifting(scene),"Nor does touching down with the engine on")
	scene.free()
	print("Failures: ",failures)
	quit(failures)
