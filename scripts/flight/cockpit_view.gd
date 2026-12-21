extends Node
## First-person view from the local Chubz's seat (I key): the pilot in the
## capsule, a passenger in a crew pod. The interior model rides on the rocket
## body at the seat part; the part's exterior is hidden from this camera only.

const Seats = preload("res://scripts/flight/seats.gd")
## The seat part's exterior meshes move to this layer while the view is on.
## Every other camera keeps the default all-layers mask and still sees them.
const HIDDEN_LAYER := 1 << 17
## Interior meshes: lit by the cabin lamp, which lights nothing else.
const INTERIOR_LAYER := 1 << 16
const MODELS := {
	"pilot": "res://assets/models/capsule_interior.glb",
	"passenger": "res://assets/models/passenger_interior.glb",
	"lounge": "res://assets/models/lounge_interior.glb",
	"horizon": "res://assets/models/horizon_interior.glb",
}
## Eye point in the part frame (Godot axes: +Z is the hatch / window side).
const EYES := {"pilot": Vector3(0,.17,-.06), "passenger": Vector3(0,.1,-.12), "horizon":Vector3(0,-.851,-.963), "lounge": Vector3(0,.126,-.494)}
## Head lean toward the look direction, so a Chubz can peer out of a porthole.
const LEAN := {"pilot": .09, "passenger": .2, "horizon":.09,"lounge": .11}
const YAW_LIMIT := {"pilot": 1.45, "passenger": 1.95, "horizon":2.55,"lounge": 2.15}
const PITCH_LIMIT := Vector2(-.95,.85)
const FOV := 74.0

var flight: Node
var camera := Camera3D.new()
var active: bool = false
var kind: String = ""
var body: RigidBody3D
var exterior: Node3D
var interior: Node3D
const Kit = preload("res://scripts/social/kit.gd")
var seat_hands: Array=[]
var seat_prop:Node3D
var seat_item:=0
var opposite: Node3D
var saved: Dictionary = {}          # GeometryInstance3D -> [layers, cast_shadow]
var look: Vector2 = Vector2.ZERO    # yaw, pitch (smoothed)
var aim: Vector2 = Vector2.ZERO     # yaw, pitch (target)
var fov_target: float = FOV
## v22: the seat body's poses of the last two physics ticks in planet
## coordinates, older first: [[PackedFloat64Array, Quaternion], ...]; see _pose().
var poses: Array = []
var pose_body: Node3D = null


func _ready() -> void:
	# Load both interiors in the background now: loading on the first I press froze ~0.4 s.
	for path in MODELS.values():
		ResourceLoader.load_threaded_request(path)
	camera.name = "CockpitCamera"
	camera.near = .02
	camera.far = 220000
	camera.fov = FOV
	camera.cull_mask = 0xFFFFF & ~HIDDEN_LAYER
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	# After launch.gd's floating-origin shift (priority 0), before FlightNet
	# places a guest's rocket copy (100): records the pose of the last tick.
	process_physics_priority = 10
	flight.boarding.disembarking.connect(disable)
	flight.boarding.seat_changed.connect(_reseat)


## The seat the local Chubz sits in: {kind, body, index} or {}.
func seat() -> Dictionary:
	var boarding: Node = flight.boarding
	if boarding.outside or not MODELS.has(boarding.seat):
		return {}
	var where := Seats.locate(boarding.all_bodies(),boarding.seat_uid)
	if where.is_empty() or where.body.broken:
		return {}
	var module_id:String=where.body.stack.parts[where.index].id
	return {"kind":module_id if module_id in ["lounge","horizon"] else boarding.seat,"body":where.body,"index":where.index}


func _scene(path: String) -> PackedScene:
	if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		var scene = ResourceLoader.load_threaded_get(path)   # waits only if still loading
		if scene: return scene
	return load(path)


func toggle() -> void:
	if active:
		disable()
	else:
		enable()


