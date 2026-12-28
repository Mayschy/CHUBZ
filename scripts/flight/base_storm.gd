extends Node3D
## The storm at the base on Kryos (v0.0.46). A minute of warning, two minutes of gusts with a howl
## before each one. Out in the open a gust takes a Chubz along; behind a rock, in the cave, in the
## rocket or on a cable (E) he stays. Afterwards cables are off, a drill lies on its side, and in the
## contract "After the storm" the head of one has flown away for good: someone has to fetch it.
##
## The host says when it begins (job_event "ice", ["storm", ...]); the wind itself is the same sum on
## every machine, and each one blows away only what it simulates. What is broken is in Contracts.base().

const World := preload("res://scripts/flight/world.gd")
const Field := preload("res://scripts/flight/kryos_field.gd")
const Look := preload("res://scripts/cargo/goods_look.gd")
const NEVER := -1e12
const WARNING := 60.0                 # s
const BLOW := 121.0
const FADE := 14.0
const PERIOD := 11.0                  # s from one gust to the next
const FORCE := {&"summit": 1.25, &"glass": 1.0, &"plain": 1.05, &"caves": 1.0, &"steam": .95, &"violet": 1.0}
const LIFT := .60                     # wind that takes a Chubz along
const SPEED := 13.0                   # m/s he goes then
const CARRY := 300.0                  # m from the landing place: no farther
const REACH := 600.0                  # m round the base where it blows
const AWAY := {&"summit": Vector2(1000,1300)}
const FETCH := Vector2(1000,1450)     # m to the lost head
const PAUSE := Vector2(480,720)       # s between two later storms
const GRAB := 1.9                     # m to a cable or a friend
const MASK := 1 | 16 | 32
const MID := .86

var flight
var began := NEVER                    # world seconds at which the warning began
var key := 0
var goal := Vector2.RIGHT             # metres east and north: where the wind goes, where the head lands
var holds := {}                       # peer -> [drill of the cable or -1, friend or 0, planet point]
var hands := {}                       # host: peer -> drill he works on
var work: Array = [0.0,0.0,0.0]       # share of the lifting or tightening
var next_in := -1.0                   # host: s to the next one
var done_gust := -1                   # host: damage was dealt up to this one
var ready_in := 6.0
var wind := 0.0                       # 0..1.3 in the open, now
var howl := 0.0
var thick := 0.0                      # 0..1 how much there is to see of it
var cover := 1.0                      # local: 1 in the open, 0 behind something
var look_in := 0.0
var blown := false                    # local
var chasing := false
var gripping := -1                    # local: drill whose repair is held down
var test_grip := false
var posed := {}                       # body -> roll angle
var loops := {}                       # peer -> the cable up to his hands
var flying := {}                      # the head on its way: {node, from, t}
var litter: Array = []                # [node, planet point, basis]
var litter_id := ""
var gauze := AudioStreamPlayer.new()
var noise := FastNoiseLite.new()
var clock := 0.0
var save_in := 3.0
var rng := RandomNumberGenerator.new()
static var _hiss: AudioStreamWAV


func _ready() -> void:
	name = "BaseStorm"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	process_physics_priority = 52         # after ice_works.gd
	noise.frequency = .5
	rng.randomize()
	add_child(gauze)


# ---------------------------------------------------------------- the wind


func age() -> float:
	return Navigation.world_seconds-began if began>NEVER else -1.0


func on() -> bool:
	return began>NEVER and age()<WARNING+BLOW


func blowing() -> bool:
	return on() and age()>=WARNING


func _power(k: int) -> float:
	return .84+.22*float(hash([key,k])%100)/100.0


## x: wind, y: howl, `t` seconds after the first gust may begin.
func gust(t: float) -> Vector2:
	if t<0.0 or t>BLOW: return Vector2.ZERO
	var u := fposmod(t,PERIOD)
	var hard := _power(int(t/PERIOD))
	var w := .2+.8*hard*smoothstep(3.4,4.1,u)*(1.0-smoothstep(7.4,8.4,u))
	var h := smoothstep(.2,3.6,u)*(1.0-smoothstep(7.6,9.0,u))
	var ends := smoothstep(BLOW,BLOW-4.0,t)
	return Vector2(w,h)*ends*FORCE.get(KryosBase.site().id,1.0)


