extends "res://tools/check_net.gd"
## Run two headless instances with -- --role host/client --port 7797.


func host_run() -> void:
	session.nick = "WeatherHost"
	check(session.host(port)==OK,"Listen")
	nav.weather_seed = 270027
	nav.world_seconds = 160.0
	nav.day_offset = .61
	if not await until(func(): return session.players.size()==2,25):
		check(false,"Guest joined")
		return finish()
	var peer: int = session.players.keys().filter(func(id): return id!=1)[0]
	for step in 2:
		if step:
			nav.world_seconds += 1800.0
			nav.day_offset = .15
		await seconds(1.1)
		var data = await ask(peer,"world")
		if not data:
			check(false,"Guest replied")
			break
		var drift: float = absf(data[0]-nav.day_phase())*nav.DAY_SECONDS
		check(drift<.15 and data[1]==nav.weather_seed,"Clock drift %.3f s and seed"%drift)
		var fronts: Array = nav.sand.fronts
		var same: bool = fronts.size()==data[2].size()
		if same:
			for i in fronts.size():
				var a: Vector4 = fronts[i]
				var b: Vector4 = data[2][i]
				same = same and Vector3(a.x-b.x,a.y-b.y,a.z-b.z).length()*Terrain.RADIUS<1 and absf(a.w-b.w)<1
		check(same,"Storm positions and radii on guest")
	await ask(peer,"done")
	finish()


var done := false


func client_command(command: String, _args: Array):
	if command=="world":
		nav.set_time(0) # Guest cannot override host phase.
		return [nav.day_phase(),nav.weather_seed,nav.sand.fronts]
	done = true
	return true


func client_run() -> void:
	session.nick = "WeatherGuest"
	check(session.join("127.0.0.1:%d"%port)==OK,"Join")
	check(await until(func(): return done,30),"Host received both samples")
	await seconds(.2)
	finish()
