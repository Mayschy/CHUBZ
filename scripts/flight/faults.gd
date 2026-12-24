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
##
## Things break because of what the crew does: a hard pull tears a tank, a hot hull sets an
## engine on fire, wings opened in the wind lose their mount, a hard landing jams the legs.
## Besides that there is bad luck, CHANCE a minute. Alone it is half of both.
##
## Repair: hold E beside the broken part (from the jump seat, on foot, on the EVA cable, or
## floating in the cabin), or from any seat with K, three times slower. Dynamite that lost its
## nerve is calmed the same way. The host rolls and judges; guests mirror `list` and send
## "I am holding".

const Props = preload("res://scripts/props.gd")
const Kit = preload("res://scripts/fx/fx_kit.gd")
const EVA = preload("res://scripts/flight/eva.gd")
const NAMES := {"engine": "ENGINE OFFLINE", "lights": "CABIN LIGHTS OUT", "solar": "SOLAR MOUNT BROKEN",
	"leak": "TANK LEAK", "fire": "ENGINE FIRE", "leg": "LEGS JAMMED", "dynamite": "NERVOUS DYNAMITE"}
const FUSE := Vector3(-1.05, -.02, .84)   # fuse box in the Horizon, module metres
const FUSE_REACH := .85
const REACH := 1.7                        # from the hull of the broken part
const HAND := 3.5                         # seconds of holding: with the wrench, or outside on the cable
const BARE := 7.0                         # on foot without the wrench
const REMOTE := HAND*3.0                    # K from any seat: three times slower
const FIRST := Vector2(45, 80)            # real seconds from launch to the first roll
const GAP := Vector2(80, 150)             # and of peace after something broke
const CHANCE := .05                       # of plain bad luck, per real minute
const ALONE := .5
const LEAK := .004                        # of what is left in the tank, per second
const BURN := 60.0                        # s until a fire eats the engine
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
var luck := CHANCE            # tests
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
	wait = random.randf_range(FIRST.x, FIRST.y)
	_build_ui()


func authority() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- queries

func engine_out() -> bool:
	return list.any(func(f): return f.kind=="engine" and _index(f.uid)>=0 and flight.rocket.stack.entries[_index(f.uid)].get("active",false))


func lights_out(module_uid: int) -> bool:
	return list.any(func(f): return f.kind=="lights" and f.uid==(module_uid & ~RocketStack.OPPOSITE))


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

func _candidates() -> Array:
	var b: RocketBody = flight.rocket
	var found := []
	var stable := calm()
	for i in b.stack.entries.size():
		var row: Dictionary = b.stack.entries[i]
		var part: RocketPart = b.stack.parts[i]
		if stable and part.thrust>0 and not part.solid and row.get("active",false) and b.liquid_fuel()>0 and not engine_out():
			found.append(["engine",int(row.uid)])
		if row.id=="horizon" and _manned(int(row.uid)) and (b.on_ground or b.altitude()>20000):
			found.append(["lights",int(row.uid)])
		if b.on_ground: continue
		if _tank(i): found.append(["leak",int(row.uid)])
		# Only while it coasts: there is a minute to put it out before it is needed.
		if part.thrust>0 and not part.solid and row.get("active",false) and b.throttle<=0. and b.delivered_thrust<=0. and b.altitude()>20000. and b.liquid_fuel()>0: found.append(["fire",int(row.uid)])
	var wings: Array = b.bus.panels
	if b.bus.extension>=1 and (wings.size()>1 or stable) and not list.any(func(f): return f.kind=="solar"):
		var row: Dictionary = wings[random.randi()%wings.size()]
		found.append(["solar",int(row.uid)])
	return found.filter(func(c): return not list.any(func(f): return f.kind==c[0] and f.uid==c[1]))


func _manned(uid: int) -> bool:
	var peers: Array = Session.players.keys() if Session.online() else [Session.me()]
	return peers.any(func(p):
		var seat: int = flight.cabin.seat_id(p)
		return seat>=0 and (seat & ~RocketStack.OPPOSITE)==uid)


func _roll(real: float) -> void:
	if not flight.launched or flight.rocket.broken or not Session.career: return
	wait -= real
	if wait>0: return
	if random.randf()>1.-pow(1.-luck*_alone(),real/60.): return
	if made>=MOST or list.size()>=2: return
	var options := _candidates()
	var fresh := options.filter(func(c): return c[0]!=last)
	if fresh: options = fresh
	if options.is_empty(): return
	var pick: Array = options[random.randi()%options.size()]
	# The engine waits for quiet moments, so take one when it comes.
	for c in options:
		if c[0]=="engine" and random.randf()<.6: pick = c
	strike(pick[0],pick[1])


func _alone() -> float:
	return 1. if Session.online() and Session.players.size()>1 else ALONE


