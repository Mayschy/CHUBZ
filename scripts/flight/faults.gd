extends Node3D
## Career mode: things break and the crew repairs them by hand. Creative never breaks.
##
## - engine: gives no thrust. Only while nobody depends on it: resting away from home,
##   or coasting on an orbit that clears the air.
## - lights: the lamps of an occupied Horizon go out. The fuse box is on its wall.
## - solar:  one opened wing stops charging. The others keep working.
## - leak:   a tank loses fuel, slower and slower.
## - fire:   an engine burns outside: weaker, and after a minute it is out (engine).
## - leg:    the legs stay as they are.
## - door:   a cargo bay stands open and flaps; its goods are shaken twice as hard.
## - valve:  an engine can not be throttled down any more.
## - chute_jam: the parachute stays in its box.
## - wiring: cables burn: first the lights are out, after a minute the instruments.
##
## Things break because of what the crew does: a hard pull tears a tank, a hot hull sets an
## engine on fire, wings opened in the wind lose their mount, a hard landing jams the legs, a
## leak nobody closes finds the engine beside it. Besides that there is bad luck. It is dealt out
## at lift-off by phases of the flight (climb, coast, descent) and never by minutes on the clock,
## so time warp skips none of it: 2-3 a flight with friends, 1-2 alone.
##
## Repair: the right tool in the hand and the left mouse button held beside the broken part (from
## the jump seat, on foot, on the EVA cable, or floating in the cabin): the extinguisher for what
## burns, the wrench for the rest, bare hands for dynamite that lost its nerve. Or from any seat
## with K, three times slower. The host rolls and judges; guests mirror `list` and send
## "I am holding".

const Props = preload("res://scripts/props.gd")
const Kit = preload("res://scripts/fx/fx_kit.gd")
const EVA = preload("res://scripts/flight/eva.gd")
const NAMES := {"engine": "ENGINE OFFLINE", "lights": "CABIN LIGHTS OUT", "solar": "SOLAR MOUNT BROKEN",
	"leak": "TANK LEAK", "fire": "ENGINE FIRE", "leg": "LEGS JAMMED", "dynamite": "NERVOUS DYNAMITE",
	"door": "CARGO DOOR OPEN", "valve": "ENGINE VALVE STUCK", "chute_jam": "PARACHUTE JAMMED", "wiring": "CABLE FIRE"}
const BURNS := ["fire","wiring"]          # the extinguisher's business
const WRENCH := 1                         # items of the kit
const BOTTLE := 6
const BY_HAND := -1                       # in place of a key: the item in the hand, left button
const FUSE := Vector3(-1.05, -.02, .84)   # fuse box in the Horizon, module metres
const FUSE_REACH := .85
const REACH := 1.7                        # from the hull of the broken part
const HAND := 5.0                         # seconds of holding, with the right tool beside it
const REMOTE := HAND*3.0                    # K from any seat: three times slower
const EARLY := 45.0                       # s after lift-off in which nothing breaks
const CLIMB := Vector2(50, 105)           # s after lift-off: when the climb has its turn
const COAST := Vector2(.12, .6)           # share of the way through space
const ROUND := 420.0                      # s of it that count on an orbit without an end
const FALL := Vector2(.6, .92)            # of the height of the air, on the way down
const PEACE := 40.0                       # s after something broke or was repaired
const ALONE := .5                         # of the chance that a mistake breaks something
const LEAK := .004                        # of what is left in the tank, per second
const SPARE := 60.0                       # kg the leak takes at most while an autopilot counts on the rest
const BURN := 60.0                        # s until a fire eats the engine
const SPREAD := 60.0                      # s until a leak beside an engine catches fire
const SHORT := 60.0                       # s until a cable fire reaches the instruments
const STUCK := .35                        # least throttle of a stuck valve
const SHUT := Vector2(20, 3)              # s after the cut-off until the safety valve closes: by hand, autopilot
const PULL := 7.0                         # g, without the jolts, for HOLD_G seconds
const HOLD_G := .6
const HOT := .9                           # of what the hull stands, flown by hand: the autopilot cuts it finer and knows why
const WIND := 700.0                       # Pa on opened wings
const HARD := 5.5                         # m/s at touchdown by hand; the autopilot comes down with up to 9.9
const NERVE := .75                        # dynamite below this wants company
const DRILL := 2500.0                     # m: here the training contract breaks something
const ARM := 1.9                          # reach from the belt of the jump seat
const MOST := 5                           # per flight
const HOLD_TIMEOUT := .5