## Along the ground at `up`.
func way(up: Vector3) -> Vector3:
	var f := KryosRegions.frame(KryosBase.site().dir)
	var w := (f.x*goal.x+f.z*goal.y).normalized()
	return w.rotated(f.y,.22*sin(clock*.21+key)).slide(up).normalized()


func metres(p: Vector3) -> float:
	return flight.world.up(p).distance_to(KryosBase.site().dir)*75000.0


## How much of it is seen from `eye`: for weather_fx.gd.
func seen(eye: Vector3) -> float:
	if thick<=0.0 or not flight.world.icy: return 0.0
	return thick*(1.0-smoothstep(900.0,2600.0,metres(eye)))*(1.0-smoothstep(1200.0,3000.0,flight.ground.agl(eye)))


func _air() -> void:
	var t := age()
	if began<=NEVER or t<0.0 or t>WARNING+BLOW+FADE:
		if began>NEVER and t>WARNING+BLOW+FADE: began = NEVER
		wind = 0.0
		howl = 0.0
		thick = 0.0
		return
	var g := gust(t-WARNING)
	wind = g.x
	howl = g.y
	if t<WARNING: thick = .5*pow(t/WARNING,1.6)
	else: thick = minf(1.0,lerpf(.5,.8,smoothstep(0.0,4.0,t-WARNING))+.2*minf(1.0,wind))*(1.0-smoothstep(WARNING+BLOW,WARNING+BLOW+FADE,t))


## 0 where a rock, the rocket, a wall or a roof keeps the wind off, else 1.
func open(p: Vector3, skip := []) -> float:
	if flight.rocket.on_ground and flight.ice._to_ship(p)<6.0 or flight.home.inside(p+flight.world.up(p)*.4): return 0.0
	var up: Vector3 = flight.world.up(p)
	var from := p+up*.8
	var space := get_world_3d().direct_space_state
	if space.intersect_ray(PhysicsRayQueryParameters3D.create(from,from+up*45.0,1,skip)): return 0.0
	var w := way(up)
	var side := w.cross(up)*.35
	for k in [side,-side]:
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from+k,from+k-w*7.5+up*.4,MASK,skip)): return 1.0
	return 0.0


# ---------------------------------------------------------------- host


func start(warning := WARNING) -> void:
	if on(): return
	_tell(["storm","on",Navigation.world_seconds-(WARNING-warning),rng.randi()%100000,_leeward()])


func _tell(args: Array) -> void:
	flight.jobs.news("ice",args)


## Where the head may land: the way there has to be fit for a sled and for feet.
func _leeward() -> Vector2:
	var far: Vector2 = AWAY.get(KryosBase.site().id,FETCH)
	var best := Vector2(far.x,0)
	var least := INF
	for i in 40:
		var q := Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(far.x,far.y)
		var worst := _steep(q)
		if KryosBase.site().id==&"steam" and KryosRegions.VENTS.any(func(v): return q.distance_to(v[0])<60.0): continue
		if worst<least:
			least = worst
			best = q
		if worst<.22: break
	return best


## The steepest 25 m on the straight way from the base.
static func _steep(q: Vector2) -> float:
	var out := 0.0
	var n := int(q.length()/25.0)
	var first := 14 if KryosBase.site().id==&"caves" else 1      # out of the bowl there is one way: up
	var before := Terrain.frost(KryosBase.direction(q*(first-1.0)/n))
	for i in range(first,n+1):
		var h := Terrain.frost(KryosBase.direction(q*i/n))
		out = maxf(out,absf(h-before)*n/q.length())
		before = h
	return out


func host(dt: float) -> void:
	var ice = flight.ice
	var b := Contracts.base()
	var landed: bool = flight.rocket.on_ground and not flight.rocket.broken
	if not on():
		if holds: _tell(["storm","holds",{}])
		if KryosBase.stormy():
			if b.storm==0:
				# The first one waits until two drills run.
				if landed and [0,1,2].filter(func(i): return ice.running_drill(i)).size()>=2:
					ready_in -= dt
					if ready_in<=0.0:
						ready_in = 6.0
						start()
			next_in = -1.0
		elif b.storms>0 and not KryosBase.running() and landed and KryosBase.begun():
			if next_in<0.0: next_in = rng.randf_range(PAUSE.x,PAUSE.y)
			next_in -= dt
			if next_in<=0.0:
				next_in = -1.0
				start()
	elif blowing():
		var k := int((age()-WARNING)/PERIOD)
		var u := fposmod(age()-WARNING,PERIOD)
		if k>done_gust and u>4.3:
			done_gust = k
			_break(k)
		_push(dt)
	_repair(dt)
	_head(dt)


