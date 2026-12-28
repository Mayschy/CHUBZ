extends CharacterBody3D
## First-person Chubz. Movement is deliberately a little loose (smoothed
## acceleration, slow turning of momentum) but bounded and stable.

const Grip = preload("res://scripts/hall_grip.gd")
const World = preload("res://scripts/flight/world.gd")
const Chubz = preload("res://scripts/chubz/chubz.gd")
const CLIMB_SPEED := 3.4
const SWIM_SPEED := 1.85
const FLOAT_DEPTH := .48
const WALK := 6.0
const RUN := 10.5
const JUMP := 6.0
const GRAVITY := 22.0
const EYE := 1.45
const BODY_LAYER := 1 << 19

var suit: Chubz
var arms: Array = []       # shoulders
var gloves: Array = []     # wrists; fingertips at local (0,-.205,0)
var elbows: Array = []     # telescopes, visible while an arm is out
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
var carry_jump: float = 1.0
var toss: float = 0.0          # m/s straight up: something went off nearby
var tow_slow: float = 1.0         # v0.0.38: pulling the scissor lift with its deck up
var cargo_hands: Array = []
var grips: Array = []             # the same two points in this body's frame, for what rides along with it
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
	suit = Chubz.new()
	suit.rotation.y = PI
	add_child(suit)
	suit.set_layers(BODY_LAYER,1)
	arms = suit.arms
	gloves = suit.hands
	elbows = suit.booms


const Kit = preload("res://scripts/social/kit.gd")
const Skis = preload("res://scripts/social/skis.gd")
var action := 0
var played := 3.
var equipped := 0
var prop: Node3D
var shove := Vector3.ZERO
var partner:Node3D
var skis: Array = []       # on the feet while they are the chosen item
var slick := 1.0           # 1 firm ground .. .1 the frozen lake of Kryos
var glide: Node            # flight only, scripts/puffin/tow.gd: moves whoever wears them
var tumble := 0.0          # s left of a fall on skis
var buddy_cam := 0.0       # 0 own eyes .. 1 in front, watching the dance

func equip(id: int) -> void:
	if equipped==id: return
	equipped=id
	if is_instance_valid(prop): prop.queue_free()
	prop=null
	if skis:
		Skis.off(suit,skis)
		skis=[]
		tumble=0.
	if id==7: skis=Skis.wear(suit)
	elif id:
		prop=Kit.prop(id)
		gloves[1].add_child(prop)
		prop.position=Vector3(0,-.135,-.03)
		prop.scale=Vector3.ONE*(.61 if id==1 else .66 if id==6 else .76)

func perform(id: int, from := 0.0) -> void:
	action=id
	played=from
	if id<Kit.FACE.size(): emote(Kit.FACE[id])


func emote(index: int) -> void:
	emotion = index
	mood_time = 3.2


func _process(dt: float) -> void:
	played += dt/maxf(1.,Engine.time_scale)
	mood_time = maxf(0,mood_time-dt)
	tumble = maxf(0.0,tumble-dt)
	if mood_time<=0: emotion = 0
	var level := level_basis().transposed()*velocity
	var speed := Vector2(level.x,level.z).length()
	var grounded := is_on_floor() or puppet
	var step := minf(1,speed/WALK) if grounded else minf(1,absf(level.y)*.5) if climbing else 0.0
	if skis and not swimming: step = minf(1.0,speed/4.0)*(1.0-smoothstep(6.0,10.0,speed))
	if swimming:
		step = clampf(speed*.35,.25,1.0)
	phase = fmod(phase+dt*(6+speed*1.12),TAU)
	var pulling: bool = hall_mode and grip.pulling()
	var hugging := holding_rail or cargo_hands.size()==2   # v18 cargo
	if action and (played>=Kit.length(action) or action==Kit.DANCE and (speed>1.2 or pulling or hugging or climbing or swimming)): action=0
	if is_instance_valid(prop): prop.visible=not hugging and not pulling and (action==0 or action in [12,13])
	suit.phase = phase
	suit.stride = lerpf(suit.stride,step,1-exp(-14*dt))
	suit.swimming = swimming
	suit.airborne = not skis and not grounded and not climbing and not swimming and not hugging and absf(level.y)>.6
	suit.mood = Chubz.WALK_MOODS[emotion]
	suit.action = action
	suit.played = played
	suit.equipped = equipped!=0 and is_instance_valid(prop) and prop.visible
	suit.aiming = equipped==6
	suit.gaze = Vector2(0,look_x*.5)
	var into := (transform*suit.transform).affine_inverse()
	for i in 2:
		if holding_rail:
			# The handhold and suit share a moving parent. Never cache a
			# world-space grip across network updates or origin shifts.
			suit.targets[i] = into*(Vector3.RIGHT*(.154 if i==0 else -.154))
		elif hugging or pulling:
			suit.targets[i] = suit.transform.affine_inverse()*grips[i] if hugging and grips.size()==2 else suit.to_local(cargo_hands[i] if hugging else grip.hand_point(i))
		else:
			suit.targets[i] = null
	# Whoever carries need not know which hand is which: each takes the end on its own side.
	if hugging and not holding_rail and suit.targets[0].x>suit.targets[1].x:
		suit.targets = [suit.targets[1],suit.targets[0]]
	suit.partner_hand = null
	if action==11 and is_instance_valid(partner):
		suit.partner_hand = suit.to_local((global_position+partner.global_position)*.5)+Vector3.UP*1.42
	suit.animate(dt)
	if is_instance_valid(prop): prop.basis = gloves[1].basis.orthonormalized().inverse()
	head.position.y = EYE+suit._bounce*.32*float(action!=Kit.DANCE)
	# The hall disables engine interpolation. Blend only local translation,
	# leaving the mouse, animation and already smoothed network puppets alone.
	if hall_mode and not puppet and not remote and get_tree().physics_interpolation:
		camera.position = head.global_basis.inverse() * last_step * (Engine.get_physics_interpolation_fraction() - 1.0)
	_watch_dance(dt)


