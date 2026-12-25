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
	"duo": "res://assets/models/duo_interior.glb",
}
## The Duo's seats stand side by side: the pilot at +x, the friend at -x (tools/build_duo_cabin.py).
const SIDE := .31
const DUO_SEAT := Vector3(SIDE,-.273,-.232)
## Eye point in the part frame (Godot axes: +Z is the hatch / window side).
const EYES := {"pilot": Vector3(0,.17,-.06), "passenger": Vector3(0,.1,-.12), "horizon":Vector3(0,-.851,-.963), "lounge": Vector3(0,.126,-.494),
	"duo": Vector3(SIDE,.19,-.19)}
## Head lean toward the look direction, so a Chubz can peer out of a porthole.
const LEAN := {"pilot": .09, "passenger": .2, "horizon":.09,"lounge": .11, "duo": .09}
const YAW_LIMIT := {"pilot": 1.45, "passenger": 1.95, "horizon":2.55,"lounge": 2.15, "duo": 1.9}
const PITCH_LIMIT := Vector2(-.95,.85)
const FOV := 74.0
## [position, colour, energy, range] of the lamps inside each cabin.
const Props = preload("res://scripts/props.gd")
const LIGHTS := {
	"pilot": [[Vector3(0,.36,.05),"ffd9a8",.62,1.35],[Vector3(0,-.28,-.1),"8fe8ff",.16,.8]],
	"passenger": [[Vector3(0,.33,.05),"ffd9a8",.62,1.35],[Vector3(0,-.28,-.1),"ffb48a",.18,.8]],
	"lounge": [[Vector3(0,.48,0),"ffdcae",.80,2.1],[Vector3(0,-.42,0),"8fe8ff",.18,1.2]],
	"duo": [[Vector3(.36,.44,-.12),"ffdcae",.50,1.5],[Vector3(-.36,.44,-.12),"ffdcae",.50,1.5],[Vector3(0,-.34,.05),"8fe8ff",.20,1.2]],
	# Dome, arcade and greenhouse each colour their own side of the room.
	"horizon": [[Vector3(0,1.15,0),"ffe2bd",.38,3.9],[Vector3(0,-.75,0),"ffe9d2",.12,2.6],
		[Vector3(.82,.18,0),"ff7fd0",.28,1.3],[Vector3(-.85,.62,0),"ff9ae0",.26,1.1]],
}

var flight: Node
var camera := Camera3D.new()
var active: bool = false
var kind: String = ""
var body: RigidBody3D
var exterior: Node3D
var interior: Node3D
const Kit = preload("res://scripts/social/kit.gd")
const Chubz = preload("res://scripts/chubz/chubz.gd")
var seat_prop:Node3D
var seat_item:=0
var gloom := 0.0               # 0 lights on .. 1 out
var shade := 0.0
var glows: Array = []          # [material, energy]
var fuse: StandardMaterial3D
var emergency: OmniLight3D
var opposite: Chubz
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
	# v0.0.30.6: place the camera before launch.gd's _process reads it for the
	# sky (planet seen from orbit) and the terrain rings. They used last frame's
	# eye: up to 520 m off right after a floating-origin shift, so the planet
	# twitched in the window several times a second in orbit.
	process_priority = -10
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
	return {"kind":module_id if module_id in ["lounge","horizon","duo"] else boarding.seat,"body":where.body,"index":where.index}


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
	if kind=="duo": preload("res://scripts/flight/duo_screen.gd").fit(interior,flight)
	if kind in ["lounge","horizon","duo"]:
		if kind=="lounge": add_poster(interior)
		opposite = Chubz.new()
		opposite.name = "Seatmate"
		opposite.seated = true
		seat_item=0
		seat_prop=null
		interior.add_child(opposite)
		opposite.scale = Vector3.ONE*(.42 if kind=="horizon" else .36)
		var second: bool = (flight.boarding.seat_uid & RocketStack.OPPOSITE)!=0
		opposite.position = Vector3(0,-.335,-.533 if second else .533)
		opposite.rotation.y = 0 if second else PI
		if kind=="duo":                    # beside him, looking the same way
			opposite.position = DUO_SEAT if second else DUO_SEAT*Vector3(-1,1,1)
			opposite.rotation.y = 0.
		if kind=="horizon": opposite.position=Vector3(0,-1.34,-1.025 if second else 1.025)
	for mesh in interior.find_children("*","GeometryInstance3D",true,false):
		mesh.layers = 1 | INTERIOR_LAYER
		# The walls are one-sided: without this the sun shines through them.
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	light_cabin(interior,kind)
	_own_glows()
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


## Cabin lights reach the interior only: the sun and the hull lamps stay outside.
static func light_cabin(cabin: Node3D, module: String) -> void:
	for row in LIGHTS[module]:
		var lamp := Props.lamp(cabin,row[0],Color(row[1]),row[3],row[2])
		lamp.omni_attenuation = .8
		lamp.light_cull_mask = INTERIOR_LAYER
		lamp.light_specular = .35
		lamp.set_meta("energy",row[2])


