extends RefCounted
## v0.0.22 flora: shared by tools/make_flora_baseline.gd and tools/check_flora.gd.
## Turns vegetation placement into short hashes, per legacy kind.

const View = preload("res://scripts/flight/terrain_view.gd")
const R := Terrain.RADIUS

## Scatter windows inside the locked zone. "dir" is a unit direction for the
## anchor (the camera re-anchors on the sphere), "cell" the scatter centre.
static var SPOTS := [
	{"name": "pad", "dir": Vector3.UP, "cell": Vector2i(2, 1)},
	{"name": "pad_6km", "dir": Vector3.UP, "cell": Vector2i(60, -30)},
	{"name": "pad_19km", "dir": Vector3.UP, "cell": Vector2i(-150, 120)},
	{"name": "ring_27km", "dir": _at(27000.0, 40.0), "cell": Vector2i(0, 0)},
	{"name": "fade_31km", "dir": _at(31000.0, 200.0), "cell": Vector2i(0, 0)},
	{"name": "kettle", "dir": Stations.direction(Stations.LIST[0]), "cell": Vector2i(1, 1)},
]


static func _at(range_m: float, azimuth: float) -> Vector3:
	var az := deg_to_rad(azimuth)
	var ang := range_m/R
	return Vector3(cos(az)*sin(ang), cos(ang), sin(az)*sin(ang))


static func anchor(spot: Dictionary) -> PackedFloat64Array:
	var d: Vector3 = spot.dir
	return PackedFloat64Array([d.x*R, d.y*R, d.z*R])


static func _row_text(row: PackedFloat32Array, i: int) -> String:
	var parts := PackedStringArray()
	for k in 12:
		parts.append("%.3f" % row[i+k])
	return ",".join(parts)


## Legacy rows (trunk, cone, crown, shrub, rock) of one scatter build.
static func scatter_rows(spot: Dictionary) -> Dictionary:
	var view := View.new()
	var a := anchor(spot)
	var f := View.World.tangent(a)
	var legacy := {}
	if view.flora.has_method("legacy_scatter"):
		legacy = view.flora.legacy_scatter(a, f, spot.cell)
	else:
		legacy = view.flora.scatter(a, f, spot.cell).buffers
	view.free()
	var out := {"name": spot.name, "count": 0, "kinds": {}}
	var all := PackedStringArray()
	for kind in ["trunk", "cone", "crown", "shrub", "rock"]:
		var buffer: PackedFloat32Array = legacy[kind]
		var lines := PackedStringArray()
		for i in range(0, buffer.size(), 16):
			lines.append(_row_text(buffer, i))
		var text := "\n".join(lines)
		out.kinds[kind] = {"count": lines.size(), "hash": text.sha256_text(), "first": lines.slice(0, 3)}
		out.count += lines.size()
		all.append(text)
	out["hash"] = "|".join(all).sha256_text()
	return out


## Launch-site groups of scripts/landscape.gd (trunks, crowns, shrubs, blades).
static func landscape_rows() -> Dictionary:
	var land = load("res://scripts/landscape.gd").new()
	land._ready()
	var groups := {}
	if "poses" in land and not land.poses.is_empty():
		groups = land.poses
	else:
		var names := ["trunks", "crowns", "shrubs", "blades"]
		var batches: Array = land.get_children()
		for i in names.size():
			var mm: MultiMesh = batches[i].multimesh
			var list := []
			for k in mm.instance_count:
				list.append(mm.get_instance_transform(k))
			groups[names[i]] = list
	var out := {}
	for key in groups:
		var lines := PackedStringArray()
		for t: Transform3D in groups[key]:
			lines.append("%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f" % [
				t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z,
				t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z])
		out[key] = {"count": lines.size(), "hash": "\n".join(lines).sha256_text(), "first": lines.slice(0, 2)}
	land.free()
	return out
