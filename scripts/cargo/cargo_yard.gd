extends Node3D
## v18 cargo: crates and G-01 bays in one scene (hall, or pad and planet).
##
## Carrying: aim at a loose crate and press LMB (or E) to pick it up, LMB again
## to put it down, RMB to throw it. An L crate slows the walk.
## v19: bay doors open and close only with a tap of R in front of the bay (a
## long hold of R stays the parachute repack). At an open bay LMB / E hands the
## carried crate to the tractor beam; with empty hands, LOOK at the open bay
## and press LMB / E to take a crate out. Nothing else near a bay eats LMB, so
## parts can be gripped next to a loaded bay.
##
## Authority: Solo and the online host decide everything here (do_*). Online
## clients ask through scripts/cargo/cargo_net.gd and show the host's state.
## Crates in a bay are the bay row's (Cargo.contents) and count as rocket mass.
## v21: no crate stack in the hangar any more. The crates a contract needs wait
## on the launch pad next to the rocket (pad_supply), only while a contract is
## active and only those the rocket does not carry already.

const Crate := preload("res://scripts/cargo/cargo_crate.gd")
## Hangar cargo corner (right of the spawn, behind the assembly console).
const SIGN_AT := Vector3(23.5, 0, 17.5)
const BAY_PALLETS := [Vector3(21.6, 0, 24.0), Vector3(25.8, 0, 24.0)]
const THROW := 5.5                    # m/s at Chubz scale 1 (the planet Chubz is .5)

var hall: HallSession = null
var flight: FlightSession = null
var k: float = 1.0                    # hall K = 2, pad and planet 1
var crates: Dictionary = {}           # id -> CargoCrate
var next_id: int = 1
var net: Node = null                  # cargo_net.gd when online
var focus: Dictionary = {}            # local player's possible action: {action, crate, bay, slot}
var prompt: Label
var notice_text: String = ""
var notice_time: float = 0.0
var supply_timer: float = 0.0
## v21: crates pad_supply() put on this pad, by kind (tests).
var supplied: Dictionary = {}
var pending_arrivals: Dictionary = {} # crate id -> slot position (global) of a beam hand-over
## v19: bays whose doors were opened with R (host / Solo decide, clients mirror).
var door_open: Dictionary = {}        # bay uid -> true
var door_target: CargoBay = null      # local: the bay an R tap would toggle
var r_down: float = -1.0              # local: msec R went down near a bay
const TAP := 350                      # R shorter than this toggles the doors
## Test hooks: forced_focus replaces the aim-based focus; actions counts what ran.
var actions: Array = []
## Test hook: hall tests normally skip the look-at-the-bay test; true keeps it.
var real_aim: bool = false


func _ready() -> void:
	name = "CargoYard"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	k = hall.K if hall else 1.0
	_build_prompt()
	if hall:
		_build_corner()
	if Session.online():
		net = preload("res://scripts/cargo/cargo_net.gd").new()
		net.yard = self
		get_parent().add_child.call_deferred(net)


func authority() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- scene access


## The local Chubz, or null (seated in flight).
func local_player() -> CharacterBody3D:
	if hall:
		return hall.player
	if flight and not flight.boarding.eva.active and flight.boarding.outside and is_instance_valid(flight.boarding.player):
		return flight.boarding.player
	return null


## The Chubz of `peer` as shown on this machine, or null.
func body_of(peer: int) -> Node3D:
	if peer == Session.me():
		return local_player()
	if hall:
		return hall.net.avatars.get(peer) if hall.net else null
	if flight and flight.net and flight.net.avatars:
		var list: Dictionary = flight.net.avatars.avatars
		if list.has(peer) and list[peer].outside and list[peer].frame.visible:
			return list[peer].body
	return null


## Every Chubz standing in this scene: [[peer, body], ...].
func everyone() -> Array:
	var list := []
	var mine := local_player()
	if mine:
		list.append([Session.me(), mine])
	if hall and hall.net:
		for peer in hall.net.avatars:
			list.append([peer, hall.net.avatars[peer]])
	elif flight and flight.net and flight.net.avatars:
		for peer in flight.net.avatars.avatars:
			var body := body_of(peer)
			if body:
				list.append([peer, body])
	return list


