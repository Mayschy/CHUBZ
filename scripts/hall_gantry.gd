extends RigidBody3D
## Scissor lift on wheels. Chubz tow it (LMB on it), walk on over the folding
## step and drive the deck with Q / E, from the deck or from the pedestal at the
## tow bar. Local +x looks at the rocket: a bridge slides out there.
## The deck and everything on it move here; scripts/hall_lift_rig.gd draws it.

const Props = preload("res://scripts/props.gd")
const Rig = preload("res://scripts/hall_lift_rig.gd")
const MIN_H := .57
const MAX_H := 36.0
const LAYER := 32
const GUARD_LAYER := 16           # hall RAIL_LAYER: stops Chubz and loose parts, not the hanging rocket
const LOADS := 4 | 256            # free parts (hall FREE_LAYER) and crates (Cargo.CRATE_LAYER)
const DECK := Vector2(1.7,1.5)    # half length and half width
const PLATE := .11
const RAIL := 1.1
const CHASSIS_TOP := .43
const PEDESTAL := Vector3(-2.02,0,-.98)
const HANDLE := Vector3(-2.56,.97,.1)
const TOP_SPEED := 4.0
const SPEED_UP := 1.2
const SLOW_DOWN := 10.0
const BRIDGE := 1.1
const BRIDGE_DROP := .06
const BRIDGE_SPEED := .9
const NEAR := 1.7                 # the bridge comes out for a rocket this close to the deck edge
const LEGS_FROM := 3.0            # deck height that calls for the outriggers

var site: Node
var height: float = MIN_H
var speed: float = 0.0            # of the deck, m/s
var stopped_by: String = ""       # what holds the deck while a button is pressed
var bridge: float = 0.0           # metres out
var front_open: bool = false
var towed: float = 0.0            # seconds since somebody pulled, counts down
var stance: float = 0.0           # outriggers, 0 up .. 1 down
var sway := Vector2.ZERO
var rig := Rig.new()
var guard := AnimatableBody3D.new()
var plate := CollisionShape3D.new()
var flap := CollisionShape3D.new()
var tower := CollisionShape3D.new()
var ramp := CollisionShape3D.new()
var front_gate := CollisionShape3D.new()
var side_gate := CollisionShape3D.new()
var rails: Array = []             # [shape, centre above the deck surface]
var jacks: Array[CollisionShape3D] = []
var probe := BoxShape3D.new()
var sway_speed := Vector2.ZERO
var last_at := Transform3D()
var last_flow := Vector3.ZERO
var last_height: float = MIN_H
var pace: float = 0.0             # deck speed as seen, also on guests' machines
var rolling: float = 0.0
var fold: float = 0.0
var front_slide: float = 0.0
var side_slide: float = 1.0
var lamp_time: float = 0.0
var hum := AudioStreamPlayer3D.new()
var clunk := AudioStreamPlayer3D.new()


