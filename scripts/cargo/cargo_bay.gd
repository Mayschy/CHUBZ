class_name CargoBay
extends Node3D
## v18 cargo: the moving parts of one G-01 bay model (hall rocket, pad, flight
## stages). hardware.gd adds it as a child of the bay model, so everything here
## is in model units (rocket scale) and follows the model's scale (hall K = 2).
## It finds the contract's nodes by name (Slot0/1, DoorL/R, Emitter0/1) and
## falls back to the procedural layout when a node is missing.
##
## The crates in the bay are the row's: row.cargo (Cargo.contents). The yard
## (cargo_yard.gd) decides want_open and starts transfers; this node only shows.

## Door swing around the model's Y axis when open (contract: DoorL +105, DoorR -105).
const Props = preload("res://scripts/props.gd")
const DOOR_ANGLE := {"DoorL": 1.8326, "DoorR": -1.8326}
const OPEN_TIME := .8
const TRANSFER := .5                  # seconds the beam needs to move a crate
const SLOT_DEFAULT := [Vector3(0, -.385, .02), Vector3(0, .385, .02)]
const EMITTER_DEFAULT := [Vector3(0, -.385, -.615), Vector3(0, .385, -.615)]
const BEAM_SHADER := preload("res://scripts/cargo/beam.gdshader")
const RADIUS := .69
## The Freight Hold: two rows of three behind wide doors.
const HOLD_RADIUS := 1.35


## Cell i of a bay, in its model's frame.
static func slot_default(id: String, i: int) -> Vector3:
	if id == "hold": return Vector3((i % 3 - 1) * .72, -.42 if i < 3 else .42, .3)
	return SLOT_DEFAULT[mini(i, 1)]


static func emitter_default(id: String, i: int) -> Vector3:
	if id == "hold": return Vector3((i % 3 - 1) * .72, -.42 if i < 3 else .42, -.55)
	return EMITTER_DEFAULT[mini(i, 1)]


var row: Dictionary = {}
var want_open: bool = false
var open: float = 0.0                 # 0 closed .. 1 open
var doors: Array = []                 # [node, rest basis, angle]
var slots: Array[Vector3] = []        # local
var emitters: Array[Vector3] = []     # local
var beams: Array = []                 # per slot {node, shell, core, glow, light, motes, length}
var shown: Array = []       # per slot [kind, Node3D] in the beam
var transfer: Array = []        # per slot {t, inward, from (global), kind, toward (Node3D)}
var clock: float = randf() * 10.0
var _posed := false                   # doors posed once (later only while `open` moves)


func _ready() -> void:
	add_to_group("cargo_bay")
	var model := get_parent() as Node3D
	var id := String(row.get("id", "cargo"))
	for i in Cargo.slots(row):
		shown.append(null)
		transfer.append({})
		var marker := _find(model, "Slot%d" % i)
		slots.append(to_local(marker.global_position) if marker else slot_default(id, i))
		var emitter := _find(model, "Emitter%d" % i)
		emitters.append(to_local(emitter.global_position) if emitter else emitter_default(id, i))
		beams.append(_build_beam(i))
	for key in DOOR_ANGLE:
		var door := _find(model, key)
		if door:
			doors.append([door, door.basis, DOOR_ANGLE[key]])


func _find(model: Node, key: String) -> Node3D:
	if not model:
		return null
	var node := model.find_child(key, true, false)
	return node as Node3D


func uid() -> int:
	return int(row.get("uid", -1))


func scale_factor() -> float:
	return global_basis.get_scale().x


func forward() -> Vector3:
	return (global_basis * Vector3.BACK).normalized()


func slot_global(i: int) -> Vector3:
	return to_global(slots[i])


## The opening in front of a cell, where the beam meets the outside.
func mouth_global(i: int) -> Vector3:
	return to_global(Vector3(slots[i].x, slots[i].y, HOLD_RADIUS if slots.size() > 2 else RADIUS))


func contents() -> Array:
	return Cargo.contents(row)


func busy(i: int) -> bool:
	return not transfer[i].is_empty()


func any_busy() -> bool:
	return transfer.any(func(t): return not t.is_empty())