## A liquid tank with something in it to lose.
func _tank(i: int) -> bool:
	var b: RocketBody = flight.rocket
	var part: RocketPart = b.stack.parts[i]
	if part.solid or part.propellant<200. or part.thrust>0: return false
	return (float(b.stack.entries[i].get("remaining",0.)) if b.priority else b.fuel/maxf(1.,b.stack.fuel_capacity)*part.propellant)>part.propellant*.25


## A tank the crew can get at: the nearest one to a jump seat, else the lowest.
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
	return random.randf()<=(_alone() if luck==CHANCE else 1.)


func _causes(dt: float) -> void:
	var b: RocketBody = flight.rocket
	if not flight.launched or b.broken or not Session.career: return
	if flight.airborne and not hopping:
		strain.clear()
		mended = 0
		drilled = false
	hopping = flight.airborne
	guided = 3. if flight.pilot.mode!="" else guided-dt
	var drill: String = flight.jobs.job().get("fault","") if flight.jobs else ""
	if drill!="" and hopping and not drilled and b.altitude()>DRILL:
		drilled = true
		var uid := _any_tank()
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
		if f.kind=="leak":
			var row: Dictionary = b.stack.entries[i]
			var share: float = float(row.remaining) if b.priority else b.fuel*b.stack.parts[i].propellant/maxf(1.,b.stack.fuel_capacity)
			var lost: float = share*(1.-exp(-LEAK*dt))
			if b.priority: row.remaining -= lost
			b.fuel = maxf(0.,b.fuel-lost)
		elif f.kind=="fire":
			f.age = f.get("age",0.)+dt
			if f.age>BURN:
				list.erase(f)
				strike("engine",f.uid)


## Dynamite aboard that is losing its nerve: [{kind, uid, fix}], fix is what is left of it.
func nervous() -> Array:
	var out := []
	if not flight.launched or not flight.cargo: return out
	for row in flight.rocket.stack.entries:
		if row.id!="cargo": continue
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
	wait = random.randf_range(GAP.x,GAP.y)
	list.append({"kind":kind,"uid":uid,"fix":0.0})
	if flight.warp and flight.warp.factor>1: flight.warp.ask("stop")
	_changed()


func _changed() -> void:
	_apply()
	sent = 0.0
	if Session.is_host(): Session.send(Callable(Session,"rpc").bind("fault_state",packed()),24*list.size()+8)


func packed() -> Array:
	return list.map(func(f): return [f.kind,f.uid,snappedf(f.fix,.01)])


## Guest: the host's list.
func receive_state(data: Array) -> void:
	var fresh := []
	for row in data: fresh.append({"kind":String(row[0]),"uid":int(row[1]),"fix":float(row[2])})
	list = fresh
	_apply()


## Marks the broken parts on the rocket and tells the crew about news.
func _apply() -> void:
	var keys := {}
	for f in list: keys["%s %d" % [f.kind,f.uid]] = f
	for row in flight.rocket.stack.entries:
		row.fault = keys.has("engine %d" % row.uid) or keys.has("solar %d" % row.uid)
		row.fire = keys.has("fire %d" % row.uid)
	flight.rocket.gear_stuck = list.any(func(f): return f.kind=="leg")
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


# ---------------------------------------------------------------- repairing

## Where the broken part is, in the scene.
func spot(f: Dictionary) -> Vector3:
	var i := _index(f.uid)
	if i<0: return Vector3.INF
	var b: RocketBody = flight.rocket
	var at: Vector3 = b.stack.positions[i]
	if f.kind in ["engine","fire"]: at += RocketPart.orientation(b.stack.entries[i]).y*-.15*b.stack.parts[i].height
	if f.kind=="leak": at += _hole(f.uid)*b.stack.parts[i].radius
	return b.global_transform*at


## Where around the tank the hole is, the same on every machine.
func _hole(uid: int) -> Vector3:
	return Vector3.RIGHT.rotated(Vector3.UP,fposmod(uid*2.4,TAU))


func _gap(f: Dictionary, p: Vector3) -> float:
	var i := _index(f.uid)
	if i<0: return INF
	var b: RocketBody = flight.rocket
	var part: RocketPart = b.stack.parts[i]
	var d: Vector3 = b.global_transform.affine_inverse()*p-b.stack.positions[i]
	return Vector2(maxf(0,Vector2(d.x,d.z).length()-part.radius),maxf(0,absf(d.y)-part.height*.5)).length()


