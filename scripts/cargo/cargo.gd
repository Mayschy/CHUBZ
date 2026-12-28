class_name Cargo
extends RefCounted
## v0.0.18 cargo: crates S / L and the G-01 cargo bay. Shared constants and
## helpers for the hall, the pad, the planet and the network.
##
## A bay's contents live in its layout row: row.cargo = ["S", ""] (Slot0, Slot1;
## "" is empty). The row travels with Workshop.layout, snapshots, flight stacks,
## stage separation and the JSON design ("cargo": [[uid, "S", "L"], ...], an
## optional field older builds ignore).

const Props = preload("res://scripts/props.gd")
const Look = preload("res://scripts/cargo/goods_look.gd")
## W = wreck salvage, L handling. The rest are the goods of goods.gd. Order is the network code.
const KINDS := ["", "S", "L", "W", "dynamite", "eggs", "glass", "soup", "ice", "hens", "balloon", "lava", "anvil", "film", "puffin", "probes", "scanner", "drill", "core", "drillhead", "mastbox", "domebox", "meltbox", "shedbox", "lightbox"]
const MASS := {"S": 30.0, "L": 80.0, "W": 80.0, "dynamite": 35.0, "eggs": 60.0, "glass": 70.0, "soup": 40.0, "ice": 90.0,
	"hens": 50.0, "balloon": 8.0, "lava": 110.0, "anvil": 240.0, "film": 25.0, "puffin": 260.0, "probes": 70.0, "scanner": 12.0, "drill": 120.0, "core": 85.0, "drillhead": 55.0, "mastbox": 130.0, "domebox": 150.0, "meltbox": 140.0, "shedbox": 120.0, "lightbox": 90.0}
const SIZE := {"S": .44, "L": .62, "W": .62, "dynamite": .44, "eggs": .62, "glass": .62, "soup": .44, "ice": .62,
	"hens": .62, "balloon": .44, "lava": .44, "anvil": .5, "film": .44, "puffin": 1.2, "probes": .62, "scanner": .44, "drill": .62, "core": .5, "drillhead": .4, "mastbox": .62, "domebox": .62, "meltbox": .62, "shedbox": .62, "lightbox": .62}      # edge, rocket scale (the hall shows K = 2)
const TITLE := {"S": "Crate S", "L": "Crate L", "W": "Wreck core (L)", "dynamite": "Dynamite", "eggs": "Eggs", "glass": "Glass",
	"soup": "Hot soup", "ice": "Ice", "hens": "Hens", "balloon": "Balloon", "lava": "Lava", "anvil": "Anvil", "film": "Film", "puffin": "H-3 Puffin", "probes": "Probe rack", "scanner": "Ice scanner", "drill": "Drill", "core": "Block of ice", "drillhead": "Drill head", "mastbox": "Folded mast", "domebox": "Folded dome", "meltbox": "Folded melter", "shedbox": "Folded shed", "lightbox": "Landing lights"}
const SLOW := {"S": .85, "L": .6, "W": .6, "dynamite": .75, "eggs": .6, "glass": .55, "soup": .8, "ice": .6,
	"hens": .6, "balloon": 1.0, "lava": .7, "anvil": .36, "film": .9, "puffin": .3, "probes": .65, "scanner": 1.0, "drill": .62, "core": .75, "drillhead": .8, "mastbox": .55, "domebox": .5, "meltbox": .52, "shedbox": .56, "lightbox": .62}       # walking speed while carrying
const MODEL := {"S": "res://assets/models/crate_small.glb", "L": "res://assets/models/crate_large.glb"}
## Bays and their cells.
const BAYS := {"cargo": 2, "hold": 6, "garage": 1}
## Bays that take crates. The garage takes one Puffin (scripts/puffin).
const CRATES := ["cargo", "hold"]
## Interaction, in rocket units (multiplied by the scene scale: hall K = 2, pad 1).
const REACH := 4.0                      # beam reach from a slot mouth
const PICK_REACH := 2.6                 # pick a loose crate up from this far (eye to crate)
const CRATE_LAYER := 1 << 8


