class_name KryosBase
extends RefCounted
## The place on Kryos where the base will stand (v0.0.45). The host picks one of the six sites
## (kryos_regions.gd) in the hangar, the Kryos autopilot lands there. Three veins of ice lie under
## every site; found, drilled and connected they are kept in the save: Contracts.base().
## {site, seed, found: [0/1 ×3], drills: [0/1 ×3], out: blocks brought up}
## Since the storms (v0.0.46, base_storm.gd): hurt: [LYING | LOOSE | HEADLESS ×3], lost: [] or metres
## east and north of the landing place where a drill head lies, storm: 1 when the storm of the contract
## has been, storms: how many there were.
## Since the house (v0.0.47, kryos_home.gd): mast, dome: 0 not there, 1 stands and wants the wrench or a
## cable, 2 works. wires: what feeds each drill, kept between flights once it hangs on the mast.
## ship: the rocket that stands there (base_ship.gd).

const HOLES := 3
const BLOCKS := 3                     # blocks of ice aboard that finish the contract
## Metres from the landing place, nearest and farthest, where a vein may lie.
const RANGE := {&"summit": Vector2(60,110), &"glass": Vector2(75,140), &"plain": Vector2(90,210), &"caves": Vector2(70,116), &"steam": Vector2(65,140), &"violet": Vector2(60,115)}
const LYING := 1
const LOOSE := 2                      # wants the wrench
const HEADLESS := 4
const FAR := 1800.0                    # m, nothing of ours is ever farther away
const FALLBACK := "plain"

static var _made := {}                # [site, seed] -> spots
static var _plots := {}
static var waking := false            # this flight begins in the beds of the dome
const WINDOW := Vector3(-.891,0,.454) # the big window of the dome, in its own axes
const MASTWARD := Vector3(.943,0,.33)


static func blank() -> Dictionary:
	return {"site": FALLBACK, "seed": 1, "found": [0,0,0], "drills": [0,0,0], "out": 0, "hurt": [0,0,0], "lost": [], "storm": 0, "storms": 0,
		"mast": 0, "dome": 0, "wires": [-2,-2,-2], "ship": {}}


## A book from a file or from the host, made safe.
static func read(data: Variant) -> Dictionary:
	var out := blank()
	if not data is Dictionary: return out
	if not KryosRegions.site(StringName(str(data.get("site","")))).is_empty(): out.site = str(data.site)
	out.seed = int(data.get("seed",1))
	out.out = int(data.get("out",0))
	for key in ["found","drills"]:
		var list: Variant = data.get(key)
		if list is Array and list.size()==HOLES:
			for i in HOLES: out[key][i] = 1 if int(list[i])!=0 else 0
	var hurt: Variant = data.get("hurt")
	if hurt is Array and hurt.size()==HOLES:
		for i in HOLES: out.hurt[i] = int(hurt[i]) & 7 if out.drills[i]==1 else 0
	var lost: Variant = data.get("lost")
	if lost is Array and lost.size()==2 and out.hurt.any(func(h): return h & HEADLESS):
		var q := Vector2(float(lost[0]),float(lost[1])).limit_length(FAR)
		out.lost = [q.x,q.y]
	elif out.hurt.any(func(h): return h & HEADLESS):
		for i in HOLES: out.hurt[i] &= ~HEADLESS      # a head without a place is not lost
	out.storm = 1 if int(data.get("storm",0))!=0 else 0
	out.storms = maxi(0,int(data.get("storms",0)))
	out.mast = clampi(int(data.get("mast",0)),0,2)
	out.dome = clampi(int(data.get("dome",0)),0,2 if out.mast==2 else 1)
	var wires: Variant = data.get("wires")
	if wires is Array and wires.size()==HOLES and out.mast>0:
		for i in HOLES:
			var from := int(wires[i])
			if out.drills[i]==1 and from!=i and (from==3 or from>=0 and from<HOLES): out.wires[i] = from
	out.ship = BaseShip.read(data.get("ship"))
	return out


## The contract that lives through the first storm.
static func stormy() -> bool:
	return running() and Contracts.current().get("storm",false)


## The contract that builds the house.
static func homely() -> bool:
	return running() and Contracts.current().get("home",false)


## The crew can begin a flight in its beds.
static func can_wake() -> bool:
	var b := Contracts.base()
	return b.dome==2 and not b.ship.is_empty() and (running() or not Contracts.active())


