extends SceneTree
## v0.0.19 hangar QA: cargo must never get in the way of the assembly, the tall
## mobile stair, and crate bookkeeping (no duplicates, no lost crates).
## godot --headless --path . --fixed-fps 60 --script res://tools/check_hangar.gd

var failures := 0
var workshop: Node
var hall: Node
var yard: Node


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


func row_of(id: String) -> Dictionary:
	for row in workshop.layout:
		if row.id == id:
			return row
	return {}


## engine, tank, G-01, capsule on the axis; `cells` loaded into the bay.
func cargo_rocket(cells := ["", ""]) -> Array:
	var rows := []
	var y := 0.0
	for id in ["engine", "tank", "cargo", "capsule"]:
		var h: float = workshop.CATALOG[id].height
		var row: Dictionary = workshop.item(id, Vector3.UP * (y + h / 2))
		if id == "cargo" and cells != ["", ""]:
			row.cargo = cells.duplicate()
		rows.append(row)
		y += h
	return rows


func enter_hall(rows: Array) -> void:
	workshop.layout = rows
	workshop.stages = 1
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	hall = current_scene
	hall.tests = true
	yard = hall.cargo
	await ticks(30)


func free_part(id: String) -> RigidBody3D:
	for body in hall.free_parts.get_children():
		if body.get_meta("id") == id and body != hall.carried and not body.is_queued_for_deletion():
			return body
	return null


## Crates by kind: loose (and carried) in the scene, loaded in the layout.
func census() -> Dictionary:
	var out := {"S": 0, "L": 0, "loose": 0, "loaded": 0}
	for id in yard.crates:
		out[yard.crates[id].kind] += 1
		out.loose += 1
	for row in workshop.layout:
		for kind in Cargo.contents(row):
			if kind != "":
				out[kind] += 1
				out.loaded += 1
	return out


## Turn the Chubz (yaw) and its head (pitch) so the camera looks at `point`.
func aim(point: Vector3) -> void:
	var player: CharacterBody3D = hall.player
	for i in 3:
		var dir: Vector3 = point - player.camera.global_position
		player.rotation = Vector3(0, atan2(-dir.x, -dir.z), 0)
		player.look_x = clampf(asin(dir.normalized().y), -1.45, 1.45)
		player.head.rotation.x = player.look_x
		player.force_update_transform()
		player.head.force_update_transform()


## Stand on the floor in front of the bay, `distance` metres from the cell mouth.
func stand_at_bay(bay: CargoBay, distance: float) -> void:
	var out := bay.forward().slide(Vector3.UP).normalized()
	var feet := bay.mouth_global(0) + out * distance
	feet.y = .05
	hall.player.global_position = feet
	hall.player.velocity = Vector3.ZERO
	hall.player.rotation = Vector3(0, atan2(out.x, out.z), 0)


## A real LMB press through the viewport: the cargo yard sees it first (_input).
## Returns true when the yard used it. Otherwise HallSession._unhandled_input
## would run click(); headless has no captured mouse, so the check calls it.
func press_lmb() -> bool:
	var before: int = yard.actions.size()
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	root.push_input(event)
	var eaten: bool = yard.actions.size() > before
	if not eaten:
		hall.click()
	return eaten


func release_lmb() -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	root.push_input(event)
	hall.grip.end_carry()


func run() -> void:
	workshop = root.get_node("Workshop")
	await owner_complaint()
	await crate_in_the_way()
	await bookkeeping()
	await crate_under_rocket()
	await dismantle_tall()
	await stair_checks()
	print("Failures: ", failures)
	quit(1 if failures else 0)


# ---------------------------------------------------------------- the owner's report