## The dancer sees itself: the view swings out in front and returns with the
## first step. Walls and the ground shorten the boom.
func _watch_dance(dt: float) -> void:
	if puppet or remote: return
	var on := action==Kit.DANCE and camera.current
	if not on and buddy_cam<=0.0: return
	buddy_cam = move_toward(buddy_cam,float(on),dt*(2.6 if on else 6.0))
	var w := smoothstep(0.0,1.0,buddy_cam)
	camera.cull_mask = 0xFFFFF if w>.12 else 0xFFFFF & ~BODY_LAYER
	if w<=.001:
		camera.transform = Transform3D.IDENTITY
		return
	var unit := global_basis.get_scale().x
	var from := global_position+global_basis.y*1.1
	var away := (global_basis*Vector3(sin(w*PI),.30*w,cos(w*PI))).normalized()*3.5*w*unit
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,from+away*1.08,1|2|4|16|32,[get_rid()]))
	if hit: away *= clampf((hit.position-from).length()/(away.length()*1.08),.15,1.0)*.92
	var goal := Transform3D(Basis.looking_at((-away).normalized(),global_basis.y.normalized()),from+away)
	var own := head.global_transform.orthonormalized()
	camera.global_transform = Transform3D(own.basis.slerp(goal.basis,w),own.origin.lerp(goal.origin,smoothstep(0.0,.35,w)))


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
	if skis and is_instance_valid(glide) and glide.ride(self,delta): return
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
	var d := direction() if tumble<=0.0 else Vector2.ZERO       # v0.0.46: the wind has him
	var unit := 1.0 if hall_mode else .5
	ladder_cooldown = maxf(0,ladder_cooldown-delta)
	var jump := tumble<=0.0 and active and (Input.is_physical_key_pressed(KEY_SPACE) or forced_jump) or remote and forced_jump
	var rail := reachable_ladder() if climbing or d.y!=0 else null
	var depth: float = Terrain.tide()-lake_world.altitude(global_position) if lake_world else 0.0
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
	# On the planet (half speed scale) Shift runs 14.7 m/s; it was 21 until v0.0.43.5.
	var wish := (transform.basis * Vector3(d.x,0,d.y)) * ((RUN*(1.0 if hall_mode else 1.4)) if run else WALK) * carry_slow * tow_slow   # v18 cargo
	var flat := Vector2(velocity.x,velocity.z)
	var goal := Vector2(wish.x,wish.z)
	if swimming:
		goal = goal.limit_length(SWIM_SPEED)
	# Loose feel: lazy acceleration, a bit more slide when stopping than when starting.
	var rate := 9.0 if d != Vector2.ZERO else 5.0
	flat = flat.lerp(goal,1.0 - exp(-rate * slick * delta))
	flat += Vector2(shove.x,shove.z)
	shove=Vector3.ZERO
	velocity.x = flat.x
	velocity.z = flat.y
	if swimming:
		# Damped buoyancy keeps the eyes above the lake, even after a jump.
		var target := clampf((depth-FLOAT_DEPTH)*9.0,-.5,3.0)
		velocity.y = lerpf(maxf(velocity.y,-.75),target,1.0-exp(-14.0*delta))
	elif toss > 0.0:
		velocity.y = toss*unit*2.0
		toss = 0.0
	elif is_on_floor():
		velocity.y = 0.0
		if jump:
			velocity.y = JUMP*unit*carry_jump
	else:
		velocity.y = maxf(velocity.y - GRAVITY * (.17 if lake_world and lake_world.icy else 1.0) * unit * delta,-45.0)
	slide(level)
	# Never leave the building: if something goes wrong, go back to the spawn point.
	if hall_mode and position.y < -3.0:
		respawn()


func respawn() -> void:
	position = Vector3(0,.2,24)
	velocity = Vector3.ZERO
	rotation = Vector3.ZERO
	look_x = 0.0
	head.rotation = Vector3.ZERO


func ray(mask: int,distance: float) -> Dictionary:
	var from := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from,from - camera.global_basis.z * distance,mask)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)
