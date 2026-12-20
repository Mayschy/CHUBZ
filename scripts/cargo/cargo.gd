class_name Cargo
extends RefCounted
## v0.0.18 cargo: crates S / L and the G-01 cargo bay. Shared constants and
## helpers for the hall, the pad, the planet and the network.
##
## A bay's contents live in its layout row: row.cargo = ["S", ""] (Slot0, Slot1;
## "" is empty). The row travels with Workshop.layout, snapshots, flight stacks,
## stage separation and the JSON design ("cargo": [[uid, "S", "L"], ...], an
## optional field older builds ignore).

const KINDS := ["", "S", "L", "W"]      # W = wreck salvage, L handling
const MASS := {"S": 30.0, "L": 80.0, "W": 80.0}
const SIZE := {"S": .44, "L": .62, "W": .62}      # edge, rocket scale (the hall shows K = 2)
const TITLE := {"S": "Crate S", "L": "Crate L", "W": "Wreck core (L)"}
const SLOW := {"S": .85, "L": .6, "W": .6}       # walking speed while carrying
const MODEL := {"S": "res://assets/models/crate_small.glb", "L": "res://assets/models/crate_large.glb"}
const BAY_MODEL := "res://assets/models/cargo_bay.glb"
const BAY_ID := "cargo"
const SLOTS := 2
## Interaction, in rocket units (multiplied by the scene scale: hall K = 2, pad 1).
const REACH := 4.0                      # beam reach from a slot mouth
const DOOR_RANGE := 5.2                 # a Chubz this close opens the doors
const PICK_REACH := 2.6                 # pick a loose crate up from this far (eye to crate)
const CRATE_LAYER := 1 << 8


static func contents(row: Dictionary) -> Array:
	var list: Array = row.get("cargo", [])
	var result := ["", ""]
	for i in mini(list.size(), SLOTS):
		if list[i] is String and MASS.has(list[i]):
			result[i] = list[i]
	return result


static func set_slot(row: Dictionary, slot: int, kind: String) -> void:
	var list := contents(row)
	list[slot] = kind
	if list == ["", ""]:
		row.erase("cargo")
	else:
		row.cargo = list


static func row_mass(row: Dictionary) -> float:
	var total := 0.0
	for kind in contents(row):
		total += MASS.get(kind, 0.0)
	return total


static func loaded(rows: Array) -> int:
	var count := 0
	for row in rows:
		for kind in contents(row):
			count += int(kind != "")
	return count


static func code(kind: String) -> int:
	return maxi(KINDS.find(kind), 0)


# ---------------------------------------------------------------- JSON


## [[uid, slot0, slot1], ...] for Workshop.encode(); empty when nothing is loaded.
static func encode_rows(rows: Array) -> Array:
	var result := []
	for row in rows:
		if row.get("id", "") == BAY_ID and contents(row) != ["", ""]:
			var list := contents(row)
			result.append([row.uid, list[0], list[1]])
	return result


## Applies the optional "cargo" field. Returns false when it is malformed.
static func decode_rows(data: Variant, rows: Array) -> bool:
	if not data is Array:
		return false
	for item in data:
		if not item is Array or item.size() != 3 or not item[0] is float:
			return false
		for kind in item.slice(1):
			if not kind is String or (kind != "" and not MASS.has(kind)):
				return false
		for row in rows:
			if float(row.uid) == item[0] and row.id == BAY_ID:
				row.cargo = [item[1], item[2]]
				if row.cargo == ["", ""]: row.erase("cargo")
	return true


# ---------------------------------------------------------------- models


static var _crates: Dictionary = {}