## "We cannot place parts while crates sit in the bay: a crate is grabbed
## instead of the part." Loaded G-01 on the crane, empty hands next to it, aim
## at a part, LMB: the part comes, the crates stay, the part snaps beside the bay.
func owner_complaint() -> void:
	await enter_hall(cargo_rocket(["S", "L"]))
	var bays: Array = yard.bays()
	check(hall.hanging and bays.size() == 1, "Loaded G-01 hangs on the crane")
	if bays.is_empty():
		return
	var bay: CargoBay = bays[0]
	var loaded0: Array = Cargo.contents(row_of("cargo"))
	stand_at_bay(bay, 3.0)
	await ticks(4)
	check(bay.reach(yard.torso(hall.player)) < Cargo.REACH, "Chubz stands within beam reach of the bay (%.2f)" % bay.reach(yard.torso(hall.player)))
	var fin := free_part("fin")
	fin.global_position = hall.player.global_position + hall.player.global_basis.z * -2.4 + Vector3.UP * .4
	fin.linear_velocity = Vector3.ZERO
	await ticks(40)
	aim(fin.global_position)
	await ticks(2)
	yard.real_aim = true
	var eaten := press_lmb()
	check(not eaten and hall.carried == fin, "Empty hands at a loaded bay: LMB on a fin grips the fin (%s)" % (str(yard.actions) if eaten else str(hall.carried)))
	check(Cargo.contents(row_of("cargo")) == loaded0 and yard.carried_by(1) == null, "Crates stay in the bay (%s)" % str(Cargo.contents(row_of("cargo"))))
	if hall.carried != fin:
		yard.real_aim = false
		return
	# Hold the fin next to the bay's side rail: the ghost shows, release attaches it.
	var cap: Dictionary = hall.capsule()
	# Held on the player's side of the bay, about 1.8 m out from the hull (closer,
	# the fin's box would rub on the stack below).
	var centre: Vector3 = hall.rocket.to_global((row_of("cargo").pos - cap.pos) * hall.K)
	var toward: Vector3 = (hall.player.global_position - centre).slide(Vector3.UP).normalized()
	var goal: Vector3 = centre + toward * (workshop.CATALOG["cargo"].radius + .9) * hall.K
	var snapped := false
	var frames := 0
	for i in 240:
		frames = i
		aim(goal)
		hall.carry_distance = clampf(hall.player.camera.global_position.distance_to(goal), 1.15, hall.REACH + 3.0)
		await physics_frame
		var hit: Dictionary = hall.snap_hit
		if not hit.is_empty() and hit.has("offset") and absf(hit.pos.y - row_of("cargo").pos.y) < .8:
			snapped = true
			break
	check(snapped, "Fin held beside the loaded bay finds a rail socket (snap after %d ticks)" % frames)
	var count: int = workshop.layout.size()
	release_lmb()
	await ticks(3)
	var fin_row := row_of("fin")
	check(workshop.layout.size() == count + 1 and not fin_row.is_empty(), "Release attaches the fin next to the bay")
	var parent: int = hall.tree().get(fin_row.get("uid", -9), {}).get("parent", -9)
	var host: String = workshop.layout[hall.index_of(parent)].id if hall.index_of(parent) >= 0 else "?"
	var touches := host == "cargo"
	check(touches, "The fin sits on the G-01 rail (on %s, %+.2f m)" % [host, fin_row.get("pos", Vector3.ZERO).y - row_of("cargo").pos.y])
	check(Cargo.contents(row_of("cargo")) == loaded0, "Crates still loaded after the attach (%s)" % str(Cargo.contents(row_of("cargo"))))
	check(absf(hall.rocket.mass - _wet()) < .5, "Rocket mass keeps the crates (%.0f / %.0f kg)" % [hall.rocket.mass, _wet()])
	# Doors open (R), Chubz looks at a part right in front of a cell: the part wins.
	# (The attach rebuilt the hanging rocket: a new bay node.)
	bay = yard.bays()[0]
	yard.request("doors", [bay.uid()])
	await until(func(): return bay.open >= 1.0, 90)
	stand_at_bay(bay, 3.0)
	await ticks(2)
	var lamp := free_part("lamp")
	var cell: Vector3 = bay.mouth_global(0)
	var eye: Vector3 = hall.player.camera.global_position
	lamp.freeze = true
	lamp.global_position = eye.lerp(cell, .45)
	await ticks(2)
	aim(lamp.global_position)
	await ticks(2)
	var focus: Dictionary = yard.aim.find_focus(hall.player)
	check(focus.get("action", "") != "unload", "Open bay: a part in the line of sight is not a crate request (%s)" % focus.get("action", "none"))
	eaten = press_lmb()
	check(not eaten and hall.carried == lamp, "Open bay: LMB on the part grips the part")
	if hall.carried == lamp:
		lamp.global_position = Vector3(-8, 1, 12)
	release_lmb()
	if is_instance_valid(lamp):
		lamp.freeze = false
	await ticks(2)
	bay = yard.bays()[0]
	# Looking at the open bay itself still takes a crate out.
	aim(bay.slot_global(1))
	await ticks(2)
	focus = yard.aim.find_focus(hall.player)
	check(focus.get("action", "") == "unload", "Looking at the open bay still offers a crate (%s)" % focus.get("action", "none"))
	yard.real_aim = false


