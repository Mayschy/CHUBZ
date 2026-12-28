class_name KryosBase
extends RefCounted
## The place on Kryos where the base will stand (v0.0.45). The host picks one of the six sites
## (kryos_regions.gd) in the hangar, the Kryos autopilot lands there. Three veins of ice lie under
## every site; found, drilled and connected they are kept in the save: Contracts.base().
## {site, seed, found: [0/1 ×3], drills: [0/1 ×3], out: blocks brought up}

const HOLES := 3
const BLOCKS := 3                     # blocks of ice aboard that finish the contract
## Metres from the landing place, nearest and farthest, where a vein may lie.
const RANGE := {&"summit": Vector2(60,110), &"glass": Vector2(75,140), &"plain": Vector2(90,210), &"caves": Vector2(70,116), &"steam": Vector2(65,140), &"violet": Vector2(60,115)}
const FALLBACK := "plain"

static var _made := {}                # [site, seed] -> spots


static func blank() -> Dictionary:
	return {"site": FALLBACK, "seed": 1, "found": [0,0,0], "drills": [0,0,0], "out": 0}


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
	return out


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
