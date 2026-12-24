extends Node3D
## A rocket part in vertex paint (tools/build_dock_parts.py). Paints itself, so every place that shows a part may use it.

func _notification(what: int) -> void:
	if what==NOTIFICATION_SCENE_INSTANTIATED: preload("res://scripts/parts/crew_chair.gd").dress(self)
