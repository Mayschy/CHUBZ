extends "check_net_flight.gd"
## Scissor lift online, two processes, started by tools/run_net_lift_checks.sh:
## the guest rides, drives from the deck and from the pedestal, and tows.

var push := 0.0


## A headless window never captures the mouse, so real Q / E are not read: send what they would.
func _process(_dt: float) -> bool:
	if push != 0.0 and hall() and hall().net:
		var h=hall()
		h.net.input_timer = 0.0
		session.send(session.rpc_id.bind(1,"hall_input",Vector2.ZERO,false,false,h.player.rotation.y,h.player.look_x,push),40)
	return false


func lift_view() -> Dictionary:
	var h=hall()
	var g=h.gantry
	return {"height":g.height,"at":g.global_position,"yaw":g.rotation.y,"bridge":g.bridge,"gate":g.front_open,"y":h.player.global_position.y,
		"line":h.hint.text,"note":h.notice.text,"towing":h.towing,"hands":h.player.grip.pulling()}


func client_command(command: String,args: Array):
	match command:
		"lift": return lift_view()
		"drive": push = args[0]
		"walk": hall().player.forced_move = args[0]
		"face":
			hall().player.rotation.y = args[0]
			hall().player.look_x = 0.0
			hall().player.head.rotation.x = 0.0
		"tow":
			hall().player.head.look_at(hall().gantry.to_global(hall().gantry.HANDLE))
			return hall().net.grab_aimed()
		"drop": hall().net.send_act("release",[])
		_: return super.client_command(command,args)
	return true


func client_run() -> void:
	check(session.join("127.0.0.1:%d" % port) == OK,"Joining")
	await until(func(): return hall() != null and hall().net != null,60)
	while session.online():
		await process_frame
	check(expecting_exit,"The host closed the game: "+session.last_message)
	finish()


func host_run() -> void:
	session.nick = "Hosty"
	workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json"))
	check(session.host(port) == OK,"Host opens UDP %d" % port)
	session.start()
	check(await until(func(): return hall() != null and session.players.size() == 2,60),"Alfa joined")
	var a := peer_named("Alfa")
	await until(func(): return hall().net and hall().net.ready_peers.has(a) and hall().net.avatars.has(a),30)
	await seconds(2.0)
	var g = hall().gantry
	var guest = hall().net.avatars[a]
	# --- on the deck
	guest.global_position = g.to_global(Vector3(.4,g.height+.05,.2))
	await seconds(.8)
	var v: Dictionary = await ask(a,"lift")
	check(v.line.begins_with("LIFT"),"Alfa on the deck sees the lift hint (%s)" % v.line)
	await ask(a,"drive",[1.0])
	await seconds(3.0)
	v = await ask(a,"lift")
	check(g.height > 4.0 and absf(guest.global_position.y-g.height) < .1,"Alfa drives the lift up with E and rides it (deck %.2f, Alfa %.2f)" % [g.height,guest.global_position.y])
	check(absf(v.y-v.height) < .15,"On Alfa's screen too, feet on the deck (%.2f / %.2f)" % [v.y,v.height])
	await ask(a,"drive",[0.0])
	await seconds(.8)
	v = await ask(a,"lift")
	check(absf(v.height-g.height) < .01,"Same height on both machines (%.2f / %.2f)" % [v.height,g.height])
	# --- bridge
	var low: float = hall().rocket.global_position.y+hall().crane.stack_low()
	var space: PhysicsDirectSpaceState3D = hall().get_world_3d().direct_space_state
	var level := low+3.0
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-20,level-.1,0),Vector3(5,level-.1,0),2))
	check(not hit.is_empty(),"A rocket hangs there")
	var rider: Vector3 = g.to_local(guest.global_position)
	g.global_position = Vector3(hit.position.x-g.DECK.x-1.0,0.02,0)
	g.set_height(level)
	guest.global_position = g.to_global(Vector3(rider.x-1,level+.03,rider.z))
	await seconds(2.5)
	v = await ask(a,"lift")
	check(g.bridge > .5 and absf(v.bridge-g.bridge) < .02 and v.gate,"The bridge is out on both machines (%.2f / %.2f)" % [g.bridge,v.bridge])
	await ask(a,"drive",[-1.0])
	await until(func(): return g.height <= g.MIN_H,15)
	await ask(a,"drive",[0.0])
	await seconds(.5)
	v = await ask(a,"lift")
	check(g.height < g.MIN_H+.01 and v.height < g.MIN_H+.01 and v.bridge < .01,"Q brings it down, bridge in (%.2f / %.2f)" % [g.height,v.height])
	# --- pedestal: the guest lifts the host
	g.global_position = hall().LIFT+Vector3(0,.02,0)
	hall().player.global_position = g.to_global(Vector3(.5,g.height+.05,0))
	hall().player.velocity = Vector3.ZERO
	guest.global_position = g.to_global(g.PEDESTAL+Vector3(-1.1,.05,0))
	await seconds(.8)
	check(g.height < g.MIN_H+.01,"The deck waits at the floor")
	await ask(a,"drive",[1.0])
	await seconds(2.0)
	await ask(a,"drive",[0.0])
	await seconds(.5)
	check(g.height > 2.0 and guest.global_position.y < .1 and absf(hall().player.global_position.y-g.height) < .1,"From the pedestal Alfa lifts the host (deck %.2f, host %.2f)" % [g.height,hall().player.global_position.y])
	# --- towing
	hall().player.respawn()
	g.set_height(g.MIN_H)
	guest.global_position = g.to_global(Vector3(-4.0,.05,.1))
	await ask(a,"face",[-PI/2])
	await seconds(.8)
	var from: Vector3 = g.global_position
	check(await ask(a,"tow"),"Alfa aims at the tow bar")
	await seconds(.4)
	v = await ask(a,"lift")
	check(hall().net.tows.has(a) and v.towing and v.hands,"and holds it with both hands")
	await ask(a,"walk",[Vector2(0,1)])
	await seconds(1.2)
	await ask(a,"walk",[Vector2.ZERO])
	await seconds(.4)
	await ask(a,"drop")
	await seconds(.8)
	v = await ask(a,"lift")
	check(g.global_position.distance_to(from) > 2.0 and g.global_position.y < .1,"The lift follows Alfa (%.1f m)" % g.global_position.distance_to(from))
	check(v.at.distance_to(g.global_position) < .05 and not v.towing and hall().net.tows.is_empty(),"Same place on both machines, hands off")
	await host_leaves([a],"lift")
	finish()