## A crate model (centre at the origin, rocket scale): the GLB from cargo-art,
## or a procedural crate until it exists.
static func crate_model(kind: String) -> Node3D:
	if kind == "W":
		var core := Node3D.new()
		core.name = "WreckCore"
		var frame := _material(Color("#433431"),.62,.55)
		var shield := _material(Color("#bc572f"),.74,.35)
		var lamp := _material(Color("#ffd694"),.3,.15,Color("#ff981a"))
		_box(core,core,Vector3(.51,.48,.51),Vector3.ZERO,frame)
		for side in [-1,1]:
			_box(core,core,Vector3(.59,.085,.59),Vector3.UP*.255*side,shield).rotation.y = .045*side
			_box(core,core,Vector3(.32,.055,.025),Vector3(0,.1,.26*side),lamp)
			for i in 5:
				_box(core,core,Vector3(.035,.04,.54),Vector3(.26*side,0,0)+Vector3.UP*(i-2)*.064,frame)
		return core
	var path: String = MODEL[kind]
	if ResourceLoader.exists(path):
		var scene = load(path)
		if scene is PackedScene:
			return scene.instantiate()
	if not _crates.has(kind):
		_crates[kind] = _crate_scene(kind)
	return _crates[kind].instantiate()


static func _material(color: Color, rough := .7, metal := 0.0, glow := Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if glow != Color.BLACK:
		m.emission_enabled = true
		m.emission = glow
	return m


static func _box(parent: Node3D, owner: Node, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = at
	mesh.material_override = material
	parent.add_child(mesh)
	mesh.owner = owner
	return mesh


static func _crate_scene(kind: String) -> PackedScene:
	var e: float = SIZE[kind]
	var root := Node3D.new()
	root.name = "Crate" + kind
	var body := _material(Color("#d98b3a") if kind == "L" else Color("#e7b45a"), .78)
	var frame := _material(Color("#33434f"), .45, .55)
	var band := _material(Color("#42d3c4"), .4, 0.0, Color("#0d3b36"))
	_box(root, root, Vector3.ONE * e * .94, Vector3.ZERO, body)
	var t := e * .085
	var h := e * .5 - t * .5
	for a in [-1, 1]:
		for b in [-1, 1]:
			_box(root, root, Vector3(e, t, t), Vector3(0, a * h, b * h), frame)
			_box(root, root, Vector3(t, e, t), Vector3(a * h, 0, b * h), frame)
			_box(root, root, Vector3(t, t, e), Vector3(a * h, b * h, 0), frame)
	_box(root, root, Vector3(e * .96, e * .12, e * .96), Vector3.ZERO, band)
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


## Procedural G-01 bay with the node names of the contract (Slot0/1, DoorL/R,
## Emitter0/1), used until assets/models/cargo_bay.glb exists.
static func bay_scene() -> PackedScene:
	var root := Node3D.new()
	root.name = "CargoBay"
	var shell := _material(Color("#b9c6cf"), .5, .35)
	var dark := _material(Color("#25323c"), .6, .3)
	var stripe := _material(Color("#f39230"), .5, .1)
	var door := _material(Color("#d4dde3"), .45, .3)
	var edge := _material(Color("#42d3c4"), .4, 0.0, Color("#0f4a44"))
	for m in [shell, dark, stripe, door, edge]:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var r := .69
	var opening := deg_to_rad(52.0)
	# Back shell, caps, inner liner and the shelf between both cells.
	_arc(root, root, r - .045, r, opening, TAU - opening, -.85, .85, shell)
	_arc(root, root, r - .07, r - .045, opening, TAU - opening, -.76, .76, dark)
	for y in [-.8, .8]:
		var cap := MeshInstance3D.new()
		var disk := CylinderMesh.new()
		disk.top_radius = r
		disk.bottom_radius = r
		disk.height = .1
		disk.radial_segments = 48
		cap.mesh = disk
		cap.position.y = y
		cap.material_override = shell
		root.add_child(cap)
		cap.owner = root
	var shelf := MeshInstance3D.new()
	var plate := CylinderMesh.new()
	plate.top_radius = r - .05
	plate.bottom_radius = r - .05
	plate.height = .05
	plate.radial_segments = 48
	shelf.mesh = plate
	shelf.material_override = dark
	root.add_child(shelf)
	shelf.owner = root
	for y in [-.835, .835]:
		_arc(root, root, r, r + .006, 0.0, TAU, y - .02, y + .02, stripe)
	for i in SLOTS:
		var y := -.385 + .77 * i
		var slot := Node3D.new()
		slot.name = "Slot%d" % i
		slot.position = Vector3(0, y, .02)
		root.add_child(slot)
		slot.owner = root
		var emitter := Node3D.new()
		emitter.name = "Emitter%d" % i
		emitter.position = Vector3(0, y, -r + .075)
		root.add_child(emitter)
		emitter.owner = root
		var dish := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = .2
		cone.bottom_radius = .13
		cone.height = .06
		cone.radial_segments = 24
		dish.mesh = cone
		dish.rotation.x = PI / 2
		dish.material_override = dark
		emitter.add_child(dish)
		dish.owner = root
		var lens := MeshInstance3D.new()
		var glass := CylinderMesh.new()
		glass.top_radius = .1
		glass.bottom_radius = .1
		glass.height = .07
		glass.radial_segments = 20
		lens.mesh = glass
		lens.rotation.x = PI / 2
		lens.material_override = edge
		emitter.add_child(lens)
		lens.owner = root
	# Doors swing out to +Z around vertical hinges at the edges of the opening:
	# DoorL on the +X side opens by +105 degrees, DoorR on -X by -105 degrees.
	for side in [1, -1]:
		var pivot := Node3D.new()
		pivot.name = "DoorL" if side > 0 else "DoorR"
		var hinge := Vector3(sin(opening) * r * side, 0, cos(opening) * r)
		pivot.position = hinge
		root.add_child(pivot)
		pivot.owner = root
		var a0 := 0.0 if side > 0 else -opening
		var a1 := opening if side > 0 else 0.0
		_arc(pivot, root, r - .04, r, a0, a1, -.75, .75, door, -hinge)
		_arc(pivot, root, r, r + .008, a0, a1, -.08, .08, edge, -hinge)
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


## A curved panel: ring sector between radii, angles (from +Z toward +X) and heights.
static func _arc(parent: Node3D, owner: Node, inner: float, outer: float, a0: float, a1: float,
		y0: float, y1: float, material: Material, shift := Vector3.ZERO) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := maxi(3, ceili((a1 - a0) / deg_to_rad(7.5)))
	var at := func(radius: float, angle: float, y: float) -> Vector3:
		return Vector3(sin(angle) * radius, y, cos(angle) * radius) + shift
	for k in steps:
		var u0 := lerpf(a0, a1, float(k) / steps)
		var u1 := lerpf(a0, a1, float(k + 1) / steps)
		for face in [[outer, 1.0], [inner, -1.0]]:
			var rad: float = face[0]
			var p := [at.call(rad, u0, y0), at.call(rad, u1, y0), at.call(rad, u1, y1), at.call(rad, u0, y1)]
			_quad(st, p, face[1] > 0)
		for y in [[y0, false], [y1, true]]:
			var p := [at.call(inner, u0, y[0]), at.call(inner, u1, y[0]), at.call(outer, u1, y[0]), at.call(outer, u0, y[0])]
			_quad(st, p, y[1])
	for end in [[a0, false], [a1, true]]:
		var p := [at.call(inner, end[0], y0), at.call(outer, end[0], y0), at.call(outer, end[0], y1), at.call(inner, end[0], y1)]
		_quad(st, p, end[1])
	st.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	mesh.material_override = material
	parent.add_child(mesh)
	mesh.owner = owner


static func _quad(st: SurfaceTool, p: Array, front: bool) -> void:
	var order := [0, 1, 2, 0, 2, 3] if front else [0, 2, 1, 0, 3, 2]
	for i in order:
		st.add_vertex(p[i])
