extends Node3D
## Switches a model’s light sources in response to the workshop lighting signal.

## One glowing copy of every lens for all rockets: the switch is common, and a material must outlive its mesh.
static var _glass := {}

var lenses: Array = []
var lamps: Array = []
var beacon: StandardMaterial3D        # L-1: the amber bar flashes twice a second and a bit
var flash: OmniLight3D
const BEAT := 1.15


func _ready() -> void:
	var model := get_parent()
	for mesh in model.find_children("*","MeshInstance3D",true,false):
		for index in mesh.mesh.get_surface_count():
			var source = mesh.get_active_material(index)
			if not source or not source.resource_name in ["LampLens","NavPort","NavStarboard","Beacon amber"]:
				continue
			var mat: StandardMaterial3D = _glass.get(source)
			if not mat:
				mat = source.duplicate()
				_glass[source] = mat
			mesh.set_surface_override_material(index,mat)
			mat.emission = Color("#d0f4ff") if source.resource_name=="LampLens" else mat.albedo_color
			mat.emission_energy_multiplier = 4
			lenses.append(mat)
			if source.resource_name=="Beacon amber":
				beacon = mat
				mat.emission = Color("#ff9a12")
	var workshop := get_node("/root/Workshop")
	workshop.lighting.connect(switch)
	switch(workshop.lights)
	set_process(beacon!=null)


## Two short flashes, then dark. Every bar on every rocket keeps the same time.
func _process(_dt: float) -> void:
	var t := fmod(Time.get_ticks_msec()*.001,BEAT)
	var on := maxf(1.0-smoothstep(.05,.13,t),smoothstep(.19,.20,t)*(1.0-smoothstep(.25,.36,t)))
	beacon.emission_energy_multiplier = .35+6.5*on
	if flash: flash.light_energy = 3.2*on


func strobe(pos: Vector3) -> void:
	flash = OmniLight3D.new()
	flash.position = pos
	flash.light_color = Color("#ffa52e")
	flash.omni_range = 9.0
	flash.light_energy = 0.0
	add_child(flash)
	lamps.append(flash)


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