var flight
var list: Array = []          # [{kind, uid, fix}]
var wait := 0.0
var made := 0
var last := ""
var repairs := 0              # finished on this machine (tests, HUD)
var holders := {}             # host: peer -> [index in list, seconds a repair takes, time]
var clock := 0.0
var sent := 0.0
var asked := 0.0
var random := RandomNumberGenerator.new()
var sure := false             # tests: every mistake and every turn breaks something
var plan: Array = []          # turns of bad luck still to come on this hop: {phase, at}
var hop := 0.0                # s since lift-off
var coasted := 0.0
var peace := 0.0
var place := Vector3.INF      # where the last thing broke, in the rocket
var mended := 0               # host: repairs since the last lift-off
var drilled := false          # the training contract had its fault on this hop
var strain := {}              # cause -> how long it lasts already; INF once it broke something
var landings := 0
var guided := 0.0             # s since the autopilot let go, counted down
var hopping := false
var job := {}                 # what the local Chubz could repair now: {index, time, key, text}
var ui := CanvasLayer.new()
var panel: PanelContainer
var rows: Array = []
var signs := {}               # "kind uid" -> Node3D with label and sparks


func _ready() -> void:
	name = "Faults"
	random.randomize()
	_build_ui()


func authority() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- queries

func engine_out() -> bool:
	return list.any(func(f): return f.kind=="engine" and _index(f.uid)>=0 and flight.rocket.stack.entries[_index(f.uid)].get("active",false))


func lights_out(module_uid: int) -> bool:
	return list.any(func(f): return f.kind=="wiring" or f.kind=="lights" and f.uid==(module_uid & ~RocketStack.OPPOSITE))


## The pilot's instruments are dark.
func blind() -> bool:
	return list.any(func(f): return f.kind=="wiring" and f.get("age",0.)>SHORT)


func _index(uid: int) -> int:
	var entries: Array = flight.rocket.stack.entries
	for i in entries.size():
		if int(entries[i].uid)==uid: return i
	return -1


## Nobody needs the engine right now.
func calm() -> bool:
	var b: RocketBody = flight.rocket
	if b.delivered_thrust>0 or b.throttle>0 or not flight.warp or flight.warp.factor>10: return false
	if b.on_ground:
		var home := false
		if not flight.world.icy:
			var pad: Vector3 = flight.world.local(PackedFloat64Array([0.0,flight.world.radius,0.0]))
			home = b.global_position.distance_to(pad)<flight.HOME_RANGE
		return flight.finished and not home and b.linear_velocity.length()<.3
	if not flight.pilot.mode in ["","Departure window","Kryos orbit"]: return false
	return EVA.reentry_time(flight.boarding)==INF


# ---------------------------------------------------------------- host: rolling

## What may break now, [kind, uid].
func _candidates(phase := "coast") -> Array:
	var b: RocketBody = flight.rocket
	var found := []
	var stable := calm()
	var burning := b.throttle>0. or b.delivered_thrust>0.
	var spare: bool = b.recovery.chute_state in ["Packed","Armed"]
	for i in b.stack.entries.size():
		var row: Dictionary = b.stack.entries[i]
		var part: RocketPart = b.stack.parts[i]
		var uid := int(row.uid)
		var motor: bool = part.thrust>0 and not part.solid and row.get("active",false) and b.liquid_fuel()>0
		if stable and motor and not engine_out(): found.append(["engine",uid])
		if row.id=="horizon" and _manned(uid) and (b.on_ground or b.altitude()>20000): found.append(["lights",uid])
		if b.on_ground: continue
		if _tank(i): found.append(["leak",uid])
		# Only while it coasts: there is a minute to put it out before it is needed.
		if motor and not burning and phase!="descent" and b.altitude()>20000.: found.append(["fire",uid])
		if motor and burning and phase=="climb" and b.throttle>.3 and _throttled(): found.append(["valve",uid])
		if row.id in Cargo.CRATES: found.append(["door",uid])
		if String(row.id) in ["chute","side_chute"] and spare and (phase!="climb" or not burning): found.append(["chute_jam",uid])
		if String(row.id) in ["capsule","duo","passenger","lounge","horizon","battery"]: found.append(["wiring",uid])
	var wings: Array = b.bus.panels
	if b.bus.extension>=1 and (wings.size()>1 or stable) and not list.any(func(f): return f.kind=="solar"):
		found.append(["solar",int(wings[random.randi()%wings.size()].uid)])
	return found.filter(func(c): return not list.any(func(f): return f.kind==c[0] and (f.uid==c[1] or c[0] in ["wiring","chute_jam"])))


## Somebody or something may still need less thrust than now, and it is no landing.
func _throttled() -> bool:
	return not braking() and (flight.pilot.mode=="" or flight.rocket.altitude()<flight.world.top*.4)


## The engines are about to set the rocket down, or the ground is close.
func braking() -> bool:
	var b: RocketBody = flight.rocket
	if ["Brake","descent","Descend","approach","Retro","Capture","Insert","Rendezvous","Deorbit","Clear"].any(func(word): return word in flight.pilot.mode): return true
	return b.linear_velocity.dot(b.up())<0. and (b.throttle>0. or b.altitude()<flight.world.top*.4)


