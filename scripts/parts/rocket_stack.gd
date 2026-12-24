class_name RocketStack
extends RefCounted
## Builds a connected stage from layout rows and computes its mass distribution.

const CAPSULE = preload("res://data/parts/capsule.tres")
const PASSENGER = preload("res://data/parts/passenger.tres")
const TANK = preload("res://data/parts/tank.tres")
const ENGINE = preload("res://data/parts/engine.tres")

var hardware := preload("res://scripts/parts/hardware.gd").new()
var parts: Array[RocketPart] = []
var turns: Array[float] = []
var entries: Array = []
var positions: Array[Vector3] = []
var origin: Vector3 = Vector3.ZERO
var centers: Array[float] = []
var height: float = 0.0
var dry_mass: float = 0.0
var fuel_capacity: float = 0.0
## v18 cargo: crate mass carried by each part (cargo bays), included in dry_mass.
var loads: Array[float] = []


static func from_rows(rows: Array,catalog: Dictionary) -> RocketStack:
	var stack := RocketStack.new(-1)
	stack.entries = rows
	stack.origin = rows[0].pos
	for row in rows:
		var spec: RocketPart = catalog[row.id]
		stack.origin.y = minf(stack.origin.y,row.pos.y-spec.height/2)
		if row.id=="capsule":
			stack.origin.x = row.pos.x
			stack.origin.z = row.pos.z
	for row in rows:
		var spec: RocketPart = catalog[row.id]
		stack.parts.append(spec)
		stack.turns.append(row.turn)
		var pos: Vector3 = row.pos-stack.origin
		stack.positions.append(pos)
		stack.centers.append(pos.y)
		stack.height = maxf(stack.height,pos.y+spec.height/2)
		stack.dry_mass += spec.dry_mass
		stack.fuel_capacity += spec.propellant
	stack.refresh_cargo()
	return stack


## v18 cargo: re-reads the crates of every row (after loading or unloading).
func refresh_cargo() -> void:
	var before := 0.0
	for amount in loads: before += amount
	loads.clear()
	var total := 0.0
	for index in parts.size():
		var amount := Cargo.row_mass(entries[index]) if index < entries.size() else 0.0
		loads.append(amount)
		total += amount
	dry_mass += total - before


func load_of(index: int) -> float:
	return loads[index] if index < loads.size() else 0.0


# Layout UIDs fit in 31 bits. Reserve bit 32 for the opposite seat, never serialized into layouts.
const OPPOSITE := 1 << 32

## Seats of a layout: the capsule row is the pilot, every passenger pod one passenger
## seat, ordered bottom to top. [{"uid": int, "kind": "pilot"|"passenger"}]
static func seat_rows(entries: Array) -> Array:
	var seats := []
	var pods := []
	for row in entries:
		if row.id == "capsule":
			seats.append({"uid":int(row.uid),"kind":"pilot"})
		elif row.id in ["passenger","lounge","horizon"]:
			pods.append(row)
	pods.sort_custom(func(a,b): return a.pos.y < b.pos.y or (a.pos.y == b.pos.y and a.uid < b.uid))
	for row in pods:
		seats.append({"uid":int(row.uid),"kind":"passenger"})
		if row.id in ["lounge","horizon"]:
			seats.append({"uid":int(row.uid) | OPPOSITE,"kind":"passenger"})
	return seats


## Jump seats (v0.0.40): one for every unbroken column of crew rail sections, lowest first.
## [{"uid": the lowest section, "kind": "chair", "sections": uids bottom to top}]
static func chair_rows(entries: Array) -> Array:
	var rails := entries.filter(func(row): return row.id=="crew_rail")
	rails.sort_custom(func(a,b): return a.pos.y<b.pos.y or (a.pos.y==b.pos.y and a.uid<b.uid))
	var columns := []
	for row in rails:
		var home := {}
		for column in columns:
			var gap: Vector3 = row.pos-column.top
			if Vector2(gap.x,gap.z).length()<.01 and absf(gap.y-1.9)<.02: home = column
		if home.is_empty():
			columns.append({"uid":int(row.uid),"kind":"chair","sections":[int(row.uid)],"top":row.pos})
		else:
			home.sections.append(int(row.uid))
			home.top = row.pos
	return columns


func _init(tanks: int) -> void:
	if tanks < 0:
		return
	parts.append(ENGINE)
	for index in tanks:
		parts.append(TANK)
	parts.append(CAPSULE)
	for part in parts:
		centers.append(height - part.attachment_y(false))
		positions.append(Vector3.UP*centers.back())
		height += part.attachment_y(true) - part.attachment_y(false)
		dry_mass += part.dry_mass
		fuel_capacity += part.propellant


func center_y(fuel: float) -> float:
	var remaining_fraction := fuel / fuel_capacity if fuel_capacity > 0.0 else 0.0
	var moment := 0.0
	for index in parts.size():
		var part := parts[index]
		moment += (part.dry_mass + load_of(index) + part.propellant * remaining_fraction) * centers[index]
	return moment / (dry_mass + fuel)


func assemble(parent: Node3D, collidable: bool) -> void:
	for index in parts.size():
		var part := parts[index]
		# The flight body adds the five moving leaves to the empty cradle.
		var scene:PackedScene=preload("res://assets/models/sunframe.glb") if collidable and part.id=="sunbook" else part.model
		var model := scene.instantiate() as Node3D
		model.position = positions[index]
		if not entries.is_empty():
			model.set_meta("part_uid",entries[index].uid)
		if not turns.is_empty():
			model.basis = RocketPart.orientation(entries[index])
		if not entries.is_empty():
			hardware.dress(model,entries[index],entries)
		parent.add_child(model)
		if collidable and part.is_leg():
			hardware.install(parent,model,model.transform,1.,entries[index])
		SetDressing.lights(model,part.id)
		if collidable:
			var shape := CylinderShape3D.new()
			shape.height = part.height
			shape.radius = part.radius
			var collider := CollisionShape3D.new()
			collider.shape = shape
			collider.position = positions[index]
			parent.add_child(collider)
