extends "check_boarding.gd"
## The pad lift: speed, easing, docking, rider, the client's deck. Heights in metres, 60 Hz.

const Drive = preload("res://scripts/flight/lift_drive.gd")
const DT := 1./60.


func run():
	alone()
	online()
	await pad()
	print("Failures: ",failures)
	quit(1 if failures else 0)


## The drive by itself: {time, top speed, sharpest change of speed, overshoot, last speed}.
func ride(from: float, to: float, stops: Array, hold := INF) -> Dictionary:
	var d := Drive.new()
	var y := from
	var dir := signf(to-from)
	var out := {"time":0.,"top":0.,"kick":0.,"past":0.,"touch":0.,"end":from}
	var last := 0.
	for i in 1200:
		var next: float = d.step(y,dir if i*DT<hold else 0.,stops,DT)
		var v := (next-y)/DT
		out.top = maxf(out.top,absf(v))
		out.kick = maxf(out.kick,absf(v-last))
		out.past = maxf(out.past,(next-to)*dir)
		if v!=0: out.touch = absf(v)
		y = next
		last = v
		out.time = i*DT
		if d.docked or (d.speed==0 and i*DT>=hold): break
	out.end = y
	return out


func alone():
	var tall := ride(.085,20.,[.085,20.,23.])
	check(tall.end==20. and tall.past<=0 and tall.time<20./2.7*.55,"20 m in %.2f s (%.2f s before), exactly on the stop" % [tall.time,20./2.7])
	check(tall.top>5.9 and tall.top<6.01 and tall.kick<.3 and tall.touch<.3,"Top speed %.1f m/s, sharpest change %.2f m/s a tick, touches at %.2f m/s" % [tall.top,tall.kick,tall.touch])
	var short := ride(2.,3.2,[.085,2.,3.2,6.])
	check(short.end==3.2 and short.time<.85,"One pod up in %.2f s" % short.time)
	var down := ride(20.,.085,[.085,20.,23.])
	check(down.end==.085 and down.past<=0 and down.touch<.3,"Soft on the ground (%.2f m/s)" % down.touch)
	var free := ride(2.,20.,[.085,2.,20.],1.)
	check(free.end>6. and free.end<9. and free.kick<.3,"Let go in between: rolls to a stop (%.2f m)" % free.end)
	var near := ride(2.,8.,[.085,2.,8.,20.],1.02)
	check(near.end==8.,"Let go just before a hatch: docks there (%.3f m)" % near.end)
	var turned := Drive.new()
	var y := 5.
	for i in 40: y = turned.step(y,1,[0.,50.],DT)
	var worst := 0.
	var v := turned.speed
	for i in 60:
		y = turned.step(y,-1,[0.,50.],DT)
		worst = maxf(worst,absf(turned.speed-v))
		v = turned.speed
	check(v<-5. and worst<.3,"Turns round without a jerk")


## A guest: 20 heights a second, late by 40-90 ms and one in ten lost.
func online():
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var host := Drive.new()
	var guest := Drive.new()
	var stops := [.085,20.,23.]
	var y := .085
	var g := y
	var heard := [y,0.,0.]
	var post := []
	var kick := 0.
	var past := 0.
	var back := 0.
	var last := 0.
	for i in 420:
		y = host.step(y,1. if y<20. else 0.,stops,DT)
		if i%3==0 and rng.randf()>.1: post.append([i+rng.randi_range(2,5),y,host.speed])
		while post and post[0][0]<=i:
			heard = [post[0][1],post[0][2],0.]
			post.pop_front()
		heard[2] += DT
		var next: float = guest.follow(g,heard[0],heard[1],heard[2],stops,DT)
		var v := (next-g)/DT
		if i>3: kick = maxf(kick,absf(v-last))
		past = maxf(past,next-20.)
		back = maxf(back,g-next)
		last = v
		g = next
	check(absf(g-20.)<.001 and guest.speed==0,"Guest's deck ends on the same stop (%.4f m)" % g)
	check(kick<.65 and past<.004 and back<.004,"...without stutter (%.2f m/s a tick), %.1f mm past it, %.1f mm back" % [kick,past*1000,back*1000])


func pad():
	var workshop = root.get_node("Workshop")
	workshop.decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var access = current_scene.boarding
	access.disembark()
	await ticks(12)
	var rider = access.player
	var rig = access.rig
	var high: float = access.high
	check(rig.wheels.size()==2 and rig.ropes.size()==4 and absf(rig.ropes[0].position.y+rig.ropes[0].scale.y-rig.crown-.24)<.001,"Ropes reach the wheels")
	var weight: float = rig.weight.position.y
	var gap := 0.
	var bounce := 0.
	await key(KEY_Q,true)
	var spent := 0
	while access.deck_height>.0851 and spent<1500:
		var eye: float = rider.camera.global_position.y
		var deck: float = access.lift.position.y
		await physics_frame
		spent += 1
		gap = maxf(gap,absf(rider.position.y-access.deck_height))
		bounce = maxf(bounce,absf(rider.camera.global_position.y-eye-(access.lift.position.y-deck)))
	await key(KEY_Q,false)
	check(access.deck_height==access.DECK_LOW and rider.is_on_floor(),"%.1f m down to the pad in %.1f s, %d hatches on the way" % [high,spent/60.,access.levels.size()-1])
	check(gap<.02 and bounce<.002,"The rider never leaves the deck (%.4f m), the eye never slips (%.5f m)" % [gap,bounce])
	check(rig.weight.position.y>weight+high*.9 and rig.weight.position.y<rig.crown,"The counterweight went up instead")
	await ticks(20)
	await key(KEY_E,true)
	await ticks(roundi((high/6.+1.6+.4*access.levels.size())*60))
	check(is_equal_approx(access.deck_height,high) and rider.is_on_floor(),"Holding E stops at the top hatch")
	await key(KEY_E,false)
	await key(KEY_E,true)
	await ticks(100)
	await key(KEY_E,false)
	check(absf(access.deck_height-access.top())<.0001,"Pressed again it climbs the last 3 m")
	await key(KEY_Q,true)
	await ticks(30)
	await key(KEY_Q,false)
	await ticks(40)
	# Somebody who called the lift stands below it.
	rider.position = rig.to_global(Vector3(-.4,.02,0))
	access.deck_height = 4.
	access.drive.speed = -5.
	await ticks(90)
	check(access.deck_height>1.0 and access.drive.speed==0,"Stops above a head (%.2f m)" % access.deck_height)
	rig.show_lift(false)
	check(rig.get_children().all(func(n): return not n is StaticBody3D or n.collision_layer+n.collision_mask==0),"Hidden without collisions")
	access.board()
