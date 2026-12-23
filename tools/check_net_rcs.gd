extends "check_net_buddy_beat.gd"
## R-4 blocks and K-9 legs with two real processes, started by tools/run_net_rcs_checks.sh:
## a guest at the stick slides the host's rocket and both see the same puffs.
const Gear := preload("res://tools/gear_design.gd")

func state() -> Dictionary:
	var f=flight()
	if f==null: return {}
	var b=f.rocket
	return {"glow":Array(b.rcs.glow),"supply":b.rcs.supply(),"gear":b.gear_down,"open":b.stack.hardware.legs[0].value,
		"bar":f.flight_hud.rcs_gauge!=null,"pilot":f.net.local_pilot(),"nitrogen":f.telemetry.nitrogen}

func client_command(command:String,args:Array):
	match command:
		"now": return state()
		"fly": flight().net.test_input={"throttle":0.,"steering":args[0],"slide":args[1]}
		"legs": flight().net.key(KEY_N)
		_: return super.client_command(command,args)
	return true

func host_run():
	session.nick="Hosty"
	Gear.lander(workshop)
	check(workshop.valid(),"Titan lander")
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.)
	nav.go(nav.PAD)
	await until(func(): return flight()!=null and flight().net!=null and flight().net.ready_peers.has(a),60)
	var f=flight()
	var net=f.net
	net.seats.erase(net.pilot_uid)
	net._enter(-1,"")
	net._grant(a,net.pilot_uid)
	await seconds(.6)
	var g:Dictionary=await ask(a,"now")
	check(g.pilot and g.bar and is_equal_approx(g.supply,1.),"The guest has the stick, the bar and full nitrogen")
	await ask(a,"legs")
	await seconds(2.2)
	g=await ask(a,"now")
	check(f.rocket.gear_down and g.gear and g.open==1. and f.rocket.stack.hardware.legs[0].value==1.,"Big legs open on both computers")
	f.staging.ignite()
	f.throttle_command=0
	var b=f.rocket
	b.throttle=0
	b.position.y=150000.
	b.linear_velocity=Vector3.ZERO
	b.angular_velocity=Vector3.ZERO
	await seconds(1.)
	await ask(a,"fly",[Vector3(0,0,-1),true])
	await seconds(.4)
	var v:Vector3=b.basis.inverse()*b.linear_velocity
	var t:=Time.get_ticks_msec()
	await seconds(1.)
	var gain:float=((b.basis.inverse()*b.linear_velocity).x-v.x)/((Time.get_ticks_msec()-t)*.001)
	g=await ask(a,"now")
	check(gain>.3 and gain<1. and b.steering==Vector3.ZERO,"Alt + D of the guest slides the rocket: %.2f m/s2"%gain)
	var same:=range(16).all(func(n): return (g.glow[n]>0)==(b.rcs.glow[n]>0))
	check(same and g.glow.max()>.2,"The same nozzles puff on both computers")
	check(g.supply<1. and absf(g.supply-b.rcs.supply())<.02,"The same nitrogen: %.3f here, %.3f there"%[b.rcs.supply(),g.supply])
	await ask(a,"fly",[Vector3.ZERO,false])
	await seconds(.8)
	g=await ask(a,"now")
	check(g.glow.max()==0. and b.push==Vector3.ZERO,"Keys up: quiet on both")
	await host_leaves([a],"RCS")
	finish()
