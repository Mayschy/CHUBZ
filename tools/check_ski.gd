extends "check_puffin.gd"
## v0.0.43.5: skis from the bench, gliding, and the tow rope behind a Puffin, in Solo.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_ski.gd

const Kit := preload("res://scripts/social/kit.gd")


func key(code: int):
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	P._input(e)


## Drives and watches the skier.
func haul(v,gas: float, turn: float, seconds: float, boost := false) -> Dictionary:
	var p = f.boarding.player
	v.gas = gas
	v.steer = turn
	v.boost = boost
	var out := {"far":0.,"deep":0.,"high":0.,"top":0.,"held":true,"side":0.,"jerk":0.}
	var last: Vector3 = p.velocity
	for i in int(seconds*60.):
		await physics_frame
		var off: Vector3 = p.global_position-v.global_position
		out.far = maxf(out.far,off.length())
		var gap: float = f.ground.clearance(p.global_position)
		out.deep = minf(out.deep,gap)
		out.high = maxf(out.high,gap)
		out.top = maxf(out.top,p.velocity.length())
		out.side = maxf(out.side,absf(off.dot(v.global_basis.x)))
		out.jerk = maxf(out.jerk,(p.velocity-last).length())
		last = p.velocity
		out.held = out.held and P.tow.towing==v.id
	return out


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	var home: Array = w.snapshot()
	session.career = true
	session._own_career = true
	book()
	await pad("sherpa",&"polar_boots")
	P = f.puffins
	f.boarding.disembark()
	await ticks(40)
	var p = f.boarding.player
	var kit = f.social
	for row in [[-1.,4],[0.,7],[1.,5]]:
		p.global_position = kit.desk.to_global(Vector3(row[0],.05,1.3))
		check(kit.near_table(p)==row[1],"On the bench: %s" % Kit.ITEMS[row[1]])
	p.global_position = kit.desk.to_global(Vector3(0,.05,1.3))
	kit.decide(1,"take",0)
	await ticks(5)
	check(kit.held(1)==7 and p.skis.size()==2 and p.suit.skiing,"Skis on the feet")
	kit.decide(1,"slot",0)
	await ticks(5)
	check(p.skis.is_empty() and not p.suit.skiing and kit.state.crew[1].bag.has(7),"Off with another slot, still in the bag")
	for v in P.list.values(): P.remove(v)
	take_off()
	await land(&"polar")
	await ticks(200)
	f.boarding.disembark()
	await ticks(60)
	p = f.boarding.player
	var v = P.list.values().filter(func(x): return x.rental)[0]
	v.steer = 0.
	P.keys = false
	await walk_to(v,Vector3(0,.3,2.6))
	check(not P.focus.has("tow"),"No rope without skis")
	kit.decide(1,"slot",kit.state.crew[1].bag.find(7))
	await ticks(10)
	await process_frame
	check(P.focus.get("tow",-1)==v.id,"With them: %s" % P.focus.get("text",""))
	P.keys = true
	key(KEY_R)
	await ticks(3)
	check(P.tow.towing==v.id and v.tow==1 and P.camera.is_current(),"R: the rope in his hands")
	v.drive(true)
	v.crew[1] = 77      # somebody drives, so that it does not roll out
	v.crew[0] = 77
	v.mine = true
	v.freeze = false
	var r: Dictionary = await haul(v,1.,0.,5.)
	print("  ",r)
	check(r.held and r.top>23. and r.far<10.5 and r.deep>-.1,"Behind it at %.0f m/s, %.1f m of rope" % [r.top,r.far])
	await process_frame
	check(P.tow.lines.size()==1 and p.cargo_hands.size()==2,"The rope is drawn, both hands on it")
	r = await haul(v,1.,.8,2.)
	print("  ",r)
	check(r.held and r.side>2.,"A turn swings him %.1f m out" % r.side)
	r = await haul(v,1.,0.,2.)
	p.forced_jump = true
	r = await haul(v,1.,0.,.1)
	p.forced_jump = false
	r = await haul(v,1.,0.,1.5)
	check(r.held and r.high>.5,"Space: %.1f m high" % r.high)
	v.charge = 1.
	r = await haul(v,1.,0.,3.,true)
	print("  ",r)
	check(r.held and r.top>31. and r.deep>-.1,"Boosters: %.0f m/s, %.1f m" % [r.top,r.far])
	r = await haul(v,-1.,0.,4.)
	check(r.held and r.deep>-.1,"It brakes, he does not sink")
	r = await haul(v,1.,0.,3.)
	key(KEY_R)
	await ticks(5)
	var pace: float = p.velocity.length()
	check(P.tow.towing<0 and v.tow==0 and p.camera.is_current() and pace>12.,"R: free, still %.0f m/s" % pace)
	v.global_position += v.global_basis.x*30.      # out of his way
	await haul(v,0.,0.,2.)
	check(p.velocity.length()<pace and p.velocity.length()>2.,"and gliding on, %.0f m/s" % p.velocity.length())
	# A wall.
	P.stand(p,p.global_position,-p.global_basis.z)
	var wall := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6,4,.6)
	var c := CollisionShape3D.new()
	c.shape = box
	wall.add_child(c)
	f.site.add_child(wall)
	var ahead: Vector3 = -p.global_basis.z.normalized()
	wall.global_transform = Transform3D(p.global_basis.orthonormalized(),p.global_position+ahead*9.)
	p.velocity = ahead*24.
	var fell := false
	for i in 60:
		await physics_frame
		fell = fell or p.tumble>0.
	check(fell and (p.global_position-wall.global_position).dot(ahead)<0.,"Wipeout, and not through the wall")
	await ticks(120)
	check(p.tumble<=0. and f.ground.clearance(p.global_position)<.3,"Up again")
	kit.decide(1,"slot",0)
	await ticks(30)
	check(p.is_on_floor() and p.suit.transform.origin.is_zero_approx(),"On foot as before")
	Contracts.reset()
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)