## What gust number `k` does. The plan is the same every time, the victims are not.
func _break(k: int) -> void:
	var order := [0,1,2]
	order.sort_custom(func(a,c): return hash([key,a])<hash([key,c]))
	# Whoever holds a cable holds its drill as well.
	var kept := holds.values().map(func(h): return h[0])
	order.sort_custom(func(a,c): return int(a in kept)<int(c in kept) or (a in kept)==(c in kept) and hash([key,a])<hash([key,c]))
	order = order.filter(func(i): return Contracts.base().drills[i]==1)
	if order.is_empty(): return
	if k==2: _hurt(order[0],KryosBase.LYING|KryosBase.LOOSE)
	elif k==5 and KryosBase.stormy() and order.size()>1 and Contracts.base().lost.is_empty(): _hurt(order[1],KryosBase.HEADLESS)
	elif k==7 and Contracts.base().mast!=2 and not KryosBase.stormy() and hash(key)%3==0 and order.size()>1: _hurt(order[1],KryosBase.LYING|KryosBase.LOOSE)
	elif k==9:
		var b := Contracts.base().duplicate(true)
		b.storms = int(b.storms)+1
		if KryosBase.stormy(): b.storm = 1
		Contracts.set_base(b)
		# What hangs on the mast is laid well: one cable at most.
		var tight: bool = b.mast==2
		for i in order:
			if tight and flight.ice.NONE in flight.ice.power: break
			if flight.ice.power[i]==flight.ice.NONE or i in kept: continue
			flight.ice._tell(["off",i])


func _hurt(i: int, bits: int) -> void:
	var b := Contracts.base().duplicate(true)
	b.hurt[i] = int(b.hurt[i])|bits
	if bits&KryosBase.HEADLESS: b.lost = [snappedf(goal.x,.1),snappedf(goal.y,.1)]
	Contracts.set_base(b)
	work[i] = 0.0
	if flight.ice.power[i]!=flight.ice.NONE: flight.ice._tell(["off",i])
	_tell(["storm","hurt",i,bits])


## Blocks and crates roll about.
func _push(dt: float) -> void:
	if wind<.35: return
	for crate in flight.cargo.loose():
		var p: Vector3 = crate.global_position
		if crate.kind=="drillhead" or metres(p)>REACH: continue
		var up: Vector3 = flight.world.up(p)
		var w := way(up)
		if metres(p)>110.0 and (p-_middle()).dot(w)>0.0: continue
		if crate.linear_velocity.dot(w)>6.0*wind: continue
		crate.sleeping = false
		crate.linear_velocity += (w*7.0+up*1.2)*wind*dt
		crate.angular_velocity += up.cross(w)*3.0*wind*dt


func _middle() -> Vector3:
	return flight.world.local(KryosBase.point(Vector2.ZERO))


## One pair of hands lifts a drill in eight seconds, two in two.
func _repair(dt: float) -> void:
	var b := Contracts.base()
	var count := [0,0,0]
	var tool := [0,0,0]
	for peer in hands.keys():
		var i: int = hands[peer]
		var body: Node3D = flight.cargo.body_of(peer)
		if not body or b.hurt[i]&3==0 or flight.cargo.torso(body).distance_to(flight.ice.here(i,.5))>5.0:
			hands.erase(peer)
			continue
		count[i] += 1
		if flight.social.held(peer)==1: tool[i] += 1
	for i in 3:
		if count[i]==0:
			work[i] = maxf(0.0,work[i]-dt*.12)
			continue
		if b.hurt[i]&KryosBase.LYING: work[i] += dt*(.125 if count[i]==1 else .5)
		else: work[i] += dt*(tool[i]/3.0+(count[i]-tool[i])/10.0)
		if work[i]<1.0: continue
		work[i] = 0.0
		var next := b.duplicate(true)
		var bit: int = KryosBase.LYING if b.hurt[i]&KryosBase.LYING else KryosBase.LOOSE
		next.hurt[i] = int(b.hurt[i])&~bit
		Contracts.set_base(next)
		_tell(["storm","mend",i,bit])
		for peer in hands.keys():
			if hands[peer]==i and bit==KryosBase.LOOSE: hands.erase(peer)
		return