func _find_job() -> Dictionary:
	if flight.chart.visible or Navigation.page!="": return {}
	var shaky := nervous()
	if list.is_empty() and shaky.is_empty(): return {}
	var boarding = flight.boarding
	if boarding.seat=="chair":
		var c: Dictionary = flight.chairs.mine()
		if c.is_empty() or not flight.chairs._find(c): return {}
		var hands_free: bool = not c.closed and c.hood<.5 and c.body==flight.rocket
		if hands_free:
			var at: Vector3 = flight.chairs.belt(c)
			for i in list.size():
				if list[i].kind!="lights" and _gap(list[i],at)<ARM: return _task(i,HAND,KEY_E)
			for f in shaky:
				if _gap(f,at)<ARM: return {"index":-1,"uid":f.uid,"kind":"dynamite","time":HAND,"key":KEY_E,"text":"Hold E   Calm the dynamite"}
	if boarding.outside:
		var p = boarding.player
		if not is_instance_valid(p): return {}
		var eva: bool = boarding.eva.active
		if eva and (boarding.eva.held or boarding.eva.winding): return {}
		if not eva and flight.cargo and not flight.cargo.focus.is_empty(): return {}
		for i in list.size():
			if list[i].kind=="lights": continue
			if _gap(list[i],p.global_position+p.global_basis.y.normalized()*.4)<REACH:
				var tool: bool = eva or flight.social.held(Session.me())==1
				if tool or list[i].kind=="fire": return _task(i,HAND,KEY_E)
				return {"index":i,"time":BARE,"key":KEY_E,"text":"Hold E   Repair     2   Wrench is faster"}
		if eva:
			for f in shaky:
				if _gap(f,p.global_position+p.global_basis.y.normalized()*.4)<REACH: return {"index":-1,"uid":f.uid,"kind":"dynamite","time":HAND,"key":KEY_E,"text":"Hold E   Calm the dynamite"}
		return {}
	var cabin = flight.cabin
	if cabin.walking():
		var pose: Array = cabin.poses[Session.me()]
		for i in list.size():
			if list[i].kind=="lights" and list[i].uid==(int(pose[2]) & ~RocketStack.OPPOSITE) and (pose[0] as Vector3+Vector3.UP*.45).distance_to(FUSE)<FUSE_REACH:
				return {"index":i,"time":HAND,"key":KEY_E,"text":"Hold E   Replace the fuse"}
		return {}
	# From the seat: what burns first, dynamite before it is too late, then the rest.
	for i in list.size():
		if list[i].kind=="fire": return _task(i,REMOTE,KEY_K)
	if shaky and (list.is_empty() or shaky[0].fix<.45):
		return {"index":-1,"uid":shaky[0].uid,"kind":"dynamite","time":REMOTE,"key":KEY_K,"text":"Hold K   Calm the dynamite over the radio (slow)"}
	return _task(0,REMOTE,KEY_K)


func _task(i: int, time: float, key: int) -> Dictionary:
	var fire: bool = list[i].kind=="fire"
	var words := ("Hold E   Extinguisher" if fire else "Hold E   Repair") if key==KEY_E else "Hold K   Extinguish from the seat (slow)" if fire else "Hold K   Repair from the seat (slow)"
	return {"index":i,"uid":list[i].uid,"kind":list[i].kind,"time":time,"key":key,"text":words}


## What the hands of the local Chubz hold for it: 0 nothing, 1 the wrench, 2 the extinguisher, 3 dynamite.
func hands() -> int:
	if not holding() or job.key!=KEY_E: return 0
	return 2 if job.get("kind","")=="fire" else 3 if job.get("kind","")=="dynamite" else 1


func holding() -> bool:
	return not job.is_empty() and Input.is_physical_key_pressed(job.key)


## Host: a guest is holding (Session.scene_call).
func fault_hold(uid: int, kind: String, seconds: float) -> void:
	var peer := Session.caller(self)
	if peer: _hold(peer,uid,kind,maxf(HAND,seconds))


func _hold(peer: int, uid: int, kind: String, seconds: float) -> void:
	if kind=="dynamite": holders[peer] = [kind,uid,seconds,clock]
	for i in list.size():
		if list[i].uid==uid and list[i].kind==kind: holders[peer] = [kind,uid,seconds,clock]


func _physics_process(dt: float) -> void:
	var real := dt/maxf(1.,Engine.time_scale)
	clock += real
	job = _find_job()
	if holding():
		var f: Dictionary = list[job.index] if job.index>=0 else job
		if authority(): _hold(Session.me(),f.uid,f.kind,job.time)
		elif clock>asked:
			asked = clock+.15
			Session.to_host(self,"fault_hold",[f.uid,f.kind,job.time],16)
	if not authority(): return
	_causes(real)
	_roll(real)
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
	if f.kind in ["fire","leak"]: node.add_child(_plume(f))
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


func _process(_dt: float) -> void:
	position = Vector3.ZERO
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
	var fire: bool = f.kind=="fire"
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
	return cloud


func _advice(f: Dictionary) -> String:
	if f.kind=="dynamite": return "Fly gently"
	if f.kind=="lights": return "Float to the fuse box   (U   Unstrap)" if not flight.cabin.walking() else "Red lamp on the wall: the fuse box"
	if flight.boarding.outside: return "Follow the  !  mark"
	if flight.boarding.seat=="chair": return "Drive to the  !  mark"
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
	for i in 2:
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
