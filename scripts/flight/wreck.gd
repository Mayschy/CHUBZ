extends Node3D
## Static wreckage follows the flight origin. Only the salvage is a cargo body.
const Kit := preload("res://scripts/fx/fx_kit.gd")
const World := preload("res://scripts/flight/world.gd")
const DIR := Terrain.CRATER_DIR
var flight: Node
var center: PackedFloat64Array
var spawned := false
var smoke: GPUParticles3D


func _ready() -> void:
	name = "Wreck"
	process_physics_priority = 51
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	var radius := Terrain.RADIUS+Terrain.main().elevation_v(DIR)
	center = PackedFloat64Array([DIR.x*radius,DIR.y*radius,DIR.z*radius])
	basis = World.tangent(center)
	hide()


func _physics_process(_delta: float) -> void:
	position = flight.world.local(center)
	var distance := position.distance_to(flight.rocket.position)
	for body in flight.cargo.everyone():
		distance = minf(distance,position.distance_to(body[1].global_position))
	visible = distance < 14000
	if visible and not smoke:
		_build()
	if smoke:
		smoke.emitting = visible
	if distance < 800 and not spawned and flight.cargo.authority():
		spawned = true
		flight.cargo.spawn("W",global_transform*Transform3D(Basis(),Vector3(5,.48,3)))


func _piece(model: String, point: Vector3, angles: Vector3, squash: Vector3) -> void:
	var part: Node3D = load("res://assets/models/"+model+".glb").instantiate()
	add_child(part)
	part.position = point
	part.rotation_degrees = angles
	part.scale = squash
	for mesh in part.find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			var original = mesh.get_active_material(i)
			if original is StandardMaterial3D:
				var burnt = original.duplicate()
				burnt.albedo_color *= Color(.76,.59,.47)
				burnt.roughness = .91
				mesh.set_surface_override_material(i,burnt)


func _build() -> void:
	_piece("titan",Vector3(-3,.85,-2),Vector3(70,-52,-12),Vector3(1.13,.91,.72))
	_piece("wide",Vector3(1,.8,1),Vector3(-102,-44,12),Vector3(.85,.78,1.1))
	_piece("capsule",Vector3(12,.56,-9),Vector3(38,-62,61),Vector3.ONE)
	_piece("quad",Vector3(-8,.46,-7),Vector3(-68,31,8),Vector3.ONE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 27019
	for i in 28:
		var p := Vector3.RIGHT.rotated(Vector3.UP,rng.randf()*TAU)*rng.randf_range(9,65)
		p.y = Terrain.main().elevation_v(DIR*Terrain.RADIUS+basis*p)-Terrain.main().elevation_v(DIR)+.12
		_piece(["fin","ring","engine_cover","brace"][i%4],p,
			Vector3(rng.randf_range(65,118),rng.randf()*360,0),Vector3.ONE*rng.randf_range(.52,1.1))
	smoke = GPUParticles3D.new()
	smoke.position = Vector3(-2,1,-1)
	smoke.local_coords = true
	smoke.amount = 56
	smoke.lifetime = 5
	smoke.preprocess = 4
	smoke.visibility_aabb = AABB(Vector3(-12,-2,-12),Vector3(24,32,24))
	var plume := ParticleProcessMaterial.new()
	plume.direction = Vector3.UP
	plume.spread = 11
	plume.gravity = Vector3(.65,.35,.18)
	plume.initial_velocity_min = 2
	plume.initial_velocity_max = 3
	plume.scale_min = .85
	plume.scale_max = 1.6
	plume.scale_curve = Kit.curve([[0,.3],[.4,.74],[1,1]])
	plume.color_ramp = Kit.ramp(PackedColorArray([Color(.23,.18,.16,.28),Color(.41,.37,.33,.23),Color(.6,.58,.54,0)]))
	smoke.process_material = plume
	var puff := QuadMesh.new()
	puff.size = Vector2.ONE*3.4
	puff.material = Kit.sprite(Kit.smoke(),false,true,false,.6)
	var embers := OmniLight3D.new()
	embers.position = Vector3(-1,1.5,-.5)
	embers.light_color = Color("#ff863a")
	embers.light_energy = 4
	embers.omni_range = 10
	add_child(embers)
	smoke.draw_pass_1 = puff
	add_child(smoke)
