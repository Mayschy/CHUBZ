class_name RocketStack
extends RefCounted

const CAPSULE = preload("res://data/parts/capsule.tres")
const TANK = preload("res://data/parts/tank.tres")
const ENGINE = preload("res://data/parts/engine.tres")

var parts: Array[RocketPart] = []
var turns: Array[int] = []
var centers: Array[float] = []
var height := 0.0
var dry_mass := 0.0
var fuel_capacity := 0.0


func _init(tanks: int) -> void:
	parts.append(ENGINE)
	for index in tanks:
		parts.append(TANK)
	parts.append(CAPSULE)
	for part in parts:
		centers.append(height - part.attachment_y(false))
		height += part.attachment_y(true) - part.attachment_y(false)
		dry_mass += part.dry_mass
		fuel_capacity += part.propellant


func center_y(fuel: float) -> float:
	var remaining_fraction := fuel / fuel_capacity if fuel_capacity > 0.0 else 0.0
	var moment := 0.0
	for index in parts.size():
		var part := parts[index]
		moment += (part.dry_mass + part.propellant * remaining_fraction) * centers[index]
	return moment / (dry_mass + fuel)


func assemble(parent: Node3D, collidable: bool) -> void:
	for index in parts.size():
		var part := parts[index]
		var model := part.model.instantiate() as Node3D
		model.position.y = centers[index]
		if not turns.is_empty():
			model.rotation.y = turns[index] * PI / 2
		parent.add_child(model)
		if collidable:
			var shape := CylinderShape3D.new()
			shape.height = part.height
			shape.radius = part.radius
			var collider := CollisionShape3D.new()
			collider.shape = shape
			collider.position.y = centers[index]
			parent.add_child(collider)
