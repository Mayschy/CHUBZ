extends Node
## Judge of the running contract (FlightSession adds this node as "Jobs").
##
## Deliveries of Creative and of the career are counted here: crates at rest in the zone of the
## destination. The career adds flights for the office, crates and people to collect at a station,
## and limits (g, minutes, soft or night landing). What happened so far lives in `run` and ends
## with the flight; the contract itself stays active until it is done or dropped.
##
## The host decides. Guests get packed() from Session.job_state and the news from job_event.
## station.gd draws the banner and the objective plate, jobs_hud.gd the gauges on it.

const EVA = preload("res://scripts/flight/eva.gd")
const Seats = preload("res://scripts/flight/seats.gd")
const Kit = preload("res://scripts/social/kit.gd")
const Field = preload("res://scripts/puffin/puffin_field.gd")
const HOME := CareerJobs.HOME
const HALFWAY := &"halfway"    # docked, not landed: orbital.gd
const HANDLING := 3.0        # s after docking until the crew of the station moves the crates
const STATE_HZ := 5.0
const JUDGE := .5
const PICKUP := 3000.0       # crates come out when somebody is this close to the station
const PAD_NEAR := 700.0      # a passenger walks this far to the rocket
const ARRIVED := 1400.0      # passengers get off anywhere on the plateau
const LANDING := 5000.0      # soft and night landings are judged within this distance
const BOARD_TIME := 3.0
const REST_SPEED := .5
const G_SMOOTH := .12        # s: a jolt shorter than this breaks nothing
const EVA_FLOOR := 70000.0
const WAVE_FLOOR := 5000.0   # duo_wave
const PHOTO_FLOOR := 80000.0
const BEACON_REACH := 7.0    # m on foot
const ALTITUDE := {&"office_ground": 1000., &"office_ten": 10000., &"office_crew": 10000., &"office_soft": 3000., &"office_engine": 5000., &"office_space": 70000.,
	&"duo_wave": 5000., &"duo_fire": 10000., &"duo_sign": 70000.}
const SOFT := 5.0
## Where the crates wait, on the station's asphalt near its north edge (site frame, metres).
const STACK := Vector3(14, 0, -31)

var flight
var riding: StringName = &""    # client in the cabin
var seat_uid := -1
var run := {}
var note := ""                  # why it failed, "" while the try is good
var smooth_g := 1.0
var waited := 0.0               # s the passenger has been walking to the rocket
var timer := 0.0
var sent := 0.0
var rested := 0.0
var landings := 0
var flying := false
var last_dir := Vector3.ZERO
var shares := []              # part of the pay each counted crate is worth
var cable := {}               # peer -> when they left the hatch


func _ready() -> void:
	name = "Jobs"
	process_physics_priority = 49          # just before the station's plate and pump
	flight.staging.separated.connect(_separated)
	_begin(true)


func authority() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- queries


## The running contract when it is one of the career's, else {}.
func job() -> Dictionary:
	var c := Contracts.current()
	return c if Contracts.active() and c.has("client_id") else {}


func kind() -> String:
	return job().get("kind","")


## Where the goods or the passenger are now: at `from` still, or on the way.
func collected() -> bool:
	return riding!=&"" if kind()=="passenger" else bool(run.picked)


## The place to fly to now: a station id, "home", "kryos", or "" for flights of the office.
func goal() -> StringName:
	var c := Contracts.current()
	if not Contracts.active() or c.is_empty(): return &""
	if not c.has("client_id"): return c.station
	if c.kind=="flight": return c.from if c.station==&"camp" and not run.picked else c.station
	if collected() or c.kind=="delivery" and not run.late: return c.station
	return c.from


func goal_direction() -> Vector3:
	var id := goal()
	if id==HOME: return Vector3.UP
	if id==HALFWAY: return Vector3.ZERO
	return Stations.direction(Stations.FLAG if id==Stations.FLAG.id else Stations.by_id(id)) if id!=&"" else Vector3.ZERO


func limit(key: String, fallback := 0.0) -> float:
	var c := job()
	var most: Dictionary = c.limits if not c.is_empty() else Goods.limits(Contracts.current().get("need",{})) if Contracts.active() else {}
	return float(most.get(key,fallback))


