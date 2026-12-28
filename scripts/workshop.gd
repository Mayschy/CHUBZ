extends Node
## Owns the shared layout and converts versioned designs into flight assemblies.

signal lighting(enabled: bool)

## Shop cards and atlas slots share this order. Append new parts and rerun tools/build_order_sheet.gd.
const SHOP_ORDER := ["capsule","chute","shield","lamp","adapter",
	"tank","wide","engine","heavy","ring","wide_ring","brace","ejector","fin","wing","ladder","leg","big_leg","rcs","passenger","cargo","booster","fairing",
	"collar","lounge","taper","titan","quad","titan_ring","aurora","horizon","shoulder","battery","solar","drogue","sunbook","titan_shield","crew_rail","dock","side_chute","duo","big_booster","hold","garage"]
const CATALOG = {
	"duo":preload("res://data/parts/duo.tres"),
	"big_booster":preload("res://data/parts/big_booster.tres"),
	"hold":preload("res://data/parts/hold.tres"),
	"garage":preload("res://data/parts/garage.tres"),
	"battery":preload("res://data/parts/battery.tres"),
	"sunbook":preload("res://data/parts/sunbook.tres"),
	"solar":preload("res://data/parts/solar.tres"),
	"drogue":preload("res://data/parts/drogue.tres"),
	"horizon":preload("res://data/parts/horizon.tres"),
	"shoulder":preload("res://data/parts/shoulder.tres"),
	"aurora":preload("res://data/parts/aurora.tres"),
	"quad":preload("res://data/parts/quad.tres"),
	"titan":preload("res://data/parts/titan.tres"),
	"taper":preload("res://data/parts/taper.tres"),
	"collar":preload("res://data/parts/collar.tres"),
	"lounge":preload("res://data/parts/lounge.tres"),
	"titan_ring":preload("res://data/parts/titan_ring.tres"),
	"titan_shield":preload("res://data/parts/titan_shield.tres"),
	"booster":preload("res://data/parts/booster.tres"),
	"fairing":preload("res://data/parts/fairing.tres"),
	"ladder":preload("res://data/parts/ladder.tres"),
	"crew_rail":preload("res://data/parts/crew_rail.tres"),
	"dock":preload("res://data/parts/dock.tres"),
	"side_chute":preload("res://data/parts/side_chute.tres"),
	"leg":preload("res://data/parts/leg.tres"),
	"big_leg":preload("res://data/parts/big_leg.tres"),
	"rcs":preload("res://data/parts/rcs.tres"),
	"lamp":preload("res://data/parts/lamp.tres"),
	"engine":RocketStack.ENGINE,"tank":RocketStack.TANK,"capsule":RocketStack.CAPSULE,
	"passenger":RocketStack.PASSENGER,
	"cargo":preload("res://data/parts/cargo.tres"),
	"heavy":preload("res://data/parts/heavy.tres"),
	"wide":preload("res://data/parts/wide.tres"),
	"adapter":preload("res://data/parts/adapter.tres"),
	"ring":preload("res://data/parts/ring.tres"),
	"wide_ring":preload("res://data/parts/wide_ring.tres"),
	"brace":preload("res://data/parts/brace.tres"),
	"ejector":preload("res://data/parts/ejector.tres"),
	"fin":preload("res://data/parts/fin.tres"),
	"wing":preload("res://data/parts/wing.tres"),
	"chute":preload("res://data/parts/chute.tres"),
	"shield":preload("res://data/parts/shield.tres"),
}
const SAVE := "user://workshop.json"
var lights: bool = false

var serial: int = 0
var stages: int = 1
var layout := [item("engine",Vector3(0,.5,0)),item("tank",Vector3(0,1.9,0)),
	item("capsule",Vector3(0,3.42,0))]


func toggle_lights() -> void:
	lights = not lights
	lighting.emit(lights)


func item(id: String,pos: Vector3,turn := 0.0) -> Dictionary:
	serial += 1
	return {"id":id,"pos":pos,"turn":turn,"uid":serial,"limit":100,"stage":0,"stop":-1}


func part(entry: Dictionary) -> RocketPart:
	return CATALOG[entry.id]


func snapshot() -> Array:
	return [layout.duplicate(true),stages]


func restore(data: Array) -> void:
	layout = data[0]
	stages = data[1]


func example() -> void:
	layout = []
	stages = 3
	var y := 0.0
	for id in ["heavy","wide","adapter","ring","engine","tank","ring","shield","capsule","chute"]:
		var height: float = CATALOG[id].height
		var row := item(id,Vector3.UP*(y+height/2))
		if id == "heavy":
			row.stop = 1
		if id == "ring":
			row.stage = 1 if layout.size()==3 else 2
		if id == "engine":
			row.stage = 1
			row.stop = 2
		layout.append(row)
		y += height