## The lost head is a crate as soon as somebody comes near, and a place on the map until then.
func _head(dt: float) -> void:
	var q := KryosBase.lost()
	if q==Vector2.INF or not flying.is_empty(): return
	var crate := head_crate()
	if not crate:
		if head_aboard(): return
		var at: Vector3 = flight.world.local(KryosBase.point(q,.35))
		for pair in flight.cargo.everyone():
			if pair[1].global_position.distance_to(at)<350.0:
				flight.cargo.spawn("drillhead",Transform3D(World.tangent(KryosBase.point(q)),at))
				return
		return
	if crate.carrier!=0: return
	var b := Contracts.base()
	for i in 3:
		if not b.hurt[i]&KryosBase.HEADLESS or crate.global_position.distance_to(flight.ice.here(i))>5.0 or crate.linear_velocity.length()>.6: continue
		flight.cargo.remove(crate)
		var next := b.duplicate(true)
		next.hurt[i] = (int(b.hurt[i])&~KryosBase.HEADLESS)|KryosBase.LOOSE
		next.lost = []
		Contracts.set_base(next)
		_tell(["storm","home",i])
		return
	save_in -= dt
	if save_in>0.0: return
	save_in = 3.0
	var now := spot_of(crate.global_position)
	if now.distance_to(q)>6.0 and now.length()<KryosBase.FAR and crate.linear_velocity.length()<.3:
		var next := b.duplicate(true)
		next.lost = [snappedf(now.x,.1),snappedf(now.y,.1)]
		Contracts.set_base(next)


func spot_of(p: Vector3) -> Vector2:
	return KryosRegions.spot(KryosRegions.frame(KryosBase.site().dir),flight.world.up(p))


func run(peer: int, args: Array) -> String:
	var body: Node3D = flight.cargo.body_of(peer)
	if not body: return ""
	var slack := 1.0 if peer==Session.me() else 2.5
	var chest: Vector3 = flight.cargo.torso(body)
	match String(args[0]):
		"grab":
			var i := int(args[1])
			if i<0 or i>2 or not flight.ice.cables[i] or not on(): return ""
			if chest.distance_to(flight.world.local(args[2]))>GRAB+1.2+slack: return "Too far away"
			holds[peer] = [i,0,args[2]]
		"friend":
			var other := int(args[1])
			var him: Node3D = flight.cargo.body_of(other)
			if other==peer or not him or not on() or holds.has(other) and holds[other][1]==peer: return ""
			if chest.distance_to(flight.cargo.torso(him))>GRAB+1.0+slack: return "Too far away"
			holds[peer] = [-1,other,PackedFloat64Array([0,0,0])]
		"loose":
			if not holds.has(peer): return ""
			holds.erase(peer)
		"hands":
			var i := int(args[1])
			if i<0: hands.erase(peer)
			elif i<3 and Contracts.base().hurt[i]&3: hands[peer] = i
			return ""
	if flight.ice.plugs.has(peer): _tell(["let",peer])
	_tell(["storm","holds",holds.duplicate()])
	return ""


## For whoever joins later, with the state of ice_works.gd.
func pack() -> Array:
	return [began,key,goal,holds.duplicate(),work.map(func(v): return snappedf(v,.02))]


func unpack(s: Array) -> void:
	began = s[0]
	key = s[1]
	goal = s[2]
	holds = s[3]
	work = s[4]


# ---------------------------------------------------------------- every machine


func receive(args: Array) -> void:
	match String(args[0]):
		"on":
			began = args[1]
			key = args[2]
			goal = args[3]
			done_gust = -1
			holds = {}
			flight.station.plate("A STORM IS COMING","Get into the rocket or behind a rock.\nOr hold on to a cable, E.",true)
		"holds": holds = args[1]
		"hurt":
			var i := int(args[1])
			work[i] = 0.0
			if int(args[2])&KryosBase.HEADLESS:
				_let_fly(i)
				flight.social.note("A drill has lost its head   •   it went with the wind")
			else: flight.social.note("A drill fell over")
			flight.ice._ring(flight.ice._socket(i),.3)
		"mend":
			var i := int(args[1])
			work[i] = 0.0
			flight.ice.kicked[i] = 0.0
			flight.ice._ring(flight.ice._socket(i),.8)
			flight.social.note("It stands   •   now tighten it" if int(args[2])==KryosBase.LYING else "As good as before")
		"home":
			flight.ice._ring(flight.ice._socket(int(args[1])),1.3)
			flight.social.note("The head is back on   •   now tighten it")