## The goods have left their owner: sun and heat count from now on.
func under_way() -> bool:
	return Contracts.active() and (job().is_empty() or collected())


## Peak g the goods on board stand, 0 without such a limit. The hop autopilot flies by it.
func gentle() -> float:
	return limit("g") if collected() or _enough(aboard()) else 0.0


## Metres along the ground from the scene point p to a place, INF on the other world.
func distance(place: StringName, p: Vector3) -> float:
	if place==HOME:
		if flight.world.icy: return INF
		var q: PackedFloat64Array = flight.world.planet(p)
		return Vector3.UP.angle_to(Vector3(q[0],q[1],q[2]))*Terrain.RADIUS
	return flight.station.goal_distance(place,p)


func _bodies() -> Array:
	return ([flight.rocket]+flight.detached).filter(func(b): return is_instance_valid(b) and b.is_inside_tree() and b.stack!=null)


## Crates of the contract inside the bays of the rocket, by kind.
func aboard() -> Dictionary:
	var count := {}
	for body in _bodies():
		if body.broken: continue
		for row in body.stack.entries:
			var cells := Cargo.contents(row)
			for i in cells.size():
				if cells[i]!="" and not Goods.ruined(cells[i],Cargo.conditions(row)[i]): count[cells[i]] = int(count.get(cells[i],0))+1
	return count


func _enough(count: Dictionary) -> bool:
	var need: Dictionary = Contracts.current().get("need",{})
	return not need.is_empty() and need.keys().all(func(k): return int(count.get(k,0))>=int(need[k]))


func _resting(body: RocketBody) -> bool:
	return not body.broken and body.on_ground and body.linear_velocity.length()<REST_SPEED


# ---------------------------------------------------------------- the run


## A clean try. `first`: the flight has just begun, so the crates may be loaded on the pad.
func _begin(first := false) -> void:
	run = {"take": Contracts.takes, "picked": false, "late": not first and flight.launched, "g": 0., "clock": 0., "rolling": false,
		"top": 0., "turn": 0., "staged": false, "touch": -1., "welcome": false, "friends": 0, "docked": false, "lined": false, "waved": false, "outside": true, "pair": false,
		"gate": 0, "lap": 0., "air": 0.}
	note = ""
	smooth_g = 1.0
	waited = 0.
	rested = 0.


## Back where the goods came from, they are handed over once more.
func _again() -> void:
	for key in ["g","clock"]: run[key] = 0.
	run.rolling = false
	run.welcome = false
	note = ""


func _separated(_cuts: Array, _bodies_now: Array, _old: RocketBody) -> void:
	if flying and flight.ground.agl(flight.rocket.position)>100.: run.staged = true


func _physics_process(dt: float) -> void:
	if authority():
		if run.take!=Contracts.takes: _changed_job()
		_measure(dt)
		timer -= dt
		if timer<=0.:
			timer = JUDGE
			_judge()
		_walk_in(dt)
		if Session.is_host():
			sent += dt/maxf(1.,Engine.time_scale)
			if sent>1./STATE_HZ:
				sent = 0.
				Session.send(Callable(Session,"rpc").bind("job_state",packed()),64)
	_block_seat()
	flight.chart.goal = goal()


## Another contract was taken in flight: the goods of the old one stay with their owner.
func _changed_job() -> void:
	_leave()
	_begin()
	if not flight.launched or not Career.on(): return
	for id in flight.cargo.crates.keys():
		var crate: CargoCrate = flight.cargo.crates[id]
		if is_instance_valid(crate): flight.cargo.remove(crate)
	for bay in flight.cargo.bays():
		var cells := Cargo.contents(bay.row)
		for i in cells.size():
			if cells[i]!="": Cargo.set_slot(bay.row,i,"")
		flight.cargo._mass_changed(bay)
	for wreck in get_tree().get_nodes_in_group("chubz_wreck"): wreck.spawned = false


