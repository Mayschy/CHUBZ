extends Node3D
## Switches a model’s light sources in response to the workshop lighting signal.

## One glowing copy of every lens for all rockets: the switch is common, and a material must outlive its mesh.
static var _glass := {}

var lenses: Array = []
var lamps: Array = []


func _ready() -> void:
	var model := get_parent()
	for mesh in model.find_children("*","MeshInstance3D",true,false):
		for index in mesh.mesh.get_surface_count():
			var source = mesh.get_active_material(index)
			if not source or not source.resource_name in ["LampLens","NavPort","NavStarboard"]:
				continue
			var mat: StandardMaterial3D = _glass.get(source)
			if not mat:
				mat = source.duplicate()
				_glass[source] = mat
			mesh.set_surface_override_material(index,mat)
			mat.emission = Color("#d0f4ff") if source.resource_name=="LampLens" else mat.albedo_color
			mat.emission_energy_multiplier = 4
			lenses.append(mat)
	var workshop := get_node("/root/Workshop")
	workshop.lighting.connect(switch)
	switch(workshop.lights)


func mount(pos: Vector3,direction: Vector3) -> void:
	var beam := SpotLight3D.new()
	beam.position = pos
	beam.basis = Basis.looking_at(direction.normalized())
	beam.light_color = Color("#d4f4ff")
	beam.light_energy = 11
	beam.spot_range = 11
	beam.spot_angle = 37
	beam.spot_angle_attenuation = 1.4
	add_child(beam)
	lamps.append(beam)


func switch(enabled: bool) -> void:
	for mat in lenses:
		mat.emission_enabled = enabled
	for lamp in lamps:
		lamp.visible = enabled
