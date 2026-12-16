class_name RocketPart
extends Resource

@export var id: StringName
@export var title: String
@export var model: PackedScene
@export var height: float
@export var radius: float
@export var dry_mass: float
@export var propellant: float
@export var thrust: float
@export var specific_impulse: float


func attachment_y(top: bool) -> float:
	return height * (0.5 if top else -0.5)
