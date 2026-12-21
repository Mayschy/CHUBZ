extends CharacterBody3D
## First-person Chubz. Movement is deliberately a little loose (smoothed
## acceleration, slow turning of momentum) but bounded and stable.

const Grip = preload("res://scripts/hall_grip.gd")
const World = preload("res://scripts/flight/world.gd")
const PIP = preload("res://assets/models/pip.glb")
const CLIMB_SPEED := 3.4
const SWIM_SPEED := 1.85
const FLOAT_DEPTH := .48
const WALK := 6.0
const RUN := 10.5
const JUMP := 6.0
const GRAVITY := 22.0
const EYE := 1.45
const BODY_LAYER := 1 << 19

var suit: Node3D
var arms: Array = []
var gloves: Array = []
var elbows: Array = []
var feet: Array = []
var features: Array = []
var lips: Array = []
var emotion: int = 0
var mood_time: float = 0.0
var phase: float = 0.0
var head := Node3D.new()
var camera := Camera3D.new()
var last_step := Vector3.ZERO
var active: bool = true
var grip: Grip
var hall_mode: bool = true
var lake_world: World
var swimming: bool = false
var climbing: bool = false
var ladder_cooldown: float = 0.0
var look_x: float = 0.0
var forced_move: Vector2 = Vector2.ZERO   # test hook: replaces keyboard input when non-zero
var forced_jump: bool = false
var forced_run: bool = false
## Online only. `remote`: a host-side body driven by a client's forced_* input.
## `puppet`: a client-side body placed by host state, never simulated locally.
var remote: bool = false
var puppet: bool = false
## v18 jetpack: scripts/flight/jetpack.gd, attached outside the rocket only.
var jetpack: Node3D = null
# v18 cargo: a carried crate slows the walk and holds both gloves (scripts/cargo/cargo_yard.gd).
var carry_slow: float = 1.0
var cargo_hands: Array = []
var holding_rail := false


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1 | 2 | 4 | 16 | 32
	floor_max_angle = deg_to_rad(52)
	floor_constant_speed = true
	floor_block_on_wall = false
	floor_snap_length = .4
	var shape := CapsuleShape3D.new()
	shape.radius = .42
	shape.height = 1.75
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = .875
	add_child(collider)
	head.position.y = EYE
	add_child(head)
	camera.fov = 78
	camera.near = .05
	camera.far = 400
	camera.cull_mask = 0xFFFFF & ~BODY_LAYER
	head.add_child(camera)
	camera.current = true
	suit = PIP.instantiate()
	suit.rotation.y = PI
	add_child(suit)
	for side in [-1,1]:
		var arm := Node3D.new()
		arm.position = Vector3(side*.50,.77,0)
		suit.add_child(arm)
		arms.append(arm)
		var glove := Node3D.new()
		glove.position.y = -.24
		suit.add_child(glove)
		var elbow := Node3D.new()
		suit.add_child(elbow)
		elbows.append(elbow)
		glove.position += arm.position
		gloves.append(glove)
		var foot := Node3D.new()
		foot.position = Vector3(side*.23,.26,0)
		suit.add_child(foot)
		feet.append(foot)
	for mesh in suit.find_children("*","MeshInstance3D",true,false):
		var id := String(mesh.name).split(".")[0].split("_")[0].split(" ")[0]
		var side := int(mesh.position.x>0)
		if id in ["Glove","Hand","Cuff","Finger","Thumb"]:
			mesh.reparent(gloves[side])
		elif id in ["Shoulder","Sleeve"]:
			# Reuse the tailored fabric and its folds for the extension.
			if id=="Sleeve" and mesh.get_aabb().size.y>.15:
				var extension := MeshInstance3D.new()
				extension.mesh = mesh.mesh
				var bounds := extension.get_aabb()
				extension.scale = Vector3(.84,1.04/bounds.size.y,.84)
				extension.position.y = .02-bounds.end.y*extension.scale.y
				elbows[side].add_child(extension)
			mesh.reparent(arms[side])
		elif id in ["Toe","Boot","Tread","Sole"]:
			mesh.reparent(feet[side])
		else:
			mesh.layers = BODY_LAYER
		if id in ["Eye","Brow","Cheek","Mouth","Catchlight"]:
			features.append([mesh,id,mesh.scale,mesh.position,mesh.rotation.z])

	# A segmented lip follows the curve of the face under the visor.
	Kit.patch(suit,BODY_LAYER)
	thumb_tip=Kit.bit(suit,Vector3(.1,.253,.107),Vector3.ZERO,Color("263344"),1)
	thumb_tip.hide()
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color("#171a27")
	var lip := SphereMesh.new()
	lip.radius = .013
	lip.height = .026
	lip.radial_segments = 10
	lip.rings = 5
	lip.material = ink
	for i in 19:
		var bead := MeshInstance3D.new()
		bead.mesh = lip
		bead.layers = BODY_LAYER
		suit.add_child(bead)
		lips.append(bead)


