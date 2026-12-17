extends SceneTree
## v0.0.12+ parachute release: any touchdown (pad, hill, lake) cuts a used chute,
## the canopy falls away and is freed, and a cut chute never opens again.
## Run: godot --headless --path . --fixed-fps 60 --script res://tools/check_chute.gd

const Landing := preload("res://tools/check_landing.gd")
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
	if water: return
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
	quit(1 if failures else 0)
