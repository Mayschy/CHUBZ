extends "res://tools/check_boarding.gd"

func run():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var access = current_scene.boarding
	access.disembark()
	await ticks(12)
	var rider = access.player
	for code in [KEY_Q, KEY_E]:
		var error := 0.0
		var distance := 0.0
		await key(code,true)
		for i in 100:
			var eye: float = rider.camera.global_position.y
			var deck: float = access.lift.global_position.y
			await physics_frame
			var travel: float = access.lift.global_position.y-deck
			distance += travel
			error = maxf(error,absf(rider.camera.global_position.y-eye-travel))
		await key(code,false)
		check(error < .002 and (distance if code == KEY_E else -distance) > 1.,
			"Deck travel %.3f m, peak camera slip %.5f m" % [distance,error])
	quit(failures)