func enable() -> bool:
	var place := seat()
	if place.is_empty():
		return false
	var model := _model(place.body,place.index)
	if not model:
		return false
	kind = place.kind
	body = place.body
	exterior = model
	interior = _scene(MODELS[kind]).instantiate()
	interior.name = "CockpitInterior"
	# Both the camera and its centimetre-scale instruments must sample the
	# same interpolated rocket pose, including when a physics tick rebases it.
	interior.top_level = true
	interior.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.add_child(interior)
	interior.reset_physics_interpolation()
	if kind in ["lounge","horizon"]:
		if kind=="lounge": add_poster(interior)
		opposite = preload("res://assets/models/pip.glb").instantiate()
		opposite.name = "Seatmate"
		Kit.patch(opposite)
		seat_hands.clear()
		seat_item=0
		seat_prop=null
		for part in opposite.find_children("*","MeshInstance3D",true,false):
			if String(part.name).get_slice(".",0).get_slice("_",0) in ["Glove","Thumb","Finger","Hand","Cuff","Sleeve"]:
				seat_hands.append([part,part.transform])
		interior.add_child(opposite)
		opposite.scale = Vector3.ONE*.433
		var second: bool = (flight.boarding.seat_uid & RocketStack.OPPOSITE)!=0
		opposite.position = Vector3(0,-.362,-.533 if second else .533)
		opposite.rotation.y = 0 if second else PI
		if kind=="horizon": opposite.position=Vector3(0,-1.34,-1.025 if second else 1.025)
		# Bring the boots forward over the seat pan, with the heels below the knees.
		for mesh in opposite.find_children("*","MeshInstance3D",true,false):
			if String(mesh.name).begins_with("Boot") or String(mesh.name).begins_with("Sole") or String(mesh.name).begins_with("Toe"):
				mesh.position.z += .33
	for mesh in interior.find_children("*","GeometryInstance3D",true,false):
		mesh.layers = 1 | INTERIOR_LAYER
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0,.36 if kind=="pilot" else .3,0)
	lamp.light_color = Color("#ffd9a8")
	lamp.light_energy = .22
	lamp.omni_range = 1.1
	if kind=="horizon":
		lamp.position=Vector3(0,.63,0)
		lamp.light_energy=.94
		lamp.omni_range=3.65
		lamp.light_color=Color("f7faff")
		lamp.omni_attenuation=.66
	if kind=="lounge":
		lamp.position.y = .48
		lamp.light_energy = .37
		lamp.omni_range = 2.1
	lamp.omni_attenuation = 1.2
	lamp.light_cull_mask = INTERIOR_LAYER
	lamp.shadow_enabled = false
	lamp.light_specular = .3
	interior.add_child(lamp)
	saved.clear()
	for mesh in model.find_children("*","GeometryInstance3D",true,false):
		saved[mesh] = [mesh.layers,mesh.cast_shadow]
		mesh.layers = HIDDEN_LAYER
		# The interior wall (with real window openings) casts the cabin's shadow.
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not active:
		look = Vector2(0,-.08)
		aim = look
		fov_target = FOV
		camera.fov = FOV
	active = true
	_place()
	camera.make_current()
	return true


## Leave the view. The flight camera becomes current again unless a Chubz
## camera (disembark) takes over right after.
func disable() -> void:
	_release()
	if active and camera.is_current():
		flight.camera.make_current()
	active = false
	kind = ""


func _release() -> void:
	for mesh in saved:
		if is_instance_valid(mesh):
			mesh.layers = saved[mesh][0]
			mesh.cast_shadow = saved[mesh][1]
	saved.clear()
	if is_instance_valid(interior):
		interior.get_parent().remove_child(interior)
		interior.queue_free()
	opposite = null
	interior = null
	exterior = null
	body = null


## The host or the net layer moved the local Chubz to another seat.
func _reseat() -> void:
	if not active:
		return
	_release()
	if not enable():
		disable()