func torso(body: Node3D) -> Vector3:
	return body.global_position + body.global_basis.y * .86


func bays() -> Array:
	var list := []
	for bay in get_tree().get_nodes_in_group("cargo_bay"):
		if bay.is_inside_tree() and bay.is_visible_in_tree() and get_parent().is_ancestor_of(bay):
			list.append(bay)
	return list


func bay_by_uid(uid: int) -> CargoBay:
	for bay in bays():
		if bay.uid() == uid:
			return bay
	return null


## The rigid body a bay belongs to (hall rocket or a RocketBody).
func vehicle_of(bay: Node) -> Node:
	var node := bay.get_parent()
	while node and not node is RigidBody3D:
		node = node.get_parent()
	return node


## Doors may open: always in the hangar; before launch or landed and quiet in flight.
func allowed(bay: CargoBay) -> bool:
	if hall:
		return hall.hanging
	var body := vehicle_of(bay) as RocketBody
	if not body or body.broken:
		return false
	if not flight.launched:
		return true
	return body.on_ground and body.delivered_thrust <= 0.0


func carried_by(peer: int) -> CargoCrate:
	for id in crates:
		if crates[id].carrier == peer:
			return crates[id]
	return null


# ---------------------------------------------------------------- crates


func spawn(kind: String, at: Transform3D, id := -1) -> CargoCrate:
	var crate := Crate.new()
	crate.kind = kind
	crate.k = k
	if id < 0:
		id = next_id
	next_id = maxi(next_id, id + 1)
	crate.net_id = id
	crate.mirror = Session.is_client()
	if hall:
		crate.layer = hall.FREE_LAYER | Cargo.CRATE_LAYER
		crate.mask = hall.FLOOR_LAYER | hall.ATTACHED_LAYER | hall.FREE_LAYER | hall.RAIL_LAYER | hall.GANTRY_LAYER | 8 | Cargo.CRATE_LAYER
		crate.home = at.origin
	else:
		crate.world = flight.world
		crate.layer = 4 | Cargo.CRATE_LAYER
		crate.mask = 1 | 8 | 16 | Cargo.CRATE_LAYER
	crates[id] = crate
	get_parent().add_child(crate)
	crate.global_transform = at
	crate.reset_physics_interpolation()
	return crate


func remove(crate: CargoCrate) -> void:
	crates.erase(crate.net_id)
	if crate.is_inside_tree():
		crate.get_parent().remove_child(crate)
	crate.queue_free()


## Where `body` holds a crate: in front of the chest, the top just below the eyes.
func hold_transform(body: Node3D, crate: CargoCrate) -> Transform3D:
	var s := body.global_basis.get_scale().x
	var basis := body.global_basis.orthonormalized()
	var half := crate.half()
	var height := maxf(1.39 * s - half, half + .06 * s)
	return Transform3D(basis, body.global_position + basis.y * height - basis.z * (.5 * s + half))


func _hands(body: Node3D, at: Transform3D, crate: CargoCrate) -> Array:
	var half := crate.half() * .98
	return [at.origin - at.basis.x * half, at.origin + at.basis.x * half]


# ---------------------------------------------------------------- frame


func _physics_process(delta: float) -> void:
	notice_time = maxf(0.0, notice_time - delta)
	var carriers := {}
	for id in crates.keys():
		var crate: CargoCrate = crates[id]
		if not is_instance_valid(crate):
			crates.erase(id)
			continue
		if crate.carrier == 0:
			if crate.mirror:
				_follow_goal(crate, delta)
			elif hall:
				_rescue_hall(crate)
			else:
				_rescue_planet(crate)
			continue
		var body := body_of(crate.carrier)
		if not body:
			# The carrier left, or (in flight) took a seat: the host / Solo drops it
			# where it is. v19 coop fix: a seated carrier used to keep the crate
			# frozen in the air at the hatch, and it jumped back into the hands
			# anywhere on the planet after the next exit.
			if authority() and (flight != null or (not Session.players.has(crate.carrier) and crate.carrier != Session.me())):
				crate.release(crate.global_transform)
			continue
		carriers[body] = crate
		var at := hold_transform(body, crate)
		if crate.arrive > 0.0:
			crate.arrive = maxf(0.0, crate.arrive - delta)
			var w := smoothstep(0.0, 1.0, 1.0 - crate.arrive / CargoBay.TRANSFER)
			at.origin = crate.arrive_from.lerp(at.origin, w)
		crate.global_transform = at
	for pair in everyone():
		var body: Node3D = pair[1]
		var crate: CargoCrate = carriers.get(body)
		body.set("carry_slow", Cargo.SLOW[crate.kind] if crate else 1.0)
		body.set("cargo_hands", _hands(body, crate.global_transform, crate) if crate else [])
	_doors()
	if flight and authority():
		supply_timer -= delta
		if supply_timer <= 0.0:
			supply_timer = 1.0
			pad_supply()