func _manned(uid: int) -> bool:
	var peers: Array = Session.players.keys() if Session.online() else [Session.me()]
	return peers.any(func(p):
		var seat: int = flight.cabin.seat_id(p)
		return seat>=0 and (seat & ~RocketStack.OPPOSITE)==uid)


func _crowd() -> bool:
	return Session.online() and Session.players.size()>1


## Bad luck of one hop, dealt at lift-off.
func _deal() -> void:
	plan.clear()
	hop = 0.
	coasted = 0.
	peace = 0.
	var turns := []
	if _crowd(): turns = [["climb",1.],["coast",1.],["descent",.45]]
	else:
		turns = [["climb",1.],["coast",.45]] if random.randf()<.5 else [["coast",1.],["climb",.45]]
		turns.append(["descent",.1])
	for t in turns:
		if not sure and random.randf()>t[1]: continue
		var span: Vector2 = {"climb": CLIMB,"coast": COAST,"descent": FALL}[t[0]]
		plan.append({"phase":t[0],"at":random.randf_range(span.x,span.y)})


## climb, coast, descent, or "" when nothing may break.
func phase() -> String:
	var b: RocketBody = flight.rocket
	if b.on_ground or hop<EARLY or braking(): return ""
	var up := b.linear_velocity.dot(b.up())
	if b.throttle<=0. and b.delivered_thrust<=0. and (b.altitude()>flight.world.top or up>-30. and b.altitude()>flight.world.top*.4): return "coast"
	return "climb" if up>0. else "descent"


## `dt` of the flight, also in time warp.
func _roll(dt: float) -> void:
	if not flight.launched or flight.rocket.broken or not Session.career or not flight.airborne: return
	hop += dt
	peace -= dt
	var now := phase()
	if now=="coast":
		if coasted==0.:
			# The turn in space comes after a share of this very coast.
			var b: RocketBody = flight.rocket
			var left: float = EVA.reentry_time(flight.boarding)
			if left<=0.: left = 2.*b.linear_velocity.dot(b.up())/b.world.gravity(b.position).length()
			for turn in plan:
				if turn.phase=="coast": turn.at *= minf(left,ROUND) if left<INF else ROUND
		coasted += dt
	if now=="" or wait>0. or peace>0. or made>=MOST or not list.is_empty(): return
	for turn in plan:
		var due := false
		match turn.phase:
			"climb": due = hop>=turn.at and now!="descent"
			"coast": due = now=="coast" and coasted>=turn.at
			"descent": due = now=="descent" and flight.rocket.altitude()<turn.at*flight.world.top
		if not due: continue
		var pick := _choose(_candidates(now))
		if pick.is_empty(): return
		plan.erase(turn)
		strike(pick[0],pick[1])
		return


## Another kind than last time, and rather far from there: somebody has to drive.
func _choose(options: Array) -> Array:
	options = options.filter(func(c): return c[0]!=last)
	if options.is_empty(): return []
	# Every kind has the same chance, however many tanks there are.
	var kinds := {}
	for c in options: kinds[c[0]] = kinds.get(c[0],[])+[c]
	var kind: String = kinds.keys()[random.randi()%kinds.size()]
	if kinds.has("engine") and random.randf()<.35: kind = "engine"      # it waits for quiet moments
	var spots: Array = kinds[kind]
	if place==Vector3.INF: return spots[random.randi()%spots.size()]
	var best: Array = spots[0]
	var far := -1.
	for c in spots:
		var d: float = flight.rocket.stack.positions[_index(c[1])].distance_to(place)*random.randf_range(.6,1.)
		if d>far:
			far = d
			best = c
	return best


func _alone() -> float:
	return 1. if _crowd() else ALONE


## A liquid tank with something in it to lose.
func _tank(i: int) -> bool:
	var b: RocketBody = flight.rocket
	var part: RocketPart = b.stack.parts[i]
	if part.solid or part.propellant<200. or part.thrust>0: return false
	return (float(b.stack.entries[i].get("remaining",0.)) if b.priority else b.fuel/maxf(1.,b.stack.fuel_capacity)*part.propellant)>part.propellant*.25


## A tank the crew can get at: the nearest one to a jump seat, else the lowest.
func _any_motor() -> int:
	var b: RocketBody = flight.rocket
	for i in b.stack.entries.size():
		if b.stack.parts[i].thrust>0 and not b.stack.parts[i].solid: return int(b.stack.entries[i].uid)
	return -1


func _any_tank() -> int:
	var b: RocketBody = flight.rocket
	var best := -1
	var gap := INF
	for i in b.stack.entries.size():
		if not _tank(i): continue
		var d: float = b.stack.positions[i].y*.01
		for c in flight.chairs.list:
			if c.body==b: d = minf(d,absf(b.stack.positions[i].y-b.stack.positions[c.index].y-c.y)*.001)
		if d<gap:
			gap = d
			best = int(b.stack.entries[i].uid)
	return best


