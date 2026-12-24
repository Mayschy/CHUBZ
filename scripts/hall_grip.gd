extends Node
## Resolves hand contacts and advances carrying, turning and towing.

signal notice_requested(text: String, tint: Color)

var hall: HallSession
var grip_yaw: float = 0.0
var toss_flip: bool = false
var pending_turn: int = 0
var release_points: Array = []
var grip_centre: Vector3 = Vector3.ZERO
var tow_offset: Transform3D = Transform3D()


# ---------------------------------------------------------------- carrying and snapping

# Only refine the broad physics hit on button-down. Both contacts live
# in body space so neither glove slides when the body trails a turn.
func surface_contacts(body: Node3D, hit: Vector3, eye: Camera3D = null) -> Array:
	if eye == null:
		eye = hall.player.camera
	var origin: Vector3 = eye.global_position
	var side: Vector3 = eye.global_basis.x
	var targets := [hit,hit+side*.36,hit-side*.36,hit+side*.18,hit-side*.18]
	var nearest := [INF,INF,INF,INF,INF]
	var points := targets.duplicate()
	for mesh in body.find_children("*","MeshInstance3D",true,false):
		var faces: PackedVector3Array = mesh.mesh.get_faces()
		var start: Vector3 = mesh.to_local(origin)
		for j in targets.size():
			if j>1 and nearest[j-1]<INF and points[j-1].distance_to(points[0])<.65:
				break
			var dir: Vector3 = (mesh.to_local(targets[j])-start).normalized()
			for k in range(0,faces.size(),3):
				var point = Geometry3D.ray_intersects_triangle(start,dir,faces[k],faces[k+1],faces[k+2])
				if point != null:
					var world: Vector3 = mesh.to_global(point)
					var distance := origin.distance_squared_to(world)
					if distance < nearest[j]:
						nearest[j] = distance
						points[j] = world
	for j in [1,2,3,4]:
		if nearest[j] < INF and points[j].distance_to(points[0]) < .65:
			return [body.to_local(points[j]),body.to_local(points[0])] if j%2==1 else [body.to_local(points[0]),body.to_local(points[j])]
	# On very narrow handles stack the second mitt behind the first.
	var support: Vector3 = points[0].move_toward(origin,.19)+side*.11
	return [body.to_local(support),body.to_local(points[0])]


func pulling() -> bool:
	return hall.carried!=null or hall.towing


func hand_point(index: int) -> Vector3:
	var point: Vector3 = (hall.carried if hall.carried else hall.gantry).to_global(hall.contacts[index])
	if hall.toss <= 0: return point
	var t := hall.toss/hall.TOSS_TIME
	var spread := sin(PI*t)
	var palm: Vector3 = hall.player.camera.to_global(Vector3((1-2*index)*(.34+.31*spread),-.38-.23*spread,-1.03))
	if t<.5:
		return release_points[index].lerp(palm,smoothstep(.04,.37,t))
	if hall.caught: point.y += hall.carried.get_child(0).position.y
	return palm.lerp(point,smoothstep(.76,1.,t))


func start_toss(flip: bool) -> void:
	if not hall.carried: return
	if hall.toss>0:
		pending_turn = 2 if flip else 1
		return
	release_points = [hand_point(0),hand_point(1)]
	grip_centre = (hall.contacts[0]+hall.contacts[1])*.5
	toss_flip = flip
	hall.caught = false
	hall.toss = .0001
	hall.ghost.visible = false
	hall.snap_hit = {}


func finish_turn() -> void:
	if hall.caught: return
	hall.caught = true
	var yaw := turn_part(hall.carried,toss_flip)
	grip_yaw += yaw
	hall.carried.rotation.y += yaw
	animate(hall.carried,0,false,false)


## How a loose part lies, see RocketPart.tilt().
static func tilt_of(part: Node) -> int:
	return 2 if part.get_meta("flipped",false) else int(part.get_meta("tilt",0))


## Quarter turns of one T: onto its side, or straight on its head if it can not lie.
static func tilt_step(part: Node) -> int:
	return 1 if RocketPart.can_lie(part.get_meta("id")) else 2