func _follow_goal(crate: CargoCrate, delta: float) -> void:
	if not crate.has_goal:
		return
	if not crate.goal_pose.is_empty():
		crate.goal = _unpack(crate.goal_pose)   # v19: after a floating origin shift too
	var at := crate.global_transform
	if at.origin.distance_to(crate.goal.origin) > 4.0 * k:
		crate.global_transform = crate.goal
		return
	var w := 1.0 - exp(-14.0 * delta)
	crate.global_transform = Transform3D(Basis(at.basis.get_rotation_quaternion().slerp(crate.goal.basis.get_rotation_quaternion(), w)),
		at.origin.lerp(crate.goal.origin, w))


func _rescue_hall(crate: CargoCrate) -> void:
	var p := crate.global_position
	if p.y < -2.0 or absf(p.x) > 40.0 or absf(p.z) > 40.0:
		crate.global_position = crate.home + Vector3.UP * (crate.half() + 1.0)
		crate.linear_velocity = Vector3.ZERO
		crate.angular_velocity = Vector3.ZERO


func _rescue_planet(crate: CargoCrate) -> void:
	var p := crate.global_position
	var below := flight.ground.agl(p)
	if below < -crate.half() - .5:
		# Fell through a patch seam: back on the surface where it was.
		var up := flight.world.up(p)
		crate.global_position = p + up * (crate.half() + .05 - below)
		crate.linear_velocity = Vector3.ZERO
		crate.angular_velocity = Vector3.ZERO


## Doors of every bay: open after an R tap, shut again whenever the rocket may
## not open them (launch, flight, a broken body) and stay shut until the next R.
func _doors() -> void:
	for bay: CargoBay in bays():
		var may := allowed(bay)
		if not may and authority():
			door_open.erase(bay.uid())
		bay.want_open = may and door_open.has(bay.uid())


## v21 (owner): the crates of the active contract wait on the launch pad, beside
## the rocket, instead of a 2 S + 2 L stack in the hangar. Host / Solo only;
## guests see them through CargoNet like any crate. Before launch only, and only
## what is missing: crates of that kind already in a bay of the rocket (the
## player already loaded them) or anywhere in this scene count. A finished or
## declined contract brings none. Returns the kinds spawned (tests).
func pad_supply() -> Array:
	var made := []
	if not flight or not authority() or flight.launched or flight.rocket.broken or not Contracts.active():
		return made
	var need: Dictionary = Contracts.current().get("need", {})
	if need.is_empty():
		return made
	var have := {}
	for id in crates:
		have[crates[id].kind] = int(have.get(crates[id].kind, 0)) + 1
	for body in [flight.rocket] + flight.detached:
		if is_instance_valid(body) and body.stack:
			for row in body.stack.entries:
				for kind in Cargo.contents(row):
					if kind != "":
						have[kind] = int(have.get(kind, 0)) + 1
	var kinds := need.keys()
	kinds.sort()
	var n := 0
	for kind in kinds:
		for i in int(need[kind]) - int(have.get(kind, 0)):
			spawn(kind, pad_spot(n, kind))
			supplied[kind] = int(supplied.get(kind, 0)) + 1
			made.append(kind)
			n += 1
	return made


