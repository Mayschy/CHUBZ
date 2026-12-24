extends SceneTree
## v22 time warp in Solo (scripts/flight/warp.gd):
##   godot --headless --path . --fixed-fps 60 --script res://tools/check_warp.gd
## . steps x1 -> x2 -> x4 at once (no vote in Solo), , drops to x1. Game time
## runs N x faster per frame while the physics step stays 1/60 s. The warp
## stops by itself below 2 km while descending, when the chute opens, on
## staging and at touchdown; it never starts on the ground. The Hopper's
## autopilot flies the same climb under x4 as under x1.

const SPOOL := 210        # ticks the clamps hold the rocket after G (ignition.gd), and some
var failures := 0
var f: Node


func check(ok: bool, text: String) -> void:
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + text)


func _init() -> void:
	run.call_deferred()


func press(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	if code in [KEY_PERIOD, KEY_COMMA, KEY_Y, KEY_N]:
		f.warp._unhandled_key_input(e)
	else:
		f._unhandled_key_input(e)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func pad() -> void:
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	for i in 20:
		await physics_frame


## Game seconds and physics ticks during `n` rendered frames.
func measure(n: int) -> Array:
	var t0: float = f.duration
	var k0 := Engine.get_physics_frames()
	var steps := {}
	for i in n:
		await process_frame
		steps[f.get_physics_process_delta_time()] = true
	return [f.duration - t0, Engine.get_physics_frames() - k0, steps.keys()]


## Altitude of the Hopper after `ticks` physics ticks of G at warp `n`.
func climb(n: int, ticks: int) -> float:
	await pad()
	press(KEY_G)
	while not f.launched and f.ignite_wait.running(): await physics_frame
	var start := Engine.get_physics_frames()
	var raised := false
	while Engine.get_physics_frames() - start < ticks:
		await physics_frame
		if not raised and n > 1 and f.ground.agl(f.rocket.position) > 40.0:
			raised = true
			while f.warp.factor < n:
				press(KEY_PERIOD)
	return f.ground.agl(f.rocket.position)


## v0.0.40: under the open main canopy x2 and x4 are fine, down to 70 m.
func parachute() -> void:
	await pad()
	f.launched = true
	var b = f.rocket
	var up: Vector3 = b.up()
	b.fuel = 0.0
	b.on_ground = false
	b.freeze = false
	b.position += up * (1400.0 - f.ground.agl(b.position))
	b.linear_velocity = -up * 40.0
	b.reset_physics_interpolation()
	b.recovery.arm()
	var early := ""
	for i in 60 * 40:
		await physics_frame
		if f.warp.canopy() or b.broken:
			break
		if early == "" and b.recovery.chute_state == "Deploying":
			press(KEY_PERIOD)
			early = f.warp.reason
	check(early.contains("parachute opening") and f.warp.factor == 1, "Not while the canopy opens (%s)" % early)
	var high: float = f.ground.agl(b.position)
	check(f.warp.canopy() and high > 400.0, "Canopy fully open at %.0f m, %.1f m/s" % [high, b.linear_velocity.length()])
	check(f.warp.blocker(2) == "" and f.warp.blocker(4) == "" and f.warp.blocker(10).contains("×4 is enough"), "x2 and x4 allowed, x10 not (%s)" % f.warp.blocker(10))
	press(KEY_PERIOD)
	await frames(5)
	check(f.warp.factor == 2, "x2 holds under the canopy")
	press(KEY_PERIOD)
	press(KEY_PERIOD)
	await frames(5)
	check(f.warp.factor == 4 and f.warp.reason.contains("×4 is enough"), "x4 holds, the next step is refused (%s)" % f.warp.reason)
	var at := 0.0
	for i in 60 * 240:
		await physics_frame
		if f.warp.factor == 1:
			at = f.ground.agl(b.position)
			break
	check(at > 60.0 and at < 70.5 and f.warp.reason.contains("almost down"), "Back to x1 at %.1f m (%s)" % [at, f.warp.reason])
	press(KEY_PERIOD)
	check(f.warp.factor == 1 and f.warp.reason.contains("almost down"), "...and it stays there")


func run() -> void:
	var system = preload("res://scripts/flight/celestial_system.gd")
	var body = system.KRYOS
	var initial: Vector3 = system.position(body,0)
	var period: float = system.period(body)
	check(initial.distance_to(system.position(body,period))<1 and initial.distance_to(-system.position(body,period*.5))<1 and absf(initial.length()-1800000)<1,"Kryos orbital radius and period")
	var w = root.get_node("Workshop")
	check(w.decode(FileAccess.get_file_as_string("res://data/hopper.json")), "Hopper design loads")
	await pad()
	var warp = f.warp
	press(KEY_PERIOD)
	check(warp.factor == 1 and Engine.time_scale == 1.0 and warp.reason.contains("launch first"), "On the pad . does nothing (%s)" % warp.reason)
	press(KEY_G)
	check(not f.launched and f.ignite_wait.running(), "G starts the engines, the clamps hold")
	press(KEY_PERIOD)
	check(warp.factor == 1 and warp.reason.contains("launch first"), "No warp while they spool up")
	for i in 400+SPOOL:
		await physics_frame
		if f.ground.agl(f.rocket.position) > 60.0:
			break
	check(f.ground.agl(f.rocket.position) > 30.0, "The Hopper climbs on G (%.0f m)" % f.ground.agl(f.rocket.position))
	var one: Array = await measure(30)
	press(KEY_PERIOD)
	var two_ok: bool = warp.factor == 2 and Engine.time_scale == 2.0 and Engine.physics_ticks_per_second == 120
	var two: Array = await measure(30)
	press(KEY_PERIOD)
	var four_ok: bool = warp.factor == 4 and Engine.time_scale == 4.0 and Engine.physics_ticks_per_second == 240
	var four: Array = await measure(30)
	print("  30 frames: x1 %.3f s %d ticks   x2 %.3f s %d ticks   x4 %.3f s %d ticks   steps %s" % [one[0], one[1], two[0], two[1], four[0], four[1], str(one[2] + two[2] + four[2])])
	check(two_ok and four_ok, ". . : x2 then x4 (time scale %.0f, %d ticks/s)" % [Engine.time_scale, Engine.physics_ticks_per_second])
	check(absf(two[0] / one[0] - 2.0) < .1 and absf(four[0] / one[0] - 4.0) < .2, "Game time per frame x2 / x4 (%.2f / %.2f)" % [two[0] / one[0], four[0] / one[0]])
	var steps: Array = one[2] + two[2] + four[2]
	check(steps.all(func(s): return absf(s - 1.0 / 60.0) < 1e-6), "Physics step stays 1/60 s (%s)" % str(steps))
	check(f.warp.badge.visible and f.warp.badge.text.contains("4"), "HUD shows %s" % f.warp.badge.text)
	press(KEY_PERIOD)
	check(warp.factor == 4, "No step past x4 below 70 km (%s)" % warp.reason)
	press(KEY_COMMA)
	check(warp.factor == 1 and Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 60, ", : back to x1 at once")
	# ---- automatic stops
	press(KEY_PERIOD)
	press(KEY_PERIOD)
	f.rocket.recovery.chute_state = "Deploying"
	await frames(3)
	check(warp.factor == 1 and warp.reason.contains("parachute"), "Chute opening stops the warp (%s)" % warp.reason)
	f.rocket.recovery.chute_state = "Armed"
	f.rocket.recovery.inflation = 0.0
	await frames(1)
	press(KEY_PERIOD)
	f.stage += 1
	await frames(3)
	check(warp.factor == 1 and warp.reason.contains("staging"), "Staging stops the warp (%s)" % warp.reason)
	press(KEY_PERIOD)
	press(KEY_PERIOD)
	check(warp.factor == 4, "Warp x4 again")
	var b = f.rocket
	f.pilot.mode = ""
	b.recovery.chute_state = "Packed"   # no canopy: the altitude rule alone
	b.recovery.inflation = 0.0
	var up: Vector3 = b.up()
	b.global_position += up * (1500.0 - f.ground.agl(b.position))
	b.linear_velocity = -up * 30.0
	b.reset_physics_interpolation()
	await frames(3)
	check(warp.factor == 1 and warp.reason.contains("below 2 km"), "Below 2 km on the way down stops the warp (%s)" % warp.reason)
	press(KEY_PERIOD)
	check(warp.factor == 1 and warp.reason.contains("below 2 km"), "...and it cannot start again there (%s)" % warp.reason)
	# Touchdown: up again above 2 km, warp, then put it on the ground.
	b.global_position += up * 1500.0
	b.linear_velocity = up * 5.0
	await frames(2)
	press(KEY_PERIOD)
	var warped: bool = warp.factor == 2
	b.global_position -= up * (f.ground.agl(b.position) - .5)
	b.linear_velocity = Vector3.ZERO
	b.reset_physics_interpolation()
	for i in 120:
		await physics_frame
		if warp.factor == 1:
			break
	check(warped and warp.factor == 1 and (warp.reason.contains("touchdown") or warp.reason.contains("below 2 km")), "Dropping it onto the ground stops the warp (%s)" % warp.reason)
	press(KEY_PERIOD)
	check(warp.factor == 1, "No warp on the ground (%s)" % warp.reason)
	# Leaving the flight always resets x1.
	b.refuel_full()
	b.recovery.chute_state = "Packed"
	b.recovery.inflation = 0.0
	for i in 60:
		await physics_frame
	press(KEY_G)
	for i in 400+SPOOL:
		await physics_frame
		if f.ground.agl(f.rocket.position) > 60.0:
			break
	press(KEY_PERIOD)
	press(KEY_PERIOD)
	var before: bool = Engine.time_scale == 4.0
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	await frames(2)
	check(before and Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 60, "Leaving the flight resets x1")
	await pad()
	f.launched = true
	f.rocket.on_ground = false
	f.rocket.freeze = false
	f.rocket.position = Vector3.UP*205000.0
	var speed := sqrt(9.81*300000.0*300000.0/505000.0)
	f.rocket.linear_velocity = Vector3.RIGHT*speed
	await frames(5)
	for i in 3: press(KEY_PERIOD)
	check(f.warp.factor == 10, "x10 in space")
	f.throttle_command = 1
	press(KEY_PERIOD)
	check(f.warp.factor == 10, "x100 refused with throttle")
	f.throttle_command = 0
	press(KEY_PERIOD)
	check(f.warp.factor == 100 and Engine.physics_ticks_per_second == 240, "x100 coast with capped ticks")
	var elapsed: Array = await measure(180)
	var drift := absf(f.rocket.altitude()-205000.0)
	check(absf(elapsed[0]-300)<2 and drift<40 and absf(f.rocket.linear_velocity.length()-speed)<.5 and f.world.radial(f.rocket.position).x>300000, "300s coast, altitude drift %.1f m, time %.1f" % [drift,elapsed[0]])
	var peak_error := drift
	for i in 1260:
		await process_frame
		peak_error = maxf(peak_error,absf(f.rocket.altitude()-205000.0))
	check(peak_error<50 and f.warp.factor==100, "Full x100 revolution, max sampled drift %.2f m" % peak_error)
	f.throttle_command = .1
	await frames(2)
	check(f.warp.factor == 1, "Throttle cancels x100")
	f.throttle_command = 0
	await frames(3)
	for i in 4: press(KEY_PERIOD)
	f.rocket.position -= f.rocket.up()*10000
	await frames(3)
	check(f.warp.factor == 1 and f.warp.reason.contains("200 km"), "Descending through 200 km stops x100")
	await parachute()
	# ---- the hop autopilot: the same climb at x1 and x4 (same 1/60 s steps)
	var plain: float = await climb(1, 1800)
	var fast: float = await climb(4, 1800)
	print("  Hopper after 1800 ticks: x1 %.2f m   x4 %.2f m AGL" % [plain, fast])
	check(plain > 1000.0 and absf(plain - fast) < 1.0, "The hop autopilot climbs the same under x4 (%.1f / %.1f m)" % [plain, fast])
	check(f.pilot.mode == "Climb", "...still climbing (%s)" % f.pilot.mode)
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	print("Failures: %d" % failures)
	quit(1 if failures else 0)