func _ready() -> void:
	set_meta("gantry",true)
	collision_layer = LAYER
	collision_mask = 1 | 2 | 4 | LAYER
	mass = 400.0
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0,.25,0)
	linear_damp = 3.0
	angular_damp = 8.0
	can_sleep = true
	var grip := PhysicsMaterial.new()
	grip.friction = .35
	physics_material_override = grip
	# chassis: box, wheels, pedestal, tow bar
	Props.collider(self,Vector3(4.1,CHASSIS_TOP,3.1),Vector3(-.19,CHASSIS_TOP/2,0))
	Props.collider(self,Vector3(.42,.12,3.1),Vector3(-2.02,.49,0))
	for at in Rig.CASTORS:
		Props.collider(self,Vector3(.36,.42,.32),at+Vector3(0,.21,0))
	Props.collider(self,Vector3(.34,.68,.46),PEDESTAL+Vector3(-.02,.86,0))
	Props.collider(self,Vector3(.10,.10,1.0),HANDLE)
	for z in [-.42,.62]:
		Props.collider(self,Vector3(.30,.5,.08),Vector3(-2.41,.72,z))
	# deck: plate, bridge and railings follow set_height()
	for shape in [plate,flap,front_gate,side_gate]:
		shape.shape = BoxShape3D.new()
		add_child(shape)
	var x := DECK.x-.05
	var z := DECK.y-.05
	for row in [[Vector3(-x,0,0),Vector3(.08,RAIL,z*2)],[Vector3(0,0,-z),Vector3(x*2,RAIL,.08)],
			[Vector3(-1.205,0,z),Vector3(.89,RAIL,.08)],[Vector3(1.205,0,z),Vector3(.89,RAIL,.08)],
			[Vector3(x,0,-1.105),Vector3(.08,RAIL,.69)],[Vector3(x,0,1.105),Vector3(.08,RAIL,.69)]]:
		rails.append([Props.collider(self,row[1]),row[0]+Vector3(0,RAIL/2,0)])
	front_gate.shape.size = Vector3(.08,RAIL,1.5)
	side_gate.shape.size = Vector3(1.5,RAIL,.08)
	rails.append([front_gate,Vector3(x,RAIL/2,0)])
	rails.append([side_gate,Vector3(0,RAIL/2,z)])
	# what must not touch the rocket: the folded arms, the step, the outriggers
	guard.sync_to_physics = false
	guard.collision_layer = GUARD_LAYER
	guard.collision_mask = 0
	add_child(guard)
	for shape in [tower,ramp]:
		shape.shape = BoxShape3D.new()
		guard.add_child(shape)
	slab(ramp,Vector3(0,.01,2.21),Vector3(0,MIN_H,1.51),1.24,.06)
	for at in Rig.LEGS:
		jacks.append(Props.collider(guard,Vector3(.26,.6,.26),at))
	add_child(rig)
	_sound()
	set_height(height)
	rig.fittings(0,0,1,0)
	rig.outriggers(0)
	_jacks()
	last_at = global_transform


func _sound() -> void:
	for player in [hum,clunk]:
		player.unit_size = 7.0
		player.max_distance = 60.0
		player.position = Vector3(-2,.6,0)
		add_child(player)
	hum.stream = Navigation.sound.hum.stream
	clunk.stream = Navigation.sound.clank.stream
	clunk.pitch_scale = .45


## Places a box whose top face runs from a to b (both at the box centre line).
static func slab(shape: CollisionShape3D,a: Vector3,b: Vector3,width: float,thick: float) -> void:
	var dir := (b - a).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < .999 else Vector3.RIGHT
	var side := dir.cross(up).normalized()
	up = side.cross(dir).normalized()
	(shape.shape as BoxShape3D).size = Vector3((b - a).length(),thick,width)
	shape.transform = Transform3D(Basis(dir,up,side),(a + b) / 2 - up * thick / 2)


# ---------------------------------------------------------------- pose


func set_height(value: float) -> void:
	var before := height
	height = clampf(value,MIN_H,MAX_H)
	if height != before and is_inside_tree():
		wake_riders()
	# A thicker plate than the drawn one as soon as there is room: loads fall on it.
	var thick := _thick()
	(plate.shape as BoxShape3D).size = Vector3(DECK.x*2,thick,DECK.y*2)
	plate.position = Vector3(0,height-thick/2,0)
	for row in rails:
		row[0].position = row[1]+Vector3(0,height,0)
	var reach := minf(height-.25,3.0)
	tower.disabled = reach < CHASSIS_TOP+.2
	if not tower.disabled:
		(tower.shape as BoxShape3D).size = Vector3(Rig.spread(height)*2+.14,reach-CHASSIS_TOP,2.8)
		tower.position = Vector3(0,(reach+CHASSIS_TOP)/2,0)
	ramp.disabled = height > MIN_H+.12
	_place_bridge()
	if rig.is_inside_tree():
		rig.pose(height,sway)


func _thick() -> float:
	return PLATE+clampf(height-MIN_H,0.0,.12)


func _place_bridge() -> void:
	flap.disabled = bridge < .1
	(flap.shape as BoxShape3D).size = Vector3(maxf(bridge,.1)+.05,.09,1.4)
	flap.position = Vector3(DECK.x-.05+(bridge+.05)/2,height-BRIDGE_DROP-.045,0)