## v21: a loaded G-01 leaving the hangar rocket (detach, Dismantle all) drops
## its crates on the floor beside `at` (there is no stock to bring them back).
func spill(row: Dictionary, at: Vector3) -> void:
	if not hall or not authority():
		return
	var n := 0
	for kind in Cargo.contents(row):
		if kind == "":
			continue
		var half: float = Cargo.SIZE[kind] * k * .5
		var spot := Vector3(at.x + (float(n) - .5) * 1.7, half + .05, at.z + 2.2)
		spot.x = clampf(spot.x, -hall.INNER + 1.0, hall.INNER - 1.0)
		spot.z = clampf(spot.z, -hall.INNER + 1.0, hall.INNER - 1.0)
		spawn(kind, Transform3D(Basis(), spot))
		n += 1


## Where the n-th supplied crate waits: on the ground east of the rocket, clear
## of the hull and of the crew lift (built on the least obstructed side, +Z for
## a round stack), side by side.
func pad_spot(n: int, kind: String) -> Transform3D:
	var rocket: RocketBody = flight.rocket
	var radius := 0.0
	for part in rocket.stack.parts:
		radius = maxf(radius, part.radius)
	var base: Vector3 = rocket.global_position
	var up: Vector3 = flight.world.up(base)
	var east: Vector3 = Vector3.RIGHT.slide(up).normalized()
	var north: Vector3 = up.cross(east).normalized()
	var spot: Vector3 = base + east * (radius + 3.0 + 1.2 * float(n / 2)) + north * (float(n % 2) - .5) * 1.6
	spot -= up * flight.ground.agl(spot)
	var half: float = Cargo.SIZE[kind] * k * .5
	return Transform3D(Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, .15 * float(n)), spot + up * (half + .03))


# ---------------------------------------------------------------- hangar corner


func _build_corner() -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#a77b4c")
	wood.roughness = .85
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color("#2c3c46")
	frame.metallic = .5
	frame.roughness = .45
	var stripe := StandardMaterial3D.new()
	stripe.albedo_color = Color("#42d3c4")
	stripe.emission_enabled = true
	stripe.emission = Color("#0d3b36")
	var support := StaticBody3D.new()
	support.name = "CargoCorner"
	support.collision_layer = hall.FLOOR_LAYER
	add_child(support)
	var pads := []
	for spot in BAY_PALLETS:
		pads.append([spot, Vector3(3.5, .295, 3.5)])
	for pad in pads:
		var at: Vector3 = pad[0]
		var size: Vector3 = pad[1]
		hall.solid(support, at + Vector3.UP * .1475, size)
		for n in 5:
			SetDressing.box(self, Vector3(size.x, .05, size.z / 5 - .12), at + Vector3(0, .27, -size.z / 2 + size.z / 10 + n * size.z / 5), wood.albedo_color)
		for n in 3:
			SetDressing.box(self, Vector3(.18, .22, size.z), at + Vector3(-size.x / 2 + .2 + n * (size.x - .4) / 2, .12, 0), frame.albedo_color)
	# Floor marking around the corner.
	SetDressing.box(self, Vector3(9.6, .012, .14), Vector3(23.7, .012, 14.9), stripe.albedo_color)
	SetDressing.box(self, Vector3(9.6, .012, .14), Vector3(23.7, .012, 26.6), stripe.albedo_color)
	var sign := Label3D.new()
	sign.text = "CARGO   /   S 30 kg   L 80 kg\nCrates wait at the pad with a contract"
	sign.font_size = 96
	sign.pixel_size = .005
	sign.outline_size = 14
	sign.visibility_range_end = 22
	sign.position = SIGN_AT + Vector3(0, 3.4, 0)
	sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(sign)
	var bay_sign := Label3D.new()
	bay_sign.text = Workshop.CATALOG[Cargo.BAY_ID].title
	bay_sign.font_size = 96
	bay_sign.pixel_size = .005
	bay_sign.outline_size = 14
	bay_sign.visibility_range_end = 22
	bay_sign.position = (BAY_PALLETS[0] + BAY_PALLETS[1]) * .5 + Vector3(0, Workshop.CATALOG[Cargo.BAY_ID].height * k + 1.8, 0)
	bay_sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(bay_sign)
	if authority():
		for spot in BAY_PALLETS:
			hall.spawn_part(Cargo.BAY_ID, spot + Vector3.UP * .3)


# ---------------------------------------------------------------- local player


