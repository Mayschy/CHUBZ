extends SceneTree
## v0.0.11 landing, terrain, water and remote boarding checks.
## Run: godot --headless --path . --script res://tools/check_landing.gd

var failures := 0
var errors := 0
var log_hook: Logger

const R := Terrain.RADIUS


class ErrorCount extends Logger:
	var count := 0
	var mutex := Mutex.new()
	var first := []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type==ERROR_TYPE_WARNING:
			return
		mutex.lock()
		count += 1
		if first.size()<8:
			first.append("%s:%d %s %s %s" % [file,line,function,code,rationale])
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _initialize():
	log_hook = ErrorCount.new()
	OS.add_logger(log_hook)
	run.call_deferred()

func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1

func ticks(count: int):
	for i in count:
		await physics_frame

func key(code: Key, pressed: bool):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await ticks(2)


# --- helpers ------------------------------------------------------------------

## Unit direction from the planet centre at a great-circle distance and azimuth.
func direction(distance: float, azimuth: float) -> Array:
	var a := distance/R
	return [sin(a)*cos(azimuth),cos(a),sin(a)*sin(azimuth)]

func elevation(d: Array) -> float:
	return Terrain.main().elevation(d[0]*R,d[1]*R,d[2]*R)

## Largest height difference over a small cross around the spot.
func roughness(d: Array, reach: float) -> float:
	var up := Vector3(d[0],d[1],d[2])
	var east := Vector3.RIGHT.slide(up).normalized()
	var north := up.cross(east)
	var centre := elevation(d)
	var worst := 0.0
	for offset in [east,-east,north,-north,(east+north)*.7071,(east-north)*.7071,(-east+north)*.7071,(-east-north)*.7071]:
		var dx: float = d[0]+offset.x*reach/R
		var dy: float = d[1]+offset.y*reach/R
		var dz: float = d[2]+offset.z*reach/R
		var n := sqrt(dx*dx+dy*dy+dz*dz)
		worst = maxf(worst,absf(elevation([dx/n,dy/n,dz/n])-centre))
	return worst

## Smooth, dry hilltop-ish spot 8..15 km out at 150..800 m.
func find_hill() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4021
	var best := []
	var best_rough := INF
	for i in 4000:
		var d := direction(rng.randf_range(8000,15000),rng.randf_range(0,TAU))
		var e := elevation(d)
		if e<150 or e>800:
			continue
		var rough := roughness(d,4.0)
		if rough<best_rough:
			best_rough = rough
			best = d
			if rough<.08: break
	return best

## Deep lake: centre below SEA-15 and the hull's surroundings flooded too.
func find_lake() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 200000:
		var d := direction(rng.randf_range(6000,60000),rng.randf_range(0,TAU))
		if elevation(d)>=Terrain.SEA-15:
			continue
		var up := Vector3(d[0],d[1],d[2])
		var east := Vector3.RIGHT.slide(up).normalized()
		var north := up.cross(east)
		var flooded := true
		for offset in [east,-east,north,-north]:
			var q: Vector3 = up+offset*40.0/R
			q = q.normalized()
			if elevation([q.x,q.y,q.z])>=Terrain.SEA-8:
				flooded = false
				break
		if flooded:
			return d
	return []

## Teleport the flight rocket so its base sits `height` m above the datum at
## the planet direction d, upright, falling at `speed`. The launch scene
## rebases its floating origin on the next physics tick.
func teleport(f, d: Array, height: float, speed: float) -> void:
	var b: RocketBody = f.rocket
	var r: float = R+height
	var origin: Vector3i = f.world.origin
	var pos := Vector3(d[0]*r-origin.x,d[1]*r-R-origin.y,d[2]*r-origin.z)
	var up := Vector3(d[0],d[1],d[2]).normalized()
	b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,up)),pos)
	b.linear_velocity = -up*speed
	b.angular_velocity = Vector3.ZERO
	b.incoming = b.linear_velocity
	b.incoming_spin = Vector3.ZERO
	b.residual = Vector3.ZERO
	b.reset_physics_interpolation()

## Ignite (as the player would), then cut the engines for an unpowered drop.
func launch_and_cut(f) -> void:
	f._ignite()
	f.throttle_command = 0
	f.rocket.throttle = 0