func _model(holder: RigidBody3D, index: int) -> Node3D:
	var stack: RocketStack = holder.stack
	var uid: Variant = stack.entries[index].uid if not stack.entries.is_empty() else null
	var spot: Vector3 = stack.positions[index]
	var path: String = stack.parts[index].model.resource_path
	for child in holder.get_children():
		if not child is Node3D or child==interior:
			continue
		if uid!=null:
			if child.has_meta("part_uid") and child.get_meta("part_uid")==uid:
				return child
		elif child.scene_file_path==path and child.position.distance_to(spot)<.01:
			return child
	return null


func handle_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		var amount: float = [.0015,.003,.005,.008][Navigation.options.sensitivity]
		var limit: float = YAW_LIMIT.get(kind,1.4)
		aim.x = clampf(aim.x-event.relative.x*amount,-limit,limit)
		aim.y = clampf(aim.y-event.relative.y*amount*(-1 if Navigation.options.invert else 1),PITCH_LIMIT.x,PITCH_LIMIT.y)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			fov_target = clampf(fov_target*(.9 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.11),32,FOV)
		elif event.button_index==MOUSE_BUTTON_MIDDLE:
			aim = Vector2(0,-.08)
			fov_target = FOV


## Point the view (yaw, pitch in radians, part frame). For tests and scripted shots.
func look_at_angles(yaw: float, pitch: float, snap := true) -> void:
	var limit: float = YAW_LIMIT.get(kind,1.4)
	aim = Vector2(clampf(yaw,-limit,limit),clampf(pitch,PITCH_LIMIT.x,PITCH_LIMIT.y))
	if snap:
		look = aim
		_place()


func _process(delta: float) -> void:
	if not active:
		return
	var place := seat()
	if place.is_empty():
		disable()
		return
	# Staging or the net layer may rebuild bodies and models: follow the seat.
	if place.body!=body or not is_instance_valid(exterior) or not exterior.is_inside_tree() \
			or not is_instance_valid(interior) or interior.get_parent()!=body:
		_release()
		if not enable():
			disable()
		return
	var weight := 1.0-exp(-14.0*delta)
	look = look.lerp(aim,weight)
	camera.fov = lerpf(camera.fov,fov_target,weight)
	_place()


func _physics_process(_delta: float) -> void:
	if not active or not is_instance_valid(body):
		poses.clear()
		pose_body = null
		return
	if pose_body != body:
		poses.clear()
		pose_body = body
	# The body's transform here is the one the engine interpolates toward next.
	poses.append([flight.world.planet(body.global_position), body.global_basis.get_rotation_quaternion()])
	if poses.size() > 2:
		poses.pop_front()


## v22 (owner: "the picture in the windows shakes a little"): the seat body's
## pose for this frame, interpolated here in planet coordinates. The engine's
## interpolation is reset at every floating-origin shift (launch.gd) and the
## reset only lands after that tick's physics step, so for one tick the body
## stood still and then jumped: at 250 m/s the ground in the window jumped
## ~1.8 m every 512 m (tools/check_cockpit_jitter.gd). Planet coordinates do
## not change at a shift, so a plain lerp of the last two ticks is smooth.
func _pose() -> Transform3D:
	# FlightNet already interpolates the frozen guest hull. A second,
	# one-tick-delayed pose puts adjacent tanks inside the guest cabin.
	if body.get("puppet") or pose_body != body or poses.size() < 2 or not get_tree().physics_interpolation:
		return body.get_global_transform_interpolated()
	var w := Engine.get_physics_interpolation_fraction()
	var a: PackedFloat64Array = poses[0][0]
	var b: PackedFloat64Array = poses[1][0]
	var mixed := PackedFloat64Array([a[0]+(b[0]-a[0])*w, a[1]+(b[1]-a[1])*w, a[2]+(b[2]-a[2])*w])
	var turn: Quaternion = poses[0][1].slerp(poses[1][1], w)
	return Transform3D(Basis(turn), flight.world.local(mixed))


