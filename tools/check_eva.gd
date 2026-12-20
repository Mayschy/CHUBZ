extends SceneTree

var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	failures += int(not ok)

func run():
	var w = root.get_node("Workshop")
	check(w.decode(FileAccess.get_file_as_string("res://data/polar.json")),"Polar Express")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 12: await physics_frame
	var b = f.boarding
	var r = f.rocket
	var eva = b.eva
	var original: int = b.seat_uid
	f.launched = true
	r.freeze = true
	r.on_ground = false
	r.position = Vector3.UP*79999
	r.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+80000))
	check(not b.can_exit(),"Below 80 km")
	r.position.y = 80000
	r.throttle = .1
	check(not b.can_exit(),"Engine interlock")
	r.throttle = 0
	r.angular_velocity = Vector3.UP*.1
	check(not b.can_exit(),"Spin interlock")
	r.angular_velocity = Vector3.ZERO
	var v: Vector3 = r.linear_velocity
	# v0.0.25: suborbital EVA is allowed with more than a minute before the air.
	r.linear_velocity = Vector3.UP*-500
	check(not b.can_exit() and "too soon" in str(b.exit_state()),"Falling suborbital: reentry too soon "+str(b.exit_state()))
	r.linear_velocity = Vector3.UP*600
	var left: float = eva.reentry_time(b)
	check(b.can_exit() and left>60 and left<INF,"Rising suborbital: EVA allowed, reentry in %.0f s" % left)
	r.linear_velocity = v
	check(eva.reentry_time(b)==INF,"Stable orbit has no reentry clock")
	check(b.can_exit(),"80 km stable orbit "+str(b.exit_state()))
	var pod = eva.hatch(b,-1)
	if pod.is_empty(): quit(1); return
	var row = r.stack.entries[pod.index]
	var turn = row.turn
	var normal = eva.outward(pod)
	row.turn = (int(turn)+1)%4
	check(absf(eva.outward(pod).dot(normal))<.001,"Rail follows module rotation")
	row.turn = turn
	var other = pod.duplicate()
	other.uid = pod.uid ^ (1<<32)
	check(eva.outward(other).dot(normal)<-.999,"Opposite lounge exit")
	var neighbor: int = (pod.index+1)%r.stack.parts.size()
	var saved = r.stack.positions[neighbor]
	r.stack.positions[neighbor] = pod.local+normal*(pod.radius+.6)
	check(eva.hatch(b,pod.uid).is_empty(),"Obstructed hatch stays shut")
	r.stack.positions[neighbor] = saved
	b.disembark()
	check(eva.active and b.outside and eva.held and b.exit_uid!=original,"Passenger hatch, initially gripping")
	if not eva.active: quit(1); return
	var stage: int = f.stage
	f._ignite()
	check(f.stage==stage and f.warp._outside(),"Stage and warp locked")
	var p = b.player
	check(p.cargo_hands.size()==2 and p.camera.current,"Hands, EVA camera")
	eva.key(b,KEY_E)
	for i in 60: eva.move(p,1./60.,Vector3.BACK)
	check(p.jetpack.fuel<1 and eva.drift.z>1,"Jetpack impulse")
	for i in 420: eva.move(p,1./60.,Vector3.ZERO)
	check(is_equal_approx((p.position+eva.BELT-eva.EXIT).length(),20.) and absf(eva.drift.z)<.01,"Tether stops radial drift")
	eva.key(b,KEY_F)
	check(eva.active,"Cannot board from a distance")
	p.jetpack.fuel = 0
	p.jetpack.locked = true
	eva.key(b,KEY_R)
	for i in 380: eva.move(p,1./60.,Vector3.ZERO)
	check(eva.held and eva.near(p),"Winch recovers without fuel")
	eva.key(b,KEY_F)
	check(not b.outside and b.seat_uid==original and not f.eva_busy() and f.camera.current,"Seat, camera and controls restored")
	b.disembark()
	r.angular_velocity = Vector3.UP*.12
	eva.tick(b,.016)
	check(not eva.active and not b.outside,"Automatic recovery")
	r.angular_velocity = Vector3.ZERO
	# v0.0.25 suborbital: out on the way up, the winch pulls Chubz in 30 s
	# before the air, the crew is sat down 10 s before it.
	r.position = Vector3.UP*80000
	r.linear_velocity = Vector3.UP*600
	b.disembark()
	check(eva.active,"Suborbital EVA starts on the way up")
	if eva.active:
		var p2 = b.player
		eva.key(b,KEY_E)
		for i in 120: eva.move(p2,1./60.,Vector3.BACK)
		check(not eva.held and not eva.near(p2),"Drifted away from the hatch")
		eva.draw(b)
		check("REENTRY IN" in b.label.text,"HUD shows the reentry clock: "+b.label.text.get_slice("\n",0))
		# Fall: place the rocket ~25 s before the air, descending.
		r.position = Vector3.UP*(f.world.top+12000)
		r.linear_velocity = Vector3.UP*-400
		var t0: float = eva.reentry_time(b)
		eva.tick(b,1./60.)
		check(t0<eva.WINCH_AT and eva.winding,"Winch starts under 30 s (%.0f s)" % t0)
		for i in 300: eva.move(p2,1./60.,Vector3.ZERO)
		check(eva.held and eva.near(p2),"Winch brings Chubz back to the hatch")
		r.position = Vector3.UP*(f.world.top+3000)
		eva.tick(b,1./60.)
		check(not eva.active and not b.outside and b.seat_uid==original,"Sat back down before reentry (%.1f s left)" % eva.reentry_time(b))
	print("Failures: ",failures)
	quit(int(failures>0))
