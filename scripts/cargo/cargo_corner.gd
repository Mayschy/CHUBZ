extends RefCounted
## Two empty G-01 bays on the square stands beside the assembly console.

const SPOTS := [Vector3(30.5,.3,26),Vector3(35.5,.3,26)]


## `stock`: this machine decides what lies in the hangar (Solo or host).
static func build(_yard: Node3D, hall: HallSession, stock: bool) -> void:
	for at: Vector3 in SPOTS:
		var plate := hall.legend(hall,Vector3(at.x,.68,29.04),(Workshop.CATALOG[Cargo.BAY_ID] as RocketPart).title.to_upper(),.17)
		plate.rotation.x = deg_to_rad(-62)
		plate.visibility_range_end = 26
		if stock and Career.is_open(Cargo.BAY_ID):
			hall.spawn_part(Cargo.BAY_ID,at)