func title() -> String:
	return (load("res://data/parts/%s.tres" % row.get("id", "cargo")) as RocketPart).title


## Free cell nearest to a point, or -1.
func free_slot(point: Vector3) -> int:
	return _nearest_slot(point, true)


## Loaded cell nearest to a point, or -1.
func full_slot(point: Vector3) -> int:
	return _nearest_slot(point, false)


func _nearest_slot(point: Vector3, empty: bool) -> int:
	var best := -1
	var gap := INF
	var list := contents()
	for i in slots.size():
		if (list[i] == "") != empty or busy(i):
			continue
		var distance := mouth_global(i).distance_to(point)
		if distance < gap:
			gap = distance
			best = i
	return best


## Distance from a point to the nearest cell mouth, in rocket units.
func reach(point: Vector3) -> float:
	var best := INF
	for i in slots.size():
		best = minf(best, mouth_global(i).distance_to(point))
	return best / maxf(scale_factor(), .001)


## The beam pulls a crate from `from` (global) into cell i.
func pull_in(i: int, from: Vector3, kind: String) -> void:
	transfer[i] = {"t": 0.0, "inward": true, "from": from, "kind": kind}
	_sound(true)


## The beam hands cell i's crate to `toward` (a crate in someone's hands).
func push_out(i: int, toward: Node3D) -> void:
	transfer[i] = {"t": 0.0, "inward": false, "toward": toward, "kind": ""}
	_sound(false)


func _sound(inward: bool) -> void:
	var nav := get_node_or_null("/root/Navigation")
	if nav and nav.get("sound") and nav.sound.has_method("beam"):
		nav.sound.beam(inward)


func _process(delta: float) -> void:
	clock += delta
	var target := 1.0 if want_open else 0.0
	var was := open
	if row.get("door", false): target = .62 + .38 * sin(clock * 5.3) * sin(clock * 1.9)     # broken: it flaps
	open = move_toward(open, target, delta / OPEN_TIME)
	if open != was or not _posed:
		_posed = true
		var swing := smoothstep(0.0, 1.0, open)
		for door in doors:
			door[0].basis = Basis(Vector3.UP, door[2] * swing) * door[1]
	var list := contents()
	for i in slots.size():
		var info: Dictionary = transfer[i]
		if not info.is_empty():
			info.t += delta
			if info.t >= TRANSFER:
				transfer[i] = {}
				info = {}
		var kind: String = list[i]
		if not info.is_empty() and info.inward:
			kind = info.kind
		elif not info.is_empty():
			kind = ""
		_show_crate(i, kind)
		var crate_at := slots[i]
		var node: Node3D = shown[i][1] if shown[i] else null
		if node:
			var bob := Vector3(0, sin(clock * 1.7 + i * 2.1) * .014, 0)
			crate_at = slots[i] + bob
			var turn := Basis(Vector3.UP, sin(clock * .63 + i) * .09) * Basis(Vector3.RIGHT, sin(clock * 1.1 + i * 1.3) * .035)
			if not info.is_empty() and info.inward:
				var w := smoothstep(0.0, 1.0, info.t / TRANSFER)
				crate_at = to_local(info.from).lerp(crate_at, w)
				turn = turn.slerp(Basis(), 1.0 - w)
			node.transform = Transform3D(turn, crate_at)
		var aim := slots[i]
		var strength := .3
		if node:
			aim = crate_at
			strength = 1.0
		if not info.is_empty():
			strength = 1.25
			if not info.inward and is_instance_valid(info.get("toward")):
				aim = to_local(info.toward.global_position)
		_drive_beam(i, aim, strength * smoothstep(.15, .9, open), not info.is_empty() and not info.inward)


func _show_crate(i: int, kind: String) -> void:
	var current: String = shown[i][0] if shown[i] else ""
	if current == kind:
		return
	if shown[i]:
		shown[i][1].queue_free()
		shown[i] = null
	if kind != "":
		var node := Cargo.crate_model(kind)
		add_child(node)
		for mesh in node.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		shown[i] = [kind, node]


