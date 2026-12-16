extends Node3D

const PIP = preload("res://assets/models/pip.glb")

var preview: Node3D
var camera := Camera3D.new()
var readout: Label
var add_tank: Button
var remove_tank: Button


func _ready() -> void:
	SetDressing.sky(self, true)
	SetDressing.ground(self, 34, Color("#354958"))
	SetDressing.box(self, Vector3(30, 13, 0.4), Vector3(0, 6, -6), Color("#263c4b"))
	for index in range(-4, 5):
		SetDressing.box(self, Vector3(0.17, 13, 0.65),
			Vector3(index * 3, 6, -5.7), Color("#536d77"))
	SetDressing.box(self, Vector3(4, 0.2, 4), Vector3(1.7, 0.1, 0), Color("#53676f"))
	for side in [-1, 1]:
		SetDressing.box(self, Vector3(0.12, 0.02, 4.1),
			Vector3(1.7 + side * 2, 0.21, 0), Color("#db8e43"))
	var pip := PIP.instantiate() as Node3D
	pip.position = Vector3(3.35, 0, 2.15)
	add_child(pip)
	add_child(camera)

	var rows := SetDressing.console(self, Vector2(48, 48))
	SetDressing.label(rows, "CHUBZ  /  WORKSHOP", 36)
	SetDressing.label(rows, "Scout Capsule  ·  Feed Tank  ·  Copperbell", 23)
	readout = SetDressing.label(rows, "", 25)
	add_tank = SetDressing.button(rows, "Add tank", _change_tanks.bind(1))
	remove_tank = SetDressing.button(rows, "Remove tank", _change_tanks.bind(-1))
	SetDressing.button(rows, "Go to launch pad", _launch)
	_rebuild()


func _change_tanks(amount: int) -> void:
	Workshop.tank_count = clampi(Workshop.tank_count + amount, 0, Workshop.MAX_TANKS)
	_rebuild()


func _rebuild() -> void:
	if is_instance_valid(preview):
		remove_child(preview)
		preview.queue_free()
	preview = Node3D.new()
	preview.position = Vector3(1.7, 0.21, 0)
	add_child(preview)
	var stack := RocketStack.new(Workshop.tank_count)
	stack.assemble(preview, false)
	camera.position = Vector3(6, stack.height * 0.52 + 1.2, maxf(8, stack.height * 1.35))
	camera.look_at(Vector3(-0.2, stack.height * 0.5, 0))
	var wet_mass := stack.dry_mass + stack.fuel_capacity
	var twr := RocketStack.ENGINE.thrust / (wet_mass * RocketForces.STANDARD_GRAVITY)
	readout.text = "Tanks    %d\nWet mass    %.0f kg\nFuel    %.0f kg\nCenter of mass    %.2f m\nMax thrust    %.0f kN\nThrust / weight    %.2f" % [
		Workshop.tank_count, wet_mass, stack.fuel_capacity, stack.center_y(stack.fuel_capacity),
		RocketStack.ENGINE.thrust / 1000.0, twr if stack.fuel_capacity > 0 else 0.0
	]
	add_tank.disabled = Workshop.tank_count == Workshop.MAX_TANKS
	remove_tank.disabled = Workshop.tank_count == 0


func _launch() -> void:
	get_tree().change_scene_to_file("res://scenes/launch.tscn")
