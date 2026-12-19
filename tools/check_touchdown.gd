extends SceneTree
## v0.0.15 landing strength: parachute descent speed, touchdown under an open
## chute on the pad, flat ground and slopes, tip-over without destruction, and
## hard crashes that must still shatter the hull.
## Run: godot --headless --path . --fixed-fps 60 --script res://tools/check_touchdown.gd

const Landing := preload("check_landing.gd")
const R := Terrain.RADIUS

var failures := 0
var errors: Landing.ErrorCount
var helper: Landing
var safe := 9.0
var crash := 12.0


func _initialize():
	errors = Landing.ErrorCount.new()
	OS.add_logger(errors)
	helper = Landing.new()
	run.call_deferred()


func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1


func ticks(count: int):
	for i in count:
		await physics_frame


## Spot whose terrain grade over 4 m lies in (lo, hi) (rise per metre).
func find_slope(lo: float, hi: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 991
	for i in 20000:
		var d: Array = helper.direction(rng.randf_range(3000,15000),rng.randf_range(0,TAU))
		if helper.elevation(d)<Terrain.SEA+20: continue
		var grade: float = helper.roughness(d,4.0)/4.0
		if grade>lo and grade<hi: return d
	return []


## kind: "capsule" (capsule + chute), "stack" (engine + tank + capsule + chute),
## "tall" (engine + 2 tanks + capsule + chute), "crew" (tall + crew pod under
## the capsule), "bare" (default stack, no chute).
func new_flight(kind: String):
	var w = root.get_node("Workshop")
	var saved: Array = w.layout.duplicate(true)
	if kind=="capsule":
		w.layout = [w.item("capsule",Vector3(0,.62,0))]
	elif kind=="tall":
		w.layout = [w.item("engine",Vector3(0,.5,0)),w.item("tank",Vector3(0,1.9,0)),
			w.item("tank",Vector3(0,3.7,0)),w.item("capsule",Vector3(0,5.22,0))]
	elif kind=="crew":
		w.layout = [w.item("engine",Vector3(0,.5,0)),w.item("tank",Vector3(0,1.9,0)),
			w.item("tank",Vector3(0,3.7,0)),w.item("passenger",Vector3(0,5.2,0)),w.item("capsule",Vector3(0,6.42,0))]
	if kind!="bare":
		var top := 0.0
		for row in w.layout:
			top = maxf(top,row.pos.y+w.part(row).height*.5)
		w.layout.append(w.item("chute",Vector3.UP*(top+Workshop.CATALOG["chute"].height*.5)))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	w.layout = saved
	await ticks(4)
	var f = current_scene
	var consts: Dictionary = f.get_script().get_script_constant_map()
	safe = consts.get("SAFE_TOUCHDOWN_SPEED",9.0)
	crash = f.rocket.crash_speed
	return f


## Drops the rocket from `height` above the spot's ground at `speed`; with a
## chute it is armed by ignition (staging). `drift` m/s sideways is held for
## the last 6 m. Returns the outcome after the hull settles.
func drop(kind: String, spot: Array, fuel: float, height: float, speed: float, drift := 0.0) -> Dictionary:
	var f = await new_flight(kind)
	var b = f.rocket
	f._ignite()
	f.throttle_command = 0
	b.throttle = 0
	if fuel>=0: b.fuel = fuel
	var floor_h: float = helper.elevation(spot)
	helper.teleport(f,spot,floor_h+height,speed)
	await ticks(2)
	if kind!="bare": b.recovery.arm()
	var before := Vector3.ZERO
	var first := -1
	var later := 0.0
	for i in 5000:
		await physics_frame
		b.throttle = 0
		if first<0:
			if b.on_ground or b.touchdown>0:
				first = i
				continue
			before = b.linear_velocity
			if drift>0 and b.altitude()-f.ground.elevation_at(b.position)<6:
				# A gust: hold the sideways speed through the last metres.
				var east: Vector3 = Vector3.RIGHT.slide(b.up()).normalized()
				b.linear_velocity = b.linear_velocity.slide(east)+east*drift
		else:
			if i-first>3: later = maxf(later,b.contact_speed)
			if b.broken or i-first>300: break
	var up: Vector3 = b.up()
	var out := {"mass": b.mass, "descent": -before.dot(up), "drift": before.slide(up).length(),
		"touchdown": b.touchdown, "impact": b.impact_speed, "later": later, "broken": b.broken,
		"tilt": rad_to_deg(acos(clampf(b.basis.y.dot(up),-1,1))), "success": f.success,
		"landed": first>=0, "chute": b.recovery.chute_state}
	print("  %s: mass %.0f descent %.2f drift %.2f touchdown %.2f impact %.2f later %.2f tilt %.0f broken %s success %s chute %s" % [
		kind,out.mass,out.descent,out.drift,out.touchdown,out.impact,out.later,out.tilt,out.broken,out.success,out.chute])
	return out


func run():
	var pad := [0.0,1.0,0.0]
	var hill: Array = helper.find_hill()
	var gentle := find_slope(.15,.28)
	var steep := find_slope(.3,.5)
	check(not hill.is_empty() and not gentle.is_empty() and not steep.is_empty(),"Found flat, gentle and steep spots")

	print("Capsule + chute, pad")
	var o := await drop("capsule",pad,-1,140,12)
	check(o.landed and o.descent>3.0 and o.descent<6.5,"Capsule sinks at 3..6.5 m/s under the chute")
	check(not o.broken and o.success and o.touchdown<=safe,"Capsule touchdown is safe")

	print("Typical stack (dry tank) + chute, flat hill")
	o = await drop("stack",hill,0,140,12)
	check(o.landed and o.descent>4.5 and o.descent<6.5,"Typical stack sinks at 4.5..6.5 m/s under the chute")
	check(not o.broken and o.success and o.touchdown<=safe and o.tilt<5,"Typical stack lands safely and upright")

	print("Fuelled stack + chute, pad")
	o = await drop("stack",pad,-1,140,12)
	check(o.landed and o.descent<safe-1.0,"Fuelled stack still sinks below the safe touchdown speed")
	check(not o.broken and o.success,"Fuelled stack lands safely")

	print("Typical stack + chute, gentle slope")
	o = await drop("stack",gentle,0,140,12)
	check(not o.broken and o.success and o.tilt<20,"Gentle slope: lands, stays standing")

	print("Typical stack + chute, flat hill, 2.5 m/s drift at touchdown")
	o = await drop("stack",hill,0,140,12,2.5)
	check(o.drift>1.5 and not o.broken,"Drifting touchdown survives")

	print("Typical stack + chute, steep slope")
	o = await drop("stack",steep,0,140,12)
	check(not o.broken and o.impact<crash,"Steep slope: tip-over does not shatter the hull")

	print("Tall stack + chute, steep slope")
	o = await drop("tall",steep,0,140,12)
	check(o.descent<7.0 and not o.broken and o.impact<crash,"Tall stack: tip-over does not shatter the hull")

	print("Crew stack + chute, gentle slope and steep slope")
	o = await drop("crew",gentle,0,140,12)
	check(o.descent<7.5 and not o.broken and o.touchdown<=safe,"Crew stack: gentle slope landing is safe")
	o = await drop("crew",steep,0,140,12)
	check(not o.broken and o.impact<crash,"Crew stack: tip-over does not shatter the hull")
	o = await drop("crew",pad,-1,140,12)
	check(not o.broken and o.touchdown<crash,"Fuelled crew stack (2.4 t) survives a chute landing")

	print("No chute, 30 m/s onto the hill")
	o = await drop("bare",hill,0,3,30)
	check(o.broken and o.impact>=crash,"30 m/s crash shatters the hull")

	print("No chute, 14 m/s onto the hill")
	o = await drop("bare",hill,0,1,14)
	check(o.broken,"14 m/s straight impact still shatters the hull")

	print("  errors: ",errors.count," ",errors.first)
	check(errors.count==0,"No errors logged")
	print("Failures: ",failures)
	# helper is a second SceneTree used for its terrain helpers: free it, or its
	# root window, worlds and fonts are reported as leaks at exit.
	helper.free()
	quit(1 if failures else 0)