func clear() -> void:
	began = NEVER
	holds = {}
	hands = {}
	work = [0.0,0.0,0.0]
	next_in = -1.0
	ready_in = 6.0
	if not flying.is_empty(): flying.node.queue_free()
	flying = {}
	_loops()
	_sweep()
	_free_local()


func _physics_process(dt: float) -> void:
	clock += dt
	_air()
	_local(dt)
	if flight.ice.built=="": return
	for peer in holds:
		var body: Node3D = flight.cargo.body_of(peer)
		if not body: continue
		var at := _hold_point(peer)
		var side: Vector3 = body.global_basis.x.normalized()*.1
		body.set("cargo_hands",[at-side,at+side])
		body.set("grips",[])


## Scene point the hands of `peer` are closed round.
func _hold_point(peer: int) -> Vector3:
	var h: Array = holds[peer]
	if h[1]:
		var him: Node3D = flight.cargo.body_of(h[1])
		return flight.cargo.torso(him) if him else Vector3.INF
	var p: Vector3 = flight.world.local(h[2])
	return p+flight.world.up(p)*(.45+.65*minf(1.0,wind))


# ---------------------------------------------------------------- the local Chubz


func _free_local() -> void:
	blown = false
	cover = 1.0
	var p = flight.puffins.player() if is_instance_valid(flight) else null
	if chasing and p: p.camera.make_current()
	chasing = false


func _local(dt: float) -> void:
	var p: CharacterBody3D = flight.puffins.player()
	var me := Session.me()
	if gripping>=0 and (not p or not _still_gripping(p)):
		gripping = -1
		flight.cargo.request("ice",["hands",-1])
	if not p or flight.puffins.riding>=0:
		if holds.has(me) and on(): flight.cargo.request("ice",["loose"])
		if p and blowing(): _shove_sled(dt)
		blown = false
		return
	if wind<=0.0 and not holds.has(me):
		blown = false
		return
	var up: Vector3 = flight.world.up(p.global_position)
	var w := way(up)
	if holds.has(me):
		blown = false
		_dangle(p,me,up,w,dt)
		return
	if metres(p.global_position)>REACH:
		blown = false
		return
	look_in -= dt
	if look_in<=0.0:
		look_in = .12
		cover = open(p.global_position,[p.get_rid()])
	var s := wind*cover
	if s<=0.0 and not blown: return
	var out: bool = metres(p.global_position)>CARRY and (p.global_position-_middle()).dot(w)>0.0
	if out: s = minf(s,.3)
	if blown: blown = s>LIFT*.7
	elif s>LIFT:
		blown = true
		if flight.cargo.carried_by(me): flight.cargo._drop_local(false)
		if flight.ice.plugs.has(me): flight.cargo.request("ice",["drop"])
		p.toss = 3.2
	if blown:
		p.tumble = maxf(p.tumble,.7)
		if p.is_on_floor(): p.toss = 1.6+1.4*absf(noise.get_noise_1d(clock*7.0))
	var pace := (SPEED if blown else 3.4)*s
	var level: Basis = p.level_basis().transposed()
	if p.skis:
		if p.velocity.dot(w)<pace: p.shove += level*w*9.0*s*dt
	else: p.shove += level*w*pace*(1.0-exp(-(5.0 if blown or p.direction()==Vector2.ZERO else 9.0)*p.slick*dt))


## Like a flag, the hands upwind.
func _dangle(p: CharacterBody3D, me: int, up: Vector3, w: Vector3, dt: float) -> void:
	var at := _hold_point(me)
	if at==Vector3.INF or p.global_position.distance_to(at)>14.0:
		flight.cargo.request("ice",["loose"])
		holds.erase(me)
		return
	var s := minf(1.0,wind*1.1)
	var middle := at+w*lerpf(.55,.95,s)+up*(.10+.45*s+.12*s*sin(clock*9.0))
	var goal_at := middle-up*MID
	goal_at += up*maxf(0.0,.02-flight.ground.agl(goal_at))
	p.global_position = p.global_position.lerp(goal_at,1.0-exp(-12.0*dt))
	p.velocity = Vector3.ZERO
	if s>.25: p.toss = .2                     # else the floor holds him by the boots
	if holds[me][1]:
		var him: Node3D = flight.cargo.body_of(holds[me][1])
		if him and him.tumble>0.0: p.tumble = maxf(p.tumble,.4)


