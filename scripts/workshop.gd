extends Node

const CATALOG = {"engine": RocketStack.ENGINE, "tank": RocketStack.TANK, "capsule": RocketStack.CAPSULE}
const SAVE := "user://workshop.json"
var layout := [item("engine", Vector3(0, .5, 0)), item("tank", Vector3(0, 1.9, 0)),
	item("capsule", Vector3(0, 3.42, 0))]


func item(id: String, pos: Vector3, turn := 0) -> Dictionary:
	return {"id": id, "pos": pos, "turn": turn}


func part(entry: Dictionary) -> RocketPart:
	return CATALOG[entry.id]


func joint(lower: Dictionary, upper: Dictionary) -> Vector3:
	return lower.pos + Vector3.UP * (part(lower).attachment_y(true) - part(upper).attachment_y(false))


func valid() -> bool:
	if layout.size() < 3:
		return false
	var ordered := sorted_parts()
	for i in ordered.size():
		var expected := "tank"
		if i == 0:
			expected = "engine"
		elif i == ordered.size() - 1:
			expected = "capsule"
		if ordered[i].id != expected:
			return false
		if i > 0 and ordered[i].pos.distance_to(joint(ordered[i-1], ordered[i])) > .001:
			return false
	return true


func sorted_parts() -> Array:
	var ordered := layout.duplicate()
	ordered.sort_custom(func(a, b): return a.pos.y < b.pos.y)
	return ordered


func flight_stack() -> RocketStack:
	var stack := RocketStack.new(layout.size() - 2)
	for entry in sorted_parts():
		stack.turns.append(entry.turn)
	return stack


func encode() -> String:
	var rows := []
	for entry in layout:
		var p: Vector3 = entry.pos
		rows.append([entry.id, p.x, p.y, p.z, entry.turn])
	return JSON.stringify({"version": 1, "parts": rows}, "", true, true)


func decode(raw: String) -> bool:
	var data = JSON.parse_string(raw)
	if not data is Dictionary or data.get("version") != 1 or not data.get("parts") is Array:
		return false
	var parsed := []
	for row in data.parts:
		if not row is Array or row.size() != 5 or not row[0] is String or not CATALOG.has(row[0]):
			return false
		for n in row.slice(1):
			if not n is float or not is_finite(n) or absf(n) > 10000:
				return false
		if row[4] != floor(row[4]) or row[4] < 0 or row[4] > 3:
			return false
		parsed.append(item(row[0], Vector3(row[1], row[2], row[3]), int(row[4])))
	layout = parsed
	return true