## What has to be watched on every tick.
func _measure(dt: float) -> void:
	var b: RocketBody = flight.rocket
	var up: bool = flight.launched and not b.on_ground and not b.broken
	if flight.airborne and not flying:
		# A new hop: only what happens from here to the next landing counts.
		for key in ["top","turn"]: run[key] = 0.
		run.staged = false
		run.docked = false
		run.lined = false
		run.touch = -1.
		run.welcome = false
		run.waved = false
		run.outside = true
	flying = flight.airborne
	if flight.orbital.docked():
		run.docked = true
		run.lined = run.lined or flight.orbital.lined
	if up and flight.net and job().get("crew",1)>1:
		var riders := _riders()
		run.outside = run.outside and not riders.is_empty()
		if b.altitude()>=WAVE_FLOOR: run.waved = run.waved or riders.any(_waving)
	if up:
		run.top = maxf(run.top,b.altitude())
		smooth_g = lerpf(smooth_g,b.proper_g,1.-exp(-dt/G_SMOOTH))
	else: smooth_g = 1.
	rested = rested+dt if flight.launched and _resting(b) else 0.
	if flight.landings!=landings:
		landings = flight.landings
		run.touch = b.touchdown
		run.friends = friends()
		run.pair = _paired()
		_touched()
	var c := job()
	if c.is_empty() or note!="" or c.kind=="flight" or not collected(): return
	if up:
		run.g = maxf(run.g,smooth_g)
		run.rolling = true
	if run.rolling: run.clock += dt
	if c.strict.has("g") and run.g>c.strict.g:
		_fail("%.1f g. The limit was %.1f." % [run.g,c.strict.g])
	elif c.limits.has("minutes"):
		# As good as new for half of the time, then it goes.
		var left := clampf(2.-2.*run.clock/(c.limits.minutes*60.),0.,1.)
		if left<1.: flight.cargo.care.age(left)
		if left<=0.: _fail("Too late. "+Goods.trait_of(_clocked(c.need),"ruin",""))


func _clocked(need: Dictionary) -> String:
	for k in need:
		if Goods.trait_of(k,"clock",false): return k
	return ""


## Goods of this kind are beyond saving. Enough of them may be left.
func spoiled(what: String) -> void:
	var need: Dictionary = Contracts.current().get("need",{})
	if not Contracts.active() or not need.has(what) or note!="": return
	if not job().is_empty() and not collected(): return
	if not flight.launched: return
	var good: int = aboard().get(what,0)+flight.puffins.goods().get(what,0)
	for id in flight.cargo.crates:
		var crate: CargoCrate = flight.cargo.crates[id]
		good += int(crate.kind==what and crate.cond>0.)
	if good<int(need[what]): _fail(Goods.trait_of(what,"ruin",""))


## Other scenes' business that has to reach the guests: see receive_event.
func news(what: String, args: Array) -> void:
	_tell(what,args)


## The rocket came down somewhere with the goods on board.
func _touched() -> void:
	var c := job()
	if c.is_empty() or note!="" or c.kind=="flight" or not collected(): return
	if distance(c.station,flight.rocket.position)>LANDING: return
	if c.strict.has("soft") and run.touch>c.strict.soft: _fail("Touched down at %.1f m/s. Under %.1f was agreed." % [run.touch,c.strict.soft])
	elif c.limits.has("night") and not Navigation.is_night(flight.world.radial(flight.rocket.position).normalized()): _fail("Landed in broad daylight.")
	else: run.welcome = true


func _fail(why: String) -> void:
	note = why
	_tell("fail",[why])


func _judge() -> void:
	var c := Contracts.current()
	_count(c)
	if Career.on(): _greet()
	if not Contracts.active() or c.is_empty(): return
	if c.get("map",false):
		if Contracts.mapped(): _complete()
		return
	if c.get("base",false):
		if flight.ice.done(): _complete()
		return
	if not c.has("client_id"):
		if _enough(flight.station.zone_counts): _complete()
		return
	if c.kind=="flight":
		if note=="" and _flown(c.id): _complete()
		return
	if HALFWAY in [c.from,c.station] and _through_the_port(c): return
	if c.from!=HALFWAY: _source(c)
	if note!="": return
	var landed: bool = run.welcome or not (c.strict.has("soft") or c.strict.has("night"))
	if c.kind=="passenger":
		if riding==&"": return
		var where := Seats.locate(_bodies(),seat_uid)
		if where.is_empty() or where.body.broken: _lost()
		elif landed and _resting(where.body) and rested>1.5 and distance(c.station,where.body.global_position)<ARRIVED: _complete()
	elif landed and run.picked and _enough(flight.station.zone_counts): _complete()