func _process(delta: float) -> void:
	var player := local_player()
	focus = {}
	var text := ""
	door_target = null
	if player and _free_hands_ok():
		focus = _find_focus(player)
		text = _describe(focus)
	if player and _doors_ok():
		door_target = _door_bay(torso(player))
		if door_target:
			var title: String = Workshop.CATALOG[Cargo.BAY_ID].title
			var line := ""
			if not allowed(door_target):
				line = "%s doors stay shut in flight" % title
			else:
				line = "R   %s %s doors" % ["close" if door_open.has(door_target.uid()) else "open", title]
			if not text.contains(line):
				text = line if text == "" else text + "\n" + line
	if notice_time > 0.0 and notice_text != "":
		text = notice_text if text == "" else notice_text + "\n" + text
	prompt.text = text
	prompt.visible = text != ""


func _free_hands_ok() -> bool:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not hall_tests():
		return false
	if hall:
		return not hall.console_open and hall.carried == null and not hall.towing
	return not flight.mission.open and not flight.chart.visible


## R is free for the doors: not on a console or map, not holding a part.
func _doors_ok() -> bool:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not hall_tests():
		return false
	if hall:
		return not hall.console_open and hall.carried == null and not hall.towing
	return flight.boarding.outside and not flight.boarding.eva.active and not flight.mission.open and not flight.chart.visible


func hall_tests() -> bool:
	return hall != null and hall.tests


func _find_focus(player: CharacterBody3D) -> Dictionary:
	var me := Session.me()
	var held := carried_by(me)
	var chest := torso(player)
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
	if not hall:
		return false
	var hit: Dictionary = player.ray(hall.FREE_LAYER | hall.GANTRY_LAYER, hall.REACH + 2.0)
	if hit.is_empty() or not (hit.collider == hall.gantry or hit.collider.get_parent() == hall.free_parts):
		return false
	var eye: Vector3 = player.camera.global_position
	var gap := INF
	for i in Cargo.SLOTS:
		gap = minf(gap, eye.distance_to(bay.mouth_global(i)))
	return eye.distance_to(hit.position) < gap


## v19: the camera points at the bay's open front (within ~22 degrees of a cell).
func _looking_at(player: CharacterBody3D, bay: CargoBay) -> bool:
	if hall_tests() and not real_aim:
		return true
	var eye: Camera3D = player.camera
	var ahead := -eye.global_basis.z
	for i in Cargo.SLOTS:
		var to := bay.slot_global(i) - eye.global_position
		if to.length() > .001 and ahead.dot(to.normalized()) > .925:
			return true
	return false


## v19: nearest bay in reach whose front faces this Chubz, open or shut.
func _door_bay(chest: Vector3) -> CargoBay:
	var best: CargoBay = null
	var gap := Cargo.REACH
	for bay: CargoBay in bays():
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
	for bay: CargoBay in bays():
		var distance := bay.reach(chest)
		if distance >= gap:
			continue
		# In front of the doors (a little to the side is fine).
		var local: Vector3 = bay.to_local(chest)
		if local.z < -.15:
			continue
		var ready := allowed(bay) and bay.open > .55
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
	var reach := Cargo.PICK_REACH * k
	var mask := Cargo.CRATE_LAYER | 1
	if hall:
		# v19: free parts block the view too, so a crate behind a part is not grabbed.
		mask |= hall.ATTACHED_LAYER | hall.GANTRY_LAYER | hall.FREE_LAYER
	var hit: Dictionary = player.ray(mask, reach)
	if hit.is_empty() or not hit.collider is CargoCrate:
		return null
	var crate: CargoCrate = hit.collider
	return crate if crate.carrier == 0 else null