func _wet() -> float:
	var mass := 0.0
	for row in workshop.layout:
		var part: RocketPart = workshop.part(row)
		mass += part.dry_mass + part.propellant + Cargo.row_mass(row)
	return mass


## A loose crate behind a free part: aiming at the part must not pick the crate.
func crate_in_the_way() -> void:
	await enter_hall(cargo_rocket())
	var player: CharacterBody3D = hall.player
	player.global_position = Vector3(-6, .05, 12)
	player.velocity = Vector3.ZERO
	player.rotation = Vector3.ZERO
	await ticks(4)
	# v21: no crate stack in the hangar; the test brings its own crate.
	var crate: CargoCrate = yard.spawn("S", Transform3D(Basis(), Vector3(-6, 1, 4)))
	var tank := free_part("tank")
	var ahead := -player.global_basis.z
	crate.global_position = player.global_position + ahead * 4.0 + Vector3.UP * crate.half()
	crate.linear_velocity = Vector3.ZERO
	tank.global_position = player.global_position + ahead * 2.2 + Vector3.UP * (workshop.CATALOG["tank"].height * hall.K / 2 + .05)
	tank.linear_velocity = Vector3.ZERO
	await ticks(30)
	aim(tank.global_position + Vector3.UP * .3)
	await ticks(2)
	var focus: Dictionary = yard.aim.find_focus(player)
	check(focus.get("action", "") != "take", "A crate behind a tank is not offered while aiming at the tank (%s)" % focus.get("action", "none"))
	var eaten := press_lmb()
	check(not eaten and hall.carried == tank, "LMB grips the tank in front of the crate")
	release_lmb()
	await ticks(10)
	# Nothing in between: the crate itself is still offered.
	tank.global_position += Vector3(6, 0, 0)
	await ticks(10)
	aim(crate.global_position)
	await ticks(2)
	focus = yard.aim.find_focus(player)
	check(focus.get("action", "") == "take" and focus.get("crate") == crate, "With a clear view the crate is offered (%s)" % focus.get("action", "none"))


# ---------------------------------------------------------------- crate bookkeeping