## Something the crew did lasted `need` seconds: the first time on a hop it breaks a part.
func _cause(key: String, now: bool, dt: float, need: float) -> bool:
	if strain.get(key,0.)==INF: return false
	strain[key] = strain.get(key,0.)+dt if now else 0.
	if not now or strain[key]<need: return false
	strain[key] = INF
	return sure or random.randf()<=_alone()


func _causes(dt: float) -> void:
	var b: RocketBody = flight.rocket
	if not flight.launched or b.broken or not Session.career: return
	if flight.airborne and not hopping:
		strain.clear()
		_deal()
		mended = 0
		drilled = false
	hopping = flight.airborne
	guided = 3. if flight.pilot.mode!="" else guided-dt
	var drill: String = flight.jobs.job().get("fault","") if flight.jobs else ""
	if drill!="" and hopping and not drilled and b.altitude()>DRILL:
		drilled = true
		var uid := _any_motor() if drill=="fire" else _any_tank()
		if uid>=0: strike(drill,uid)
	if wait>1e6 or list.size()>=2: return               # tests want peace
	var hard: bool = flight.landings!=landings
	landings = flight.landings
	if _cause("pull",hopping and flight.jobs.smooth_g>PULL,dt,HOLD_G):
		var uid := _any_tank()
		if uid>=0: strike("leak",uid)
	elif _cause("heat",hopping and flight.pilot.mode=="" and b.recovery.heat_load>HOT,dt,1.):
		for i in b.stack.entries.size():
			if b.stack.parts[i].thrust>0 and not b.stack.parts[i].solid and not has("engine",int(b.stack.entries[i].uid)):
				strike("fire",int(b.stack.entries[i].uid))
				break
	elif _cause("wind",hopping and b.bus.extension>.3 and _wind(b)>WIND,dt,.5):
		if not list.any(func(f): return f.kind=="solar"): strike("solar",int(b.bus.panels[random.randi()%b.bus.panels.size()].uid))
	elif hard and guided<=0. and b.on_ground and b.touchdown>HARD and b.gear_down and not list.any(func(f): return f.kind=="leg") and _cause("leg",true,1.,0.):
		for row in b.stack.entries:
			if RocketPart.leg(row.id):
				strike("leg",int(row.uid))
				break


func _wind(b: RocketBody) -> float:
	return .5*preload("res://scripts/flight/rocket_forces.gd").air(b.altitude())*b.linear_velocity.length_squared()


func has(kind: String, uid: int) -> bool:
	return list.any(func(f): return f.kind==kind and f.uid==uid)


## Host, every tick: what broken things do.
func _suffer(dt: float) -> void:
	var b: RocketBody = flight.rocket
	for f in list.duplicate():
		var i := _index(f.uid)
		if i<0 or b.broken: continue
		f.age = f.get("age",0.)+dt
		if f.kind=="leak":
			var row: Dictionary = b.stack.entries[i]
			var share: float = float(row.remaining) if b.priority else b.fuel*b.stack.parts[i].propellant/maxf(1.,b.stack.fuel_capacity)
			var lost: float = share*(1.-exp(-LEAK*dt))
			if guided>0.: lost = minf(lost,maxf(0.,SPARE-f.get("lost",0.)))
			f.lost = f.get("lost",0.)+lost
			if b.priority: row.remaining -= lost
			b.fuel = maxf(0.,b.fuel-lost)
			if f.age>SPREAD and not f.get("spread",false):
				f.spread = true
				var motor := _neighbour(i)
				if motor>=0: strike("fire",motor)
		elif f.kind=="fire":
			if f.age>BURN:
				list.erase(f)
				strike("engine",f.uid)
		elif f.kind=="valve": _valve(f,b,dt)


## The engine that sits right at tank `i`, -1 without one.
func _neighbour(i: int) -> int:
	var stack: RocketStack = flight.rocket.stack
	for k in stack.parts.size():
		if stack.parts[k].thrust<=0 or stack.parts[k].solid or has("engine",int(stack.entries[k].uid)) or has("fire",int(stack.entries[k].uid)): continue
		var gap: Vector3 = stack.positions[k]-stack.positions[i]
		var beside := gap.slide(Vector3.UP).length()<stack.parts[i].radius+stack.parts[k].radius+.3
		if beside and absf(gap.y)<stack.parts[i].half(stack.entries[i])+stack.parts[k].half(stack.entries[k])+.3: return int(stack.entries[k].uid)
	return -1


## A stuck valve holds the thrust it had. Some seconds after the cut-off the safety valve closes
## behind it; it opens again with the next burn, and an autopilot that lands works around it.
func _valve(f: Dictionary, b: RocketBody, dt: float) -> void:
	var row: Dictionary = b.stack.entries[_index(f.uid)]
	if not f.has("floor"): f.floor = maxf(STUCK,b.throttle)
	if b.throttle>.01: f.shut = 0.
	elif f.has("shut"): f.shut += dt
	else: f.shut = SHUT.x                # it was not burning at all
	var least: float = f.floor
	if flight.pilot.mode!="" and braking() or f.shut>=(SHUT.y if guided>0. else SHUT.x): least = 0.
	row.valve = least