# ---------------------------------------------------------------- the beam


func _build_beam(i: int) -> Dictionary:
	var node := Node3D.new()
	node.name = "Beam%d" % i
	node.position = emitters[i]
	node.visible = false
	add_child(node)
	var stretch := Node3D.new()
	node.add_child(stretch)
	var shell := _cone(stretch, .1, .3, 0.0)
	var core := _cone(stretch, .035, .075, 1.0)
	# The lens on the back wall glows while the beam runs.
	var lit := Props.paint(Color("#9ffff0"))
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var glow := Props.drum(node, .11, .012, Vector3(0, 0, .04), lit)
	glow.rotation.x = PI / 2
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := Props.lamp(self, slots[i] + Vector3(0, 0, .1), Color("#5ff5dc"), 5.0, 0.0)
	light.visible = false              # _drive_beam skips dark beams: start dark
	var motes := GPUParticles3D.new()
	motes.amount = 22
	motes.lifetime = 1.1
	motes.local_coords = true
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(.12, .12, .3)
	process.direction = Vector3(0, 0, -1)
	process.spread = 8.0
	process.initial_velocity_min = .35
	process.initial_velocity_max = .6
	process.gravity = Vector3.ZERO
	process.scale_min = .5
	process.scale_max = 1.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(.25, Color(1, 1, 1, 1))
	fade.add_point(.75, Color(1, 1, 1, .8))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	motes.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(.025, .025)
	var spark := StandardMaterial3D.new()
	spark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spark.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark.vertex_color_use_as_albedo = true
	spark.albedo_color = Color("#b8fff2")
	spark.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = spark
	motes.draw_pass_1 = quad
	motes.emitting = false
	node.add_child(motes)
	return {"node": node, "stretch": stretch, "shell": shell, "core": core, "light": light,
		"motes": motes, "process": process, "glow": glow}


func _cone(parent: Node3D, bottom: float, top: float, core: float) -> ShaderMaterial:
	var cone := Props.tube(bottom, top, 1.0, 28)
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var material := ShaderMaterial.new()
	material.shader = BEAM_SHADER
	material.set_shader_parameter("core", core)
	Props.mesh(parent, cone, Vector3(0, .5, 0), material).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return material


## Points beam i from its emitter at `aim` (local) with the given strength.
func _drive_beam(i: int, aim: Vector3, strength: float, outward: bool) -> void:
	var beam: Dictionary = beams[i]
	var node: Node3D = beam.node
	var on := strength > .01
	if not on and not node.visible:
		return                        # already dark: nothing to update
	node.visible = on
	var light: OmniLight3D = beam.light
	var k := scale_factor()
	light.light_energy = .55 * strength
	light.omni_range = .9 * k
	light.visible = on and (slots.size() < 3 or i % 3 == 1)     # six lamps in one hold are four too many
	beam.motes.emitting = on and strength > .5
	if not on:
		return
	var span := aim - emitters[i]
	var length := maxf(span.length(), .05)
	var along := span / length
	var side := along.cross(Vector3.UP)
	if side.length_squared() < .0001:
		side = along.cross(Vector3.RIGHT)
	side = side.normalized()
	var other := side.cross(along).normalized()
	# The cone widens with distance, a little, so a long beam does not look like a pipe.
	var wide := clampf(length / .65, 1.0, 2.2)
	beam.stretch.basis = Basis(side * wide, along * length, other * wide)
	var flow := -1.0 if outward else 1.0
	for material: ShaderMaterial in [beam.shell, beam.core]:
		material.set_shader_parameter("strength", strength)
		material.set_shader_parameter("flow", flow)
		material.set_shader_parameter("rings", 4.0 + 4.0 * length)
	var process: ParticleProcessMaterial = beam.process
	# Motes travel along local -Z of the beam node; aim that axis at the emitter.
	beam.motes.basis = Basis.looking_at(-along if not outward else along, Vector3.UP if absf(along.y) < .99 else Vector3.BACK)
	beam.motes.position = along * length * .5
	process.emission_box_extents = Vector3(.1 * wide, .1 * wide, length * .5)
	beam.glow.visible = true