## Docked at Halfway: its crew takes the goods out of the bays, or puts them in.
func _through_the_port(c: Dictionary) -> bool:
	if not flight.orbital.docked() or flight.orbital.docked_for<HANDLING: return false
	if c.from==HALFWAY:
		if note!="": _again()
		if run.picked and _enough(aboard()): return false
		if _load(c.need): run.picked = true
		elif note=="": flight.social.note("No room: Latch needs an empty G-01 bay")
		return false
	if note!="" or not _enough(aboard()): return false
	run.welcome = true
	shares.clear()
	var left: Dictionary = c.need.duplicate()
	for bay in flight.cargo.bays():
		var cells := Cargo.contents(bay.row)
		for i in cells.size():
			if int(left.get(cells[i],0))<=0 or Goods.ruined(cells[i],Cargo.conditions(bay.row)[i]): continue
			left[cells[i]] -= 1
			shares.append(Goods.share(Cargo.conditions(bay.row)[i]))
			Cargo.set_slot(bay.row,i,"")
		flight.cargo._mass_changed(bay)
	_complete()
	shares.clear()
	return true


func _load(need: Dictionary) -> bool:
	var goods := []
	var there := aboard()
	for k in need:
		for i in int(need[k])-int(there.get(k,0)): goods.append(k)
	var room := []
	for bay in flight.cargo.bays():
		var cells := Cargo.contents(bay.row)
		for i in cells.size():
			if cells[i]=="": room.append([bay,i])
	if room.size()<goods.size(): return false
	for i in goods.size():
		Cargo.set_slot(room[i][0].row,room[i][1],goods[i])
		flight.cargo._mass_changed(room[i][0])
	return true


## Crates resting in the zone of the contract's destination.
func _count(c: Dictionary) -> void:
	var place: StringName = c.get("station",&"kettle")
	var zone := {}
	for k in c.get("need",{}): zone[k] = 0
	flight.station.zone_counts = zone
	shares.clear()
	if place==&"": return
	for crate in flight.cargo.loose():
		if not is_instance_valid(crate) or crate.carrier!=0 or crate.arrive>0. or not crate.is_inside_tree(): continue
		if not zone.has(crate.kind) or crate.cond<=0.: continue
		var floats: bool = Goods.trait_of(crate.kind,"floats",false) and not flight.world.icy
		if crate.linear_velocity.length()>(1.5 if floats else REST_SPEED): continue
		# A slow throw can briefly pass through zero velocity.
		var bottom: float = flight.ground.agl(crate.global_position)-crate.half()
		if (absf(bottom)<.15 or floats and bottom<3.) and distance(place,crate.global_position)<=float(c.get("zone",Contracts.ZONE)):
			zone[crate.kind] += 1
			shares.append(Goods.share(crate.cond))


## Standing at a station once is enough to know whoever lives there.
func _greet() -> void:
	if flight.orbital.docked(): Contracts.visit(HALFWAY)
	if not flight.launched or flight.world.icy or rested<=0.: return
	var i: int = flight.station.site_at(flight.rocket.global_position)
	if i>=0: Contracts.visit(flight.station.sites[i].station.id)


# ---------------------------------------------------------------- flights of the office