const Kit = preload("res://scripts/social/kit.gd")
var action := 0
var played := 3.
var equipped := 0
var prop: Node3D
var shove := Vector3.ZERO
var partner:Node3D
var thumb_tip: MeshInstance3D

func equip(id: int) -> void:
	if equipped==id: return
	equipped=id
	if is_instance_valid(prop): prop.queue_free()
	prop=null
	if id:
		prop=Kit.prop(id)
		gloves[1].add_child(prop)
		prop.position=Vector3(0,-.14,.056)
		prop.scale=Vector3.ONE*(.61 if id==1 else .76)

func perform(id: int) -> void:
	action=id
	played=0
	if id<Kit.FACE.size(): emote(Kit.FACE[id])


func emote(index: int) -> void:
	emotion = index
	mood_time = 3.2


func _process(dt: float) -> void:
	played += dt/maxf(1.,Engine.time_scale)
	var blend := Kit.weight(played)
	thumb_tip.hide()
	if played>=2.35: action=0
	mood_time = maxf(0,mood_time-dt)
	if mood_time<=0: emotion = 0
	var level := level_basis().transposed()*velocity
	var speed := Vector2(level.x,level.z).length()
	var step := minf(1,speed/WALK) if is_on_floor() or puppet else minf(1,absf(level.y)*.5) if climbing else 0.0
	if swimming:
		step = clampf(speed*.35,.25,1.0)
	phase = fmod(phase+dt*(6+speed*1.12),TAU)
	var pulling: bool = hall_mode and grip.pulling()
	var hugging := holding_rail or cargo_hands.size()==2   # v18 cargo
	if is_instance_valid(prop): prop.visible=not hugging and not pulling and (action==0 or action>=12)
	var weight := 1-exp(-14*dt)
	var bounce := absf(sin(phase))*step*.065
	var joy := float(emotion==3)*absf(sin(mood_time*6))
	var giggle := float(emotion==1)*sin(mood_time*21)
	suit.position.y = bounce+.105*joy+.016*giggle
	suit.rotation.z = .085*sin(phase)*step+.05*giggle+.085*float(emotion==2)
	head.position.y = EYE+bounce*.32
	# The hall disables engine interpolation. Blend only local translation,
	# leaving the mouse, animation and already smoothed network puppets alone.
	if hall_mode and not puppet and not remote and get_tree().physics_interpolation:
		camera.position = head.global_basis.inverse() * last_step * (Engine.get_physics_interpolation_fraction() - 1.0)
	for i in 2:
		var side := i*2-1
		var stride := side*sin(phase)*step
		var foot: Node3D = feet[i]
		foot.position.z = .13*stride+.075
		foot.position.y = .26+.11*maxf(0,side*cos(phase))*step
		foot.rotation.x = -.32*stride
		var arm: Node3D = arms[i]
		var swing := .72*stride-.25-.45*joy-.25*giggle
		if swimming:
			swing = 1.0+.85*stride
		var glove: Node3D = gloves[i]
		var elbow: Node3D = elbows[i]
		var pose := Basis.from_euler(Vector3(swing,0,side*(.18+joy*1.35)))
		elbow.visible = false
		if pulling or hugging:
			var tip: Vector3
			if holding_rail:
				# The handhold and suit share a moving parent. Never cache a
				# world-space grip across network updates or origin shifts.
				var bar := Vector3.RIGHT*(.154 if i==0 else -.154)
				tip = (transform*suit.transform).affine_inverse()*bar
			else:
				tip = suit.to_local(cargo_hands[i] if hugging else grip.hand_point(i))
			var reach := tip-arm.position
			if reach.length()>.55:
				var joint := arm.position+reach*.37+Vector3(side*.22,-.29,0)
				var axis := (joint-tip).normalized()
				var front := Vector3.RIGHT.cross(axis).normalized()
				if front.is_zero_approx(): front = Vector3.FORWARD
				glove.basis = Basis(axis.cross(front),axis,front)
				glove.position = tip+axis*.205
				elbow.visible = true
				elbow.position = joint
				elbow.basis = glove.basis.scaled_local(Vector3(1,joint.distance_to(glove.position),1))
				var upper := joint-arm.position
				arm.basis = Basis(Quaternion(Vector3.DOWN,upper.normalized())).scaled_local(Vector3(1,upper.length()/.228,1))
				continue
			# A very close contact (e.g. the tow handle beside the player).
			glove.basis = pose
			glove.position = tip+pose.y*.205
			arm.basis = pose
			continue
		if i==1 and equipped:
			pose=Basis.from_euler(Vector3(-1.32,0,-.19))
		if action and (i==1 or action<=4 or action==10):
			pose=pose.slerp(Kit.pose(action,played,side),blend)
		arm.basis=pose
		glove.basis=pose
		glove.position=arm.position-pose.y*.24
		if i==1:
			if prop: prop.basis=pose.inverse()
			if action in [6,9,11]:
				var goal := Vector3(.32,1.31,.38) if action==6 else (Vector3(.095,1.19,.47) if action==9 else Vector3(.38,1.18,.57))
				if action==11 and is_instance_valid(partner):
					var middle:Vector3=(global_position+partner.global_position)*.5
					goal=suit.to_local(middle)+Vector3.UP*1.23
					goal=arm.position+(goal-arm.position).limit_length(.94)
				glove.position=glove.position.lerp(goal,blend)
				var link := arm.position-glove.position
				arm.basis=Basis(Quaternion(Vector3.UP,link.normalized())).scaled_local(Vector3(1,minf(1.48,link.length()/.24),1))
				elbow.visible=true
				elbow.position=arm.position
				elbow.basis=Basis(Quaternion(Vector3.UP,link.normalized())).scaled_local(Vector3(1,link.length(),1))
			if action in [7,8]:
				glove.rotate_object_local(Vector3.UP,blend*(1.55 if action==7 else -1.55))
				var sign_y:=1 if action==7 else -1
				thumb_tip.visible=blend>.35
				thumb_tip.position=glove.position+Vector3(-.065,.164*sign_y*blend,.126)
				thumb_tip.rotation.z=.21*sign_y

	for i in lips.size():
		var x := (i-9)/9.0
		var curve: float = [.006,.034,-.033,.046,-.012][emotion]
		lips[i].position = Vector3(.076*x,1.065+curve*x*x,.349-.006*x*x)
	for item in features:
		var mesh: MeshInstance3D = item[0]
		var side := signf(mesh.position.x)
		var target: Vector3 = item[2]
		var pos: Vector3 = item[3]
		var roll: float = item[4]
		match item[1]:
			"Eye","Catchlight":
				target.y *= [1.,.28,1.14,.72,.68][emotion]
				if emotion==2: pos.y -= .019
			"Brow":
				roll += side*[0.,.2,-.55,.13,.61][emotion]
				pos.y += [0.,.013,0.,.03,-.023][emotion]
			"Mouth":
				mesh.visible = emotion==1
				target.x *= 1.62
				target.y *= [0.31,1.18,.55,.72,.34][emotion]
			"Cheek": target *= 1.24 if emotion in [1,3,4] else 1.
		mesh.scale = mesh.scale.lerp(target,weight)
		mesh.position = mesh.position.lerp(pos,weight)
		mesh.rotation.z = lerpf(mesh.rotation.z,roll,weight)