## Dynamite aboard that is losing its nerve: [{kind, uid, fix}], fix is what is left of it.
func nervous() -> Array:
	var out := []
	if not flight.launched or not flight.cargo: return out
	for row in flight.rocket.stack.entries:
		if not row.id in Cargo.CRATES: continue
		var cells := Cargo.contents(row)
		var worst := 1.
		for k in cells.size():
			if cells[k]=="dynamite": worst = minf(worst,Cargo.conditions(row)[k])
		if worst<NERVE: out.append({"kind":"dynamite","uid":int(row.uid),"fix":worst})
	return out


## Breaks a part now. Also the entry for tests.
func strike(kind: String, uid: int) -> void:
	last = kind
	made += 1
	peace = PEACE
	var at := _index(uid)
	if at>=0: place = flight.rocket.stack.positions[at]
	list.append({"kind":kind,"uid":uid,"fix":0.0,"age":0.0})
	if flight.warp and flight.warp.factor>1: flight.warp.ask("stop")
	_changed()


func _changed() -> void:
	_apply()
	sent = 0.0
	if Session.is_host(): Session.send(Callable(Session,"rpc").bind("fault_state",packed()),24*list.size()+8)


func packed() -> Array:
	return list.map(func(f): return [f.kind,f.uid,snappedf(f.fix,.01),snappedf(f.get("age",0.),.1)])


## Guest: the host's list.
func receive_state(data: Array) -> void:
	var fresh := []
	for row in data: fresh.append({"kind":String(row[0]),"uid":int(row[1]),"fix":float(row[2]),"age":float(row[3]) if row.size()>3 else 0.})
	list = fresh
	_apply()


## Marks the broken parts on the rocket and tells the crew about news.
func _apply() -> void:
	var keys := {}
	for f in list: keys["%s %d" % [f.kind,f.uid]] = f
	for row in flight.rocket.stack.entries:
		row.fault = keys.has("engine %d" % row.uid) or keys.has("solar %d" % row.uid)
		row.fire = keys.has("fire %d" % row.uid)
		row.door = keys.has("door %d" % row.uid)
		if not keys.has("valve %d" % row.uid): row.erase("valve")
	_hold_state()
	for key in keys:
		if not signs.has(key):
			signs[key] = _sign(keys[key])
			Navigation.sound.alarm(true)
			flight.flight_hud.lines_book.tell("fault_"+keys[key].kind)
	for key in signs.keys():
		if keys.has(key): continue
		if is_instance_valid(signs[key]): signs[key].queue_free()
		signs.erase(key)
		repairs += 1
		Navigation.sound.alarm(false)
		flight.flight_hud.lines_book.tell("repaired")


## What a fault keeps the rocket from doing. Again every tick: a stage may have made a new body.
func _hold_state() -> void:
	flight.rocket.gear_stuck = list.any(func(f): return f.kind=="leg")
	flight.rocket.recovery.jammed = list.any(func(f): return f.kind=="chute_jam")
	if Workshop.lights and list.any(func(f): return f.kind=="wiring"): Workshop.toggle_lights()


# ---------------------------------------------------------------- repairing

## Where the broken part is, in the scene.
func spot(f: Dictionary) -> Vector3:
	var i := _index(f.uid)
	if i<0: return Vector3.INF
	var b: RocketBody = flight.rocket
	var at: Vector3 = b.stack.positions[i]
	if f.kind in ["engine","fire"]: at += RocketPart.orientation(b.stack.entries[i]).y*-.15*b.stack.parts[i].height
	if f.kind=="valve": at += RocketPart.orientation(b.stack.entries[i]).y*.2*b.stack.parts[i].height
	if f.kind in ["leak","wiring","valve"]: at += _hole(f.uid)*b.stack.parts[i].radius
	if f.kind=="door": at += RocketPart.orientation(b.stack.entries[i]).z*b.stack.parts[i].radius
	return b.global_transform*at


## Where around the tank the hole is, the same on every machine.
func _hole(uid: int) -> Vector3:
	return Vector3.RIGHT.rotated(Vector3.UP,fposmod(uid*2.4,TAU))


func _gap(f: Dictionary, p: Vector3) -> float:
	var i := _index(f.uid)
	if i<0: return INF
	var b: RocketBody = flight.rocket
	return b.stack.parts[i].clearance(b.stack.entries[i],b.global_transform.affine_inverse()*p-b.stack.positions[i])


## The kit item a fault asks for; dynamite wants empty hands.
static func tool_for(kind: String) -> int:
	return BOTTLE if kind in BURNS else 0 if kind=="dynamite" else WRENCH