## Fuse box of the Horizon: a small door with a lamp, green or a blinking red.
static func add_fuse_box(cabin: Node3D) -> StandardMaterial3D:
	var at: Vector3 = preload("res://scripts/flight/faults.gd").FUSE
	var box := Node3D.new()
	box.name = "FuseBox"
	cabin.add_child(box)
	box.position = at
	box.rotation.y = atan2(-at.x,-at.z)
	var shell := Props.paint(Color("#e0dccd"),.45,.1)
	var trim := Props.paint(Color("#f0692a"),.45,.1)
	var dark := Props.paint(Color("#27323b"),.5,.3)
	Props.box(box,Vector3(.24,.30,.07),Vector3.ZERO,trim)
	Props.box(box,Vector3(.205,.265,.075),Vector3(0,0,.004),shell)
	Props.box(box,Vector3(.03,.07,.02),Vector3(.075,-.01,.048),dark)
	for i in 3: Props.box(box,Vector3(.09,.012,.01),Vector3(-.03,-.05-.028*i,.043),dark)
	var tag := Props.tag(box,"FUSES",Vector3(-.02,.045,.0435),48,.00062,0)
	tag.modulate = Color("#27323b")
	var lamp := Props.lit(Props.paint(Color("#5dff9a")),Color("#5dff9a"),2.0)
	var bulb := SphereMesh.new()
	bulb.radius = .019
	bulb.height = .038
	Props.mesh(box,bulb,Vector3(-.03,.098,.044),lamp)
	for m in box.find_children("*","GeometryInstance3D",true,false): m.layers = 1|INTERIOR_LAYER
	return lamp


## Career: the lamps of a broken Horizon flicker out, one red emergency light stays.
func _dim(delta: float) -> void:
	if kind!="horizon" or not flight.faults: return
	var out: bool = flight.faults.lights_out(flight.boarding.seat_uid)
	gloom = move_toward(gloom,float(out),delta*1.6)
	if gloom==shade and not out: return
	shade = gloom
	var left := 1.0-gloom
	if gloom>0. and gloom<1.: left *= .35+.65*float(sin(gloom*61.)>.1)
	for node in interior.get_children():
		if node is OmniLight3D and node.has_meta("energy"): node.light_energy = float(node.get_meta("energy"))*left
	for m in glows: m[0].emission_energy_multiplier = m[1]*lerpf(.03,1.,left)
	if not is_instance_valid(emergency):
		emergency = Props.lamp(interior,Vector3(0,1.2,0),Color("#ff3a24"),3.4,0.)
		emergency.light_cull_mask = INTERIOR_LAYER
	var pulse := .5+.5*sin(Time.get_ticks_msec()*.0042)
	emergency.light_energy = gloom*(.10+.16*pulse)
	fuse.albedo_color = Color("#ff3a24") if out else Color("#5dff9a")
	fuse.emission = fuse.albedo_color
	fuse.emission_energy_multiplier = 1.+7.*pulse*float(out)


## Own copies of the glowing materials, so one dark cabin does not dim the next.
func _own_glows() -> void:
	glows.clear()
	gloom = 0.
	shade = 0.
	if kind!="horizon": return
	fuse = add_fuse_box(interior)
	var copies := {}
	for mesh in interior.find_children("*","MeshInstance3D",true,false):
		if mesh.get_parent().name=="FuseBox" or not mesh.mesh: continue
		for i in mesh.mesh.get_surface_count():
			var m := mesh.get_active_material(i) as StandardMaterial3D
			if not m or not m.emission_enabled or m.resource_name=="": continue
			if not copies.has(m):
				copies[m] = m.duplicate()
				glows.append([copies[m],m.emission_energy_multiplier])
			mesh.set_surface_override_material(i,copies[m])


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
	_dim(delta)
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
			camera.global_transform=frame*_to_screen(Transform3D(Basis(Vector3.UP,dir.x)*Basis(Vector3.RIGHT,dir.y),at))
			return
		var sitting:=Transform3D(view,eye)
		if flight.boarding.seat_uid & RocketStack.OPPOSITE: sitting=sitting.rotated(Vector3.UP,PI)
		camera.global_transform=frame*_to_screen(sitting)
		return
	if kind in ["lounge","duo"]:
		var other_uid: int = flight.boarding.seat_uid ^ RocketStack.OPPOSITE
		opposite.visible = flight.boarding.taken.has(other_uid) and flight.jobs.seat_uid!=other_uid and not (flight.net and other_uid in flight.net.eva_crew.values())
		if opposite.visible and flight.net and flight.social:
			_seat_pose(flight.net.seats.get(other_uid,0))
		if flight.boarding.seat_uid & RocketStack.OPPOSITE:
			if kind=="lounge": frame = frame.rotated_local(Vector3.UP,PI)
			else: eye.x -= 2.*SIDE
	camera.global_transform = frame*Transform3D(view,eye)


## Step up to the Buddy Beat screen while playing.
func _to_screen(from:Transform3D) -> Transform3D:
	var beat=flight.cabin.beat
	return from.interpolate_with(beat.stand(),smoothstep(0.,1.,beat.zoom)) if beat.zoom>0 else from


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
	var move:Array=social.moves.get(peer,[0,-99.])
	var elapsed:float=social.clock-move[1]
	var id:int=move[0] if elapsed<Kit.length(move[0]) else 0
	var item:int=social.held(peer)
	if item not in [1,4,5]: item=0
	if item!=seat_item:
		if seat_prop: seat_prop.queue_free()
		seat_item=item
		seat_prop=Kit.prop(item) if item else null
		if seat_prop:
			opposite.hands[1].add_child(seat_prop)
			seat_prop.position=Vector3(0,-.135,-.03)
	if seat_prop: seat_prop.visible=not id or id in [12,13]
	opposite.action=id
	opposite.played=elapsed
	opposite.equipped=seat_prop!=null and seat_prop.visible
	var view=flight.flight_hud.crew_panel.portrait(peer)
	opposite.mood=view.mood if view else "IDLE"
	opposite.animate(get_process_delta_time())
	if seat_prop: seat_prop.basis=opposite.hands[1].basis.orthonormalized().inverse().scaled_local(Vector3.ONE*.72)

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
	opposite.seated=not walking
	_seat_pose(peer)