func ports(rows: Array,exclude := -1) -> Array:
	var result := []
	for row in rows:
		result.append_array(part(row).sockets(row))
	# Never compare rails with one another. A rail can serve several
	# non-overlapping feet, each with a separate graph edge.
	var joints := []
	for a in result:
		if a.uid == exclude or a.occupied or a.kind=="mount":
			continue
		# A rail section over a joint belongs to the part behind its middle, or else to the next one.
		if a.has("slack"): _bridge(result,a,exclude,joints)
		if a.occupied: continue
		for b in result:
			if a.uid == b.uid or b.uid == exclude or b.occupied:
				continue
			if not RocketPart.compatible(a,b):
				continue
			if RocketPart.align(b,a,Vector3.ZERO).length_squared() >= .000001:
				continue
			var mate: Dictionary = b
			if b.kind=="mount":
				mate = b.duplicate()
				mate.key += "@"+a.key
				mate.pos = a.pos
				joints.append(mate)
			a.occupied = true
			mate.occupied = true
			a.peer = mate
			mate.peer_key = a.key
			break
	result.append_array(joints)
	return result


func _bridge(sockets: Array,foot: Dictionary,exclude: int,joints: Array) -> void:
	var near := INF
	var hold := {}
	for b in sockets:
		if b.kind!="mount" or b.uid in [foot.uid,exclude] or not RocketPart.compatible(foot,b): continue
		if not RocketPart.rail_rests(b,foot.pos): continue
		var away: float = maxf(0.,absf(foot.pos.y-b.pos.y)-b.span)
		if away<near:
			near = away
			hold = b
	if hold.is_empty(): return
	var mate := hold.duplicate()
	mate.key += "@"+foot.key
	mate.pos = foot.pos
	mate.occupied = true
	mate.peer_key = foot.key
	foot.occupied = true
	foot.peer = mate
	joints.append(mate)


func groups(rows: Array,cuts := []) -> Array:
	var sets := {}
	for row in rows:
		sets[row.uid] = [row]
	for a in ports(rows):
		if not a.has("peer"):
			continue
		var b: Dictionary = a.peer
		if severed(a,cuts) or severed(b,cuts):
			continue
		var left: Array = sets[a.uid]
		var right: Array = sets[b.uid]
		if left != right:
			left.append_array(right)
			for row in right:
				sets[row.uid] = left
	var result := []
	for group in sets.values():
		if not group in result:
			result.append(group)
	return result


func severed(socket: Dictionary,cuts: Array) -> bool:
	return socket.uid in cuts and socket.name in ["top","outer"]


func valid() -> bool:
	var cabins := 0
	var engines := 0
	var tanks := 0
	var solid_start := false
	for i in layout.size():
		var entry: Dictionary = layout[i]
		var spec := part(entry)
		cabins += int(entry.id in RocketStack.COCKPITS)
		engines += int(spec.thrust>0 and entry.stage==0 and entry.limit>0)
		tanks += int(spec.propellant>0 and not spec.solid)
		if spec.solid:
			if entry.limit!=100 or entry.stop!=-1: return false
			if entry.stage==0: solid_start = true
		if entry.stage>=stages or entry.stop>=stages:
			return false
		if entry.stop >= 0 and entry.stop <= entry.stage:
			return false
		for j in i:
			if overlap(entry,layout[j]):
				return false
	return cabins==1 and engines>0 and (solid_start or tanks>0) and groups(layout).size()==1


func overlap(a: Dictionary,b: Dictionary) -> bool:
	if RocketPart.lying(a) or RocketPart.lying(b): return _overlap_lying(a,b)
	var d: Vector3 = a.pos-b.pos
	var play := RocketPart.RAIL_PLAY if (a.id=="crew_rail")!=(b.id=="crew_rail") else .001
	return absf(d.y)<(part(a).height+part(b).height)/2-.001 and Vector2(d.x,d.z).length()<part(a).radius+part(b).radius-play