## Work within reach of the hands: with the wrong thing in them only the advice to change it.
func _by_hand(f: Dictionary, index: int) -> Dictionary:
	var need := tool_for(f.kind)
	var bag: Array = flight.social.state.crew.get(Session.me(),{}).get("bag",[])
	var out := {"index":index,"uid":f.uid,"kind":f.kind,"time":HAND,"key":BY_HAND}
	if flight.social.held(Session.me())!=need:
		out.key = 0
		out.text = "%d   %s" % [bag.find(need)+1,{0:"Hands free, please",WRENCH:"Take the wrench",BOTTLE:"Take the extinguisher"}[need]]
	else: out.text = "Hold LMB   "+{"dynamite":"Calm the dynamite","lights":"Replace the fuse","fire":"Put it out","wiring":"Put it out"}.get(f.kind,"Repair")
	return out


func _find_job() -> Dictionary:
	if flight.chart.visible or Navigation.page!="": return {}
	var shaky := nervous()
	if list.is_empty() and shaky.is_empty(): return {}
	var boarding = flight.boarding
	var here := {}
	if boarding.seat=="chair":
		var c: Dictionary = flight.chairs.mine()
		if c.is_empty() or not flight.chairs._find(c): return {}
		if not c.closed and c.hood<.5 and c.body==flight.rocket: here = _reach(flight.chairs.belt(c),ARM,shaky)
		# Without the tool he may still ask for help over the radio.
		if not here.is_empty() and (here.key==BY_HAND or not Input.is_physical_key_pressed(KEY_K)): return here
	if boarding.outside:
		var p = boarding.player
		if not is_instance_valid(p): return {}
		if boarding.eva.active and (boarding.eva.held or boarding.eva.winding): return {}
		if not boarding.eva.active and flight.cargo and not flight.cargo.focus.is_empty(): shaky = []
		return _reach(p.global_position+p.global_basis.y.normalized()*.4,REACH,shaky)
	var cabin = flight.cabin
	if cabin.walking():
		var pose: Array = cabin.poses[Session.me()]
		for i in list.size():
			if list[i].kind=="lights" and list[i].uid==(int(pose[2]) & ~RocketStack.OPPOSITE) and (pose[0] as Vector3+Vector3.UP*.45).distance_to(FUSE)<FUSE_REACH: return _by_hand(list[i],i)
		return {}
	# From the seat: what burns first, dynamite before it is too late, then the rest.
	for i in list.size():
		if list[i].kind in BURNS: return _remote(i)
	if shaky and (list.is_empty() or shaky[0].fix<.45):
		return {"index":-1,"uid":shaky[0].uid,"kind":"dynamite","time":REMOTE,"key":KEY_K,"text":"Hold K   Calm the dynamite over the radio (slow)"}
	return _remote(0)


## The first broken thing within `reach` of `p`; one the hands are ready for goes first.
func _reach(p: Vector3, reach: float, shaky: Array) -> Dictionary:
	var found := {}
	for i in list.size():
		if list[i].kind=="lights" or _gap(list[i],p)>=reach: continue
		var work := _by_hand(list[i],i)
		if work.key==BY_HAND: return work
		if found.is_empty(): found = work
	for f in shaky:
		if found.is_empty() and _gap(f,p)<reach: found = _by_hand(f,-1)
	return found


func _remote(i: int) -> Dictionary:
	return {"index":i,"uid":list[i].uid,"kind":list[i].kind,"time":REMOTE,"key":KEY_K,
		"text":"Hold K   Extinguish from the seat (slow)" if list[i].kind in BURNS else "Hold K   Repair from the seat (slow)"}


## What the hands of the local Chubz do in the jump seat: 0 nothing, 1 the wrench turns, 2 powder,
## 3 dynamite, 4 the wrench and 5 the extinguisher only held ready.
func hands() -> int:
	var item: int = flight.social.held(Session.me())
	if flight.social.spraying(Session.me()): return 2
	if holding() and job.key==BY_HAND: return 3 if job.kind=="dynamite" else 1
	return 4 if item==WRENCH else 5 if item==BOTTLE else 0


func holding() -> bool:
	if job.is_empty() or job.key==0: return false
	return flight.social.using() if job.key==BY_HAND else Input.is_physical_key_pressed(job.key)


## Host: a guest is holding (Session.scene_call).
func fault_hold(uid: int, kind: String, seconds: float) -> void:
	var peer := Session.caller(self)
	if not peer: return
	if seconds<REMOTE and flight.social.held(peer)!=tool_for(kind): return
	_hold(peer,uid,kind,maxf(HAND,seconds))


func _hold(peer: int, uid: int, kind: String, seconds: float) -> void:
	if kind=="dynamite": holders[peer] = [kind,uid,seconds,clock]
	for i in list.size():
		if list[i].uid==uid and list[i].kind==kind: holders[peer] = [kind,uid,seconds,clock]