func _unhandled_input(event: InputEvent) -> void:
	if not active or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		turn(event.relative)


func turn(relative: Vector2) -> void:
	var nav := get_node_or_null("/root/Navigation")
	var sens: float = [.55,1.,1.6,2.4][nav.options.sensitivity] if nav else 1.0
	var flip: float = -1.0 if nav and nav.options.invert else 1.0
	rotation.y -= relative.x * .0026 * sens
	look_x = clampf(look_x - relative.y * .0026 * sens * flip,-1.45,1.45)
	head.rotation.x = look_x


func direction() -> Vector2:
	if forced_move != Vector2.ZERO:
		return forced_move
	var d := Vector2.ZERO
	if active:
		d.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		d.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	return d.limit_length(1.0)


# Measure in the local frame so the same rungs work at both workshop and pad scale.
func reachable_ladder() -> Node3D:
	if ladder_cooldown>0 or not (active or remote): return null
	var torso := global_position+global_basis.y*.86
	for rail in get_tree().get_nodes_in_group("chubz_ladder"):
		if not rail.is_inside_tree() or not rail.is_visible_in_tree(): continue
		var point: Vector3 = rail.to_local(torso)
		# v0.0.21: 1.05 (was .92) bridges a short gap between ladder runs (Hopper adapter).
		# Keep hold across the recessed rungs of an adapter.
		if point.x<0 or point.x>(.82 if climbing else .62) or absf(point.z)>.34 or absf(point.y)>1.05: continue
		if global_basis.z.normalized().dot(rail.global_basis.x.normalized())>.35:
			return rail
	return null


