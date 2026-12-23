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
const KINDS := ["", "S", "L", "W", "dynamite", "eggs", "glass", "soup", "ice", "hens", "balloon", "lava", "anvil", "film"]
const MASS := {"S": 30.0, "L": 80.0, "W": 80.0, "dynamite": 35.0, "eggs": 60.0, "glass": 70.0, "soup": 40.0, "ice": 90.0,
	"hens": 50.0, "balloon": 8.0, "lava": 110.0, "anvil": 240.0, "film": 25.0}
const SIZE := {"S": .44, "L": .62, "W": .62, "dynamite": .44, "eggs": .62, "glass": .62, "soup": .44, "ice": .62,
	"hens": .62, "balloon": .44, "lava": .44, "anvil": .5, "film": .44}      # edge, rocket scale (the hall shows K = 2)
const TITLE := {"S": "Crate S", "L": "Crate L", "W": "Wreck core (L)", "dynamite": "Dynamite", "eggs": "Eggs", "glass": "Glass",
	"soup": "Hot soup", "ice": "Ice", "hens": "Hens", "balloon": "Balloon", "lava": "Lava", "anvil": "Anvil", "film": "Film"}
const SLOW := {"S": .85, "L": .6, "W": .6, "dynamite": .75, "eggs": .6, "glass": .55, "soup": .8, "ice": .6,
	"hens": .6, "balloon": 1.0, "lava": .7, "anvil": .36, "film": .9}       # walking speed while carrying
const MODEL := {"S": "res://assets/models/crate_small.glb", "L": "res://assets/models/crate_large.glb"}
const BAY_ID := "cargo"
const SLOTS := 2
## Interaction, in rocket units (multiplied by the scene scale: hall K = 2, pad 1).
const REACH := 4.0                      # beam reach from a slot mouth
const PICK_REACH := 2.6                 # pick a loose crate up from this far (eye to crate)
const CRATE_LAYER := 1 << 8


## Launch mass of a layout row: structure, propellant and crates.
static func wet_mass(part: RocketPart, row: Dictionary) -> float:
	return part.dry_mass + part.propellant + row_mass(row)


static func contents(row: Dictionary) -> Array:
	var list: Array = row.get("cargo", [])
	var result := ["", ""]
	for i in mini(list.size(), SLOTS):
		if list[i] is String and MASS.has(list[i]):
			result[i] = list[i]
	return result


## Condition of the goods in the two cells, 1 when nothing is known.
static func conditions(row: Dictionary) -> Array:
	var list: Array = row.get("cargo_state", [])
	return [list[0], list[1]] if list.size() == SLOTS else [1.0, 1.0]


static func set_condition(row: Dictionary, slot: int, cond: float) -> void:
	var list := conditions(row)
	list[slot] = cond
	row.cargo_state = list


static func set_slot(row: Dictionary, slot: int, kind: String, cond := 1.0) -> void:
	var list := contents(row)
	list[slot] = kind
	set_condition(row, slot, cond)
	if list == ["", ""]:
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


## [[uid, slot0, slot1], ...] for Workshop.encode(); empty when nothing is loaded.
static func encode_rows(rows: Array) -> Array:
	var result := []
	for row in rows:
		if row.get("id", "") == BAY_ID and contents(row) != ["", ""]:
			var list := contents(row)
			result.append([row.uid, list[0], list[1]])
	return result


## Applies the optional "cargo" field. Returns false when it is malformed.
static func decode_rows(data: Variant, rows: Array) -> bool:
	if not data is Array:
		return false
	for item in data:
		if not item is Array or item.size() != 3 or not item[0] is float:
			return false
		for kind in item.slice(1):
			if not kind is String or (kind != "" and not MASS.has(kind)):
				return false
		for row in rows:
			if float(row.uid) == item[0] and row.id == BAY_ID:
				row.cargo = [item[1], item[2]]
				if row.cargo == ["", ""]: row.erase("cargo")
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
