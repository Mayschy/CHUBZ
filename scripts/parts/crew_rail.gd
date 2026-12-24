extends Node3D
## One 1.9 m section of the J-1 crew rail. Paints itself, so every place that shows a part may use it.

const Chair = preload("res://scripts/parts/crew_chair.gd")
const LENGTH := 1.9


func _notification(what: int) -> void:
	if what==NOTIFICATION_SCENE_INSTANTIATED: Chair.dress(self)


## End stops only where the track really ends.
func join(row: Dictionary, rows: Array) -> void:
	var up := RocketPart.orientation(row).y.y
	for other in rows:
		if other.id!="crew_rail": continue
		var gap: Vector3 = other.pos-row.pos
		if Vector2(gap.x,gap.z).length()>.01 or absf(absf(gap.y)-LENGTH)>.02: continue
		find_child("StopTop" if gap.y*up>0 else "StopBottom",true,false).visible = false
