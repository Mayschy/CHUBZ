class_name BaseShip
extends RefCounted
## The rocket that was left standing at the base on Kryos (v0.0.47). It is kept with the base:
## Contracts.base().ship = {rows, stage, stages, kryos}, and the crew can wake up beside it.
## A row is [id, x, y, z, turn, uid, limit, stage, stop, tilt, roll, flags, propellant left, crates].

const MOST := 90
const FLIPPED := 1
const BOTTOM := 2
const ACTIVE := 4


static func pack(flight) -> Dictionary:
	var b: RocketBody = flight.rocket
	var share := b.fuel/b.stack.fuel_capacity if b.stack.fuel_capacity>0.0 else 0.0
	var rows := []
	for i in b.stack.entries.size():
		var r: Dictionary = b.stack.entries[i]
		var flags := (FLIPPED if r.get("flipped",false) else 0)|(BOTTOM if r.get("bottom_first",false) else 0)|(ACTIVE if r.get("active",false) else 0)
		var left: float = r.get("remaining",0.0) if b.priority else b.stack.parts[i].propellant*share
		rows.append([r.id,snappedf(r.pos.x,.0001),snappedf(r.pos.y,.0001),snappedf(r.pos.z,.0001),r.turn,int(r.uid),int(r.limit),int(r.stage),int(r.stop),RocketPart.tilt(r),int(r.get("roll",0)),flags,snappedf(left,.1),
			Cargo.contents(r) if Cargo.BAYS.has(String(r.id)) else []])
	return {"rows": rows,"stage": flight.stage,"stages": Career.shop().aloft,"kryos": flight.express==&"kryos"}


## Only what can be built again; {} for anything else (a file, or the host of the game).
static func read(data: Variant) -> Dictionary:
	if not data is Dictionary or not data.get("rows") is Array or data.rows.is_empty() or data.rows.size()>MOST: return {}
	var out := {"rows": [],"stages": clampi(int(data.get("stages",1)),1,256),"stage": 0,"kryos": bool(data.get("kryos",false))}
	out.stage = clampi(int(data.get("stage",0)),0,out.stages)
	var seen := {}
	var cabins := 0
	for r in data.rows:
		if not r is Array or r.size()!=14 or not r[0] is String or not Career.shop().CATALOG.has(r[0]) or not r[13] is Array: return {}
		for k in range(1,13):
			if not (r[k] is float or r[k] is int) or not is_finite(r[k]) or absf(r[k])>2147483647.0: return {}
		if absf(r[1])>10000 or absf(r[2])>10000 or absf(r[3])>10000 or seen.has(int(r[5])): return {}
		seen[int(r[5])] = true
		cabins += int(r[0] in RocketStack.COCKPITS)
		var row: Array = r.duplicate(true)
		for k in range(5,12): row[k] = int(r[k])
		row[6] = clampi(row[6],0,100)
		row[12] = clampf(r[12],0.0,(Career.shop().CATALOG[r[0]] as RocketPart).propellant)
		var slots: int = Cargo.BAYS.get(r[0],0)
		if slots==0 or row[13].size()!=slots or not row[13].all(func(kind): return kind is String and (kind=="" or Cargo.MASS.has(kind))): row[13] = []
		out.rows.append(row)
	return out if cabins>0 else {}


## Rows for RocketStack.from_rows().
static func rows(ship: Dictionary) -> Array:
	var out := []
	for r in ship.get("rows",[]):
		var row := {"id": r[0],"pos": Vector3(r[1],r[2],r[3]),"turn": float(r[4]),"uid": r[5],"limit": r[6],"stage": r[7],"stop": r[8]}
		if r[9]: row.tilt = r[9]
		if r[10]: row.roll = r[10]
		if r[11]&FLIPPED: row.flipped = true
		if r[11]&BOTTOM: row.bottom_first = true
		if r[11]&ACTIVE: row.active = true
		row.remaining = r[12]
		if RocketPart.leg(row.id):          # it stands on them: unfolding under it they went into the ice
			row.deployed = true
			row.extension = 1.0
		if r[13].any(func(kind): return kind!=""): row.cargo = r[13].duplicate()
		out.append(row)
	return out