## T (`over`) lays the part on its next side, R turns it around its own axis. Returns the yaw the body takes.
static func turn_part(part: Node3D, over: bool) -> float:
	var roll := int(part.get_meta("roll",0))
	var yaw := 0
	if over:
		var now := posmod(tilt_of(part)+tilt_step(part),4)
		part.set_meta("flipped",now==2)
		part.set_meta("tilt",now%2*now)
		if now%2==0:
			yaw = roll if now==0 else -roll
			part.set_meta("roll",0)
	elif tilt_of(part)%2: part.set_meta("roll",(roll+1)%4)
	else: yaw = 1
	part.set_meta("turn",fposmod(part.get_meta("turn")+yaw,4.))
	return yaw*PI/2


## Model and collider of a loose part as its metas say.
static func settle(part: Node3D) -> void:
	var pose := Quaternion(Vector3.RIGHT,tilt_of(part)*PI/2)*Quaternion(Vector3.UP,part.get_meta("roll",0)*PI/2)
	part.get_child(0).quaternion = pose
	part.get_child(0).position = Vector3.ZERO
	if part.get_child_count()>1 and part.get_child(1) is CollisionShape3D: part.get_child(1).quaternion = pose


## The toss of a part at t = 0..1: spin in the air, regrip, land in the hands.
static func animate(part: Node3D, t: float, flip: bool, caught: bool) -> void:
	var model: Node3D = part.get_child(0)
	if t <= 0:
		settle(part)
		return
	var spin := 0. if caught else smoothstep(.16, .76, t)
	var tilt := tilt_of(part)
	var pitch: float = tilt + (tilt_step(part) * spin if flip else 0.)
	var roll := Quaternion(Vector3.UP, (part.get_meta("roll", 0) + (spin if not flip and tilt % 2 else 0.)) * PI / 2)
	var yaw := Quaternion(Vector3.UP, spin * PI / 2 if not flip and tilt % 2 == 0 else 0.)
	model.quaternion = yaw * Quaternion(Vector3.RIGHT, pitch * PI / 2) * roll
	model.position = Vector3(0, .76 * 4 * t * (1. - t) - .15 * sin(PI * minf(1., t / .22)), 0)


func toss_step(dt: float) -> void:
	hall.toss = minf(hall.toss+dt,hall.TOSS_TIME)
	var t := hall.toss/hall.TOSS_TIME
	if not hall.caught and t>=.76:
		finish_turn()
		# Recast from the player's side after rotation, avoiding crossed arms.
		var aim := hall.carried.global_position
		aim.y += grip_centre.y
		hall.contacts = surface_contacts(hall.carried,aim)
		grip_centre = (hall.contacts[0]+hall.contacts[1])*.5
	animate(hall.carried,t,toss_flip,hall.caught)
	if t>=1.:
		hall.toss = 0.
		animate(hall.carried,0,false,false)
		if pending_turn:
			var flip := pending_turn==2
			pending_turn = 0
			start_toss(flip)


func begin_carry(body: RigidBody3D,hit := Vector3.INF) -> void:
	if hall.carried:
		end_carry()
	hall.carried = body
	body.gravity_scale = 0.0
	body.linear_velocity = Vector3.ZERO
	body.collision_mask = hall.FLOOR_LAYER | hall.FREE_LAYER | hall.ATTACHED_LAYER | hall.GANTRY_LAYER | hall.RAIL_LAYER | 8
	hall.contacts = surface_contacts(body,hit) if hit.is_finite() else [Vector3.ZERO,Vector3.ZERO]
	grip_yaw = body.rotation.y-hall.player.rotation.y
	hall.carry_distance = 1.85