## Cells of a bay row (two for anything unknown: older designs and tests).
static func slots(row: Dictionary) -> int:
	return BAYS.get(String(row.get("id", "")), 2)


static func empty(row: Dictionary) -> bool:
	return contents(row).all(func(kind): return kind == "")


## Launch mass of a layout row: structure, propellant and crates.
static func wet_mass(part: RocketPart, row: Dictionary) -> float:
	return part.dry_mass + part.propellant + row_mass(row)


static func contents(row: Dictionary) -> Array:
	var list: Array = row.get("cargo", [])
	var result := []
	result.resize(slots(row))
	result.fill("")
	for i in mini(list.size(), result.size()):
		if list[i] is String and MASS.has(list[i]):
			result[i] = list[i]
	return result


## Condition of the goods in the cells, 1 when nothing is known.
static func conditions(row: Dictionary) -> Array:
	var list: Array = row.get("cargo_state", [])
	if list.size() == slots(row):
		return list.duplicate()
	var fresh := []
	fresh.resize(slots(row))
	fresh.fill(1.0)
	return fresh


static func set_condition(row: Dictionary, slot: int, cond: float) -> void:
	var list := conditions(row)
	list[slot] = cond
	row.cargo_state = list


static func set_slot(row: Dictionary, slot: int, kind: String, cond := 1.0) -> void:
	var list := contents(row)
	list[slot] = kind
	set_condition(row, slot, cond)
	if list.all(func(cell): return cell == ""):
		row.erase("cargo")
		row.erase("cargo_state")
	else:
		row.cargo = list


static func row_mass(row: Dictionary) -> float:
	var total := 0.0
	for kind in contents(row):
		total += MASS.get(kind, 0.0)
	return total


static func loaded(rows: Array) -> int:
	var count := 0
	for row in rows:
		for kind in contents(row):
			count += int(kind != "")
	return count


static func code(kind: String) -> int:
	return maxi(KINDS.find(kind), 0)


# ---------------------------------------------------------------- JSON


## [[uid, slot0, slot1, ...], ...] for Workshop.encode(); empty when nothing is loaded.
static func encode_rows(rows: Array) -> Array:
	var result := []
	for row in rows:
		if BAYS.has(String(row.get("id", ""))) and not empty(row):
			result.append([row.uid] + contents(row))
	return result


## Applies the optional "cargo" field. Returns false when it is malformed.
static func decode_rows(data: Variant, rows: Array) -> bool:
	if not data is Array:
		return false
	for item in data:
		if not item is Array or not item.size() - 1 in BAYS.values() or not item[0] is float:
			return false
		for kind in item.slice(1):
			if not kind is String or (kind != "" and not MASS.has(kind)):
				return false
		for row in rows:
			if float(row.uid) == item[0] and BAYS.has(String(row.id)):
				if item.size() - 1 != slots(row):
					return false
				row.cargo = item.slice(1)
				if empty(row): row.erase("cargo")
	return true


# ---------------------------------------------------------------- models


## A crate model (centre at the origin, rocket scale).
static func crate_model(kind: String) -> Node3D:
	if kind == "W":
		var core := Node3D.new()
		core.name = "WreckCore"
		var frame := Props.paint(Color("#433431"),.62,.55)
		var shield := Props.paint(Color("#bc572f"),.74,.35)
		var lamp := Props.lit(Props.paint(Color("#ffd694"),.3,.15),Color("#ff981a"))
		Props.box(core,Vector3(.51,.48,.51),Vector3.ZERO,frame)
		for side in [-1,1]:
			Props.box(core,Vector3(.59,.085,.59),Vector3.UP*.255*side,shield).rotation.y = .045*side
			Props.box(core,Vector3(.32,.055,.025),Vector3(0,.1,.26*side),lamp)
			for i in 5:
				Props.box(core,Vector3(.035,.04,.54),Vector3(.26*side,0,0)+Vector3.UP*(i-2)*.064,frame)
		return core
	if not MODEL.has(kind):
		return Look.build(kind)
	return load(MODEL[kind]).instantiate()