## Orientation of "level ground" for this body. Identity in the hall and on the
## pad; on remote ground Chubz lives in a frame squared to local gravity, so the
## loose movement below is computed in that frame and converted for the solver.
func level_basis() -> Basis:
	var parent := get_parent_node_3d()
	return parent.global_basis.orthonormalized() if parent else Basis()


func slide(level: Basis) -> void:
	# A level walk on a tilted planet frame can round to a tiny upward
	# velocity in world space. Keep the floor contact unless actually jumping.
	var stick := lake_world and is_on_floor() and velocity.y <= 0.0 and not climbing and not swimming
	velocity = level*velocity
	up_direction = level.y
	move_and_slide()
	if stick and not is_on_floor():
		apply_floor_snap()
	velocity = level.transposed()*velocity


func _physics_process(delta: float) -> void:
	if puppet:
		return
	var level := level_basis()
	velocity = level.transposed()*velocity
	if jetpack: jetpack.step(delta)   # v18 jetpack: thrust before walk, jump and gravity
	var before := global_position
	_move(delta,level)
	last_step = global_position - before
	if last_step.length_squared() > 1.0:
		last_step = Vector3.ZERO   # respawn
	velocity = level*velocity


func _move(delta: float, level: Basis) -> void:
	var d := direction()
	var unit := 1.0 if hall_mode else .5
	ladder_cooldown = maxf(0,ladder_cooldown-delta)
	var jump := active and (Input.is_physical_key_pressed(KEY_SPACE) or forced_jump) or remote and forced_jump
	var rail := reachable_ladder() if climbing or d.y!=0 else null
	var depth: float = Terrain.SEA-lake_world.altitude(global_position) if lake_world else 0.0
	swimming = depth>FLOAT_DEPTH-.04 and (not is_on_floor() or depth>FLOAT_DEPTH)
	if lake_world:
		floor_snap_length = 0.0 if swimming else .4
	# Back away from a submerged rung instead of climbing down into the lake.
	if rail and absf(d.x)<.5 and not jump and not (swimming and d.y>0):
		swimming = false
		climbing = true
		var outward := level.transposed()*rail.global_basis.x.normalized()
		# Keep a comfortable distance from the rungs.
		var gap: float = rail.to_local(global_position+global_basis.y*.86).x
		var grip := .18 if rail.has_meta("stand_off") else .22
		velocity = -d.y*Vector3.UP*CLIMB_SPEED*unit-outward*.6*unit*clampf((gap-grip)*5.0,-1.0,1.0)
		slide(level)
		return
	if climbing:
		climbing = false
		ladder_cooldown = .28
		if jump: velocity = level.transposed()*global_basis.z*3.0+Vector3.UP*JUMP*unit
	var run := active and Input.is_physical_key_pressed(KEY_SHIFT) or remote and forced_run
	# v0.0.21: on the planet (half speed scale) Shift runs twice as fast as before.
	var wish := (transform.basis * Vector3(d.x,0,d.y)) * ((RUN*(1.0 if hall_mode else 2.0)) if run else WALK) * carry_slow   # v18 cargo
	var flat := Vector2(velocity.x,velocity.z)
	var goal := Vector2(wish.x,wish.z)
	if swimming:
		goal = goal.limit_length(SWIM_SPEED)
	# Loose feel: lazy acceleration, a bit more slide when stopping than when starting.
	var rate := 9.0 if d != Vector2.ZERO else 5.0
	flat = flat.lerp(goal,1.0 - exp(-rate * delta))
	flat += Vector2(shove.x,shove.z)
	shove=Vector3.ZERO
	velocity.x = flat.x
	velocity.z = flat.y
	if swimming:
		# Damped buoyancy keeps the eyes above the lake, even after a jump.
		var target := clampf((depth-FLOAT_DEPTH)*9.0,-.5,3.0)
		velocity.y = lerpf(maxf(velocity.y,-.75),target,1.0-exp(-14.0*delta))
	elif is_on_floor():
		velocity.y = 0.0
		if jump:
			velocity.y = JUMP*unit
	else:
		velocity.y = maxf(velocity.y - GRAVITY * (.17 if lake_world and lake_world.icy else 1.0) * unit * delta,-45.0)
	slide(level)
	# Never leave the building: if something goes wrong, go back to the spawn point.
	if hall_mode and position.y < -3.0:
		respawn()


func respawn() -> void:
	position = Vector3(0,.2,17)
	velocity = Vector3.ZERO
	rotation = Vector3.ZERO
	look_x = 0.0
	head.rotation = Vector3.ZERO


func ray(mask: int,distance: float) -> Dictionary:
	var from := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from,from - camera.global_basis.z * distance,mask)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)