func _flown(id: StringName) -> bool:
	if Field.ours(id): return flight.puffins.field.done(id)
	match id:
		&"office_wave": return _waved()
		&"ridge_beacon": return _at_beacon()
		&"halfway_photo":
			var crew := _outside() if flight.social and flight.rocket.altitude()>=PHOTO_FLOOR else []
			return crew.filter(_waving).size()>1
		&"office_orbit":
			var b: RocketBody = flight.rocket
			var dir: Vector3 = b.world.radial(b.position).normalized()
			if flight.world.icy or b.broken or b.altitude()<b.world.top: run.turn = 0.
			elif last_dir!=Vector3.ZERO: run.turn += last_dir.angle_to(dir)
			last_dir = dir
			return run.turn>=TAU
	# Everything else ends with a landing and somebody to tell about it.
	if rested<1. or run.touch<0. or flight.landings==0: return false
	match id:
		&"office_soft": return run.top>=ALTITUDE[id] and run.touch<SOFT
		&"office_stage": return run.staged
		&"office_dock": return run.docked
		&"halfway_line": return run.docked and run.lined
		&"duo_wave": return run.top>=ALTITUDE[id] and run.waved and run.friends>0
		&"duo_fire": return run.top>=ALTITUDE[id] and flight.faults.mended>0 and run.friends>0
		&"duo_sign": return run.top>=ALTITUDE[id] and run.pair
		&"kettle_outside": return run.outside and run.friends>0 and distance(&"kettle",flight.rocket.global_position)<ARRIVED
		&"office_crew": return run.top>=ALTITUDE[id] and flight.faults.mended>0
		&"office_engine": return run.top>=ALTITUDE[id] and _bodies().any(func(b): return _resting(b) and b.stack.parts.any(func(p): return p.thrust>0 and not p.solid))
	return run.top>=ALTITUDE.get(id,INF)


## Friends of the pilot who are aboard now: Career pays extra for each of them.
func friends() -> int:
	if not flight.net: return 0
	var n := 0
	for uid in flight.net.seats:
		if flight.net.seat_body(uid)==flight.rocket and Session.players.has(flight.net.seats[uid]): n += 1
	return maxi(0,n-1)


## Peers on the jump seats of the rocket.
func _riders() -> Array:
	return flight.net.seats.values().filter(func(peer): return flight.boarding.seat_kind(peer)=="chair")


## His last wave is not over yet.
func _waving(peer: int) -> bool:
	var move: Array = flight.social.moves.get(peer,[0,-99.])
	return move[0]==Kit.move_id(4) and flight.social.clock-move[1]<Kit.length(move[0])


## Pilot and friend in the two seats of one Duo.
func _paired() -> bool:
	if not flight.net: return false
	for row in flight.rocket.stack.entries:
		if row.id=="duo" and flight.net.seats.has(int(row.uid)) and flight.net.seats.has(int(row.uid) | RocketStack.OPPOSITE): return true
	return false


func _at_beacon() -> bool:
	for node in get_tree().get_nodes_in_group("chubz_highlands"):
		if flight.world.icy or not node.beacon.visible: continue
		for pair in flight.cargo.everyone():
			if pair[1].global_position.distance_to(node.beacon.global_position)<BEACON_REACH: return true
	return false


func _outside() -> Array:
	if flight.net: return flight.net.eva_crew.keys()
	return [Session.me()] if flight.boarding.eva.active else []


## Somebody on the cable has started to wave since they left the hatch.
func _waved() -> bool:
	var crew := _outside() if flight.social and flight.rocket.altitude()>=EVA_FLOOR else []
	for peer in cable.keys():
		if not peer in crew: cable.erase(peer)
	for peer in crew:
		if not cable.has(peer): cable[peer] = flight.social.clock
		var move: Array = flight.social.moves.get(peer,[0,-99.])
		if move[0]==Kit.move_id(4) and move[1]>cable[peer]: return true
	return false


# ---------------------------------------------------------------- at the station


## Crates wait where they are collected, as soon as somebody is near enough to see them.
func _source(c: Dictionary) -> void:
	var b: RocketBody = flight.rocket
	var away := INF
	if not b.broken: away = distance(c.from,b.global_position)
	var beside: bool = away<(FlightSession.HOME_RANGE if c.from==HOME else PICKUP) and rested>.5
	if note!="" and beside: _again()
	if c.kind=="passenger": return
	var load := aboard()
	if beside or not flight.launched: run.picked = _enough(load)
	elif not run.picked: run.picked = _enough(load) and away<INF
	# On the pad the yard brings them (cargo_yard.pad_supply).
	if run.picked or c.from==HOME and not run.late: return
	for pair in flight.cargo.everyone(): away = minf(away,distance(c.from,pair[1].global_position))
	if away>PICKUP or c.from==HOME and not beside: return
	if c.from==&"crater": return         # wreck.gd puts the core there
	flight.cargo.purge(c.need)
	var towed: Dictionary = flight.puffins.goods()
	for k in towed: load[k] = int(load.get(k,0))+int(towed[k])
	for id in flight.cargo.crates:
		var k: String = flight.cargo.crates[id].kind
		load[k] = int(load.get(k,0))+1
	var n := 0
	for k in c.need:
		for i in int(c.need[k])-int(load.get(k,0)):
			flight.cargo.spawn(k,flight.cargo.pad_spot(n,k) if c.from==HOME else _stack_spot(c.from,n,k))
			n += 1


