extends SceneTree
## v0.0.18 jetpack: hangar has none; outside on the pad and on remote ground
## holding Space in the air lifts Chubz above a plain jump but under the
## ceiling; the tank drains, sneezes empty, refuses to relight and refills on
## the ground after the pause; a puppet shows flames from pose flags.
## Run: godot --headless --path . --fixed-fps 60 --script res://tools/check_jetpack.gd

var failures := 0
# Loaded at run time: preloading hall_player here would compile it before the
# autoloads exist.
var Jetpack: GDScript
var PLAYER: GDScript


func _initialize():
	run.call_deferred()


func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok: failures += 1


func ticks(count: int):
	for i in count:
		await physics_frame


## Height of Chubz along its level frame (the frame's local y).
func height(p) -> float:
	return p.position.y


func land(p, limit := 400) -> bool:
	for i in limit:
		await physics_frame
		if p.is_on_floor():
			return true
	return false


## Hold Space for `count` ticks; returns {peak, burn_ticks, min_fuel, sneezes, flame}.
func hold(p, count: int, release := true) -> Dictionary:
	var base := height(p)
	var out := {"peak": 0.0, "burn": 0, "min_fuel": 1.0, "flame": false, "flags": 0, "sneezes": p.jetpack.sneezes}
	p.forced_jump = true
	for i in count:
		await physics_frame
		out.peak = maxf(out.peak,height(p)-base)
		if p.jetpack.burning:
			out.burn += 1
			out.flags |= p.jetpack.net_flags()
		out.min_fuel = minf(out.min_fuel,p.jetpack.fuel)
		out.flame = out.flame or p.jetpack.cones[0].visible
	if release:
		p.forced_jump = false
	out.sneezes = p.jetpack.sneezes-out.sneezes
	return out


