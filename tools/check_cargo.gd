extends SceneTree
## v0.0.18 cargo: G-01 bay part, crates S / L, carrying, loading and unloading
## with the beam, mass, the hangar -> pad transfer, doors in flight, relaunch,
## crates on the planet (floating origin), crash debris and the JSON field.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_cargo.gd

const R := Terrain.RADIUS
var failures := 0
var workshop: Node


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failures += int(not ok)


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func until(test: Callable, frames: int) -> bool:
	for i in frames:
		if test.call():
			return true
		await physics_frame
	return test.call()


func uid_of(id: String) -> int:
	for row in workshop.layout:
		if row.id == id:
			return row.uid
	return -1


func row_of(rows: Array, id: String) -> Dictionary:
	for row in rows:
		if row.id == id:
			return row
	return {}


## engine, tank, cargo bay, capsule on the axis.
func cargo_rocket() -> Array:
	var rows := []
	var y := 0.0
	for id in ["engine", "tank", "cargo", "capsule"]:
		var h: float = workshop.CATALOG[id].height
		rows.append(workshop.item(id, Vector3.UP * (y + h / 2)))
		y += h
	return rows


## Stand a Chubz on the floor (height `floor_y`) in front of a bay cell, facing it.
func stand_at(player: CharacterBody3D, bay: CargoBay, slot: int, distance := 1.6, floor_y := .05) -> void:
	var mouth := bay.mouth_global(slot)
	var out := bay.forward().slide(Vector3.UP).normalized()
	var feet := mouth + out * distance * bay.scale_factor()
	feet.y = floor_y
	player.global_position = feet
	player.velocity = Vector3.ZERO
	player.global_rotation = Vector3(0, atan2(out.x, out.z), 0)
	player.reset_physics_interpolation()


func run() -> void:
	workshop = root.get_node("Workshop")
	await part_checks()
	await hall_checks()
	await pad_checks()
	await supply_checks()
	await planet_checks()
	print("Failures: ", failures)
	quit(1 if failures else 0)


# ---------------------------------------------------------------- the part