func end_carry() -> void:
	if not hall.carried:
		return
	if hall.toss>0:
		finish_turn()
		hall.carried.get_child(0).position = Vector3.ZERO
		hall.toss = 0.
		pending_turn = 0
	var body := hall.carried
	hall.carried = null
	hall.ghost.visible = false
	body.gravity_scale = 1.0
	body.collision_mask = hall.FLOOR_LAYER | hall.ATTACHED_LAYER | hall.FREE_LAYER | hall.RAIL_LAYER | hall.GANTRY_LAYER | 8
	if hall.net and hall.net.carry.held(body):
		return
	var hit := hall.assembly.best_snap(body)
	if not hit.is_empty():
		hall.assembly.attach(body,hit)
	elif hall.snap_blocked != "":
		notice_requested.emit(hall.snap_blocked,SetDressing.WARNING)

static func pull_velocity(offset: Vector3, mass_kg: float) -> Vector3:
	var effort := clampf(sqrt(mass_kg/1500.0),0,1)
	return (offset*lerpf(16,10,effort)).limit_length(lerpf(22,10,effort))


func carry_step(dt: float) -> void:
	if not hall.carried:
		return
	var camera: Camera3D = hall.player.camera
	var part: RocketPart = Workshop.CATALOG[hall.carried.get_meta("id")]
	var effort := clampf(sqrt(hall.carried.mass/1500.0),0,1)
	var yaw := wrapf(hall.player.rotation.y+grip_yaw-hall.carried.rotation.y,-PI,PI)
	var rate := lerpf(23,13,effort)
	var spin := lerpf(hall.carried.angular_velocity.y,clampf(yaw*10,-6,6),1-exp(-rate*dt))
	hall.carried.angular_velocity = Vector3.UP*spin
	if hall.toss>0: toss_step(dt)
	var centre: Vector3 = grip_centre if hall.toss>0 else (hall.contacts[0]+hall.contacts[1])*.5
	var target := camera.global_position-camera.global_basis.z*hall.carry_distance-camera.global_basis.y*.38
	target -= hall.carried.global_basis*centre
	target.y = maxf(target.y,(part.radius if tilt_of(hall.carried)%2 else part.height*.5)*hall.K+.12)
	var wish := pull_velocity(target-hall.carried.global_position,hall.carried.mass)
	hall.carried.linear_velocity = hall.carried.linear_velocity.lerp(wish,1-exp(-rate*dt))
	if hall.toss>0: return
	hall.snap_hit = hall.assembly.best_snap(hall.carried)
	hall.ghost.visible = false
	if not hall.snap_hit.is_empty():
		hall.assembly.show_ghost(String(hall.carried.get_meta("id")),hall.snap_hit)

# ---------------------------------------------------------------- scissor lift (gantry)


func begin_tow(hit := Vector3.INF) -> void:
	if hall.crane.on_gantry():
		notice_requested.emit("Step off the lift to pull it",SetDressing.WARNING)
		return
	hall.towing = true
	var grip: Vector3 = hall.gantry.to_local(hit) if hit.is_finite() else Vector3.ZERO
	hall.contacts = [grip,grip-hall.gantry.global_basis.inverse()*hall.player.camera.global_basis.x*.32]
	tow_offset = hall.player.global_transform.affine_inverse() * hall.gantry.global_transform


func end_tow() -> void:
	hall.towing = false


func tow_step() -> void:
	hall.player.tow_slow = 1.0
	if not hall.towing or hall.net and Session.is_client():
		return
	if hall.player.global_position.distance_to(hall.gantry.global_position) > 16.0:
		end_tow()
		return
	pull(hall.player,tow_offset)


## `body` drags the lift along; with the deck up both go slowly.
func pull(body: CharacterBody3D,offset: Transform3D) -> void:
	var goal: Transform3D = body.global_transform * offset
	var top: float = hall.gantry.tow_speed()
	body.tow_slow = minf(1.0,top / body.WALK)
	hall.gantry.towed = .3
	var delta := goal.origin - hall.gantry.global_position
	delta.y = 0.0
	hall.gantry.linear_velocity = Vector3(delta.x * 7.0,hall.gantry.linear_velocity.y,delta.z * 7.0).limit_length(top)
	var yaw := wrapf(goal.basis.get_euler().y - hall.gantry.rotation.y,-PI,PI)
	hall.gantry.angular_velocity = Vector3(0,clampf(yaw * 5.0,-top * .45,top * .45),0)
	hall.gantry.sleeping = false