func _stack_spot(station: StringName, n: int, crate: String) -> Transform3D:
	for s in flight.station.sites:
		if s.station.id!=station: continue
		var spot: Vector3 = s.node.to_global(STACK+Vector3(1.3*n,0,.25*n))
		var up: Vector3 = flight.world.up(spot)
		spot += up*(Cargo.SIZE[crate]*.5+.03-flight.ground.agl(spot))
		return Transform3D((s.node.global_basis*Basis(Vector3.UP,.18*n)).orthonormalized(),spot)
	return Transform3D()


# ---------------------------------------------------------------- the passenger


## uid of a free place in a Vista of the rocket, -1 without one.
func free_seat() -> int:
	for row in flight.rocket.stack.entries:
		if row.id!="lounge": continue
		for uid in [int(row.uid) | RocketStack.OPPOSITE,int(row.uid)]:
			if not _sat(uid): return uid
	return -1


func _sat(uid: int) -> bool:
	if uid==seat_uid: return true
	if flight.net: return flight.net.seats.has(uid)
	return not flight.boarding.outside and flight.boarding.seat_uid==uid


## The rocket stands at the passenger's station with a free place in a Vista.
func passenger_ready() -> bool:
	return waited>0. if Session.is_client() else _ready_to_board()


func _ready_to_board() -> bool:
	var c := job()
	if c.get("kind","")!="passenger" or riding!=&"" or note!="": return false
	var b: RocketBody = flight.rocket
	return flight.launched and _resting(b) and b.delivered_thrust<=0. and distance(c.from,b.global_position)<PAD_NEAR and free_seat()>=0


## Nobody has to press anything: a rocket that waits is an invitation.
func _walk_in(dt: float) -> void:
	waited = waited+dt if _ready_to_board() else 0.
	if waited>=BOARD_TIME: board()


## Puts the passenger into the seat. Also for whoever wants to skip the walk.
func board() -> bool:
	if not authority() or not _ready_to_board(): return false
	seat_uid = free_seat()
	riding = job().passenger
	waited = 0.
	_again()
	_tell("aboard",[String(riding)])
	return true


func _leave() -> void:
	riding = &""
	seat_uid = -1


func _lost() -> void:
	var who: Dictionary = Career.CLIENTS[riding]
	_leave()
	_begin()
	_tell("lost",["%s is back at %s and will not discuss it." % [who.name,who.place]])


## boarding.taken is rebuilt from the seat map online, so the seat is claimed again every tick.
var _blocked := -1
func _block_seat() -> void:
	var taken: Dictionary = flight.boarding.taken
	if _blocked>=0 and _blocked!=seat_uid:
		if not flight.net or not flight.net.seats.has(_blocked): taken.erase(_blocked)
		_blocked = -1
	if seat_uid>=0:
		taken[seat_uid] = 0
		_blocked = seat_uid


func seat_note() -> String:
	return "%s sits there" % Career.CLIENTS[riding].name if riding!=&"" else ""


# ---------------------------------------------------------------- news


func _complete() -> void:
	var crew := []
	if Session.online():
		for peer in Session.players: crew.append(Session.player_name(peer))
	else: crew.append(Session.nick)
	var id := String(Contracts.current().id)
	var quality := 1.
	if not shares.is_empty(): quality = shares.reduce(func(a,b): return a+b)/shares.size()
	Contracts.complete(crew,quality,run.friends if flight.rocket.on_ground else friends())
	_leave()
	var reward := Contracts.last_reward if Career.on() else {}
	if Session.is_host(): Session.send(Callable(Session,"rpc").bind("station_event","complete",[id,crew,reward]),96)
	flight.station.celebrate(reward)