func _physics_process(dt: float) -> void:
	var real := dt/maxf(1.,Engine.time_scale)
	clock += real
	_hold_state()
	job = _find_job()
	if holding():
		var f: Dictionary = list[job.index] if job.index>=0 else job
		if authority(): _hold(Session.me(),f.uid,f.kind,job.time)
		elif clock>asked:
			asked = clock+.15
			Session.to_host(self,"fault_hold",[f.uid,f.kind,job.time],16)
	if not authority(): return
	_causes(real)
	_roll(dt)
	_suffer(dt)
	for peer in holders:
		var h: Array = holders[peer]
		if h[0]!="dynamite" or clock-h[3]>HOLD_TIMEOUT: continue
		var at := _index(h[1])
		if at<0: continue
		var row: Dictionary = flight.rocket.stack.entries[at]
		for k in Cargo.contents(row).size():
			if Cargo.contents(row)[k]=="dynamite" and Cargo.conditions(row)[k]>0.: Cargo.set_condition(row,k,minf(1.,Cargo.conditions(row)[k]+real/h[2]))
	for f in list.duplicate():
		if _index(f.uid)<0:       # staged away
			list.erase(f)
			if flight.jobs and flight.jobs.job().get("fault","")!="" and mended==0: drilled = false
			_changed()
			continue
		var speed := 0.0
		for peer in holders.keys():
			var h: Array = holders[peer]
			if clock-h[3]>HOLD_TIMEOUT: holders.erase(peer)
			elif h[0]==f.kind and h[1]==f.uid: speed += 1./h[2]
		if speed>0: f.fix = minf(1.,f.fix+speed*real)
		else: f.fix = maxf(0.,f.fix-.1*real)
		if f.fix>=1.:
			list.erase(f)
			peace = maxf(peace,PEACE)
			mended += 1
			Contracts.repaired()
			_changed()
	if Session.is_host() and not list.is_empty():
		sent += real
		if sent>.2:
			sent = 0.
			Session.send(Callable(Session,"rpc").bind("fault_state",packed()),24*list.size()+8)


# ---------------------------------------------------------------- what the crew sees

func _sign(f: Dictionary) -> Node3D:
	var node := Node3D.new()
	add_child(node)
	if f.kind=="lights": return node
	if f.kind in ["fire","leak","wiring"]: node.add_child(_plume(f))
	var mark := Props.tag(node,"!",Vector3.UP*.1,120,.0011,26,BaseMaterial3D.BILLBOARD_ENABLED)
	mark.name = "Mark"
	mark.fixed_size = true
	mark.no_depth_test = true
	mark.modulate = SetDressing.ORANGE
	mark.outline_modulate = Color("#10262d")
	var arc := ParticleProcessMaterial.new()
	arc.direction = Vector3.UP
	arc.spread = 180
	arc.initial_velocity_min = .8
	arc.initial_velocity_max = 2.6
	arc.gravity = Vector3.DOWN*(0. if flight.rocket.altitude()>flight.world.top else 3.)
	arc.scale_min = .4
	arc.scale_max = 1.
	arc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	var i := _index(f.uid)
	arc.emission_sphere_radius = flight.rocket.stack.parts[i].radius*.9 if i>=0 else .3
	arc.color = Color("#9fe8ff") if f.kind=="solar" else Color("#ffc26a")
	var sparks := Kit.emitter(26,.55,arc,Kit.sprite(Kit.streak(),true,false,true),Vector2(.035,.24))
	sparks.name = "Sparks"
	sparks.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	sparks.explosiveness = .75
	sparks.local_coords = true
	sparks.emitting = true
	node.add_child(sparks)
	return node


func _process(dt: float) -> void:
	position = Vector3.ZERO
	var dark: float = move_toward(flight.hud.modulate.a,.05 if blind() else 1.,dt*1.5)
	if dark!=flight.hud.modulate.a: flight.hud.modulate.a = dark
	var show_marks: bool = flight.boarding.outside or flight.boarding.seat=="chair"
	for f in list:
		var node = signs.get("%s %d" % [f.kind,f.uid])
		if not is_instance_valid(node) or f.kind=="lights": continue
		var at := spot(f)
		node.visible = at!=Vector3.INF
		if node.visible:
			node.global_position = at
			if node.has_node("Plume"): node.get_node("Plume").global_basis = flight.rocket.get_global_transform_interpolated().basis
		node.get_node("Mark").visible = show_marks
	var shown: Array = list+nervous()
	panel.visible = not shown.is_empty() and Navigation.page=="" and not flight.mission.open and not flight.chart.visible
	if not panel.visible: return
	for i in rows.size():
		var row: Dictionary = rows[i]
		row.box.visible = i<shown.size()
		if i>=shown.size(): continue
		var f: Dictionary = shown[i]
		row.title.text = NAMES[f.kind]
		var mine: bool = not job.is_empty() and (job.index==i or job.index<0 and f.kind=="dynamite")
		row.hint.text = job.text if mine else _advice(f)
		row.bar.value = f.fix*100.
		row.bar.visible = f.fix>.005
	panel.reset_size()


