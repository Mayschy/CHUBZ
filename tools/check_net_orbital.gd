extends "check_net_buddy_beat.gd"
## Halfway Station with two or three real processes, started by tools/run_net_orbital_checks.sh:
## guests see the ship and the station as they stood to each other at the moment shown, take a
## line across from a module and from a jump seat, and finish the contract together.

var tape:Array=[]            # [time of the host, ship in the station's frame, exact place known]
var taping:=false
var hop:=0.                  # m, most the drawn ship jumped beside the station between two frames
var last_rel:=Vector3.INF
var last_time:=0.
var flying:=false
var flown:=0.
var waited:=0
var starved:=0               # guest: frames without news for too long, this machine is too slow for three games
var spool:=0.                # longest cable of a friend drawn here


class Tape extends Node:
	var tick:Callable
	func _init(): process_physics_priority=1<<19
	func _physics_process(_dt): tick.call()


func _initialize():
	super()
	var t:=Tape.new()
	t.tick=_tape
	root.add_child(t)


## Host: the bodies stand at net.clock. Guest: they are drawn as they stood at `shown`.
func _tape():
	var f=flight()
	if not taping or f==null or not is_instance_valid(f.rocket) or f.net==null: return
	var o=f.orbital
	if session.is_host(): tape.append([f.net.clock,o.frame(o.clock).affine_inverse()*f.rocket.global_position])
	elif starving():
		starved+=1
	elif is_finite(f.net.shown) and o.lag<INF: tape.append([o.clock-o.lag,o.global_transform.affine_inverse()*f.rocket.global_position])
	if tape.size()>9000: tape.pop_front()


## No packet for a tenth of a second beyond the usual delay: everything waits and then catches up.
func starving() -> bool:
	if session.is_host(): return false
	var r=flight().net.replay
	var h:Array=r.history.get(flight().rocket.get_meta("net_id",-1),[])
	return h.is_empty() or r.shown>h[-1][0]+.1 or r.shown<h[0][0]


func _process(dt:float) -> bool:
	var f=flight()
	if f and taping and f.net and is_instance_valid(f.rocket) and starving(): waited=5
	waited-=1                    # the catching up is drawn over the next frames
	if waited>0: last_rel=Vector3.INF
	elif f and taping and is_instance_valid(f.rocket):
		var rel:Vector3=f.orbital.get_global_transform_interpolated().affine_inverse()*f.rocket.get_global_transform_interpolated().origin
		var t:=Time.get_ticks_usec()*1e-6
		if last_rel!=Vector3.INF: hop=maxf(hop,rel.distance_to(last_rel)-45.*(t-last_time))
		last_rel=rel
		last_time=t
	if f and taping and f.net:
		for a in f.net.avatars.avatars.values():
			if a.has("cable") and a.has("rail") and is_instance_valid(a.cable): spool=maxf(spool,a.cable.length)
	return super(dt)


func tape_on(on:bool):
	taping=on
	if on:
		tape.clear()
		hop=0.
		starved=0
		last_rel=Vector3.INF


## Largest and mean gap between what a guest was shown and what was.
func compare(theirs:Array) -> Array:
	var worst:=0.
	var sum:=0.
	var n:=0
	var at:=0.
	var k:=0
	for s in theirs:
		while k<tape.size()-2 and tape[k+1][0]<s[0]: k+=1
		if tape.size()<2 or s[0]<tape[k][0] or s[0]>tape[k+1][0]+1e-6: continue
		var there:Vector3=tape[k][1].lerp(tape[k+1][1],(s[0]-tape[k][0])/maxf(tape[k+1][0]-tape[k][0],1e-6))
		var off:=there.distance_to(s[1])
		if off>worst:
			worst=off
			at=s[0]
		sum+=off
		n+=1
	return [worst,sum/maxf(1,n),n,at]