func _shove_sled(dt: float) -> void:
	var v = flight.puffins.list.get(flight.puffins.riding)
	if v and v.mine and not v.freeze and metres(v.global_position)<REACH: v.linear_velocity += way(flight.world.up(v.global_position))*2.6*wind*dt


func _still_gripping(p: CharacterBody3D) -> bool:
	if Contracts.base().hurt[gripping]&3==0 or flight.cargo.torso(p).distance_to(flight.ice.here(gripping,.5))>4.0: return false
	return test_grip or Input.is_physical_key_pressed(KEY_E) or flight.social.using() and flight.social.held(Session.me())==1


## For ice_works.gd: [what E does, words]. Empty: nothing of the storm.
func offer(p: CharacterBody3D, chest: Vector3) -> Array:
	var me := Session.me()
	var full: bool = flight.cargo.carried_by(me)!=null or flight.ice.plugs.has(me)
	if holds.has(me): return [["loose"],"E   Let go"]
	if blown: return [[],""]
	if on() and not flight.cargo.carried_by(me) and age()>WARNING-25.0:
		var hold := _nearest(chest)
		if hold: return [hold,"E   Hold on"]
		for pair in flight.cargo.everyone():
			if pair[0]!=me and chest.distance_to(flight.cargo.torso(pair[1]))<GRAB and not (holds.has(pair[0]) and holds[pair[0]][1]==me):
				return [["friend",pair[0]],"E   Hold on to %s" % Session.players.get(pair[0],{}).get("name","him")]
	if not full:
		var b := Contracts.base()
		var hot := -1
		var near := 3.4
		for i in 3:
			if b.hurt[i]==0 or not flight.ice.drills[i]: continue
			var gap: float = chest.distance_to(flight.ice.here(i,.5))
			if gap<near:
				near = gap
				hot = i
		if hot>=0:
			var h: int = b.hurt[hot]
			var done := "   %d%%" % roundi(work[hot]*100.0) if work[hot]>.01 else ""
			if h&KryosBase.LYING: return [["hands",hot],"Hold E   Lift it%s   •   two are faster" % done]
			if h&KryosBase.LOOSE:
				if flight.social.using() and flight.social.held(me)==1 and gripping<0: grip(hot)
				return [["hands",hot],"Hold E   Tighten it%s%s" % [done,"" if flight.social.held(me)==1 else "   •   faster with the wrench in hand"]]
			return [[],"Its head has flown away   •   %d m from here" % roundi(KryosBase.lost().distance_to(KryosBase.spots()[hot]))]
	if on():
		var left := ceili(WARNING-age())
		if left>0: return [[],"Storm in %d s" % left] if not full else []
	return []


## A cable within reach of the hands.
func _nearest(chest: Vector3) -> Array:
	var best := GRAB
	var out := []
	for i in 3:
		var c = flight.ice.cables[i]
		if not c or not c.has("line"): continue
		var zero: Vector3 = c.node.global_position
		for q in c.line:
			var gap: float = chest.distance_to(zero+q)
			if gap<best:
				best = gap
				out = ["grab",i,flight.world.planet(zero+q)]
	return out


func grip(i: int) -> void:
	gripping = i
	flight.cargo.request("ice",["hands",i])


# ---------------------------------------------------------------- where the head is


func head_crate() -> CargoCrate:
	for c in flight.cargo.crates.values():
		if is_instance_valid(c) and c.kind=="drillhead": return c
	return null


func head_aboard() -> bool:
	return flight.puffins.goods().has("drillhead") or int(flight.jobs.aboard().get("drillhead",0))>0


## Direction from the middle of Kryos to the lost head, or to its drill once somebody has it. ZERO: nothing lost.
func errand() -> Vector3:
	if KryosBase.lost()==Vector2.INF: return Vector3.ZERO
	var c := head_crate()
	if c and c.carrier==0: return flight.world.up(c.global_position)
	if c or head_aboard():
		for i in 3:
			if Contracts.base().hurt[i]&KryosBase.HEADLESS: return KryosBase.direction(KryosBase.spots()[i])
	return KryosBase.direction(KryosBase.lost())


func carried() -> bool:
	var c := head_crate()
	return c!=null and c.carrier!=0 or c==null and head_aboard()