## Fire behind the bell, or a white jet out of the tank.
func _plume(f: Dictionary) -> GPUParticles3D:
	var fire: bool = f.kind in BURNS
	var i := _index(f.uid)
	var size: float = flight.rocket.stack.parts[i].radius if i>=0 else .6
	var motion := ParticleProcessMaterial.new()
	motion.direction = Vector3.UP if fire else _hole(f.uid)
	motion.spread = 24. if fire else 9.
	motion.initial_velocity_min = .7 if fire else 3.
	motion.initial_velocity_max = 1.9 if fire else 5.
	motion.gravity = Vector3.ZERO
	motion.damping_min = 0. if fire else 2.5
	motion.damping_max = .4 if fire else 4.
	motion.scale_min = .5
	motion.scale_max = 1.1
	if fire:
		motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		motion.emission_ring_axis = Vector3.UP
		motion.emission_ring_radius = size*.95
		motion.emission_ring_inner_radius = size*.7
		motion.emission_ring_height = .5
	var growth := Curve.new()
	growth.add_point(Vector2(0,.35 if fire else .12))
	growth.add_point(Vector2(.4,1. if fire else .5))
	growth.add_point(Vector2(1,.1 if fire else 1.))
	var curve := CurveTexture.new()
	curve.curve = growth
	motion.scale_curve = curve
	var tint := Gradient.new()
	tint.set_color(0,Color(1.,.55,.14,1.) if fire else Color(.93,.97,1.,.8))
	tint.set_color(1,Color(.9,.12,.03,0.) if fire else Color(.9,.95,1.,0.))
	var ramp := GradientTexture1D.new()
	ramp.gradient = tint
	motion.color_ramp = ramp
	var cloud := Kit.emitter(54 if fire else 38,.8 if fire else 1.1,motion,Kit.sprite(Kit.smoke(),fire,not fire,false),Vector2.ONE*(size*.75 if fire else .6))
	cloud.name = "Plume"
	cloud.local_coords = true
	cloud.emitting = true
	if fire:
		var glow := OmniLight3D.new()
		glow.light_color = Color("#ff8a35")
		glow.light_energy = 2.2
		glow.omni_range = size*4.
		cloud.add_child(glow)
	if f.kind=="wiring":                 # a small one, out of a hatch in the wall
		motion.direction = _hole(f.uid)
		motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		motion.emission_sphere_radius = .09
		motion.scale_max = .6
		motion.scale_min = .25
	return cloud


func _advice(f: Dictionary) -> String:
	if f.kind=="dynamite": return "Fly gently"
	if f.kind=="wiring" and blind() and not flight.boarding.outside: return "Instruments out. Red things burn: extinguisher"
	if f.kind=="lights": return "Float to the fuse box   (U   Unstrap)" if not flight.cabin.walking() else "Red lamp on the wall: the fuse box"
	if flight.boarding.outside: return "Follow the  !  mark"
	if flight.boarding.seat=="chair": return "Drive to the  !  mark     K   From here (slow)"
	if flight.rocket.on_ground: return "Go outside   (hold F)"
	if flight.chairs.way_out()>=0: return "E   Take the jump seat"
	return "Go outside: pilot  X,  crew  hold F"


func _build_ui() -> void:
	ui.layer = 4
	ui.set_meta("keep_outside",true)
	add_child(ui)
	panel = PanelContainer.new()
	var skin := SetDressing.surface(Color("#2a1410ee"),12,SetDressing.ORANGE,2)
	skin.content_margin_left = 16
	skin.content_margin_right = 18
	skin.content_margin_top = 8
	skin.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel",skin)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.position = Vector2(22,640)
	panel.custom_minimum_size.x = 400
	ui.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",10)
	panel.add_child(stack)
	for i in 3:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation",1)
		stack.add_child(box)
		var title := SetDressing.label(box,"",21)
		title.add_theme_font_override("font",SetDressing.font("bold"))
		title.add_theme_color_override("font_color",SetDressing.ORANGE)
		var hint := SetDressing.label(box,"",17)
		hint.add_theme_font_override("font",SetDressing.font("bold"))
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(360,12)
		bar.show_percentage = false
		bar.add_theme_stylebox_override("background",SetDressing.surface(Color("#06151d"),6,SetDressing.PANEL_EDGE,1))
		bar.add_theme_stylebox_override("fill",SetDressing.surface(SetDressing.TEAL,6))
		box.add_child(bar)
		rows.append({"box":box,"title":title,"hint":hint,"bar":bar})
	panel.hide()