func _place() -> void:
	if not is_instance_valid(body) or not is_instance_valid(interior) or not is_instance_valid(exterior):
		return
	var frame: Transform3D = _pose()*exterior.transform
	interior.global_transform = frame
	var heading := Basis(Vector3.UP,look.x)
	var eye: Vector3 = EYES[kind]+heading*Vector3(0,0,LEAN[kind]*clampf(absf(look.x)/1.2,0,1))
	var view := Basis(Vector3.UP,PI+look.x)*Basis(Vector3.RIGHT,look.y)
	if kind=="horizon" and flight.cabin:
		_horizon_pose()
		if flight.cabin.walking():
			var cabin=flight.cabin
			var at:Vector3=cabin.views[Session.me()][0]+Vector3.UP*cabin.EYE
			var dir:Vector2=cabin.direction
			camera.global_transform=frame*Transform3D(Basis(Vector3.UP,dir.x)*Basis(Vector3.RIGHT,dir.y),at)
			return
		if flight.boarding.seat_uid & RocketStack.OPPOSITE: frame=frame.rotated_local(Vector3.UP,PI)
	if kind=="lounge":
		var other_uid: int = flight.boarding.seat_uid ^ RocketStack.OPPOSITE
		opposite.visible = flight.boarding.taken.has(other_uid) and not (flight.net and other_uid in flight.net.eva_crew.values())
		if opposite.visible and flight.net and flight.social:
			_seat_pose(flight.net.seats.get(other_uid,0))
		if flight.boarding.seat_uid & RocketStack.OPPOSITE:
			frame = frame.rotated_local(Vector3.UP,PI)
	camera.global_transform = frame*Transform3D(view,eye)


## Camera position in the seat part's frame (tests).
func local_eye() -> Vector3:
	if not is_instance_valid(body) or not is_instance_valid(interior):
		return Vector3.INF
	return interior.global_transform.affine_inverse()*camera.global_position


static func add_poster(cabin: Node3D) -> void:
	for photo in [false,true]:
		var panel := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(.16,.235) if photo else Vector2(.174,.249)
		var paper := StandardMaterial3D.new()
		paper.roughness = 1.0
		paper.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if photo:
			paper.albedo_texture = load("res://assets/models/vista_poster.png")
		quad.material = paper
		panel.mesh = quad
		panel.rotation.y = -PI/2
		panel.position = Vector3(.819 if photo else .82,-.315,0)
		cabin.add_child(panel)

func _seat_pose(peer:int):
	var social=flight.social
	var move:Array=social.moves.get(peer,[0,-4.])
	var elapsed:float=social.clock-move[1]
	var id:int=move[0] if elapsed<2.35 else 0
	var item:int=social.held(peer)
	if item not in [1,4,5]: item=0
	if item!=seat_item:
		if seat_prop: seat_prop.queue_free()
		seat_item=item
		seat_prop=Kit.prop(item) if item else null
		if seat_prop:
			opposite.add_child(seat_prop)
			seat_prop.position=Vector3(.44,.8,.39)
			seat_prop.scale=Vector3.ONE*.72
	if seat_prop: seat_prop.visible=not id or id==12
	for h in seat_hands:
		Kit.seat_hand(h[0],h[1],id,elapsed,item!=0)

func _horizon_pose():
	var uid:int=flight.boarding.seat_uid ^ RocketStack.OPPOSITE
	var peer:int=flight.net.seats.get(uid,0) if flight.net else 0
	opposite.visible=peer!=0 and not flight.net.eva_crew.has(peer)
	if not opposite.visible: return
	var walking:bool=flight.cabin.views.has(peer)
	var side:=1 if uid & RocketStack.OPPOSITE else -1
	if walking:
		var pose:Array=flight.cabin.views[peer]
		opposite.position=pose[0]
		opposite.rotation.y=pose[1].x+PI
	else:
		opposite.position=Vector3(0,-1.34,side*1.025)
		opposite.rotation.y=PI if side>0 else 0.
	for foot in opposite.find_children("*","MeshInstance3D",true,false):
		if String(foot.name).get_slice(".",0) in ["Boot","Sole","Toe","Tread"]:
			if not foot.has_meta("seat_z"): foot.set_meta("seat_z",foot.position.z)
			foot.position.z=foot.get_meta("seat_z")-(.33 if walking and not String(foot.name).begins_with("Tread") else 0.)
	_seat_pose(peer)
