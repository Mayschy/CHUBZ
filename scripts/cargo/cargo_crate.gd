class_name CargoCrate
extends RigidBody3D
## v18 cargo: one crate, S (30 kg) or L (80 kg). A plain rigid box on the floor or
## the planet; frozen (kinematic, no collisions) while a Chubz carries it. Online
## clients keep every crate frozen and place it from the host's state.

var kind: String = "S"
var cond: float = 1.0                 # condition of the goods, see goods.gd
var net_id: int = 0
var carrier: int = 0                  # peer carrying it, 0 when loose
var k: float = 1.0                    # scene scale: hall K = 2, pad and planet 1
## Flight: the planet frame (world.gd) for radial gravity. Null in the hall.
var world: RefCounted = null
var layer: int = Cargo.CRATE_LAYER
var mask: int = 1
var home: Vector3 = Vector3.ZERO      # hall: back to the stack if lost
var arrive: float = 0.0               # seconds left of a beam hand-over into the hands
var arrive_from: Vector3 = Vector3.ZERO
var mirror: bool = false              # online client copy: never simulated
var goal: Transform3D = Transform3D() # client: latest host pose
var has_goal: bool = false
## v19 coop: flight goal as sent ([planet float64, quaternion]); the scene pose is
## rebuilt from it every tick, so a floating origin shift cannot leave it stale.
var goal_pose: Array = []
var model: Node3D


func _ready() -> void:
	name = "Crate%s_%d" % [kind, net_id]
	mass = Cargo.MASS[kind]
	model = Cargo.crate_model(kind)
	model.scale = Vector3.ONE * k
	add_child(model)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3.ONE * Cargo.SIZE[kind] * k
	shape.shape = box
	add_child(shape)
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = .85
	physics_material_override.bounce = .05
	continuous_cd = true
	angular_damp = 1.5
	linear_damp = .1
	if world:
		gravity_scale = 0.0
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	_apply_layers()


func half() -> float:
	return Cargo.SIZE[kind] * k * .5


func held() -> bool:
	return carrier != 0


func _apply_layers() -> void:
	var loose := carrier == 0
	collision_layer = layer if loose else 0
	collision_mask = mask if loose and not mirror else 0
	freeze = mirror or not loose


## Picked up by `peer`: no collisions, moved by the yard every tick.
func hold(peer: int) -> void:
	carrier = peer
	_apply_layers()


## Put down or thrown: a physical body again (a frozen copy on online clients).
func release(at: Transform3D, velocity := Vector3.ZERO) -> void:
	carrier = 0
	arrive = 0.0
	global_transform = at
	_apply_layers()
	if not freeze:
		linear_velocity = velocity
		angular_velocity = Vector3.ZERO
	reset_physics_interpolation()


func _physics_process(_delta: float) -> void:
	if world and not freeze:
		# Radial gravity of Chubterra (the project gravity points along -Y only).
		apply_central_force(world.gravity(global_position) * mass)