func _describe(f: Dictionary) -> String:
	if f.is_empty():
		return ""
	var bay_title: String = Workshop.CATALOG[Cargo.BAY_ID].title
	match f.action:
		"take":
			var c: CargoCrate = f.crate
			return "%s   %d kg      LMB / E   pick up" % [Cargo.TITLE[c.kind], Cargo.MASS[c.kind]]
		"load":
			return "LMB / E   load into %s      RMB   throw" % bay_title
		"unload":
			return "LMB / E   take a crate from %s" % bay_title
		"drop":
			var c: CargoCrate = f.crate
			var line := "%s   %d kg      LMB   put down      RMB   throw" % [Cargo.TITLE[c.kind], Cargo.MASS[c.kind]]
			if f.has("bay"):
				var bay: CargoBay = f.bay
				if not allowed(bay):
					line = "%s doors stay shut in flight\n" % bay_title + line
				elif bay.free_slot(Vector3.ZERO) < 0 and not bay.busy(0) and not bay.busy(1):
					line = "%s is full\n" % bay_title + line
			return line
	return ""


func _input(event: InputEvent) -> void:
	if event is InputEventKey and not event.echo and (event.physical_keycode == KEY_R or event.keycode == KEY_R):
		if event.pressed:
			r_down = Time.get_ticks_msec() if door_target else -1.0
		elif r_down >= 0.0:
			var tap := Time.get_ticks_msec() - r_down < TAP
			r_down = -1.0
			if tap and is_instance_valid(door_target):
				request("doors", [door_target.uid()])
		return
	if focus.is_empty():
		return
	if focus.has("bay") and not is_instance_valid(focus.bay):
		# v19: the rocket was rebuilt after the last _process (attach / detach):
		# the focused bay node is gone. Using it would crash.
		focus = {}
		return
	var button: bool = event is InputEventMouseButton and event.pressed
	var key: bool = event is InputEventKey and event.pressed and not event.echo and (
		event.physical_keycode == KEY_E or event.keycode == KEY_E)
	if button and event.button_index == MOUSE_BUTTON_LEFT:
		act(false)
		get_viewport().set_input_as_handled()
	elif button and event.button_index == MOUSE_BUTTON_RIGHT and focus.action in ["drop", "load"]:
		act(true)
		get_viewport().set_input_as_handled()
	elif key and focus.action in ["take", "load", "unload"]:
		act(false)
		get_viewport().set_input_as_handled()


## Runs the focused action (LMB / E), or throws the carried crate (RMB).
func act(throw: bool) -> void:
	var f := focus
	if f.is_empty() or (f.has("bay") and not is_instance_valid(f.bay)):
		return
	var me := Session.me()
	if throw:
		_drop_local(true)
		return
	match f.action:
		"take":
			request("take", [f.crate.net_id])
		"drop":
			_drop_local(false)
		"load":
			request("load", [f.bay.uid(), f.slot])
		"unload":
			request("unload", [f.bay.uid(), f.slot])
	actions.append(f.action)


func _drop_local(throw: bool) -> void:
	var player := local_player()
	var crate := carried_by(Session.me())
	if not player or not crate:
		return
	var at := _free_spot(player, crate)
	if at == Transform3D():
		say("No room to put it down here")
		return
	var s := player.global_basis.get_scale().x
	var velocity: Vector3 = player.velocity if player is CharacterBody3D else Vector3.ZERO
	if throw:
		velocity += (-player.camera.global_basis.z + player.global_basis.y.normalized() * .35).normalized() * THROW * s
	actions.append("throw" if throw else "drop")
	request("drop", [_pack(at), velocity / maxf(s, .01), throw])


## The carried crate's pose, or a nearby free one; Transform3D() when blocked.
func _free_spot(body: Node3D, crate: CargoCrate) -> Transform3D:
	var at := hold_transform(body, crate)
	var s := body.global_basis.get_scale().x
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE * Cargo.SIZE[crate.kind] * k * .96
	query.shape = box
	query.collision_mask = (hall.FLOOR_LAYER | hall.ATTACHED_LAYER | hall.GANTRY_LAYER | hall.RAIL_LAYER) if hall else (1 | 16)
	query.collision_mask |= Cargo.CRATE_LAYER
	query.exclude = [crate.get_rid(), body.get_rid()]
	var up := body.global_basis.y.normalized()
	for step in [Vector3.ZERO, up * .12 * s, -body.global_basis.z.normalized() * -.25 * s + up * .12 * s, up * .35 * s]:
		var test := at.translated(step)
		query.transform = test
		if space.intersect_shape(query, 1).is_empty():
			return test
	return Transform3D()


func say(text: String) -> void:
	notice_text = text
	notice_time = 2.4