## v19: crates and parts asleep on the deck would hover when it goes down
## (moving a body's shapes does not wake what rests on them).
func wake_riders() -> void:
	for body in _find(Vector3(DECK.x*2+.6,2.6,DECK.y*2+.6),Vector3(0,height+.9,0),LOADS,32):
		if body is RigidBody3D and not body.freeze:
			body.sleeping = false


# ---------------------------------------------------------------- who stands where


## True when a point (global) is above the deck or the bridge.
func over_deck(point: Vector3) -> bool:
	var local := to_local(point)
	if local.y < height-.6 or local.y > height+3.5:
		return false
	return absf(local.x) < DECK.x+.1 and absf(local.z) < DECK.y+.1 \
		or local.x > 0 and local.x < DECK.x+bridge+.3 and absf(local.z) < .9


func carries(point: Vector3) -> bool:
	return over_deck(point)


## Standing at the pedestal on the floor.
func at_pedestal(point: Vector3) -> bool:
	var local := to_local(point)
	return local.y < 1.0 and Vector2(local.x-PEDESTAL.x+.35,local.z-PEDESTAL.z).length() < 1.45 and not over_deck(point)


## Q / E of a Chubz here move the deck.
func controls(point: Vector3) -> bool:
	return over_deck(point) or at_pedestal(point)


# ---------------------------------------------------------------- driving (Solo and host)


## One physics tick with the button `dir` (-1, 0, +1). `riders`: every Chubz in the hall.
func drive(dir: float,delta: float,riders: Array) -> void:
	_bridge_step(delta,riders)
	if dir == 0.0:
		stopped_by = ""
		speed = move_toward(speed,0.0,SLOW_DOWN*delta)
	else:
		if speed*dir < 0.0:
			speed = move_toward(speed,0.0,SLOW_DOWN*delta)
		else:
			speed = clampf(speed+dir*SPEED_UP*delta,-TOP_SPEED,TOP_SPEED)
			if absf(speed) < .3: speed = .3*signf(dir)
	var room := MAX_H-height if speed > 0.0 else height-MIN_H
	speed = clampf(speed,-sqrt(5.0*room)-.04,sqrt(5.0*room)+.04)
	var move := clampf(speed*delta,MIN_H-height,MAX_H-height)
	if absf(move) < .00001:
		return
	var aboard := riders.filter(func(body): return over_deck(body.global_position+Vector3(0,.1,0)))
	var loads := _loads()
	var what := _obstacle(move,aboard,loads)
	if what != "":
		speed = 0.0
		stopped_by = "" if what == "bridge" else what
		return
	stopped_by = ""
	var before := height
	set_height(height+move)
	var lift := Vector3(0,height-before,0)
	for body in aboard:
		body.global_position += lift
	for body: RigidBody3D in loads:
		body.global_position += lift
		body.sleeping = false
	sleeping = false


## Loose parts and crates that stand on the deck; what hangs in somebody's hands follows the hands.
func _loads() -> Array:
	return _find(Vector3(DECK.x*2-.1+bridge,2.2,DECK.y*2-.2),Vector3(bridge/2,height+1.13,0),LOADS,24).filter(
		func(body): return body is RigidBody3D and not body.freeze and body.gravity_scale > 0.0)