## Where the dome and the mast stand: {dome, mast: metres east and north, turn: of the dome}. The
## most level ground 30 to 48 m from the rocket; the big window looks at it.
static func plots() -> Dictionary:
	var b := Contracts.base()
	var id := [b.site,b.seed]
	if _plots.has(id): return _plots[id]
	var best := {}
	var least := INF
	for i in 64:
		var q := Vector2.from_angle(TAU*i/32.0+.1*(b.seed%7))*(33.0 if i<32 else 44.0)
		var turn := _angle(Vector3(-q.x,0,-q.y))-_angle(WINDOW)
		var m := Basis(Vector3.UP,turn)*MASTWARD*10.5
		var p := q+Vector2(m.x,m.z)
		if not _free(b.site,q) or not _free(b.site,p) or spots().any(func(s): return s.distance_to(q)<22.0 or s.distance_to(p)<14.0): continue
		var cost := _rough(q,4.6)+.6*_rough(p,2.6)+(.05 if i>=32 else 0.0)
		if cost<least:
			least = cost
			best = {"dome": q,"mast": p,"turn": turn,"rough": cost}
	if best.is_empty(): best = {"dome": Vector2(36,0),"mast": Vector2(36,11),"turn": 0.0,"rough": 0.0}
	_plots[id] = best
	return best


static func _angle(v: Vector3) -> float:
	return atan2(-v.z,v.x)


static func _rough(q: Vector2, r: float) -> float:
	var low := INF
	var high := -INF
	for k in 9:
		var h := Terrain.frost(direction(q+(Vector2.from_angle(TAU*k/8.0)*r if k<8 else Vector2.ZERO)))
		low = minf(low,h)
		high = maxf(high,h)
	return high-low


static func whole() -> bool:
	return Contracts.base().hurt.all(func(h): return h==0)


## Where the head lies, metres east and north. INF: nowhere.
static func lost() -> Vector2:
	var l: Array = Contracts.base().lost
	return Vector2(l[0],l[1]) if l.size()==2 else Vector2.INF


static func running() -> bool:
	return Contracts.active() and Contracts.current().get("base",false)


## Something of ours stands there already.
static func begun() -> bool:
	return Contracts.base().drills.any(func(d): return d==1)


static func site() -> Dictionary:
	return KryosRegions.site(StringName(Contracts.base().site))


## The base is where the autopilot goes: while the contract runs, and later when no other one does.
static func chosen() -> bool:
	return running() or begun() and not Contracts.active()


## Where the feet of the rocket go, as a direction from the middle of Kryos.
static func landing() -> Vector3:
	return (site().dir as Vector3).normalized() if chosen() else Stations.flag_point(Stations.FLAG_SPOT).normalized()


static func place() -> String:
	return String(site().title) if chosen() else "the flag"


## Crates the contract still has to bring.
static func need() -> Dictionary:
	var b := Contracts.base()
	var out := {}
	if 0 in b.found: out.scanner = 1
	var left: int = b.drills.count(0)
	if left>0: out.drill = left
	if homely():
		if b.mast==0: out.mastbox = 1
		if b.dome==0: out.domebox = 1
	return out


## Metres east and north of the landing place, the same for everybody.
static func spots() -> Array:
	var b := Contracts.base()
	var id := [b.site,b.seed]
	if _made.has(id): return _made[id]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	var far: Vector2 = RANGE[StringName(b.site)]
	var start := rng.randf()*TAU
	var out := []
	for i in HOLES:
		var q := Vector2.ZERO
		for attempt in 60:
			q = Vector2.from_angle(start+TAU*i/HOLES+rng.randf_range(-.55,.55)+attempt*.05)*lerpf(far.x,far.y,sqrt(rng.randf()))
			if _free(b.site,q): break
		out.append(q)
	_made[id] = out
	return out


static func _free(id: String, q: Vector2) -> bool:
	match id:
		"caves": return q.distance_to(Vector2(0,-78))>58.0
		"steam": return KryosRegions.VENTS.all(func(v): return q.distance_to(v[0])>38.0)
	return true


static func direction(q: Vector2) -> Vector3:
	return KryosRegions.dir(KryosRegions.frame(site().dir),q)


## In planet metres, on the ice.
static func point(q: Vector2, up := 0.0) -> PackedFloat64Array:
	var n := direction(q)
	var r := 75000.0+Terrain.frost(n)+up
	return PackedFloat64Array([n.x*r,n.y*r,n.z*r])
