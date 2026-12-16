extends SceneTree

var failures := 0

func _init():
	run.call_deferred()

func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok:
		failures += 1

func run():
	var nav = root.get_node("Navigation")
	var sound = nav.sound
	sound.volume_changed("music",22)
	sound.volume_changed("effects",70)
	var seen := {}
	for player in sound.voices:
		var kind: String = sound.voices[player]
		if seen.has(kind): continue
		seen[kind] = true
		var pcm: PackedByteArray = player.stream.data
		var peak := 0
		for i in range(0,pcm.size(),2):
			peak = maxi(peak,absi(pcm.decode_s16(i)))
		check(peak>1000 and peak<32767,kind+" PCM peak "+str(peak))
	change_scene_to_file(nav.HALL)
	await scene_changed
	var scene := current_scene
	scene.player.forced_move = Vector2(0,-1)
	for i in 90: await physics_frame
	check(sound.mode=="hall" and sound.boot.volume_linear>0,"Hall and footsteps")
	sound.volume_changed("effects",0)
	check(sound.boot.volume_linear<.0001,"Mute effects")
	sound.volume_changed("effects",70)
	nav.settings()
	check(nav.overlay.find_children("*","HSlider",true,false).size()==2,"Volume controls")
	nav.resume()
	change_scene_to_file(nav.PAD)
	await scene_changed
	current_scene._ignite()
	for i in 12: await physics_frame
	check(sound.mode=="flight" and sound.stage==1 and sound.roar.volume_linear>0,"Ignition and flight")
	var b: RocketBody = current_scene.rocket
	b.position.y = b.world.top+100
	for i in 6: await process_frame
	check(sound.mode=="space","Space score")
	sound.volume_changed("music",0)
	for player in sound.melody+sound.chord:
		if player.volume_linear>.0001: failures += 1
	print("Audio failures ",failures)
	quit(int(failures>0))