## Name of whatever a deck step of `move` metres would run into.
func _obstacle(move: float,aboard: Array,loads: Array) -> String:
	var room := absf(move)+.05
	if move < 0.0:
		var under := height-_thick()-room/2
		var found := _find(Vector3(DECK.x*2-.04,room,DECK.y*2-.04),Vector3(0,under,0),1 | 2 | 8 | LOADS,4,aboard)
		if not found.is_empty():
			return _title(found[0])
		if bridge > .1 and not _find(Vector3(bridge,room,1.38),Vector3(DECK.x+.02+bridge/2,height-.15-room/2,0),1 | 2 | 8 | LOADS,1,aboard).is_empty():
			return "bridge" if _bridge_free(aboard) else "Something under the bridge"
		return ""
	var hard := 1 | 2
	if not _find(Vector3(DECK.x*2,PLATE+room,DECK.y*2),Vector3(0,height-PLATE/2+room/2,0),hard,1).is_empty():
		return "The rocket is in the way"
	for row in rails:
		if row[0].disabled: continue
		var size: Vector3 = row[0].shape.size
		if not _find(size+Vector3(0,room,0),row[0].position+Vector3(0,room/2,0),hard,1).is_empty():
			return "The railing touches something"
	if bridge > .1 and not _find(Vector3(bridge+.05,.1+room,1.4),flap.position+Vector3(0,room/2,0),hard,1).is_empty():
		return "bridge" if _bridge_free(aboard) else "The bridge touches something"
	for body: Node3D in aboard:
		if not _find(Vector3(.6,1.7+room,.6),to_local(body.global_position)+Vector3(0,.9+room/2,0),hard,1).is_empty():
			return "Mind your head"
	for body: RigidBody3D in loads:
		for shape in body.get_children():
			if shape is CollisionShape3D and _touches(shape.shape,shape.global_transform.translated(Vector3.UP*(room-.02)),hard):
				return "The load touches something"
	return ""


static func _title(body: Object) -> String:
	return "Somebody is under the deck" if body is CharacterBody3D else "Something is under the deck"


func _find(size: Vector3,at: Vector3,mask: int,limit: int,without: Array = []) -> Array:
	probe.size = size
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.transform = global_transform.translated_local(at)
	query.collision_mask = mask
	query.exclude = [get_rid()]+without.map(func(body): return body.get_rid())
	return get_world_3d().direct_space_state.intersect_shape(query,limit).map(func(hit): return hit.collider)


func _touches(shape: Shape3D,at: Transform3D,mask: int) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = at
	query.collision_mask = mask
	query.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()


# ---------------------------------------------------------------- bridge


## Comes out by itself when the hanging rocket is in front of the raised deck, as
## far as there is room, and goes back when nobody stands on it.
func _bridge_step(delta: float,riders: Array) -> void:
	var goal := 0.0
	front_open = false
	if height > 1.2 and towed <= 0.0:
		var ahead := Vector3(NEAR,2.6,DECK.y*2)
		if not _find(ahead,Vector3(DECK.x+NEAR/2,height+.2,0),2,1).is_empty():
			var free := _free_ahead(clampf(speed*.25,-.6,.6))
			goal = clampf(free-.06,0.0,BRIDGE)
			front_open = true
	if goal < bridge or not front_open:
		if not _bridge_free(riders):
			goal = maxf(goal,bridge)
			front_open = true
	if not is_equal_approx(goal,bridge):
		bridge = move_toward(bridge,goal,BRIDGE_SPEED*delta)
		_place_bridge()
		sleeping = false


## Guests: the bridge as the host has it.
func mirror_bridge(out: float,open: bool) -> void:
	front_open = open
	if absf(out-bridge) > .001:
		bridge = out
		_place_bridge()


## Clear distance in front of the deck edge at the height of the bridge, `drift` m of it above or below.
func _free_ahead(drift: float) -> float:
	probe.size = Vector3(.04,.12+absf(drift),1.38)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.transform = global_transform.translated_local(Vector3(DECK.x+.03,height-.11+drift/2,0))
	query.collision_mask = 1 | 2 | 8 | LOADS
	query.exclude = [get_rid()]
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(query,1).is_empty():
		return 0.0
	query.motion = global_basis.x*(BRIDGE+.3)
	return space.cast_motion(query)[0]*(BRIDGE+.3)


func _bridge_free(riders: Array) -> bool:
	if bridge < .1:
		return true
	for body: Node3D in riders:
		var local := to_local(body.global_position)
		if local.x > DECK.x-.25 and local.x < DECK.x+bridge+.6 and absf(local.z) < 1.1 and absf(local.y-height) < .7:
			return false
	return _find(Vector3(bridge,.5,1.3),Vector3(DECK.x+bridge/2,height+.24,0),LOADS,1).is_empty()