func _build_prompt() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 21
	canvas.set_meta("keep_outside", true)
	add_child(canvas)
	prompt = Label.new()
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.add_theme_font_size_override("font_size", 26)
	prompt.add_theme_color_override("font_color", Color("#dffcf6"))
	prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt.add_theme_constant_override("outline_size", 6)
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.offset_top = 70
	prompt.offset_bottom = 150
	prompt.offset_left = -700
	prompt.offset_right = 700
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	canvas.add_child(prompt)


# ---------------------------------------------------------------- authority


## Local wish: the host (or Solo) runs it at once, a client asks the host.
func request(kind: String, args: Array) -> void:
	if authority():
		run(Session.me(), kind, args)
	elif net:
		net.ask(kind, args)


## Host / Solo: one Chubz's cargo action. Returns "" or the refusal.
func run(peer: int, kind: String, args: Array) -> String:
	var refusal := ""
	match kind:
		"take": refusal = do_take(peer, int(args[0]))
		"drop": refusal = do_drop(peer, _unpack(args[0]), args[1], bool(args[2]) if args.size() > 2 else false)
		"load": refusal = do_load(peer, int(args[0]), int(args[1]))
		"unload": refusal = do_unload(peer, int(args[0]), int(args[1]))
		"doors": refusal = do_doors(peer, int(args[0]))
		_: refusal = "?"
	if refusal != "":
		if peer == Session.me():
			say(refusal)
		elif net:
			net.tell(peer, refusal)
	return refusal


func do_take(peer: int, id: int) -> String:
	var crate: CargoCrate = crates.get(id)
	var body := body_of(peer)
	if not crate or crate.carrier != 0 or not body:
		return "Somebody else has it"
	if carried_by(peer):
		return "Your hands are full"
	var slack := 2.0 if peer != Session.me() else 1.0
	if torso(body).distance_to(crate.global_position) > (Cargo.PICK_REACH + 1.0) * k * slack:
		return "Too far away"
	crate.hold(peer)
	return ""


func do_drop(peer: int, at: Transform3D, velocity: Vector3, throw: bool) -> String:
	var crate := carried_by(peer)
	if not crate:
		return ""
	var body := body_of(peer)
	if body and at.origin.distance_to(torso(body)) > 3.0 * k:
		at = hold_transform(body, crate)
	var s: float = body.global_basis.get_scale().x if body else 1.0
	crate.release(at, velocity * s)
	if throw:
		crate.angular_velocity = Vector3(randf_range(-2, 2), randf_range(-1, 1), randf_range(-2, 2))
	return ""


## v19: R at a bay toggles its doors (host / Solo).
func do_doors(peer: int, uid: int) -> String:
	var bay := bay_by_uid(uid)
	var body := body_of(peer)
	if not bay or not body:
		return "The bay is gone"
	if not allowed(bay):
		return "The doors stay shut in flight"
	var slack := 1.6 if peer != Session.me() else 1.15
	if bay.reach(torso(body)) > Cargo.REACH * slack:
		return "Get closer to the bay"
	if door_open.has(uid):
		door_open.erase(uid)
	else:
		door_open[uid] = true
	_doors()
	if net:
		net.push()
	return ""


func do_load(peer: int, uid: int, slot: int) -> String:
	var crate := carried_by(peer)
	var bay := bay_by_uid(uid)
	var body := body_of(peer)
	if not crate or not bay or not body or slot < 0 or slot >= Cargo.SLOTS:
		return "The bay is gone"
	if not allowed(bay):
		return "The doors stay shut in flight"
	if Cargo.contents(bay.row)[slot] != "" or bay.busy(slot):
		slot = bay.free_slot(crate.global_position)
		if slot < 0:
			return "%s is full" % Workshop.CATALOG[Cargo.BAY_ID].title
	var slack := 1.6 if peer != Session.me() else 1.15
	if bay.reach(torso(body)) > Cargo.REACH * slack:
		return "Get closer to the bay"
	var from := crate.global_position
	var kind := crate.kind
	Cargo.set_slot(bay.row, slot, kind)
	bay.pull_in(slot, from, kind)
	remove(crate)
	_mass_changed(bay)
	if net:
		net.beam(uid, slot, true, from, 0)
	return ""