## The same for a part on its side: at every height it is a rectangle, an upright one a disc.
func _overlap_lying(a: Dictionary,b: Dictionary) -> bool:
	if not RocketPart.lying(a): return _overlap_lying(b,a)
	var one := part(a)
	var other := part(b)
	var d: Vector3 = b.pos-a.pos
	var low := maxf(-one.radius,d.y-other.half(b))
	var high := minf(one.radius,d.y+other.half(b))
	if high-low<.001: return false
	var along := RocketPart.orientation(a).y
	var across := along.cross(Vector3.UP)
	if not RocketPart.lying(b):
		var h := clampf(0.,low,high)
		var w := sqrt(maxf(0.,one.radius*one.radius-h*h))
		return Vector2(maxf(0.,absf(d.dot(along))-one.height*.5),maxf(0.,absf(d.dot(across))-w)).length()<other.radius-.001
	var along_b := RocketPart.orientation(b).y
	var across_b := along_b.cross(Vector3.UP)
	for k in 9:
		var h := lerpf(low,high,k/8.)
		var w := sqrt(maxf(0.,one.radius*one.radius-h*h))
		var v := sqrt(maxf(0.,other.radius*other.radius-(h-d.y)*(h-d.y)))
		var apart := false
		for axis: Vector3 in [along,across,along_b,across_b]:
			var reach := one.height*.5*absf(axis.dot(along))+w*absf(axis.dot(across))+other.height*.5*absf(axis.dot(along_b))+v*absf(axis.dot(across_b))
			apart = apart or absf(d.dot(axis))>=reach-.001
		if not apart: return true
	return false


## Stages of the rocket that flies: the one in the hangar, or the one that stood on Kryos (base_ship.gd).
var aloft: int:
	get: return int(Contracts.base().ship.get("stages",stages)) if KryosBase.waking else stages


func flight_stack(for_launch := false) -> RocketStack:
	if for_launch and KryosBase.waking:
		var left := BaseShip.rows(Contracts.base().ship)
		if left: return RocketStack.from_rows(left,CATALOG)
		KryosBase.waking = false
	var rows := layout.duplicate(true)
	# Old saved designs can contain the delivery crates. Start every contract
	# with the manifest on the pad, without modifying the saved design.
	if for_launch:
		var puffins := 0
		for row in rows:
			if row.id=="garage":      # the Puffin is no delivery; Career takes no more than it owns
				if Cargo.contents(row)[0]=="puffin": puffins += 1
				if Career.on() and puffins>Career.at_hand(): row.erase("cargo")
			elif Contracts.active(): row.erase("cargo")
		# This one brings its own Puffin.
		if (KryosBase.stormy() or KryosBase.homely()) and puffins==0:
			for row in rows:
				if row.id=="garage":
					Cargo.set_slot(row,0,"puffin")
					break
	rows.sort_custom(func(a,b): return a.pos.y < b.pos.y)
	return RocketStack.from_rows(rows,CATALOG)


func encode() -> String:
	var rows := []
	for entry in layout:
		var p: Vector3 = entry.pos
		rows.append([entry.id,p.x,p.y,p.z,entry.turn,entry.uid,entry.limit,entry.stage,entry.stop])
	var result := {"version":2,"stages":stages,"parts":rows}
	var flips := []
	for entry in layout:
		if entry.get("flipped",false): flips.append(entry.uid)
	if flips: result.flipped = flips
	var sides := []
	for entry in layout:
		if RocketPart.lying(entry): sides.append([entry.uid,RocketPart.tilt(entry),int(entry.get("roll",0))])
	if sides: result.lying = sides
	if layout.any(func(row): return row.get("bottom_first",false)):
		result.bottom_first = true
	var cargo := Cargo.encode_rows(layout)
	if cargo: result.cargo = cargo
	return JSON.stringify(result,"",true,true)


## Crew rails weigh little and make no drag, so a design with them is still that design.
## v0.0.20: the current layout is the design stored in `path` (same parts,
## positions, stages and stops; loaded cargo does not matter). `refit` also accepts
## R-4 blocks bolted on: the autopilots fly such a rocket just the same.
func matches_file(path: String, refit := false) -> bool:
	var rows := layout.filter(func(row): return row.id!="crew_rail" and not (refit and row.id=="rcs"))
	var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if not data is Dictionary or not data.get("parts") is Array:
		return false
	data.parts = data.parts.filter(func(source): return source[0]!="crew_rail")
	if data.parts.size() != rows.size():
		return false
	for i in rows.size():
		var row: Dictionary = rows[i]
		var source: Array = data.parts[i]
		if RocketPart.lying(row) or row.id != source[0] or row.pos.distance_to(Vector3(source[1],source[2],source[3])) > .02 \
				or row.limit != source[6] or (row.id!="chute" and row.stage!=source[7]) or row.stop != source[8]:
			return false
	return true


func integer(value: Variant,low: int,high: int) -> bool:
	return value is float and is_finite(value) and value==floor(value) and value>=low and value<=high