func judge(peers:Array,what:String,limit:=.3,smooth:=true):
	await seconds(.6)
	tape_on(false)
	for peer in peers:
		var theirs:Array=await ask(peer,"tape",[],20.)
		var c:=compare(theirs[0])
		if c[2]<=40 and theirs[2]>60:
			skip("%s: %s"%[what,session.player_name(peer)],"this machine sends too late, %d ticks without news"%theirs[2])
			continue
		check(c[2]>40 and c[0]<limit,"%s: %s sees them within %.3f m (mean %.3f, %d ticks, worst at %.2f, %d without news)"%[what,session.player_name(peer),c[0],c[1],c[2],c[3],theirs[2]])
		if smooth: check(theirs[1]<.6,"%s: no jump for %s (%.2f m)"%[what,session.player_name(peer),theirs[1]])


func record(peers:Array):
	for peer in peers: await ask(peer,"record",[true])
	tape_on(true)


func client_command(command:String,args:Array):
	var f=flight()
	match command:
		"record":
			tape_on(args[0])
			return true
		"tape":
			taping=false
			return [tape.duplicate(),hop,starved]
		"station":
			if f==null: return {}
			var o=f.orbital
			return {"state":o.state,"line":o.line,"hook":o.hook,"rope":o.rope.visible,"note":f.social.hint,"met":o.met,"model":o.model.visible,"gap":o.gap(),"out":f.boarding.eva.active,"stage":f.stage,
				"contract":Contracts.active(),"reward":Contracts.last_reward,"warp":f.warp.factor,"scale":Engine.time_scale,"spool":spool,"cable":f.boarding.eva.cable.length if f.boarding.eva.active else 0.,"label":f.boarding.label.text,"flown":flown}
		"across":
			across()
			return true
		"seat":
			f.net.request_seat(args[0])
			return true
		"leave":
			f.boarding.disembark()
			return true
		"home":
			f.net.request_eva(false)
			return true
		"me": return f.boarding.player.position if f.boarding.eva.active else null
		"vote":
			f.warp.ask(args[0])
			return true
		_: return super.client_command(command,args)


## Lets go of the rail and flies to the nearest hook, E there.
func across():
	var f=flight()
	var e=f.boarding.eva
	var o=f.orbital
	e.held=false
	f.boarding.player.holding_rail=false
	flown=0.
	while not o.line and flown<60. and e.active and o.state==o.PULLED:
		var p=f.boarding.player
		var best:Vector3=Vector3.ONE*1e6
		for h in o.Model.HOOKS:
			var to:Vector3=o.global_transform*h-p.global_position
			if to.length()<best.length(): best=to
		var way:Vector3=p.get_parent_node_3d().global_basis.inverse()*best
		var wish:=way.normalized()*minf(14.,sqrt(8.*way.length()))
		e.test_thrust=(wish-e.drift).limit_length() if wish.distance_to(e.drift)>.4 else Vector3.ZERO
		if o.hook_near(p.global_position)>=0: e.key(f.boarding,KEY_E)
		await physics_frame
		flown+=1./60.
	e.test_thrust=Vector3.ZERO


func put(at:Vector3,speed:=Vector3.ZERO,lean:=0.) -> void:
	var f=flight()
	var o=f.orbital
	var b=f.rocket
	await physics_frame          # between two frames the ship is a step ahead of the clock
	f.throttle_command=0.
	b.throttle=0.
	var frame:Transform3D=o.frame(o.clock)
	var turn:=Basis(Vector3.RIGHT,lean)
	b.global_transform=frame*Transform3D(turn,at-turn*o.face(b))
	b.linear_velocity=o.velocity(o.clock)+frame.basis*speed
	b.angular_velocity=Vector3.ZERO
	b.reset_physics_interpolation()