## A steady powered-descent stand-in: hold the sink rate at `speed` until the
## base is `release` m above the surface (ground or water), then let go.
func descend(f, speed: float, release: float, water := false) -> void:
	var b: RocketBody = f.rocket
	for i in 1200:
		var floor_h: float = Terrain.SEA if water else f.ground.elevation_at(b.position)
		if b.altitude()-floor_h<=release or b.broken:
			return
		b.linear_velocity = -b.up()*speed
		b.angular_velocity = Vector3.ZERO
		await physics_frame

func new_flight():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	await ticks(4)
	return current_scene


# --- checks -------------------------------------------------------------------

func run():
	var clock := Time.get_ticks_msec()
	terrain_checks()

	var workshop = root.get_node("Workshop")
	for y in [1.18,2.22]:
		workshop.layout.append(workshop.item("ladder",Vector3(.765,y,0)))
	check(workshop.valid(),"L-3 sections fit the tank rail")
	var f = await new_flight()
	workshop.layout.pop_back()
	workshop.layout.pop_back()
	print("  scene load errors: ",log_hook.count," ",log_hook.first)
	check(f!=null and f.rocket!=null and f.relief!=null and f.ground!=null and log_hook.count==0,"Launch scene loads without errors")
	f.relief.settle(f.camera.global_position)
	var scatter := 0
	for kind in f.relief.scatter:
		scatter += f.relief.scatter[kind].multimesh.instance_count
	print("  relief builds %d   scatter %d   ground patches %d" % [f.relief.builds,scatter,f.ground.patches.size()])
	check(f.relief.builds>0 and scatter>0,"Relief built with scatter")
	check(f.ground.patches.size()>0 and absf(f.ground.agl(f.rocket.position))<.1,"Ground patch under pad rocket")
	check(not f.mission.visible,"Mission menu hidden before touchdown")

	await hill_checks(f)
	print("  elapsed %.1f s" % ((Time.get_ticks_msec()-clock)/1000.0))
	await water_checks()
	print("  elapsed %.1f s" % ((Time.get_ticks_msec()-clock)/1000.0))
	await water_hard_entry_check()
	print("  elapsed %.1f s" % ((Time.get_ticks_msec()-clock)/1000.0))
	await water_crash_check()
	print("  script/engine errors during run: ",log_hook.count)
	for line in log_hook.first: print("    ",line)
	check(log_hook.count==0,"No errors logged during run")
	print("Elapsed %.1f s" % ((Time.get_ticks_msec()-clock)/1000.0))
	print("Failures: ",failures)
	quit(1 if failures else 0)


func terrain_checks() -> void:
	var t := Terrain.main()
	var other := Terrain.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var lo := INF
	var hi := -INF
	var wet := 0
	var agree := true
	var stable := true
	var n := 6000
	for i in n:
		var p := Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized()*R
		var e := t.elevation(p.x,p.y,p.z)
		lo = minf(lo,e)
		hi = maxf(hi,e)
		if e<Terrain.SEA: wet += 1
		if t.elevation(p.x,p.y,p.z)!=e: stable = false
		if other.elevation(p.x,p.y,p.z)!=e: agree = false
	print("  terrain min %.1f  max %.1f  water share %.1f%%" % [lo,hi,100.0*wet/n])
	check(lo>=Terrain.SEA-40 and hi<=Terrain.TOP,"Terrain range")
	check(wet>n/4 and wet<n/2,"Oceans and lakes cover a quarter to half the globe")
	var summit := t.elevation(43000,274557.8,113000)
	check(summit>3000 and summit<=4000,"Northeast mountain range (%.1f m)" % summit)
	check(stable and agree,"Terrain deterministic across instances")
	var flat := t.elevation(0,R,0)==0.0
	for k in 16:
		var d := direction(500,k*TAU/16)
		flat = flat and elevation(d)==0.0
		flat = flat and t.elevation(d[0]*(R+300),d[1]*(R+300),d[2]*(R+300))==0.0
	check(flat,"Pad and 500 m ring exactly flat")
	var beyond := 0
	for k in 16:
		if absf(elevation(direction(9000,k*TAU/16)))>1: beyond += 1
	check(beyond>8,"Relief away from pad")