# ---------------------------------------------------------------- towing


## The higher the deck, the slower it may be pulled.
func tow_speed() -> float:
	return lerpf(9.0,1.6,smoothstep(1.0,22.0,height))


# ---------------------------------------------------------------- everything that only shows


func _physics_process(delta: float) -> void:
	# From the pose alone, so guests' machines show the same as the host's.
	var flow := (global_position-last_at.origin)/delta
	var turn := wrapf(global_rotation.y-last_at.basis.get_euler().y,-PI,PI)/delta
	if flow.length() > 30.0:
		flow = Vector3.ZERO           # moved by hand (tests, loading)
		turn = 0.0
	last_at = global_transform
	var local := global_basis.inverse()*flow
	pace = lerpf(pace,(height-last_height)/delta,1-exp(-20*delta))
	var step := height-last_height
	last_height = height
	towed = maxf(towed-delta,0.0)
	rolling = .5 if Vector2(flow.x,flow.z).length() > .12 or absf(turn) > .12 or towed > 0.0 else maxf(rolling-delta,0.0)
	if rolling > 0.0:
		var speeds := []
		for at in Rig.CASTORS:
			speeds.append(local+Vector3.UP.cross(at)*turn)
		rig.roll(speeds,delta)
	_sway(local,delta)
	_fit(delta)
	_signal(step,delta)


## The deck lags behind the chassis and swings out. Only drawn: riders keep their feet.
func _sway(flow: Vector3,delta: float) -> void:
	var push := (flow-last_flow)/delta
	last_flow = flow
	var soft := pow(height/MAX_H,1.5)
	sway_speed += (-sway*14.0-sway_speed*1.3-Vector2(push.x,push.z).limit_length(12.0)*soft*.5)*delta
	var before := sway
	sway = (sway+sway_speed*delta).limit_length(.24*soft)
	if sway.distance_to(before) > .0004 or sway != Vector2.ZERO and sway.length()+sway_speed.length() < .002:
		if sway.length()+sway_speed.length() < .002:
			sway = Vector2.ZERO
			sway_speed = Vector2.ZERO
		rig.pose(height,sway)


func _fit(delta: float) -> void:
	var stand := float(height > LEGS_FROM and rolling <= 0.0)
	if stance != stand:
		stance = move_toward(stance,stand,delta/(1.5 if stand else .8))
		rig.outriggers(stance)
		_jacks()
	linear_damp = lerpf(3.0,14.0,stance)
	var low := height < MIN_H+.02
	var folded := move_toward(fold,0.0 if low and towed <= 0.0 else 1.0,delta/.7)
	var front := move_toward(front_slide,float(front_open),delta/.5)
	var side := move_toward(side_slide,float(height < MIN_H+.12),delta/.5)
	front_gate.disabled = front > .5
	side_gate.disabled = side > .5
	if folded != fold or front != front_slide or side != side_slide or rig.bridge.position.x != 1.64+bridge:
		fold = folded
		front_slide = front
		side_slide = side
		rig.fittings(bridge,front,side,fold)


func _jacks() -> void:
	for i in jacks.size():
		jacks[i].disabled = stance < .1
		jacks[i].position = Vector3(Rig.LEGS[i].x,.3,rig.legs[i].position.z+signf(Rig.LEGS[i].z)*.09)


func _signal(step: float,delta: float) -> void:
	var moving := absf(pace) > .03
	lamp_time = lamp_time+delta if moving else 0.0
	rig.flash(pow(maxf(0.0,sin(lamp_time*7.5)),2.0) if moving else 0.0)
	rig.press(int(signf(pace)) if moving else 0,delta)
	if Navigation.sound.muted_driver:
		return
	var loud: float = Navigation.sound.effects*.01
	if moving:
		hum.pitch_scale = 1.15+absf(pace)*.14
		hum.volume_linear = loud*minf(1.0,.25+absf(pace)*.3)*1.4
		if not hum.playing: hum.play()
	elif hum.playing:
		hum.stop()
		if height in [MIN_H,MAX_H]:
			clunk.volume_linear = loud*.35
			clunk.play()