## One visit: caught, `who` goes out from the seat he is in, hooks up, everybody docks.
func visit(peers:Array,who:int,from:String):
	var f=flight()
	var o=f.orbital
	await put(Vector3(0,-400,0))
	await seconds(1.5)
	await record(peers)
	await put(Vector3(25,-146,20),Vector3(0,2,0),.5)
	await seconds(1.2)
	tape_on(true)                 # the ship was moved by hand just now, that is no flight
	for peer in peers: await ask(peer,"record",[true])
	check(o.state==o.PULLED,"%s: caught"%from)
	await ask(who,"leave")
	check(await until(func(): return f.net.eva_crew.has(who),5),"%s: he is out"%from)
	await until(func(): return o.pace>3.5,6.)
	var slow:float=o.pace
	await seconds(.3)
	probe.rpc_id(who,"run","across",[])
	var apart:=0.
	var far:=0.
	while not o.line and o.state==o.PULLED:
		await seconds(.25)
		var mine=await ask(who,"me")
		var a:Dictionary=f.net.avatars.avatars.get(who,{})
		if mine==null or not a.has("rail"): continue
		far=maxf(far,(mine as Vector3).length())
		apart=maxf(apart,(a.belt-f.boarding.eva.BELT).distance_to(mine))
	check(o.line,"%s: the line is on"%from)
	check(far>45.,"%s: beyond the old end of the cable, %.0f m, and the host let him"%[from,far])
	check(apart<9.,"%s: the host draws him where he was a moment ago (%.1f m)"%[from,apart])
	await seconds(.4)
	for peer in peers:
		var g:Dictionary=await ask(peer,"station")
		check(g.line and g.rope and g.note==("You" if peer==who else session.player_name(who))+" hooked the ship up","%s: %s reads \"%s\""%[from,session.player_name(peer),g.note])
		if peer!=who: check(g.spool>45.,"%s: %s sees %.0f m of cable"%[from,session.player_name(peer),g.spool])
	check(f.social.hint==session.player_name(who)+" hooked the ship up" and spool>45.,"%s: so does the host: %s, %.0f m"%[from,f.social.hint,spool])
	var quick:=0.
	while o.state==o.PULLED:
		quick=maxf(quick,o.pace)
		await process_frame
	check(o.docked() and quick/slow>2.2,"%s: %.1f instead of %.1f m/s, docked"%[from,quick,slow])
	await seconds(1.)
	await judge(peers,from)
	await record(peers)
	o.undock()
	f.throttle_command=1.
	await seconds(.7)
	check(o.docked() and f.net.eva_crew.has(who),"%s: the ship stays while he is outside"%from)
	await ask(who,"home")
	check(await until(func(): return not f.net.eva_crew.has(who),5),"%s: back inside"%from)
	await seconds(2.)
	await judge(peers,from+", docked",.05)