func hill_checks(f) -> void:
	var spot := find_hill()
	check(not spot.is_empty(),"Found hill landing spot")
	if spot.is_empty(): return
	var e := elevation(spot)
	print("  hill spot %.0f m from pad, elevation %.1f m, roughness %.2f m" % [Terrain.pad_distance(spot[0]*R,spot[1]*R,spot[2]*R),e,roughness(spot,4.0)])
	var b: RocketBody = f.rocket
	launch_and_cut(f)
	check(f.launched and not b.freeze,"Ignition unfreezes rocket")
	teleport(f,spot,e+30,4.0)
	await physics_frame
	await descend(f,4.0,.3)
	var landed := false
	for i in 900:
		await physics_frame
		if f.finished and f.boarding.exit_state()[0]=="ok":
			landed = true
			break
	await ticks(10)
	var agl: float = f.ground.agl(b.position)
	print("  origin %s  altitude %.2f  ground %.2f  agl %.2f  landings %d  success %s  touchdown %.2f  state %s" % [
		f.world.origin,b.altitude(),f.ground.elevation_at(b.position),agl,f.landings,f.success,b.touchdown,f.boarding.exit_state()])
	check(f.world.origin.length()>5000,"Floating origin rebased to the hill")
	check(not b.broken,"Hill landing survives")
	check(f.finished and f.landings>=1 and f.success,"Hill landing recorded as safe")
	check(absf(agl)<1.5 and absf(b.altitude()-e)<1.5,"Rocket rests on terrain surface")
	check(b.up().dot(b.basis.y)>.95,"Rocket upright on hill")
	# v22 (owner): no mission plate any more, the outcome is still recorded.
	check(not f.mission.visible and f.mission.outcome=="SAFE LANDING","Touchdown recorded without a mission plate (%s)" % f.mission.outcome)
	check(landed and f.boarding.exit_state()[0]=="ok","Exit allowed after settling")
	check(f.throttle_command==0 and b.throttle==0,"Touchdown leaves throttle cut")

	# v22: Tab no longer unfolds a mission card.
	await key(KEY_TAB,true)
	await key(KEY_TAB,false)
	check(not f.mission.open and not f.mission.visible,"Tab shows no mission plate")

	# Step outside.
	var access = f.boarding
	var ladders := get_nodes_in_group("chubz_ladder").size()
	await key(KEY_F,true)
	await ticks(48)
	await key(KEY_F,false)
	check(access.outside and access.remote,"Hold F exits on remote ground")
	if not access.outside:
		return
	var chubz = access.player
	var floored := false
	for i in 90:
		await physics_frame
		if chubz.is_on_floor():
			floored = true
			break
	var chubz_agl: float = f.ground.agl(chubz.global_position)
	check(get_nodes_in_group("chubz_ladder").size()==ladders,"Exit adds no automatic ladder")
	check(floored and absf(chubz_agl)<.6,"Chubz stands on the ground")
	var start: Vector3 = chubz.global_position
	chubz.forced_move = Vector2(0,1)
	await ticks(60)
	chubz.forced_move = Vector2(1,0)
	await ticks(40)
	chubz.forced_move = Vector2.ZERO
	await ticks(30)
	chubz_agl = f.ground.agl(chubz.global_position)
	var walked: float = chubz.global_position.distance_to(start)
	print("  walked %.2f m  agl %.2f  on floor %s" % [walked,chubz_agl,chubz.is_on_floor()])
	check(walked>1.5 and chubz.is_on_floor() and chubz_agl>-.5 and chubz_agl<.6,"Walk on hill terrain")
	check(not access.near_hatch(),"Hatch out of reach on the ground")

	# A longer run away from the rocket: the collision patch must follow Chubz.
	var patches_before: int = f.ground.built
	start = chubz.global_position
	var worst := INF
	var off_floor := 0
	await key(KEY_SHIFT,true)
	chubz.forced_move = Vector2(0,1)
	for i in 1080:
		await physics_frame
		worst = minf(worst,f.ground.agl(chubz.global_position))
		if not chubz.is_on_floor(): off_floor += 1
	chubz.forced_move = Vector2.ZERO
	await key(KEY_SHIFT,false)
	await ticks(40)
	walked = chubz.global_position.distance_to(start)
	chubz_agl = f.ground.agl(chubz.global_position)
	print("  run %.1f m  min agl %.2f  final agl %.2f  ticks off floor %d  patches built %d -> %d  on floor %s" % [
		walked,worst,chubz_agl,off_floor,patches_before,f.ground.built,chubz.is_on_floor()])
	check(walked>60 and worst>-.5 and absf(chubz_agl)<.6 and chubz.is_on_floor(),"Long walk stays on terrain")
	check(f.ground.built>patches_before,"Ground patch follows Chubz")
	check(f.throttle_command==0 and b.throttle==0,"Shift outside does not touch throttle")

	access.place_player()
	await ticks(30)
	chubz.forced_move = Vector2(0,-1)
	for i in 180:
		await physics_frame
		if access.near_hatch(): break
	check(chubz.climbing and access.near_hatch(),"Climb installed L-3 sections from ground to hatch")
	await key(KEY_F,true)
	await key(KEY_F,false)
	check(not access.outside and access.player==null and f.camera.current,"F boards at hatch")

	# Fly again.
	var low: float = f.ground.agl(b.position)
	await key(KEY_SHIFT,true)
	await ticks(70)
	await key(KEY_SHIFT,false)
	print("  throttle after holding Shift %.2f" % f.throttle_command)
	check(f.throttle_command>.9,"Shift raises throttle after touchdown")
	await ticks(90)
	var high: float = f.ground.agl(b.position)
	print("  relaunch agl %.2f -> %.2f  vertical speed %.2f  fuel %.0f" % [low,high,b.linear_velocity.dot(b.up()),b.fuel])
	check(high>low+3 and not b.broken,"Rocket flies again after reboarding")
	check(f.airborne,"Airborne flag re-armed")
	f.throttle_command = 0
	# Second touchdown is recorded too.
	var count: int = f.landings
	await ticks(2)
	await descend(f,4.0,.3)
	for i in 600:
		await physics_frame
		if f.landings>count or b.broken: break
	await ticks(6)
	print("  second touchdown: landings %d  broken %s  success %s  touchdown %.2f  agl %.2f" % [f.landings,b.broken,f.success,b.touchdown,f.ground.agl(b.position)])
	check(f.landings==count+1 and f.success and not b.broken,"Second touchdown recorded")