func do_unload(peer: int, uid: int, slot: int) -> String:
	var bay := bay_by_uid(uid)
	var body := body_of(peer)
	if not bay or not body or slot < 0 or slot >= Cargo.SLOTS:
		return "The bay is gone"
	if carried_by(peer):
		return "Your hands are full"
	if not allowed(bay):
		return "The doors stay shut in flight"
	var kind: String = Cargo.contents(bay.row)[slot]
	if kind == "" or bay.busy(slot):
		slot = bay.full_slot(torso(body))
		if slot < 0:
			return "The bay is empty"
		kind = Cargo.contents(bay.row)[slot]
	var slack := 1.6 if peer != Session.me() else 1.15
	if bay.reach(torso(body)) > Cargo.REACH * slack:
		return "Get closer to the bay"
	Cargo.set_slot(bay.row, slot, "")
	var from := bay.slot_global(slot)
	var crate := spawn(kind, Transform3D(bay.global_basis.orthonormalized(), from))
	crate.hold(peer)
	crate.arrive = CargoBay.TRANSFER
	crate.arrive_from = from
	bay.push_out(slot, crate)
	_mass_changed(bay)
	if net:
		net.beam(uid, slot, false, from, crate.net_id)
	return ""


## Crates in or out of a bay change the vehicle's mass and centre of mass.
func _mass_changed(bay: CargoBay) -> void:
	if hall:
		var mass := 0.0
		var moment := Vector3.ZERO
		for entry in Workshop.layout:
			var part := Workshop.part(entry)
			var wet := part.dry_mass + part.propellant + Cargo.row_mass(entry)
			mass += wet
			moment += hall.local_of(entry) * wet
		if mass > 0.0:
			hall.rocket.mass = mass
			hall.rocket.center_of_mass = moment / mass
		hall.refresh()
		return
	var body := vehicle_of(bay) as RocketBody
	if body:
		body.stack.refresh_cargo()
		body._update_mass()


## Client: the host moved a crate with the beam (cargo_net.gd).
func show_beam(uid: int, slot: int, inward: bool, from: Vector3, id: int) -> void:
	var bay := bay_by_uid(uid)
	if not bay:
		return
	if inward:
		var kind: String = Cargo.contents(bay.row)[slot]
		for crate_id in crates.keys():
			var crate: CargoCrate = crates[crate_id]
			if crate.carrier != 0 and crate.global_position.distance_to(from) < 3.0 * k:
				kind = crate.kind
				from = crate.global_position
				remove(crate)
				break
		if kind == "":
			return
		Cargo.set_slot(bay.row, slot, kind)
		bay.pull_in(slot, from, kind)
	else:
		Cargo.set_slot(bay.row, slot, "")
		var crate: CargoCrate = crates.get(id)
		if crate:
			crate.arrive = CargoBay.TRANSFER
			crate.arrive_from = from
			bay.push_out(slot, crate)
		else:
			pending_arrivals[id] = [from, uid, slot]


# ---------------------------------------------------------------- network form


## Hall coordinates as they are; flight coordinates in planet float64.
func _pack(at: Transform3D) -> Array:
	var q := at.basis.get_rotation_quaternion()
	var p: PackedFloat64Array = flight.world.planet(at.origin) if flight else PackedFloat64Array([at.origin.x, at.origin.y, at.origin.z])
	return [p, q]


func _unpack(data: Array) -> Transform3D:
	var p: PackedFloat64Array = data[0]
	var origin: Vector3 = flight.world.local(p) if flight else Vector3(p[0], p[1], p[2])
	return Transform3D(Basis((data[1] as Quaternion).normalized()), origin)


func pack_point(point: Vector3) -> PackedFloat64Array:
	return flight.world.planet(point) if flight else PackedFloat64Array([point.x, point.y, point.z])


func unpack_point(p: PackedFloat64Array) -> Vector3:
	return flight.world.local(p) if flight else Vector3(p[0], p[1], p[2])


## Loose crates for ground collision (launch.gd adds them to ground.track).
func loose() -> Array:
	var list := []
	for id in crates:
		if crates[id].carrier == 0:
			list.append(crates[id])
	return list