## v21: no hangar stock any more (crates wait at the pad with a contract). The
## crates of the design stay in its bay, a loaded bay leaving the rocket drops
## them on the floor, nothing is added or removed behind the players' backs.
func bookkeeping() -> void:
	# Re-entering the hangar with a loaded bay (back from the pad): just those two.
	await enter_hall(cargo_rocket(["S", "L"]))
	var c := census()
	check(c.S == 1 and c.L == 1 and c.loaded == 2 and c.loose == 0, "v21: back in the hangar with a loaded bay: only its S + L, no stack (%s)" % str(c))
	await ticks(150)
	c = census()
	check(c.S == 1 and c.L == 1 and c.loose == 0, "v21: no restock (%s)" % str(c))
	# Dismantle all: the bay's crates drop out onto the floor.
	hall.console_panel.dismantle_all()
	await ticks(130)
	c = census()
	check(c.S == 1 and c.L == 1 and c.loaded == 0 and c.loose == 2, "Dismantle all: the bay's S + L land on the floor (%s)" % str(c))
	var resting := 0
	for id in yard.crates:
		var r: CargoCrate = yard.crates[id]
		if absf(r.global_position.y - r.half()) < .15 and r.linear_velocity.length() < .2:
			resting += 1
	check(resting == 2, "Both spilled crates rest on the floor (%d)" % resting)
	var path := "user://hangar_check.json"
	workshop.layout = cargo_rocket(["L", "L"])
	hall.save_design(path)
	workshop.layout = []
	hall.rebuild(true)
	await ticks(4)
	hall.load_design(path)
	await ticks(150)
	c = census()
	check(c.loaded == 2 and c.loose == 2 and c.S == 1 and c.L == 3, "Loading a design with crates: its 2 L, the 2 loose stay, no duplicates (%s)" % str(c))
	var carried_ok := true
	for id in yard.crates:
		carried_ok = carried_ok and is_instance_valid(yard.crates[id]) and yard.crates[id].is_inside_tree()
	check(carried_ok, "Every crate in the list is in the scene")
	# Detach the loaded bay (bottom leaf): its crates come back on the stack.
	workshop.layout = []
	var y := 0.0
	for id in ["cargo", "capsule"]:
		var h: float = workshop.CATALOG[id].height
		var row: Dictionary = workshop.item(id, Vector3.UP * (y + h / 2))
		if id == "cargo":
			row.cargo = ["S", "S"]
		workshop.layout.append(row)
		y += h
	hall.rebuild(true)
	await ticks(150)
	c = census()
	check(c.loaded == 2 and c.loose == 2 and c.S == 3 and c.L == 1, "Swap in a design with 2 S loaded: its 2 S, the 2 loose stay (%s)" % str(c))
	check(hall.detach(row_of("cargo").uid), "A loaded G-01 detaches")
	await ticks(150)
	c = census()
	check(c.S == 3 and c.L == 1 and c.loaded == 0 and c.loose == 4, "Detached bay: its crates drop onto the floor (%s)" % str(c))
	var empty_bay := true
	for body in hall.free_parts.get_children():
		if body.get_meta("id") == "cargo" and body.has_meta("cargo"):
			empty_bay = false
	check(empty_bay, "The detached bay lies empty on the floor")
	# A crate thrown on the stair deck rides it, one under the rocket gets rescued.
	await _crate_on_stair()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _crate_on_stair() -> void:
	var g = hall.gantry
	g.set_height(6.0)
	await ticks(5)
	var crate: CargoCrate = null
	for id in yard.crates:
		if yard.crates[id].carrier == 0:
			crate = yard.crates[id]
	crate.global_position = g.to_global(Vector3((g.DECK_START + g.DECK_END) / 2, g.height + crate.half() + .3, 0))
	crate.linear_velocity = Vector3.ZERO
	await ticks(90)
	var on_deck: bool = g.over_deck(crate.global_position) and crate.global_position.y > g.height
	check(on_deck, "A crate rests on the stair deck (y %.2f, deck %.1f)" % [crate.global_position.y, g.height])
	hall.gantry_input = 1.0
	await ticks(60)
	hall.gantry_input = 0.0
	await ticks(30)
	check(crate.global_position.y > g.height and crate.global_position.y < g.height + crate.half() * 2 + .3, "It rides up with the deck (y %.2f, deck %.1f)" % [crate.global_position.y, g.height])
	hall.gantry_input = -1.0
	await ticks(400)
	hall.gantry_input = 0.0
	await ticks(90)
	check(crate.global_position.y > 0 and crate.global_position.y < g.height + crate.half() * 2 + .3, "and back down (y %.2f, deck %.1f)" % [crate.global_position.y, g.height])


# ---------------------------------------------------------------- crane and crates