func water_checks() -> void:
	var spot := find_lake()
	check(not spot.is_empty(),"Found lake")
	if spot.is_empty(): return
	var bed := elevation(spot)
	var workshop = root.get_node("Workshop")
	workshop.layout.append(workshop.item("ladder",Vector3(.765,2.38,0)))
	workshop.layout.append(workshop.item("ladder",Vector3(-.765,2.38,0),2))
	print("  lake %.0f m from pad, bed %.1f m" % [Terrain.pad_distance(spot[0]*R,spot[1]*R,spot[2]*R),bed])
	var f = await new_flight()
	workshop.layout.pop_back()
	workshop.layout.pop_back()
	var b: RocketBody = f.rocket
	launch_and_cut(f)
	teleport(f,spot,Terrain.SEA+15,6.0)
	await physics_frame
	await descend(f,6.0,.3,true)
	var entered := 0.0
	for i in 120:
		await physics_frame
		if b.wet>0:
			entered = b.wet
			break
	await ticks(4)
	print("  splashes %d  wet %.2f  broken %s  entry %.2f  outcome %s" % [f.splashes.size(),b.wet,b.broken,b.touchdown,f.mission.outcome])
	check(f.splashes.size()>0,"Splash spawned")
	check(entered>0 and not b.broken,"Gentle water entry survives")
	var lowest := INF
	for i in 300:
		await physics_frame
		lowest = minf(lowest,b.altitude())
	var heights := []
	for i in 60:
		await physics_frame
		heights.append(b.altitude())
	var spread: float = heights.max()-heights.min()
	print("  base altitude %.2f (lowest %.2f, last-second spread %.2f)  SEA %.1f  bed %.1f  wet %.2f  tilt %.2f  state %s" % [
		b.altitude(),lowest,spread,Terrain.SEA,f.ground.elevation_at(b.position),b.wet,b.up().dot(b.basis.y),f.boarding.exit_state()])
	check(not b.broken and b.wet>.02 and b.wet<1.0,"Rocket floats partly submerged")
	check(absf(b.altitude()-Terrain.SEA)<4.0 and lowest>bed+2,"Floats near surface, never reaches bed")
	check(spread<.5,"Floating rocket settles")
	for i in 900:
		if f.boarding.can_exit(): break
		await physics_frame
	var state: Array = f.boarding.exit_state()
	check(state[0]=="ok","Exit allowed after settling on water")
	check(f.finished and f.mission.outcome=="SPLASHDOWN","Splashdown reported")
	await key(KEY_F,true)
	await ticks(48)
	await key(KEY_F,false)
	var access = f.boarding
	check(access.outside and access.remote,"Hold F exits afloat")
	if not access.outside:
		return
	var chubz = access.player
	await ticks(180)
	var start: Vector3 = chubz.global_position
	chubz.forced_move = Vector2(0,1)
	var drift := 0.0
	for i in 120:
		await physics_frame
		drift = maxf(drift,absf(f.world.altitude(chubz.global_position)-Terrain.SEA))
	chubz.forced_move = Vector2.ZERO
	check(chubz.swimming and drift<1 and not chubz.is_on_floor(),"Swim near surface above deep lake bed")
	check(chubz.global_position.distance_to(start)>1.5,"Swim away from rocket")
	check(not access.near_hatch(),"Cannot board from across lake")
	chubz.forced_move = Vector2(0,-1)
	var climbed := false
	for i in 300:
		await physics_frame
		climbed = climbed or chubz.climbing
		if access.near_hatch(): break
	check(climbed and access.near_hatch(),"Swim back and climb installed L-3 to the hatch")
	await key(KEY_F,true)
	await key(KEY_F,false)
	check(not access.outside and f.camera.current,"F boards floating craft at hatch")