func run():
	var clock := Time.get_ticks_msec()
	Jetpack = load("res://scripts/flight/jetpack.gd")
	PLAYER = load("res://scripts/hall_player.gd")
	var g: float = PLAYER.GRAVITY*.5
	var plain: float = pow(PLAYER.JUMP*.5,2)/(2*g)    # outside: unit .5
	print("  plain jump outside %.2f m, ceiling %.1f m" % [plain,Jetpack.CEILING])

	# --- hangar: no pack, holding Space is just a jump
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall := current_scene
	hall.tests = true
	await ticks(30)
	var walker = hall.player
	check(walker.jetpack==null and walker.find_child("Jetpack",false,false)==null,"No jetpack in the hangar")
	var start: float = walker.position.y
	var top := start
	walker.forced_jump = true
	for i in 120:
		await physics_frame
		top = maxf(top,walker.position.y)
	walker.forced_jump = false
	var hall_jump: float = pow(PLAYER.JUMP,2)/(2*PLAYER.GRAVITY)
	check(top-start<hall_jump+.12,"Holding Space in the hangar only jumps (%.2f m, jump %.2f m)" % [top-start,hall_jump])

	# --- pad, before launch: Chubz steps out with the pack on
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var pad = current_scene
	var access = pad.boarding
	await ticks(8)
	access.disembark()
	var p = access.player
	check(p.jetpack!=null and p.jetpack.model!=null and p.jetpack.model.get_parent()==p.suit.torso,"Pack on Chubz's back outside")
	check(p.jetpack.needle!=null and p.jetpack.nozzles.size()==2 and p.jetpack.model.find_child("NozzleL",true,false)!=null,"Model has gauge needle and nozzles")
	# Walk-free spot on the pad floor, away from the lift and the rocket.
	var away: Vector3 = Vector3(access.capsule.x,0,access.capsule.z)-Vector3(access.rig.position.x,0,access.rig.position.z)
	away = away.normalized() if away.length()>.1 else Vector3.RIGHT
	p.position = Vector3(access.capsule.x,.3,access.capsule.z)+away*6.0
	p.velocity = Vector3.ZERO
	check(await land(p),"Chubz stands on the pad")
	await ticks(10)
	check(not p.jetpack.gauge.visible or p.jetpack.hint_time>0,"Gauge hidden when full on the ground (after the hint)")

	# A tap: plain jump (peak measured until touchdown).
	var base: float = height(p)
	var tap: Dictionary = await hold(p,4)
	for i in 120:
		await physics_frame
		tap.peak = maxf(tap.peak,height(p)-base)
		if p.is_on_floor(): break
	print("  tap jump %.2f m, burn ticks %d" % [tap.peak,tap.burn])
	check(tap.peak>plain-.08 and tap.peak<plain+.15 and tap.burn==0,"A short tap stays a plain jump (%.2f m)" % tap.peak)
	await ticks(60)
	check(is_equal_approx(p.jetpack.fuel,1.0),"Tank full after a tap")

	# Hold through the whole tank.
	var full: Dictionary = await hold(p,300)
	print("  hold: peak %.2f m, burn %.2f s, min fuel %.2f, sneezes %d, flags %d" % [full.peak,full.burn/60.0,full.min_fuel,full.sneezes,full.flags])
	check(full.peak>plain+2.5,"Thrust lifts well above a jump (%.2f m)" % full.peak)
	check(full.peak<=Jetpack.CEILING+.3,"But not above the ceiling (%.2f <= %.1f m)" % [full.peak,Jetpack.CEILING])
	check(absf(full.burn/60.0-Jetpack.BURN)<.35,"Full tank burns about %.1f s (%.2f s)" % [Jetpack.BURN,full.burn/60.0])
	check(full.min_fuel==0.0 and full.sneezes==1,"Empty tank sneezes once")
	check(full.flame and full.flags&Jetpack.FLAG_BURN,"Flame shown and burn flag sent while burning")
	check(await land(p),"Chubz comes back down")
	check(p.jetpack.locked and p.jetpack.fuel<.02,"Empty pack locked on landing")

	# Locked: a held jump only coughs.
	var dry: Dictionary = await hold(p,50)
	await land(p)
	check(dry.burn==0 and dry.peak<plain+.15,"Empty pack does not relight (%.2f m)" % dry.peak)
	# v0.0.21: the pack refills whenever it is not used, wherever Chubz is
	# (on bumpy ground is_on_floor() flickers; the old floor-only timer never ran).
	var before: float = p.jetpack.fuel
	await ticks(int(Jetpack.RECHARGE_DELAY*60)+30)
	check(p.jetpack.fuel>before,"Unused pack refills (%.2f -> %.2f)" % [before,p.jetpack.fuel])
	await ticks(int(Jetpack.RECHARGE*Jetpack.REARM*60)+20)
	check(not p.jetpack.locked and p.jetpack.fuel>=Jetpack.REARM,"Pack rearms while refilling (%.2f)" % p.jetpack.fuel)
	await ticks(int(Jetpack.RECHARGE*(1-Jetpack.REARM)*60)+10)
	check(p.jetpack.fuel>=.999,"Full again about %.1f s after the pause" % Jetpack.RECHARGE)

	# Partial burn, then refill from there.
	var part: Dictionary = await hold(p,60)
	check(part.min_fuel<.85 and part.min_fuel>.5 and part.sneezes==0,"One second of thrust uses a third (%.2f left)" % part.min_fuel)
	await land(p)
	await ticks(int((Jetpack.RECHARGE_DELAY+Jetpack.RECHARGE*.5)*60)+10)
	check(p.jetpack.fuel>=.999,"Partial tank refills")

	# Fall from the ceiling region: holding again brakes the fall.
	p.position.y += 3.0
	p.velocity = Vector3.ZERO
	await ticks(20)
	var falling: float = p.velocity.y
	var brake: Dictionary = await hold(p,40)
	check(falling< -1.5 and not p.is_on_floor() and p.velocity.y>falling+.5 and brake.burn>0,"Thrust while falling brakes (%.2f -> %.2f m/s)" % [falling,p.velocity.y])
	await land(p)

	# Puppet of another player: flags only.
	var pup = PLAYER.new()
	pup.hall_mode = false
	pup.active = false
	pup.puppet = true
	pup.scale = Vector3.ONE*.5
	pad.add_child(pup)
	pup.camera.current = false
	pup.collision_layer = 0
	pup.collision_mask = 0
	Jetpack.attach(pup,false)
	await ticks(4)
	check(pup.jetpack.gauge==null and not pup.jetpack.cones[0].visible,"Puppet pack: no gauge, no flame")
	pup.jetpack.show_flags(Jetpack.FLAG_BURN)
	await ticks(12)
	check(pup.jetpack.cones[0].visible and pup.jetpack.smoke.emitting,"Puppet shows flame and smoke from the burn flag")
	pup.jetpack.show_flags(Jetpack.FLAG_SNEEZE)
	await ticks(2)
	check(pup.jetpack.sneeze_time>0,"Puppet sneezes from the flag")
	pup.jetpack.show_flags(0)
	await ticks(40)
	check(not pup.jetpack.cones[0].visible,"Puppet flame goes out")
	pup.queue_free()

	# --- remote ground: lift off with the engines cut, settle, step out
	access.board()
	await ticks(4)
	pad._ignite()
	pad.throttle_command = 0
	pad.rocket.throttle = 0
	var ready := false
	for i in 600:
		await physics_frame
		if access.exit_state()[0]=="ok":
			ready = true
			break
	if not ready:
		print("  exit state ",access.exit_state())
	access.disembark()
	p = access.player
	check(access.outside and access.remote and p.jetpack!=null,"Pack on remote ground too")
	check(await land(p),"Chubz stands beside the rocket")
	p.position += Vector3(2.5,0,0)   # frame-local: step clear of the hull
	await land(p)
	await ticks(10)
	var outside: Dictionary = await hold(p,120)
	print("  remote ground hold: peak %.2f m" % outside.peak)
	check(outside.peak>plain+2.5 and outside.peak<=Jetpack.CEILING+.3,"Thrust along the local vertical on remote ground (%.2f m)" % outside.peak)
	await land(p)
	access.board()
	await ticks(2)
	check(not access.outside and not is_instance_valid(p),"Boarding drops the pack with Chubz")

	print("Elapsed %.1f s" % ((Time.get_ticks_msec()-clock)/1000.0))
	print("Failures: ",failures)
	quit(1 if failures else 0)
