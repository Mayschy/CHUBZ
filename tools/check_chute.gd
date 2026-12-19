extends SceneTree
## v0.0.12+ parachute release: any touchdown (pad, hill, lake) cuts a used chute,
## the canopy falls away and is freed, and a cut chute needs EVA repacking.
## Run: godot --headless --path . --fixed-fps 60 --script res://tools/check_chute.gd

const Landing := preload("check_landing.gd")
const R := Terrain.RADIUS

var failures := 0
var errors: Landing.ErrorCount
var helper: Landing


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


## The default test rocket is engine + tank + capsule; put a chute on the capsule.
func new_flight():
	var workshop = root.get_node("Workshop")
	var top := 0.0
	for row in workshop.layout:
		top = maxf(top,row.pos.y+workshop.part(row).height*.5)
	workshop.layout.append(workshop.item("chute",Vector3.UP*(top+Workshop.CATALOG["chute"].height*.5)))
	var valid: bool = workshop.valid()
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	workshop.layout.pop_back()
	await ticks(4)
	var f = current_scene
	check(valid and f.rocket.stack.parts.any(func(p): return p.id==&"chute"),"Test rocket carries a chute")
	return f


## Drop from `height` m above `floor_h`, arm, wait for the canopy and touchdown.
func chute_drop(label: String, spot: Array, floor_h: float, water := false) -> void:
	var f = await new_flight()
	var b: RocketBody = f.rocket
	var r = b.recovery
	f._ignite()
	f.throttle_command = 0
	b.throttle = 0
	helper.teleport.call(f,spot,floor_h+160,12.0)
	await ticks(2)
	r.arm()
	var opened := false
	var landed := false
	for i in 2400:
		await physics_frame
		b.throttle = 0
		if r.inflation>=1 and r.canopy and r.canopy.visible: opened = true
		if b.on_ground or b.wet>0:
			landed = true
			break
	await ticks(3)
	print("  %s: opened %s landed %s state %s inflation %.2f status %s wet %.2f broken %s" % [
		label,opened,landed,r.chute_state,r.inflation,r.status,b.wet,b.broken])
	check(opened and landed,"%s: canopy opened and rocket came down" % label)
	check(r.chute_state=="Cut" and r.inflation==0 and r.braking==Vector3.ZERO,"%s: touchdown cuts the chute" % label)
	check(r.status=="PARACHUTE CUT","%s: HUD shows PARACHUTE CUT" % label)
	await ticks(int(r.CUT_SECONDS*60)+30)
	check(r.canopy==null,"%s: released canopy disappears" % label)
	r.arm()
	check(r.chute_state=="Cut","%s: cut chute cannot be re-armed" % label)
	var feet: Vector3 = b.to_global(r.outlet) - b.up() * 1.25
	if water:
		check(not f.boarding.nearby_chute(feet), "Floating rocket cannot be repacked")
		return
	if label == "Pad":
		var eva = f.boarding
		check(eva.nearby_chute(feet) == b and not eva.nearby_chute(feet + Vector3.RIGHT * 10), "Repack requires proximity")
		eva._repack_tick(4.0, b, true)
		eva._repack_tick(0.1, b, false)
		eva._repack_tick(4.9, b, true)
		check(r.chute_state == "Cut", "Releasing R resets progress")
		eva._repack_tick(0.1, b, true)
		check(r.chute_state == "Packed", "v20: five seconds repacks, not armed yet")
		check(r.toggle_arm() and r.chute_state == "Armed", "v20: P arms the repacked chute")
		check(r.toggle_arm() and r.chute_state == "Packed", "v20: P again disarms it")

		r.chute_state = "Packed"
		# Simulate a fresh spent pack and a remote peer's stream of poses.
		r.chute_state = "Cut"
		var host = load("res://scripts/net/flight_net.gd").new()
		host.flight = f
		b.set_meta("net_id", 1)
		host._repack_pose(7, feet, 100.0, 1)
		check(r.chute_state == "Cut", "Single packet cannot bypass host timer")
		for i in 102:
			host.clock += 0.05
			host._repack_pose(7, feet, (i + 1) * 0.05, 1)
		check(r.chute_state == "Packed", "Host accepts five seconds of nearby EVA poses (packed, P arms)")
		host.free()
		helper.teleport.call(f, spot, floor_h + 120, 15.0)
		await ticks(60)
		check(r.inflation == 0, "v20: a packed (not armed) chute stays shut on the descent")
		r.toggle_arm()
		await ticks(60)
		check(r.inflation > 0 and r.canopy != null, "Repacked chute opens on next descent after P (%s)" % r.chute_state)
		return
	# Hop back up and fall: the spent chute must stay inactive.
	helper.teleport.call(f,spot,floor_h+120,15.0)
	await ticks(2)
	r.arm()
	var reopened := false
	for i in 300:
		await physics_frame
		if r.inflation>0 or r.canopy: reopened = true
		if b.on_ground: break
	check(not reopened,"%s: spent chute stays inactive on a second descent" % label)


func run():
	var pad := [0.0,1.0,0.0]
	await chute_drop("Pad",pad,0.0)
	var hill: Array = helper.find_hill()
	if not hill.is_empty():
		await chute_drop("Hill",hill,helper.elevation(hill))
	var lake: Array = helper.find_lake()
	if not lake.is_empty():
		await chute_drop("Lake",lake,Terrain.SEA,true)
	print("  errors: ",errors.count," ",errors.first)
	check(errors.count==0,"No errors logged")
	print("Failures: ",failures)
	# helper is a second SceneTree used for its terrain helpers: free it, or its
	# root window, worlds and fonts are reported as leaks at exit.
	helper.free()
	quit(1 if failures else 0)


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	return e