## A crate left under the rocket: lowering the crane stops on it instead of
## pressing it into the floor; once it is gone the crane goes down again.
func crate_under_rocket() -> void:
	await enter_hall(cargo_rocket(["L", "L"]))
	hall.refresh()
	check(not hall.launch.disabled and hall.info.text.contains("%.0f kg" % _wet()), "Launch ready with a loaded bay, console mass counts the crates (%s)" % hall.info.text.get_slice("\n", 1))
	var crate: CargoCrate = yard.spawn("L", Transform3D(Basis(), Vector3(8, 1, 8)))   # v21: no stack, bring one
	crate.global_position = Vector3(hall.rocket.global_position.x, crate.half() + .05, hall.rocket.global_position.z)
	crate.linear_velocity = Vector3.ZERO
	await ticks(20)
	var floor_hook: float = maxf(hall.crane.needed_hook() - 1.14, hall.SLING - hall.rig.lowest_y() + .06)
	hall.crane_input = -1.0
	await ticks(240)
	hall.crane_input = 0.0
	await ticks(30)
	check(hall.hook_y > floor_hook + .5, "Crane stops on the crate (hook %.2f, floor limit %.2f)" % [hall.hook_y, floor_hook])
	check(crate.global_position.y > crate.half() - .08, "The crate is not pressed into the floor (y %.2f, half %.2f)" % [crate.global_position.y, crate.half()])
	check(hall.notice.text.contains("sits on something"), "The player is told why (%s)" % hall.notice.text)
	crate.global_position += Vector3(8, 0, 6)
	await ticks(10)
	hall.crane_input = -1.0
	await ticks(240)
	hall.crane_input = 0.0
	check(absf(hall.hook_y - floor_hook) < .05, "Crate gone: the crane goes down to its floor limit (%.2f)" % hall.hook_y)


## Dismantle all on the 37 m Orbiter: every part lands on the floor in reach
## (they used to stand as an axis-locked tower as tall as the rocket).
func dismantle_tall() -> void:
	await enter_hall([])
	workshop.decode(FileAccess.get_file_as_string("res://data/orbiter.json"))
	hall.rebuild(true)
	await ticks(60)
	var count: int = workshop.layout.size()
	var before: int = hall.free_count()
	hall.console_panel.dismantle_all()
	await ticks(240)
	var high := []
	var apart := true
	var mine: Array = hall.free_parts.get_children().slice(before)
	for body in mine:
		var part: RocketPart = workshop.CATALOG[body.get_meta("id")]
		if body.global_position.y > part.height * hall.K / 2 + .4:
			high.append("%s %.1f" % [body.get_meta("id"), body.global_position.y])
	check(mine.size() == count and high.is_empty(), "Dismantled Orbiter: all %d parts on the floor (%s)" % [mine.size(), ", ".join(high)])
	var reach := true
	for body in mine:
		reach = reach and absf(body.global_position.x) < hall.INNER and absf(body.global_position.z) < hall.INNER
	check(reach, "and inside the hall")


# ---------------------------------------------------------------- the tall stair


