extends RefCounted
## What the local Chubz can do with the crate it holds or the crate or bay it
## looks at. Pure queries for CargoYard: nothing here changes the yard.

var yard: Node3D                  # CargoYard


func find_focus(player: CharacterBody3D) -> Dictionary:
	var me := Session.me()
	var held: CargoCrate = yard.carried_by(me)
	var chest: Vector3 = yard.torso(player)
	if held:
		var best := _bay_near(chest, true)
		if not best.is_empty():
			return {"action": "load", "crate": held, "bay": best.bay, "slot": best.slot}
		var shut := _bay_near(chest, true, true)
		if not shut.is_empty():
			return {"action": "drop", "crate": held, "bay": shut.bay, "slot": -1}
		return {"action": "drop", "crate": held}
	var aimed := _aimed_crate(player)
	if aimed:
		return {"action": "take", "crate": aimed}
	var bay := _bay_near(chest, false)
	if not bay.is_empty() and _looking_at(player, bay.bay) and not _part_in_view(player, bay.bay):
		return {"action": "unload", "bay": bay.bay, "slot": bay.slot}
	return {}


## v19: hangar, a free part between the eye and the bay: LMB is for the part.
func _part_in_view(player: CharacterBody3D, bay: CargoBay) -> bool:
	if not yard.hall:
		return false
	var hit: Dictionary = player.ray(yard.hall.FREE_LAYER | yard.hall.GANTRY_LAYER, yard.hall.REACH + 2.0)
	if hit.is_empty() or not (hit.collider == yard.hall.gantry or hit.collider.get_parent() == yard.hall.free_parts):
		return false
	var eye: Vector3 = player.camera.global_position
	var gap := INF
	for i in Cargo.SLOTS:
		gap = minf(gap, eye.distance_to(bay.mouth_global(i)))
	return eye.distance_to(hit.position) < gap


## v19: the camera points at the bay's open front (within ~22 degrees of a cell).
func _looking_at(player: CharacterBody3D, bay: CargoBay) -> bool:
	if yard.hall_tests() and not yard.real_aim:
		return true
	var eye: Camera3D = player.camera
	var ahead := -eye.global_basis.z
	for i in Cargo.SLOTS:
		var to := bay.slot_global(i) - eye.global_position
		if to.length() > .001 and ahead.dot(to.normalized()) > .925:
			return true
	return false


## v19: nearest bay in reach whose front faces this Chubz, open or shut.
func door_bay(chest: Vector3) -> CargoBay:
	var best: CargoBay = null
	var gap := Cargo.REACH
	for bay: CargoBay in yard.bays():
		var distance := bay.reach(chest)
		if distance < gap and bay.to_local(chest).z >= -.15:
			best = bay
			gap = distance
	return best


## The nearest bay this Chubz can use: loading needs a free cell, unloading a
## full one. `any` also returns a bay in reach whose doors cannot open (slot -1).
func _bay_near(chest: Vector3, loading: bool, any := false) -> Dictionary:
	var best := {}
	var gap := Cargo.REACH
	for bay: CargoBay in yard.bays():
		var distance := bay.reach(chest)
		if distance >= gap:
			continue
		# In front of the doors (a little to the side is fine).
		var local: Vector3 = bay.to_local(chest)
		if local.z < -.15:
			continue
		var ready: bool = yard.allowed(bay) and bay.open > .55
		if any:
			if not ready or (bay.free_slot(chest) < 0 if loading else bay.full_slot(chest) < 0):
				best = {"bay": bay, "slot": -1}
				gap = distance
			continue
		if not ready:
			continue
		var slot := bay.free_slot(chest) if loading else bay.full_slot(chest)
		if slot < 0:
			continue
		best = {"bay": bay, "slot": slot}
		gap = distance
	return best


func _aimed_crate(player: CharacterBody3D) -> CargoCrate:
	var reach: float = Cargo.PICK_REACH * yard.k
	var mask := Cargo.CRATE_LAYER | 1
	if yard.hall:
		# v19: free parts block the view too, so a crate behind a part is not grabbed.
		mask |= yard.hall.ATTACHED_LAYER | yard.hall.GANTRY_LAYER | yard.hall.FREE_LAYER
	var hit: Dictionary = player.ray(mask, reach)
	if hit.is_empty() or not hit.collider is CargoCrate:
		return null
	var crate: CargoCrate = hit.collider
	return crate if crate.carrier == 0 else null


func describe(f: Dictionary) -> String:
	if f.is_empty():
		return ""
	var bay_title: String = Workshop.CATALOG[Cargo.BAY_ID].title
	match f.action:
		"take":
			var c: CargoCrate = f.crate
			return "%s      LMB / E   pick up" % label(c)
		"load":
			return "LMB / E   load into %s      RMB   throw" % bay_title
		"unload":
			return "LMB / E   take a crate from %s" % bay_title
		"drop":
			var c: CargoCrate = f.crate
			var line := "%s      LMB   put down      RMB   throw" % label(c)
			var heat: float = yard.care.burn.get(Session.me(), 0.0) if yard.care else 0.0
			if heat > .25:
				line = "Hot hands   %s\n" % "▮".repeat(ceili(heat * 8.0)) + line
			if f.has("bay"):
				var bay: CargoBay = f.bay
				if not yard.allowed(bay):
					line = "%s doors stay shut in flight\n" % bay_title + line
				elif bay.free_slot(Vector3.ZERO) < 0 and not bay.busy(0) and not bay.busy(1):
					line = "%s is full\n" % bay_title + line
			return line
	return ""


## "Eggs   82%   60 kg"
func label(c: CargoCrate) -> String:
	var word := Goods.state_word(c.kind, c.cond)
	return "%s%s   %d kg" % [Cargo.TITLE[c.kind], "   " + word if word != "" else "", Cargo.MASS[c.kind]]


## The carried crate's pose, or a nearby free one; Transform3D() when blocked.
func free_spot(body: Node3D, crate: CargoCrate) -> Transform3D:
	var at: Transform3D = yard.hold_transform(body, crate)
	var s := body.global_basis.get_scale().x
	var space := yard.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE * Cargo.SIZE[crate.kind] * yard.k * .96
	query.shape = box
	query.collision_mask = (yard.hall.FLOOR_LAYER | yard.hall.ATTACHED_LAYER | yard.hall.GANTRY_LAYER | yard.hall.RAIL_LAYER) if yard.hall else (1 | 16)
	query.collision_mask |= Cargo.CRATE_LAYER
	query.exclude = [crate.get_rid(), body.get_rid()]
	var up := body.global_basis.y.normalized()
	for step in [Vector3.ZERO, up * .12 * s, -body.global_basis.z.normalized() * -.25 * s + up * .12 * s, up * .35 * s]:
		var test: Transform3D = at.translated(step)
		query.transform = test
		if space.intersect_shape(query, 1).is_empty():
			return test
	return Transform3D()