func _tell(what: String, args: Array) -> void:
	if Session.is_host(): Session.send(Callable(Session,"rpc").bind("job_event",what,args),64)
	receive_event(what,args)


func receive_event(what: String, args: Array) -> void:
	match what:
		"spool": flight.ignite_wait.show(args[0])
		"gate": flight.puffins.gate(args[0])
		"lap": flight.social.note("Too slow   •   back to the first gate")
		"probe": flight.probes.receive(args)
		"ice": flight.ice.receive(args)
		"key": _pressed(args[0],args[1],args[2])
		"orbital": flight.orbital.receive_event(args[0],args.slice(1))
		"crew_lost": flight.watch.show(args[0],args[1])
		"blast": flight.cargo.care.show_blast(flight.world.local(args[0]))
		"fail": flight.station.plate("NOT THIS TIME",String(args[0])+"\n"+retry_text(),true)
		"lost": flight.station.plate("PASSENGER LOST",String(args[0]),true)
		"aboard": flight.station.plate("%s IS ABOARD" % String(Career.CLIENTS[StringName(args[0])].name).to_upper(),"One seat of the Vista is taken.",false)


## P and N belong to the whole crew: everybody reads whose hand it was.
func _pressed(peer: int, what: String, on: bool) -> void:
	var who := "You" if peer==Session.me() else Session.player_name(peer)
	var words: String = {"chute": "%s armed the parachute   (P)" if on else "%s packed the parachute away   (P)","legs": "%s put the legs out   (N)" if on else "%s folded the legs   (N)"}.get(what,"%s")
	flight.social.note(words % who)


## Host and Solo: a crew member pressed P or N.
func key(peer: int, what: String) -> void:
	var b: RocketBody = flight.rocket
	if what=="chute":
		if b.broken or not b.has_chute: return
		if b.recovery.jammed:
			flight.social.publish(["note",peer,"Parachute jammed   •   it wants a wrench"],peer)
			return
		b.recovery.toggle_arm()
		if Session.online(): news("key",[peer,what,b.recovery.chute_state!="Packed"])
	else:
		var was := b.gear_down
		b.toggle_legs()
		if Session.online() and was!=b.gear_down: news("key",[peer,what,b.gear_down])


func retry_text() -> String:
	var c := job()
	if c.is_empty(): return ""
	return "The contract stays open. Start again from %s." % CareerJobs.place(c.from)


func packed() -> Array:
	return [String(riding),seat_uid,note,waited,run.picked,run.late,snappedf(run.g,.01),snappedf(run.clock,.1),snappedf(run.top,1.),snappedf(run.turn,.001),snappedf(smooth_g,.01),run.staged,run.rolling,run.gate,snappedf(run.lap,.1),snappedf(run.air,.1)]


func receive_state(data: Array) -> void:
	if data.size()<16: return
	riding = StringName(data[0])
	seat_uid = data[1]
	note = data[2]
	waited = data[3]
	run.picked = data[4]
	run.late = data[5]
	run.g = data[6]
	run.clock = data[7]
	run.top = data[8]
	run.turn = data[9]
	smooth_g = data[10]
	run.staged = data[11]
	run.rolling = data[12]
	run.gate = data[13]
	run.lap = data[14]
	run.air = data[15]


# ---------------------------------------------------------------- words for the plate


## What to do now, one short line.
func task() -> String:
	if KryosBase.running(): return flight.ice.task()
	var c := job()
	if c.is_empty(): return Contracts.current().get("goal","")
	if c.kind=="flight": return (note+"  New crates are on the way" if note!="" else flight.puffins.field.task()) if Field.ours(c.id) else c.goal
	var from := CareerJobs.place(c.from)
	var to := CareerJobs.place(c.station)
	if note!="": return "Failed. Start again from %s" % from
	if c.kind=="passenger":
		var who: String = Career.CLIENTS[c.passenger].name
		if riding!=&"": return "%s is aboard. Land at %s" % [who,to]
		return "%s is on the way to the rocket" % who if waited>0. else "Collect %s at %s" % [who,from]
	if collected() or c.kind=="delivery" and not run.late: return "Bring %s to %s" % [Goods.list(c.need),to]
	return "Load %s at %s" % [Goods.list(c.need),from]