## Unpowered drop from 15 m above the water at 23 m/s: about 29 m/s at entry,
## below WATER_CRASH, so the hull survives but it is not a gentle splashdown.
func water_hard_entry_check() -> void:
	var spot := find_lake()
	if spot.is_empty(): return
	var f = await new_flight()
	var b: RocketBody = f.rocket
	launch_and_cut(f)
	teleport(f,spot,Terrain.SEA+15,23.0)
	for i in 240:
		await physics_frame
		if b.wet>0 and f.finished: break
	await ticks(60)
	print("  hard entry: entry %.1f  broken %s  wet %.2f  splashes %d  outcome %s" % [b.touchdown,b.broken,b.wet,f.splashes.size(),f.mission.outcome])
	check(b.touchdown>24 and b.touchdown<=30 and f.mission.outcome=="HARD LANDING" and not b.broken and b.wet>0,"Hard water entry below crash speed survives")
	check(f.splashes.size()>0 and f.finished and f.mission.outcome!="","Hard water entry reported")
	await ticks(360)
	print("  hard entry after 6 s: base altitude %.2f  wet %.2f  speed %.2f" % [b.altitude(),b.wet,b.linear_velocity.length()])
	check(not b.broken and absf(b.altitude()-Terrain.SEA)<4.0,"Deep plunge bobs back to the surface")
	# Fly on from the lake and set down gently on dry land: the hard splash must
	# not leave the hull primed to shatter on its next (gentle) contact.
	var hill := find_hill()
	var e := elevation(hill)
	print("  impact_speed carried after splash %.1f (crash_speed %.1f)" % [b.impact_speed,b.crash_speed])
	teleport(f,hill,e+20,4.0)
	await physics_frame
	await descend(f,4.0,.3)
	var count: int = f.landings
	for i in 300:
		await physics_frame
		if f.landings>count or b.broken: break
	await ticks(6)
	print("  dry landing after hard splash: broken %s  touchdown %.2f  impact %.1f  landings %d  agl %.2f" % [b.broken,b.touchdown,b.impact_speed,f.landings,f.ground.agl(b.position)])
	check(not b.broken and f.landings>count,"Gentle landing after a hard splash survives")


func water_crash_check() -> void:
	var spot := find_lake()
	if spot.is_empty(): return
	var f = await new_flight()
	var b: RocketBody = f.rocket
	launch_and_cut(f)
	teleport(f,spot,Terrain.SEA+15,26.0)
	for i in 120:
		await physics_frame
		if b.broken: break
	await ticks(6)
	print("  water crash: broken %s  impact %.1f  splashes %d  debris %d  outcome %s" % [b.broken,b.impact_speed,f.splashes.size(),f.debris.size(),f.mission.outcome])
	check(b.broken,"Fast water entry breaks the rocket")
	check(f.finished and not f.success and f.mission.outcome=="VEHICLE LOST","Water crash reported")
	check(f.boarding.exit_state()[0]=="locked","No exit after water crash")