## Refit saved copies of the original Express only when every position
## matches the old stack. Keep custom staging, part IDs and throttle limits.
func _refit_express(rows: Array) -> void:
	if not rows.any(func(r): return r.id=="aurora" and is_equal_approx(r.pos.y,9.02)):
		return
	var design = JSON.parse_string(FileAccess.get_file_as_string("res://data/kryos_vista.json"))
	if rows.size()!=design.parts.size(): return
	var positions := []
	for i in rows.size():
		var target: Array = design.parts[i]
		var pos := Vector3(target[1],target[2],target[3])
		var offset := .56 if target[0]=="aurora" else (1.12 if pos.y>8.46 else 0.)
		if rows[i].id!=target[0] or rows[i].pos.distance_to(pos+Vector3.UP*offset)>.002:
			return
		positions.append(pos)
	for i in rows.size():
		rows[i].pos = positions[i]


func decode(raw: String) -> bool:
	var data = JSON.parse_string(raw)
	if not data is Dictionary or not integer(data.get("version"),1,2) or not data.get("parts") is Array:
		return false
	var legacy: bool = data.version==1
	if not legacy and not integer(data.get("stages"),1,256):
		return false
	var count := 1 if legacy else int(data.stages)
	var parsed := []
	var ids := {}
	for row in data.parts:
		if not row is Array or row.size()!=(5 if legacy else 9) or not row[0] is String or not CATALOG.has(row[0]):
			return false
		for n in row.slice(1,4):
			if not n is float or not is_finite(n) or absf(n)>10000:
				return false
		if not row[4] is float or not integer(roundf(row[4]*6),0,23) or absf(row[4]*6-roundf(row[4]*6))>.00001:
			return false
		var entry := item(row[0],Vector3(row[1],row[2],row[3]),float(row[4]))
		if not legacy:
			if not integer(row[5],1,2147483647) or ids.has(row[5]) or not integer(row[6],0,100):
				return false
			if not integer(row[7],0,count-1) or not integer(row[8],-1,count-1):
				return false
			ids[row[5]] = true
			entry.uid = int(row[5])
			serial = maxi(serial,entry.uid)
			entry.limit = int(row[6])
			entry.stage = int(row[7])
			entry.stop = int(row[8])
		parsed.append(entry)
	_refit_express(parsed)
	if not legacy and data.has("flipped"):
		if not data.flipped is Array: return false
		for uid in data.flipped:
			if not integer(uid,1,2147483647) or not ids.has(uid): return false
		for entry in parsed:
			if float(entry.uid) in data.flipped: entry.flipped = true
	if not legacy and data.has("lying"):
		if not data.lying is Array: return false
		for side in data.lying:
			if not side is Array or side.size()!=3 or not ids.has(side[0]) or not integer(side[1],1,3) or side[1]==2 or not integer(side[2],0,3): return false
			for entry in parsed:
				if float(entry.uid)!=side[0]: continue
				if not RocketPart.can_lie(entry.id) or entry.get("flipped",false): return false
				entry.tilt = int(side[1])
				if side[2]>0: entry.roll = int(side[2])
	if not legacy and data.get("bottom_first")==true:
		for row in parsed: row.bottom_first = true
	if not legacy and data.has("cargo") and not Cargo.decode_rows(data.cargo,parsed):
		return false
	# Remove only obsolete chute stages from v2 designs.
	var obsolete := {}
	for entry in parsed:
		if entry.id=="chute":
			obsolete[entry.stage] = true
			entry.stage = 0
			entry.stop = -1
	for entry in parsed:
		if part(entry).action()!="":
			obsolete.erase(entry.stage)
		obsolete.erase(entry.stop)
	for index in range(count-1,0,-1):
		if not obsolete.has(index): continue
		count -= 1
		for entry in parsed:
			if entry.stage>=index: entry.stage -= 1
			if entry.stop>index: entry.stop -= 1
	layout = parsed
	stages = count
	# Only untouched, unloaded factory designs are upgraded. Float positions
	# round-trip through Vector3, so comparing the original JSON is unreliable.
	if count==2 and not data.has("cargo") and not data.has("flipped") and layout.any(func(r): return r.id=="aurora") and not layout.any(func(r): return r.id in ["sunbook","crew_rail"]):
		for path in ["res://data/kryos_33.json","res://data/kryos_32.json","res://data/kryos_vista.json"]:
			if not matches_file(path): continue
			var old=JSON.parse_string(FileAccess.get_file_as_string(path))
			var original:bool=data.get("bottom_first",false)==old.get("bottom_first",false)
			for i in parsed.size():
				var source:Array=old.parts[i]
				if parsed[i].uid!=int(source[5]) or absf(parsed[i].turn-source[4])>.00001 or parsed[i].pos.distance_to(Vector3(source[1],source[2],source[3]))>.0001:
					original=false
			if original: return decode(FileAccess.get_file_as_string("res://data/kryos_express.json"))
	return true


func _ready() -> void:
	if "--verify-return" in OS.get_cmdline_user_args():
		var runner = load("res://scripts/verify_return.gd").new()
		add_child(runner)
		runner.call_deferred("run")
