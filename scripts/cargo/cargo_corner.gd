extends RefCounted
## Cargo corner of the hangar (right of the spawn, behind the assembly console):
## two pallets with an empty G-01 each, floor marking and signs.

const Props = preload("res://scripts/props.gd")
const SIGN_AT := Vector3(23.5, 3.4, 17.5)
const BAY_PALLETS := [Vector3(21.6, 0, 24.0), Vector3(25.8, 0, 24.0)]
const WOOD := Color("#a77b4c")
const FRAME := Color("#2c3c46")
const STRIPE := Color("#42d3c4")


## `stock`: this machine decides what lies in the hangar (Solo or host).
static func build(yard: Node3D, hall: HallSession, stock: bool) -> void:
	var support := StaticBody3D.new()
	support.name = "CargoCorner"
	support.collision_layer = hall.FLOOR_LAYER
	yard.add_child(support)
	var size := Vector3(3.5, .295, 3.5)
	for at: Vector3 in BAY_PALLETS:
		hall.solid(support, at + Vector3.UP * .1475, size)
		for n in 5:
			SetDressing.box(yard, Vector3(size.x, .05, size.z / 5 - .12), at + Vector3(0, .27, -size.z / 2 + size.z / 10 + n * size.z / 5), WOOD)
		for n in 3:
			SetDressing.box(yard, Vector3(.18, .22, size.z), at + Vector3(-size.x / 2 + .2 + n * (size.x - .4) / 2, .12, 0), FRAME)
	# Floor marking around the corner.
	SetDressing.box(yard, Vector3(9.6, .012, .14), Vector3(23.7, .012, 14.9), STRIPE)
	SetDressing.box(yard, Vector3(9.6, .012, .14), Vector3(23.7, .012, 26.6), STRIPE)
	var bay: RocketPart = Workshop.CATALOG[Cargo.BAY_ID]
	_sign(yard, "CARGO   /   S 30 kg   L 80 kg\nCrates wait at the pad with a contract", SIGN_AT)
	_sign(yard, bay.title, (BAY_PALLETS[0] + BAY_PALLETS[1]) * .5 + Vector3(0, bay.height * hall.K + 1.8, 0))
	if stock:
		for spot in BAY_PALLETS:
			hall.spawn_part(Cargo.BAY_ID, spot + Vector3.UP * .3)


static func _sign(yard: Node3D, text: String, at: Vector3) -> void:
	Props.tag(yard, text, at, 96, .005, 14, BaseMaterial3D.BILLBOARD_FIXED_Y).visibility_range_end = 22
