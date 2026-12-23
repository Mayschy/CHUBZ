extends Node3D
## The flag on Kryos. One pole, one pennant, one lamp. Nobody remembers planting it.
const Props = preload("res://scripts/props.gd")
const POLE := 2.6
var lamp: StandardMaterial3D
var spot := PackedFloat64Array()


func _ready() -> void:
	name = "KryosFlag"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	var white := Props.paint(Color("#e9eef0"),.45,.1)
	var dark := Props.paint(Color("#22313c"),.5,.4)
	Props.drum(self,.16,.05,Vector3(0,.025,0),dark)
	Props.drum(self,.022,POLE,Vector3(0,POLE*.5,0),white)
	var cloth := PlaneMesh.new()
	cloth.orientation = PlaneMesh.FACE_Z
	cloth.size = Vector2(.86,.46)
	cloth.subdivide_width = 14
	cloth.center_offset = Vector3(.43,0,0)
	var skin := ShaderMaterial.new()
	skin.shader = preload("res://scripts/fx/pennant.gdshader")
	var flag := Props.mesh(self,cloth,Vector3(.02,POLE-.27,0),skin)
	flag.name = "Pennant"
	lamp = Props.lit(Props.paint(SetDressing.ORANGE),SetDressing.ORANGE,3.0)
	var bulb := SphereMesh.new()
	bulb.radius = .05
	bulb.height = .1
	Props.mesh(self,bulb,Vector3(0,POLE+.04,0),lamp)
	var p := Stations.flag_point()
	spot = PackedFloat64Array([p.x,p.y,p.z])


func place(world) -> void:
	visible = world.icy
	if visible: transform = Transform3D(world.tangent(spot),world.local(spot))


func blink(seconds: float) -> void:
	lamp.emission_energy_multiplier = 9.0 if fmod(seconds,2.0)<.12 else .8