# ---------------------------------------------------------------- look


func _process(dt: float) -> void:
	_sound()
	var p = flight.puffins.player()
	var here := {}
	if flight.world.icy and flight.ice.built!="":
		for pair in flight.cargo.everyone():
			var body: Node3D = pair[1]
			var hung: bool = holds.has(pair[0])
			if not hung and (body.tumble<=0.0 or flight.puffins.tow.worn(body)): continue
			here[body] = true
			_pose(body,hung,dt)
	for body in posed.keys():
		if here.has(body): continue
		if is_instance_valid(body): body.suit.transform = Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO)
		posed.erase(body)
	# From outside, because that is where it is funny.
	var hung_me := holds.has(Session.me())
	var want: bool = p!=null and flight.puffins.riding<0 and not flight.puffins.tow.chasing and (hung_me or blown or chasing and p.tumble>0.0)
	if want!=chasing and p and flight.puffins.riding<0:
		if want: flight.puffins.camera.make_current()
		else: p.camera.make_current()
	chasing = want
	if want:
		var nose: Vector3 = -p.global_basis.z.normalized()
		flight.puffins.chase(p.get_global_transform_interpolated().origin,nose,Vector3.ZERO,p.velocity.length(),false,4.2,dt)
	if p: p.camera.h_offset = .035*wind*cover*noise.get_noise_1d(clock*14.0)
	_loops()
	_fly(dt)
	_trail_of_things()


func _pose(body: Node3D, hung: bool, dt: float) -> void:
	var up: Vector3 = flight.world.up(body.global_position)
	var w := way(up)
	var turn := body.global_basis.orthonormalized().inverse()
	var spin: Basis
	if hung:
		var s := minf(1.0,wind*1.1)
		var head := (up*(1.05-s)-w*s+up.cross(w)*.14*s*sin(clock*8.0)).normalized()
		var local := turn*head
		spin = Basis(Quaternion(Vector3.UP,local)) if local.y>-.98 else Basis(Vector3.RIGHT,PI)
		posed[body] = 0.0
	else:
		posed[body] = float(posed.get(body,0.0))+dt*(3.0+7.0*minf(1.0,body.tumble))
		var axis := (turn*up.cross(w)).normalized()
		# The last half second puts him on his feet.
		var angle := lerp_angle(0.0,posed[body],smoothstep(0.0,.5,body.tumble))
		spin = Basis(axis,angle)
	var mid := Vector3.UP*MID
	body.suit.transform = Transform3D(spin*Basis(Vector3.UP,PI),mid-spin*mid)


## The piece of cable he has pulled up.
func _loops() -> void:
	for peer in loops.keys():
		if holds.has(peer) and holds[peer][0]>=0 and flight.cargo.body_of(peer): continue
		loops[peer].queue_free()
		loops.erase(peer)
	for peer in holds:
		if holds[peer][0]<0 or not flight.cargo.body_of(peer): continue
		if not loops.has(peer):
			var node := Node3D.new()
			for k in 2:
				var rope := MeshInstance3D.new()
				var pipe := CylinderMesh.new()
				pipe.top_radius = .022
				pipe.bottom_radius = .022
				pipe.height = 1.0
				pipe.radial_segments = 6
				pipe.rings = 1
				rope.mesh = pipe
				rope.material_override = flight.ice._rubber()
				node.add_child(rope)
			add_child(node)
			loops[peer] = node
		var hand := _hold_point(peer)
		var up: Vector3 = flight.world.up(hand)
		var along := _along(holds[peer])
		for k in 2:
			var foot: Vector3 = flight.world.local(holds[peer][2])+along*(1.7 if k else -1.7)
			foot -= up*(flight.ground.agl(foot)-.03)
			var d := hand-foot
			var y := d.normalized()
			var x := y.cross(up).normalized()
			loops[peer].get_child(k).global_transform = Transform3D(Basis(x,d,x.cross(y)),foot+d*.5)


## The way the cable runs where it is held.
func _along(h: Array) -> Vector3:
	var c = flight.ice.cables[h[0]]
	if not c: return Vector3.ZERO
	var p: Vector3 = flight.world.local(h[2])-c.node.global_position
	var best := 0
	for i in c.line.size():
		if c.line[i].distance_squared_to(p)<c.line[best].distance_squared_to(p): best = i
	return (c.line[mini(best+3,c.line.size()-1)]-c.line[maxi(best-3,0)]).normalized()