func host_run():
	session.nick="Hosty"
	session.career=true
	session._own_career=true
	Contracts.reset()
	var s:Dictionary=Contracts._own()
	for client in Career.CLIENTS: s.rep[String(client)]=200
	s.met=["halfway"]
	s.money=200000
	for row in CareerJobs.OFFICE: s.done[String(row.id)]=1
	check(workshop.decode(FileAccess.get_file_as_string("res://data/courier.json")),"Courier")
	# A module for Alfa under the capsule.
	var tall:float=workshop.CATALOG.passenger.height
	for i in range(workshop.layout.size()-1,-1,-1):
		var row:Dictionary=workshop.layout[i]
		if row.id=="ladder" and row.pos.y>16.: workshop.layout.remove_at(i)
		elif row.id in ["capsule","dock"]: row.pos.y+=tall
	var bay:Dictionary=workshop.layout.filter(func(r): return r.id=="cargo")[0]
	workshop.layout.append(workshop.item("passenger",bay.pos+Vector3.UP*(workshop.CATALOG.cargo.height+tall)*.5))
	check(workshop.valid(),"with a module and two jump seats")
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==players_wanted,60),"Everybody joined")
	await seconds(1.5)
	check(Contracts.accept(&"halfway_first")=="","First handshake taken")
	nav.go(nav.PAD)
	await until(func(): return flight()!=null and flight().net!=null and flight().net.ready_peers.size()==players_wanted-1,60)
	await seconds(1.)
	var f=flight()
	var o=f.orbital
	f.faults.wait=1e12
	var alfa:=peer_named("Alfa")
	var peers:=[alfa]
	if players_wanted>2: peers.append(peer_named("Bravo"))
	for peer in peers:           # who came second to the module sits in a chair
		if f.net.kind_of(f.net.my_seat_of(peer))=="passenger": alfa=peer
	check(f.net.kind_of(f.net.my_seat_of(alfa))=="passenger","One guest in the module")
	for row in f.rocket.stack.entries:
		if row.id=="cargo":
			Cargo.set_slot(row,0,"L")
			Cargo.set_slot(row,1,"S")
	f.rocket.stack.refresh_cargo()

	# In orbit by hand: the upper stage, 43 km below the station and closing.
	f.launched=true
	f.airborne=true
	f.stage=2
	f.rocket.freeze=false
	o.met=true
	o.phase=1.-o.rate()*o.clock
	var c:PackedFloat64Array=o.coords(o.clock)
	f.world.origin=Vector3i(int(c[0]),int(c[1]-300000),int(c[2]))
	f._ignite()
	await seconds(1.)
	await put(Vector3(0,-43000,0),Vector3(0,900,0))
	await seconds(2.)
	for peer in peers:
		var g:Dictionary=await ask(peer,"station")
		check(g.met and g.stage==f.stage and absf(g.gap-o.gap())<600.,"%s has the orbit: %.0f and %.0f m"%[session.player_name(peer),g.gap,o.gap()])
	await put(Vector3(0,-42500,0),Vector3(0,900,0))
	await seconds(1.)
	await record(peers)
	check(await until(func(): return o.beside(),10),"Closer than 40 km")
	await seconds(1.2)
	await judge(peers,"Coming within 40 km",1.5,false)
	await put(Vector3(0,-38800,0),Vector3(0,-900,0))
	await seconds(.7)
	await record(peers)
	await until(func(): return not o.beside(),10)
	await seconds(1.)
	await judge(peers,"and out again",1.5,false)

	# The guest of the module takes the line.
	await visit(peers,alfa,"Module")
	check(await until(func(): return not Contracts.active(),8),"Latch takes the crates")
	await seconds(1.)
	for peer in peers:
		var g:Dictionary=await ask(peer,"station")
		check(not g.contract and g.reward==Contracts.last_reward and not g.reward.is_empty(),"%s: contract complete, %s"%[session.player_name(peer),g.reward])
	# Time runs at the port.
	f.warp.ask("propose")
	for i in 5:
		if f.warp.factor==100: break
		await seconds(.3)
		for peer in peers: await ask(peer,"vote",["yes"])
		await seconds(.5)
		if f.warp.factor<100: f.warp.ask("propose")
	await seconds(1.)
	var fast:=true
	for peer in peers: fast=fast and (await ask(peer,"station")).warp==100
	check(f.warp.factor==100 and fast,"x100 at the port for all (%d, %s)"%[f.warp.factor,f.warp.note])
	await record(peers)
	await seconds(3.)
	await judge(peers,"Docked at x100",2.,false)
	var drawn:=0.
	for i in 40:
		await process_frame
		drawn=maxf(drawn,o.get_global_transform_interpolated().origin.distance_to(f.rocket.get_global_transform_interpolated()*o.face(f.rocket)))
	await physics_frame
	print("drawn ",drawn," tick ",Engine.physics_ticks_per_second," ",Engine.time_scale," gap ",o.gap())
	check(o.docked() and drawn<.5 and o.gap()<.1 and not f.rocket.broken,"The ship holds on: %.3f m"%o.gap())
	f.warp.ask("stop")
	await seconds(1.5)
	await record(peers)
	await seconds(1.5)
	await judge(peers,"After the warp")

	# Let go, then once more from the jump seat.
	await record(peers)
	o.undock()
	check(await until(func(): return o.state==o.FREE,40),"Clear of the port")
	await seconds(1.)
	await judge(peers,"Release")
	var rider:int=peers.back()
	if f.net.kind_of(f.net.my_seat_of(rider))!="chair":
		var chair:int=f.chairs.list.filter(func(x): return not f.net.seats.has(x.uid))[0].uid
		await ask(rider,"seat",[chair])
		await seconds(.6)
	check(f.net.kind_of(f.net.my_seat_of(rider))=="chair","%s in a jump seat"%session.player_name(rider))
	await visit(peers,rider,"Jump seat")
	await host_leaves(peers,"the station")
	finish()