func stair_checks() -> void:
	await enter_hall(cargo_rocket())
	var g = hall.gantry
	var player: CharacterBody3D = hall.player
	check(g.MAX_H >= 17.0, "Stair deck goes up to %.0f m" % g.MAX_H)
	g.set_height(g.MIN_H)
	check(absf(g.foot_x - g.FOOT) < .001, "Low stair keeps its foot at the chassis")
	g.set_height(11.0)
	check(absf(g.foot_x - g.FOOT) < .001 and g.slope_deg() < 46.0, "At the old 11 m the stair is unchanged (%.1f deg)" % g.slope_deg())
	var steepest := 0.0
	var h: float = g.MIN_H
	while h <= g.MAX_H + .01:
		g.set_height(h)
		steepest = maxf(steepest, g.slope_deg())
		h += .5
	check(steepest < 46.0, "Never steeper than 46 deg (Chubz walks up to 52; %.1f)" % steepest)
	# Raise to the top with Q/E from the deck; the long flight slides out.
	g.set_height(4.0)
	await ticks(5)
	player.global_position = g.to_global(Vector3((g.DECK_START + g.DECK_END) / 2, g.height + .2, 0))
	player.velocity = Vector3.ZERO
	await ticks(20)
	check(hall.on_gantry(), "Chubz on the deck")
	hall.gantry_input = 1.0
	await until(func(): return g.height >= g.MAX_H, 900)
	hall.gantry_input = 0.0
	await ticks(30)
	check(is_equal_approx(g.height, g.MAX_H), "E raises the deck to the new maximum (%.2f m)" % g.height)
	check(player.global_position.y > g.MAX_H - .3 and hall.on_gantry(), "Chubz rode up and stands on the deck (y %.1f)" % player.global_position.y)
	check(g.foot_x < g.FOOT - 3.0 and absf(g.global_position.y) < .3, "The lower flight slid out (foot %.1f m) and the stair stays on its wheels" % g.foot_x)
	var steps: int = g.steps.multimesh.visible_instance_count
	check(steps <= g.steps.multimesh.instance_count and steps >= 30, "Every step is drawn (%d of %d)" % [steps, g.steps.multimesh.instance_count])
	# Walk up from the floor on foot.
	var foot: Vector3 = g.to_global(Vector3(g.foot_x - 1.2, 0, 0))
	player.global_position = foot + Vector3(0, .1, 0)
	player.velocity = Vector3.ZERO
	var deck_end: Vector3 = g.to_global(Vector3(g.DECK_END, 0, 0))
	player.look_at_from_position(player.global_position, Vector3(deck_end.x, player.global_position.y, deck_end.z))
	await ticks(5)
	check(not hall.on_gantry() and player.global_position.y < .5, "Chubz starts on the floor at the foot")
	player.forced_move = Vector2(0, -1)
	var top := await until(func(): return g.over_deck(player.global_position + Vector3(0, .1, 0)) and player.global_position.y > g.height - .3, 900)
	player.forced_move = Vector2.ZERO
	await ticks(40)
	check(top, "Chubz walks up the %.0f m stair on foot" % g.height)
	check(player.is_on_floor() and player.global_position.y > g.height - .3 and g.over_deck(player.global_position + Vector3(0, .1, 0)), "and stands on the deck (y %.2f)" % player.global_position.y)
	# Under the slid-out flight Chubz is not on the stair: Q / E do nothing there.
	player.global_position = g.to_global(Vector3(g.FOOT - 3.0, 0, 0)) + Vector3(0, .05, 0)
	player.velocity = Vector3.ZERO
	await ticks(10)
	check(player.global_position.y < .3 and not hall.on_gantry(), "Standing under the slid-out stair is not standing on it")
	# Towing the long stair still works, with the foot slid out.
	player.global_position = g.to_global(Vector3(g.FOOT - 2.5, 0, 0)) + Vector3(0, .1, 0)
	player.velocity = Vector3.ZERO
	player.look_at_from_position(player.global_position, Vector3(deck_end.x, player.global_position.y, deck_end.z))
	await ticks(5)
	var g0: Vector3 = g.global_position
	hall.begin_tow()
	player.forced_move = Vector2(0, 1)
	await ticks(90)
	player.forced_move = Vector2.ZERO
	hall.end_tow()
	await ticks(30)
	check(hall.towing == false and g.global_position.distance_to(g0) > 2.0 and absf(g.global_position.y) < .3, "The 18 m stair still rolls when pulled (%.1f m)" % g.global_position.distance_to(g0))
	# Down again: the foot returns under the chassis.
	player.global_position = g.to_global(Vector3((g.DECK_START + g.DECK_END) / 2, g.height + .2, 0))
	player.velocity = Vector3.ZERO
	await ticks(10)
	hall.gantry_input = -1.0
	await until(func(): return g.height <= g.MIN_H, 900)
	hall.gantry_input = 0.0
	await ticks(30)
	check(absf(g.foot_x - g.FOOT) < .001 and player.global_position.y < g.MIN_H + 1.0, "Lowered: foot back at the chassis, Chubz rode down (y %.1f)" % player.global_position.y)