func _let_fly(i: int) -> void:
	if not flying.is_empty(): flying.node.queue_free()
	var node := Look.build("drillhead")
	add_child(node)
	var p: Vector3 = flight.ice.here(i,1.6)
	node.global_position = p
	flying = {"node": node,"from": flight.world.planet(p),"t": 0.0}


func _fly(dt: float) -> void:
	if flying.is_empty(): return
	flying.t += dt
	var t: float = flying.t
	var p: Vector3 = flight.world.local(flying.from)
	var up: Vector3 = flight.world.up(p)
	flying.node.global_position = p+way(up)*(6.0*t+7.0*t*t)+up*(5.0*t+.8*sin(t*3.0))
	flying.node.rotate(up.cross(way(up)).normalized(),-dt*9.0)
	if t>6.0:
		flying.node.queue_free()
		flying = {}


func _sweep() -> void:
	for row in litter: row[0].queue_free()
	litter = []
	litter_id = ""


## Things of ours along the way the wind went.
func _trail_of_things() -> void:
	var q := KryosBase.lost()
	var id: String = "" if q==Vector2.INF or flight.ice.built=="" else flight.ice.built+str(Contracts.base().hurt.map(func(h): return h&KryosBase.HEADLESS))
	if id!=litter_id:
		_sweep()
		litter_id = id
		if id!="":
			var dice := RandomNumberGenerator.new()
			dice.seed = hash(id)
			var kinds := ["mark","S","plug","soup","mark","film"]
			for k in kinds.size():
				var at := q*(k+1.0)/(kinds.size()+1.0)+Vector2(dice.randf_range(-14,14),dice.randf_range(-14,14))
				if metres_of(at)<130.0: continue
				var node: Node3D = Look.ice_thing("ice_"+kinds[k]) if kinds[k] in ["mark","plug"] else Cargo.crate_model(kinds[k])
				add_child(node)
				var up: float = .02 if kinds[k]=="mark" else .04 if kinds[k]=="plug" else Cargo.SIZE[kinds[k]]*.38
				var point := KryosBase.point(at,up)
				var b: Basis = World.tangent(point)*Basis(Vector3.UP,dice.randf()*TAU)*Basis(Vector3.RIGHT,dice.randf_range(.3,.6)*(1.0 if dice.randf()<.5 else -1.0))
				node.global_basis = b
				litter.append([node,point])
	for row in litter: row[0].global_position = flight.world.local(row[1])


static func metres_of(q: Vector2) -> float:
	return q.length()


# ---------------------------------------------------------------- sound


func _sound() -> void:
	var loud := 0.0
	if thick>0.0 and Navigation.sound and not Navigation.sound.muted_driver:
		var cam := get_viewport().get_camera_3d()
		var near := seen(cam.global_position) if cam else 0.0
		loud = near*(.10+.30*howl+.32*minf(1.2,wind))*Navigation.sound.effects*.01
		if not flight.boarding.outside or flight.home.indoors: loud *= .35
	if loud<=.002:
		if gauze.playing: gauze.stop()
		return
	if not gauze.stream: gauze.stream = hiss()
	if not gauze.playing: gauze.play()
	gauze.volume_linear = loud
	gauze.pitch_scale = .62+.55*howl+.12*wind+.05*sin(clock*1.7)


## Four seconds of wind with a whistle in it, looped.
static func hiss() -> AudioStreamWAV:
	if _hiss: return _hiss
	var n := 22050*4
	var tail := 6000
	var raw := PackedFloat32Array()
	raw.resize(n+tail)
	var dice := RandomNumberGenerator.new()
	dice.seed = 46
	var low := 0.0
	var a := 0.0
	var b := 0.0
	for i in n+tail:
		var t := i/22050.0
		var white := dice.randf()*2.0-1.0
		low += (white-low)*.05
		# A resonance that wanders: the howl.
		var w := TAU*(430.0+90.0*sin(TAU*t*.5)+35.0*sin(TAU*t*1.25))/22050.0
		a += w*b
		b += w*(white*.35-a-b*.035)
		raw[i] = low*1.5+clampf(a*.09,-.55,.55)
	var data := raw.slice(0,n)
	for i in tail:
		var k := float(i)/tail
		data[i] = raw[i]*sqrt(k)+raw[n+i]*sqrt(1.0-k)
	_hiss = Field._wave(data,true)
	return _hiss