func part_checks() -> void:
	var bay: RocketPart = workshop.CATALOG.get("cargo")
	check(bay != null and bay.id == &"cargo" and bay.title == "G-01 Cargo Bay", "Catalog has G-01 Cargo Bay")
	check(is_equal_approx(bay.height, 1.7) and is_equal_approx(bay.radius, .69) and is_equal_approx(bay.dry_mass, 260.0) and bay.action() == "", "Bay is 1.7 m, r 0.69, 260 kg, inert")
	var model: Node3D = bay.model.instantiate()
	var names := []
	for key in ["Slot0", "Slot1", "DoorL", "DoorR", "Emitter0", "Emitter1"]:
		if model.find_child(key, true, false): names.append(key)
	check(names.size() == 6, "Bay model has Slot0/1, DoorL/R, Emitter0/1 (%s)" % str(names))
	var bounds := AABB()
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = mesh.global_transform * mesh.get_aabb() if mesh.is_inside_tree() else _chain(mesh, model) * mesh.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	check(absf(bounds.size.y - 1.7) < .05 and absf(bounds.get_center().y) < .05, "Bay model 1.7 m tall, centred (%.3f)" % bounds.size.y)
	model.free()
	for kind in ["S", "L"]:
		var crate := Cargo.crate_model(kind)
		var b := AABB()
		for mesh in crate.find_children("*", "MeshInstance3D", true, false):
			var box: AABB = _chain(mesh, crate) * mesh.get_aabb()
			b = b.merge(box) if b.has_volume() else box
		check(absf(b.size.x - Cargo.SIZE[kind]) < .03 and b.get_center().length() < .03, "Crate %s model %.2f m, centred" % [kind, b.size.x])
		crate.free()
	var entry: Dictionary = workshop.item("cargo", Vector3.ZERO)
	var sockets: Array = bay.sockets(entry)
	var kinds := sockets.map(func(s): return s.kind)
	check(kinds.count("top") == 1 and kinds.count("base") == 1 and kinds.count("mount") == RocketPart.RAIL_COUNT, "Bay couples top and bottom and has side rails")
	# Stack and mass.
	var rows := cargo_rocket()
	var empty := RocketStack.from_rows(rows.duplicate(true), workshop.CATALOG)
	var loaded_rows := rows.duplicate(true)
	row_of(loaded_rows, "cargo").cargo = ["S", "L"]
	var full := RocketStack.from_rows(loaded_rows, workshop.CATALOG)
	check(is_equal_approx(full.dry_mass - empty.dry_mass, 110.0), "Two crates add 110 kg to the stack (%.1f)" % (full.dry_mass - empty.dry_mass))
	check(full.center_y(0) > empty.center_y(0), "Crates move the centre of mass up toward the bay")
	Cargo.set_slot(row_of(loaded_rows, "cargo"), 1, "")
	full.refresh_cargo()
	check(is_equal_approx(full.dry_mass - empty.dry_mass, 30.0), "Unloading updates the stack mass (%.1f)" % (full.dry_mass - empty.dry_mass))
	# JSON: the optional field round-trips, old designs still load.
	workshop.layout = cargo_rocket()
	workshop.stages = 1
	Cargo.set_slot(row_of(workshop.layout, "cargo"), 0, "L")
	var text: String = workshop.encode()
	workshop.layout = []
	check(workshop.decode(text) and Cargo.contents(row_of(workshop.layout, "cargo")) == ["L", ""], "Design JSON keeps the crates")
	var data: Dictionary = JSON.parse_string(text)
	data.cargo = [[1.0, "X", ""]]
	check(not workshop.decode(JSON.stringify(data)), "Malformed cargo field is rejected")
	check(workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json")) and Cargo.loaded(workshop.layout) == 0, "data/orbiter.json still loads")
	check(not workshop.encode().contains("cargo"), "No cargo field without crates")


func _chain(node: Node, top: Node) -> Transform3D:
	var t := Transform3D()
	var n := node
	while n and n != top:
		t = (n as Node3D).transform * t if n is Node3D else t
		n = n.get_parent()
	return t


# ---------------------------------------------------------------- hangar


var hall: Node


func hall_checks() -> void:
	workshop.layout = cargo_rocket()
	workshop.stages = 1
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	hall = current_scene
	hall.tests = true
	await ticks(30)
	var yard: Node = hall.cargo
	# v21: no crate stack in the hangar (crates wait at the pad with a contract).
	check(yard != null and yard.crates.size() == 0, "v21: no crate stack in the hangar (%d)" % (yard.crates.size() if yard else -1))
	# The test brings its own crates onto the floor of the cargo corner.
	yard.spawn("L", Transform3D(Basis(), Vector3(22.8, Cargo.SIZE.L * hall.K * .5 + .05, 17.5)))
	yard.spawn("S", Transform3D(Basis(), Vector3(24.4, Cargo.SIZE.S * hall.K * .5 + .05, 17.5)))
	var bays_on_floor: int = hall.free_parts.get_children().filter(func(b): return b.get_meta("id") == "cargo").size()
	check(bays_on_floor == 2, "Two G-01 bays on the cargo pallets")
	check(root.get_node("Workshop").SHOP_ORDER.has("cargo"), "G-01 in the parts counter")
	await ticks(90)
	var resting := 0
	for id in yard.crates:
		var c: CargoCrate = yard.crates[id]
		if absf(c.global_position.y - c.half()) < .1 and c.linear_velocity.length() < .1:
			resting += 1
	check(resting == 2, "Crates rest on the floor (%d)" % resting)
	var bays: Array = yard.bays()
	check(bays.size() == 1, "One bay on the hanging rocket")
	if bays.is_empty(): return
	var bay: CargoBay = bays[0]
	var player: CharacterBody3D = hall.player
	check(not bay.want_open and bay.open == 0.0, "Doors shut while nobody is near")
	# Pick up an L crate.
	var large: CargoCrate = null
	for id in yard.crates:
		if yard.crates[id].kind == "L": large = yard.crates[id]
	player.global_position = large.global_position + Vector3(0, -large.global_position.y + .05, 1.9)
	player.rotation = Vector3.ZERO
	player.look_x = -.35
	player.head.rotation.x = player.look_x
	await ticks(3)
	var f: Dictionary = yard.aim.find_focus(player)
	check(f.get("action") == "take" and f.get("crate") != null, "Aiming at a crate offers pick up (%s)" % yard.aim.describe(f).replace("\n", " / "))
	var large_id := large.net_id
	yard.request("take", [large_id])
	await ticks(2)
	check(large.carrier == 1 and large.freeze and large.collision_layer == 0, "LMB / E picks the crate up")
	check(is_equal_approx(player.carry_slow, Cargo.SLOW.L) and player.cargo_hands.size() == 2, "L crate slows the walk, both gloves hold it")
	var before := player.global_position
	player.forced_move = Vector2(0, -1)
	await ticks(30)
	player.forced_move = Vector2.ZERO
	var walked := player.global_position.distance_to(before)
	check(large.global_position.distance_to(yard.hold_transform(player, large).origin) < .05, "Crate rides in front of Chubz")
	check(walked > .3 and walked < 6.0 * Cargo.SLOW.L * .5 + .3, "Slower walk with an L crate (%.2f m in .5 s)" % walked)
	# Raise the rocket so the bay is reachable from the floor: stand at the cell.
	var mass0: float = hall.rocket.mass
	stand_at(player, bay, 0)
	await ticks(20)
	check(bay.open == 0.0, "v19: doors stay shut when Chubz is near (%.2f)" % bay.open)
	yard.request("doors", [bay.uid()])
	var opened := await until(func(): return bay.open >= 1.0, 90)
	check(bay.want_open and opened, "Doors open after R (%.2f)" % bay.open)
	var door: Node3D = bay.doors[0][0] if bay.doors.size() else null
	check(door != null and absf(door.basis.get_euler().y) > 1.5, "Doors swing ~105 degrees")
	stand_at(player, bay, 0)
	await ticks(2)
	f = yard.aim.find_focus(player)
	check(f.get("action") == "load", "Carrying near the open bay offers loading (%s)" % yard.aim.describe(f).replace("\n", " / "))
	if f.get("action") == "load":
		yard.focus = f
		yard.act(false)
	await ticks(2)
	var row: Dictionary = row_of(workshop.layout, "cargo")
	check(Cargo.contents(row).has("L") and not yard.crates.has(large_id), "Beam takes the crate into a cell")
	check(is_equal_approx(hall.rocket.mass - mass0, 80.0), "Rocket mass grows by 80 kg (%.1f)" % (hall.rocket.mass - mass0))
	check(bay.busy(f.slot) and bay.beams[f.slot].node.visible, "The beam is on while pulling")
	await ticks(40)
	check(not bay.busy(f.slot) and bay.shown[f.slot] != null and bay.shown[f.slot][1].position.distance_to(bay.slots[f.slot]) < .05, "Crate floats in its cell")
	check(player.carry_slow == 1.0 and player.cargo_hands.is_empty(), "Hands free again")
	# Empty hands: the beam hands it back.
	f = yard.aim.find_focus(player)
	check(f.get("action") == "unload", "Empty hands at the bay offer taking a crate (%s)" % yard.aim.describe(f))
	yard.request("unload", [bay.uid(), f.get("slot", 0)])
	await ticks(2)
	var back: CargoCrate = yard.carried_by(1)
	check(back != null and back.kind == "L" and Cargo.contents(row) == ["", ""], "Unload puts the crate in Chubz's hands")
	check(is_equal_approx(hall.rocket.mass, mass0), "Rocket mass back to empty")
	await ticks(40)
	check(back.global_position.distance_to(yard.hold_transform(player, back).origin) < .05, "Beam hand-over ends in the hands")
	# Load L again, then an S: both stay for the pad.
	yard.request("load", [bay.uid(), 0])
	await ticks(35)
	var small: CargoCrate = null
	for id in yard.crates:
		if yard.crates[id].kind == "S": small = yard.crates[id]
	yard.request("take", [small.net_id])
	check(small.carrier == 0, "Too far from a crate: no pick up")
	player.global_position = small.global_position + Vector3(0, -small.global_position.y + .05, 1.6)
	await ticks(2)
	yard.request("take", [small.net_id])
	await ticks(2)
	check(small.carrier == 1, "Pick up S")
	# Put down, away from the stack.
	player.global_position += Vector3(-4.0, 0, 0)
	await ticks(2)
	var at: Transform3D = yard.aim.free_spot(player, small)
	yard.request("drop", [yard._pack(at), Vector3.ZERO, false])
	await ticks(90)
	check(small.carrier == 0 and absf(small.global_position.y - small.half()) < .12, "Put down: the crate rests on the floor (%.2f)" % small.global_position.y)
	yard.request("take", [small.net_id])
	await ticks(2)
	stand_at(player, bay, 1)
	await ticks(3)
	yard.request("load", [bay.uid(), 1])
	await ticks(35)
	check(Cargo.contents(row) == ["L", "S"], "Both cells loaded (%s)" % str(Cargo.contents(row)))
	yard.request("load", [bay.uid(), 1])
	check(yard.notice_text != "", "Refusal text when there is nothing to load")
	await ticks(130)
	check(yard.crates.size() == 0, "v21: no restock in the hangar (%d loose, both loaded)" % yard.crates.size())
	hall.refresh()
	check(hall.info.text.contains("%.0f kg" % (mass0 + 110.0)) or hall.info.text.contains("%.0f" % (mass0 + 110.0)), "Console mass includes the crates")


# ---------------------------------------------------------------- pad and flight


var flight: Node


func pad_checks() -> void:
	var cells := Cargo.contents(row_of(workshop.layout, "cargo"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	flight = current_scene
	await ticks(6)
	var rocket: RocketBody = flight.rocket
	var row := row_of(rocket.stack.entries, "cargo")
	check(Cargo.contents(row) == cells and cells == ["L", "S"], "Crates ride to the pad (%s)" % str(Cargo.contents(row)))
	var plain := RocketStack.from_rows(cargo_rocket(), workshop.CATALOG)
	check(is_equal_approx(rocket.mass - (plain.dry_mass + rocket.fuel), 110.0), "Pad rocket is 110 kg heavier (%.1f)" % (rocket.mass - plain.dry_mass - rocket.fuel))
	var yard: Node = flight.cargo
	var bay: CargoBay = yard.bays()[0] if yard.bays().size() else null
	check(bay != null and bay.shown[0] != null and bay.shown[1] != null, "Both crates float in the pad bay")
	check(not bay.want_open, "Doors shut while everybody is inside")
	flight.boarding.disembark()
	await ticks(4)
	var player: CharacterBody3D = flight.boarding.player
	stand_at(player, bay, 0, 1.4, rocket.global_position.y + .05)
	await ticks(3)
	yard.request("doors", [bay.uid()])
	var opened := await until(func(): return bay.open >= 1.0, 90)
	check(opened, "Doors open for Chubz on the pad")
	# Unload the S crate and leave it on the pad for the floating origin check.
	yard.request("unload", [bay.uid(), 1])
	await ticks(35)
	var crate: CargoCrate = yard.carried_by(1)
	check(crate != null and crate.kind == "S" and crate.k == 1.0, "Pad: unload S into the hands")
	check(is_equal_approx(rocket.mass - (plain.dry_mass + rocket.fuel), 80.0), "Pad rocket loses 30 kg")
	if crate:
		var spot: Transform3D = Transform3D(Basis(), rocket.global_position + Vector3(4.0, 1.0, 3.0))
		yard.request("drop", [yard._pack(spot), Vector3.ZERO, false])
	await ticks(150)
	var agl: float = flight.ground.agl(crate.global_position) if crate else -99.0
	check(crate != null and crate.carrier == 0 and absf(agl - crate.half()) < .15, "Crate rests on the pad (agl %.2f)" % agl)
	pad_crate = crate
	pad_planet = flight.world.planet(crate.global_position)
	flight.boarding.enter_seat(flight.boarding.hatches()[0].uid, "pilot")
	await ticks(3)
	flight._ignite()
	for i in 240:
		await physics_frame
		if flight.ground.agl(rocket.position) > 30.0:
			break
	await ticks(20)
	check(flight.launched and not rocket.on_ground and not yard.allowed(bay), "In flight the bay is locked")
	check(bay.open == 0.0 and not bay.want_open, "Doors closed in flight")
	check(absf(rocket.mass - (rocket.stack.dry_mass + rocket.fuel)) < 2.0 and is_equal_approx(rocket.stack.dry_mass - plain.dry_mass, 80.0), "Loaded L still counts in flight (%.2f, %.2f)" % [rocket.mass - rocket.stack.dry_mass - rocket.fuel, rocket.stack.dry_mass - plain.dry_mass])
	# Relaunch from the pad: the hangar's crates again.
	flight.relaunch()
	await scene_changed
	await ticks(6)
	flight = current_scene
	check(Cargo.contents(row_of(flight.rocket.stack.entries, "cargo")) == ["L", "S"], "Relaunch keeps the hangar's crates")


var pad_crate: CargoCrate
var pad_planet: PackedFloat64Array


## v21 (owner): the crates of an active contract wait on the pad, only those the
## rocket does not carry; none without a contract or after it is done.
func supply_checks() -> void:
	var saved: Array = workshop.layout.duplicate(true)
	Contracts.reset()
	# The relaunched pad from pad_checks: L + S aboard, contract taken -> nothing.
	check(Contracts.accept(&"supply_kettle") == "", "Contract taken")
	await ticks(80)
	check(flight.cargo.crates.is_empty() and flight.cargo.supplied.is_empty(), "Supply: L + S already aboard, no crates on the pad (%d, supplied %s)" % [flight.cargo.crates.size(), flight.cargo.supplied])
	# Empty bay: L + S appear beside the rocket, once.
	var row := row_of(workshop.layout, "cargo")
	Cargo.set_slot(row, 0, "")
	Cargo.set_slot(row, 1, "")
	flight.relaunch()
	await scene_changed
	await ticks(80)
	flight = current_scene
	var yard: Node = flight.cargo
	var kinds := {}
	for id in yard.crates: kinds[yard.crates[id].kind] = int(kinds.get(yard.crates[id].kind, 0)) + 1
	check(kinds == {"L": 1, "S": 1}, "Supply: L + S wait on the pad (%s)" % str(kinds))
	var rocket: RocketBody = flight.rocket
	var up: Vector3 = flight.world.up(rocket.global_position)
	for id in yard.crates:
		var c: CargoCrate = yard.crates[id]
		var agl: float = flight.ground.agl(c.global_position)
		var off: float = (c.global_position - rocket.global_position).slide(up).length()
		check(absf(agl - c.half()) < .15 and c.linear_velocity.length() < .1 and off > 2.5 and off < 9.0,
			"Supply: %s rests on the pad beside the rocket (agl %.2f, %.1f m from the axis)" % [c.kind, agl, off])
	# Taken and loaded: no second set.
	flight.boarding.disembark()
	await ticks(4)
	var bay: CargoBay = yard.bays()[0]
	var player: CharacterBody3D = flight.boarding.player
	var large: CargoCrate = null
	for id in yard.crates:
		if yard.crates[id].kind == "L": large = yard.crates[id]
	player.global_position = large.global_position - up * large.half() + Vector3(0, 0, 1.0)
	await ticks(2)
	yard.request("take", [large.net_id])
	await ticks(2)
	stand_at(player, bay, 0, 1.4, rocket.global_position.y + .05)
	await ticks(3)
	yard.request("doors", [bay.uid()])
	await until(func(): return bay.open >= 1.0, 90)
	yard.request("load", [bay.uid(), 0])
	await ticks(80)
	var cells := Cargo.contents(row_of(rocket.stack.entries, "cargo"))
	check(cells[0] == "L" and yard.crates.size() == 1 and yard.supplied == {"L": 1, "S": 1}, "Supply: L loaded, S still waits, nothing new (%s, %d loose)" % [str(cells), yard.crates.size()])
	# Done or declined: no crates.
	Contracts.decline()
	Cargo.set_slot(row, 0, "")
	flight.relaunch()
	await scene_changed
	await ticks(80)
	flight = current_scene
	check(flight.cargo.crates.is_empty(), "Supply: no contract, no crates (%d)" % flight.cargo.crates.size())
	check(Contracts.accept(&"supply_kettle") == "", "Contract taken again")
	Contracts.complete(["Test"])
	await ticks(80)
	check(flight.cargo.crates.is_empty(), "Supply: completed contract, no crates (%d)" % flight.cargo.crates.size())
	Contracts.reset()
	workshop.layout = saved
	flight.relaunch()
	await scene_changed
	await ticks(6)
	flight = current_scene


# ---------------------------------------------------------------- planet


func find_hill() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4021
	var best := []
	var best_rough := INF
	for i in 2500:
		var a := rng.randf_range(8000, 15000) / R
		var az := rng.randf_range(0, TAU)
		var d := [sin(a) * cos(az), cos(a), sin(a) * sin(az)]
		var e: float = Terrain.main().elevation(d[0] * R, d[1] * R, d[2] * R)
		if e < 150 or e > 800:
			continue
		var rough := 0.0
		for k in 4:
			var q := Vector3(d[0], d[1], d[2]) + Vector3(cos(k * PI / 2), 0, sin(k * PI / 2)) * 4.0 / R
			q = q.normalized()
			rough = maxf(rough, absf(Terrain.main().elevation(q.x * R, q.y * R, q.z * R) - e))
		if rough < best_rough:
			best_rough = rough
			best = d
			if rough < .08: break
	return best


func planet_checks() -> void:
	var f: Node = flight
	var yard: Node = f.cargo
	var rocket: RocketBody = f.rocket
	# A crate on the pad before take-off: it must stay there while the origin moves.
	var spot_pad: Transform3D = Transform3D(Basis(), rocket.global_position + Vector3(-4.0, .6, 2.5))
	var pad_box: CargoCrate = yard.spawn("L", spot_pad)
	await ticks(120)
	var anchor: PackedFloat64Array = f.world.planet(pad_box.global_position)
	var spot := find_hill()
	check(not spot.is_empty(), "Found a hill to land on")
	if spot.is_empty(): return
	var e: float = Terrain.main().elevation(spot[0] * R, spot[1] * R, spot[2] * R)
	f._ignite()
	f.throttle_command = 0
	rocket.throttle = 0
	var r: float = R + e + 30
	var origin: Vector3i = f.world.origin
	var up := Vector3(spot[0], spot[1], spot[2]).normalized()
	rocket.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), Vector3(spot[0] * r - origin.x, spot[1] * r - R - origin.y, spot[2] * r - origin.z))
	rocket.linear_velocity = -up * 4.0
	rocket.angular_velocity = Vector3.ZERO
	rocket.incoming = rocket.linear_velocity
	rocket.residual = Vector3.ZERO
	rocket.reset_physics_interpolation()
	for i in 1500:
		await physics_frame
		if rocket.altitude() - f.ground.elevation_at(rocket.position) > .3 and not rocket.on_ground:
			rocket.linear_velocity = -rocket.up() * 4.0
			rocket.angular_velocity = Vector3.ZERO
		if f.finished and f.boarding.exit_state()[0] == "ok":
			break
	await ticks(10)
	print("  origin %s finished %s broken %s agl %.2f exit %s" % [f.world.origin, f.finished, rocket.broken, f.ground.agl(rocket.position), f.boarding.exit_state()])
	check(f.world.origin.length() > 5000 and f.finished and not rocket.broken, "Landed on the hill, origin rebased")
	var moved: PackedFloat64Array = f.world.planet(pad_box.global_position)
	var drift := Vector3(moved[0] - anchor[0], moved[1] - anchor[1], moved[2] - anchor[2]).length()
	var pad_agl: float = f.ground.agl(pad_box.global_position)
	check(drift < .3 and absf(pad_agl - pad_box.half()) < .2, "Crate left on the pad stays put across the origin shift (drift %.2f m, agl %.2f)" % [drift, pad_agl])
	var bay: CargoBay = yard.bays()[0]
	check(yard.allowed(bay), "Landed: the bay may open")
	f.boarding.disembark()
	await ticks(30)
	var player: CharacterBody3D = f.boarding.player
	check(f.boarding.remote and player != null, "Chubz outside on remote ground")
	# The beam reaches from the ground at the foot of the rocket.
	var foot := bay.mouth_global(0) + bay.forward().slide(rocket.up()).normalized() * 1.2
	foot -= rocket.up() * (f.ground.agl(foot))
	player.global_position = foot + rocket.up() * .05
	player.velocity = Vector3.ZERO
	await ticks(20)
	check(player.is_on_floor() or absf(f.ground.agl(player.global_position)) < .3, "Chubz stands below the bay")
	check(bay.open == 0.0, "v19: doors stay shut after landing until R")
	yard.request("doors", [bay.uid()])
	var opened := await until(func(): return bay.open >= 1.0, 120)
	check(opened, "Doors open on the planet")
	yard.request("unload", [bay.uid(), 0])
	await ticks(40)
	var crate: CargoCrate = yard.carried_by(1)
	check(crate != null and crate.kind == "L", "Unload L on the planet (reach %.2f)" % bay.reach(yard.torso(player)))
	if crate == null: return
	var at: Transform3D = yard.aim.free_spot(player, crate)
	yard.request("drop", [yard._pack(at), Vector3.ZERO, false])
	await ticks(200)
	var agl: float = f.ground.agl(crate.global_position)
	check(crate.carrier == 0 and absf(agl - crate.half()) < .2 and crate.linear_velocity.length() < .2, "Crate rests on the terrain (agl %.2f)" % agl)
	check(is_equal_approx(rocket.stack.dry_mass - RocketStack.from_rows(cargo_rocket(), workshop.CATALOG).dry_mass, 30.0), "Rocket mass: only the S crate left aboard")
	yard.request("take", [crate.net_id])
	await ticks(2)
	check(crate.carrier == 1, "Pick the crate up from the ground")
	yard.request("load", [bay.uid(), 1])
	await ticks(35)
	check(Cargo.contents(row_of(rocket.stack.entries, "cargo")) == ["L", "S"], "Load it back on the planet (%s)" % str(Cargo.contents(row_of(rocket.stack.entries, "cargo"))))
	# Crash: crates tumble out as debris.
	var debris: int = f.debris.size()
	rocket.impact_point = rocket.global_position
	f.crash_fx.shatter(rocket)
	check(f.debris.size() == debris + 4 + 2, "Crash spills both crates with the wreck (%d pieces)" % (f.debris.size() - debris))
