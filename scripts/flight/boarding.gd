extends Node3D
## Service lift before launch. After landing, only installed ladders provide access.
const ROAM := 1500.0

const LIFT_SPEED := 2.7
const MAX_EXIT_SPEED := .35
const MAX_EXIT_SPIN := .25
const SETTLE_TIME := .6
const HOLD := .65
const REPACK_SECONDS := 5.0
const REPACK_REACH := 3.0
const DECK_LOW := .085
## v19: the deck rises this far above the top hatch (nose, chute, tall cargo).
const LIFT_EXTRA := 3.0
var top_stop: bool = false            # held E stopped at the top hatch
const PLAYER = preload("res://scripts/hall_player.gd")
const Seats = preload("res://scripts/flight/seats.gd")
const Jetpack = preload("res://scripts/flight/jetpack.gd")   # v18 jetpack
const STEEL := Color("#405666")
const EDGE := Color("#f39230")
const GRIP := Color("#102533")
const MINT := Color("#42d3c4")

signal disembarking
signal boarded
signal seat_changed   # after entering or leaving a seat; read seat / seat_uid

var rocket: RocketBody
var launched: bool = false
var camera: Camera3D
var chart: Control
var mission: CanvasLayer
var ground: Node3D
var axis: Callable
var wait_release := false
var eva := preload("res://scripts/flight/eva.gd").new()
var outside: bool = false
var player: CharacterBody3D
# The rider is carried manually. AnimatableBody3D would defer Jolt's
# collision pose to the next step even after force_update_transform().
var lift: StaticBody3D
var rig: Node3D
var bridge: StaticBody3D
var label: Label
var capsule: Vector3 = Vector3.ZERO
var deck_height: float = 0.
var high: float = 0.
var hold: float = 0.
var holding: bool = false
var repack_time := 0.0
var repack_target: RocketBody
var hatch_local: Vector3 = Vector3.ZERO
var remote: bool = false           # outside away from the pad lift
var frame: Node3D             # level frame under Chubz on remote ground
var marker: Node3D
var settle: float = 0.0             # seconds the vehicle has been at rest
var flash: float = 0.0              # a refused exit attempt, for the badge
## Seats. A seat is the layout uid of its capsule (pilot) or passenger pod.
var seat: String = Seats.PILOT     # "pilot" | "passenger" | "" (outside or spectator)
var seat_uid: int = -1             # seat part of the local Chubz, -1 when outside
var exit_uid: int = -1             # the seat Chubz last left, its hatch is the exit
## Online hook (null in Solo): request_seat(uid), seat_left(uid). The host
## answers with enter_seat(uid, kind) or refuse(text).
var net: Object = null
## Returns every RocketBody that can hold a seat ([rocket] + detached).
## Unset: the parent's rocket and detached bodies.
var bodies: Callable
## uid -> anything for seats other players occupy, set by the net layer.
var taken: Dictionary = {}
var notice: String = ""            # refusal shown instead of the prompt
var notice_time: float = 0.0
var levels: Dictionary = {}        # hatch uid -> lift deck height, last tick
var detent: float = 0.0            # lift pause at an intermediate hatch
## Online pad (v0.0.15): one lift for everybody, set by FlightNet through
## share_lift(). It is built before anyone leaves a seat, so players still
## inside see it too. The host owns deck_height and moves it with the Q/E of
## every player standing at it (clients send theirs with net.lift_input()).
## Clients ease their deck to the host's height (lift_target). Every client
## carries its own Chubz when it rides, as before. Solo never sets this.
var shared_lift: bool = false
var lift_target: float = -1.0


func _ready() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size",26)
	label.add_theme_color_override("font_outline_color",Color("#0c202a"))
	label.add_theme_constant_override("outline_size",8)
	ui.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -126
	label.offset_bottom = -18
	label.visible = false
	if rocket and seat==Seats.PILOT and seat_uid<0:
		var own := Seats.hatches(all_bodies())
		if not own.is_empty() and own[0].kind==Seats.PILOT:
			seat_uid = own[0].uid


## Bodies that can hold a seat. Launch may set `bodies`; otherwise the parent
## flight's rocket and detached bodies.
func all_bodies() -> Array:
	if bodies.is_valid():
		return bodies.call()
	var parent := get_parent()
	var rest: Variant = parent.get("detached") if parent else null
	if rest is Array:
		return [rocket]+rest
	return [rocket]


## [{uid, kind, position (global), body, index, local, radius}] on intact
## bodies, pilot first, then passengers bottom to top.
func hatches() -> Array:
	return Seats.hatches(all_bodies())


## Solo may board Horizon directly from outside. Other pods remain multiplayer seats.
func boardable() -> Array:
	var list := hatches()
	if net:
		return list
	return list.filter(func(h): return h.kind==Seats.PILOT or h.body.stack.parts[h.index].id=="horizon")


## The body that carries the local seat (or the last exit hatch), else rocket.
func seat_body() -> RocketBody:
	var uid := seat_uid if seat_uid>=0 else exit_uid
	var where := Seats.locate(all_bodies(),uid)
	if where.is_empty():
		return rocket
	return where.body


## Why Chubz may or may not leave right now: [state, text]. state is "ok",
## "wait" (will open by itself) or "locked".
func exit_state() -> Array:
	if get_parent().get("cabin") and get_parent().cabin.walking(): return ["locked","U   Strap in first"]
	var body := seat_body()
	if body.broken:
		return ["locked",""]
	if not launched:
		return ["ok","EXIT   hold F"]
	if not body.on_ground and body==rocket and body.altitude()>=(11000 if rocket.world.icy else 60000) and not outside:
		if net and net.eva_crew.size() and seat==Seats.PILOT:
			return ["locked","EVA   R to recall crew"]
		return eva.status(self)
	if body.delivered_thrust>0:
		return ["locked","EXIT LOCKED   engines running"]
	if not body.on_ground:
		return ["locked","EXIT LOCKED   in flight"]
	if settle<SETTLE_TIME:
		return ["wait","HOLD ON   still moving"]
	return ["ok","EXIT   hold F"]


func can_exit() -> bool:
	return exit_state()[0]=="ok"


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or event.echo:
		return
	if (boardable().is_empty() if outside else seat_body().broken):
		return
	var code: int = event.physical_keycode if event.physical_keycode else event.keycode
	if code==KEY_F and not event.pressed:
		wait_release = false
	if eva.active:
		if event.pressed and code==KEY_F: wait_release = true
		if event.pressed: eva.key(self,code)
		if code in [KEY_F,KEY_E,KEY_R,KEY_SPACE]: get_viewport().set_input_as_handled()
		return
	if code == KEY_F:
		if outside:
			if event.pressed and near_hatch():
				board()
			get_viewport().set_input_as_handled()
		elif not event.pressed or chart.visible:
			holding = false
			hold = 0.
			label.visible = false
		elif can_exit():
			holding = true
		elif seat_body().on_ground:
			flash = 1.2
	elif outside and event.pressed and code==KEY_N and near_vehicle():
		rocket.toggle_legs()
		get_viewport().set_input_as_handled()


func near_hatch() -> bool:
	if eva.active: return eva.near(player)
	return not near_seat().is_empty()


## The closest hatch Chubz can board from here (outside only), or {}.
func near_seat() -> Dictionary:
	if not outside or not player:
		return {}
	var best := {}
	var gap := INF
	for hatch in boardable():
		if _reaches(hatch):
			var d: float = player.global_position.distance_to(hatch.position)
			if d<gap or (is_equal_approx(d,gap) and taken.has(best.uid) and not taken.has(hatch.uid)):
				gap = d
				best = hatch
	return best


func _reaches(hatch: Dictionary) -> bool:
	var spot: Vector3 = hatch.position
	if remote:
		var up: Vector3 = rocket.world.up(spot)
		var offset: Vector3 = player.global_position+up*.43-spot
		var reach: float = hatch.radius+1.15
		return absf(offset.dot(up))<.9 and offset.slide(up).length()<reach
	var torso := player.position + Vector3.UP*.43
	return absf(torso.y-spot.y)<.69 and Vector2(torso.x-spot.x,torso.z-spot.z).length() < maxf(1.68,hatch.radius+1.0)


## The hatch the marker points at: the one in reach, else the nearest
## boardable one, else the exit hatch. Also refreshes `capsule`.
func _target() -> Dictionary:
	var near := near_seat()
	if not near.is_empty():
		capsule = near.position
		return near
	var best := {}
	var gap := INF
	var list := boardable()
	for hatch in list:
		var d: float = player.global_position.distance_to(hatch.position)
		if d<gap or (is_equal_approx(d,gap) and taken.has(best.uid) and not taken.has(hatch.uid)):
			gap = d
			best = hatch
	if best.is_empty():
		for hatch in hatches():
			if hatch.uid==exit_uid:
				best = hatch
	if not best.is_empty():
		capsule = best.position
	return best


func _noun(hatch: Dictionary) -> String:
	return "crew pod" if hatch.get("kind","")==Seats.PASSENGER else "capsule"


func _board_prompt(hatch: Dictionary) -> String:
	if taken.has(hatch.uid):
		return "Cockpit taken" if hatch.kind==Seats.PILOT else "Crew pod taken"
	return "F   Board %s" % _noun(hatch)


func near_vehicle() -> bool:
	var offset: Vector3 = player.global_position-rocket.global_position
	return offset.slide(rocket.up()).length()<4.5


func nearby_chute(feet: Vector3) -> RocketBody:
	var nearest: RocketBody
	var reach := REPACK_REACH
	for body: RocketBody in all_bodies():
		if not is_instance_valid(body) or body.broken or not body.on_ground or body.wet > 0:
			continue
		if body.recovery.chute_state != "Cut" or body.linear_velocity.length() > MAX_EXIT_SPEED or body.angular_velocity.length() > MAX_EXIT_SPIN:
			continue
		var hands := body.to_local(feet + body.up() * 1.25)
		for i in body.stack.parts.size():
			if body.stack.parts[i].id in ["chute","drogue"]:
				var distance := hands.distance_to(body.stack.positions[i])
				if distance < reach:
					nearest = body
					reach = distance
	return nearest


func _repack_tick(dt: float, target: RocketBody, held: bool) -> String:
	if target != repack_target or not held or not target:
		repack_time = 0.0
	repack_target = target
	if not target:
		return ""
	if not held:
		return "Hold R   Repack chute (5 s)"
	repack_time += dt
	if repack_time + 0.00001 >= REPACK_SECONDS:
		if net and Session.is_client():
			return "Repacking chute…"
		target.recovery.repack()
		repack_time = 0.0
		notice = "Parachute packed • P to arm"
		notice_time = 2.5
		return notice
	return "Repacking chute   %d%%" % int(100 * repack_time / REPACK_SECONDS)


func _physics_process(dt: float) -> void:
	if eva.active:
		eva.tick(self,dt)
		return
	var body := seat_body()
	var replica := body.puppet and body==rocket and net!=null
	var speed: float = net.main.velocity.length() if replica else body.linear_velocity.length()
	var spin: float = net.main.spin if replica else body.angular_velocity.length()
	var resting: bool = body.on_ground and speed<MAX_EXIT_SPEED and spin<MAX_EXIT_SPIN
	settle = settle+dt if resting else 0.0
	flash = maxf(0,flash-dt)
	notice_time = maxf(0,notice_time-dt)
	if notice and notice_time<=0:
		notice = ""
		if not outside and not holding: label.visible = false
	# F held through "still moving" starts the exit as soon as it is allowed.
	if not wait_release and not holding and not outside and launched and can_exit() and not chart.visible and Input.is_physical_key_pressed(KEY_F):
		holding = true
	if holding:
		if not can_exit() or chart.visible or not Input.is_physical_key_pressed(KEY_F):
			holding = false
			hold = 0.
			label.visible = false
		else:
			hold += dt
			label.visible = true
			var hatch_name := "crew pod" if seat==Seats.PASSENGER or (launched and not rocket.on_ground) else "capsule"
			label.text = "Leaving %s    %d%%" % [hatch_name,mini(100,roundi(100*hold/HOLD))]
			if hold>=HOLD: disembark()
	if eva.active: return
	if shared_lift:
		_shared_lift(dt)
	if not outside:
		if not holding:
			label.visible = not notice.is_empty() and not body.broken
			label.text = notice
			# v0.0.25: seated crew see the reentry clock while somebody is outside.
			var crew_out: bool = net != null and not net.eva_crew.is_empty()
			if crew_out and not body.broken:
				var left: float = eva.reentry_time(self)
				if left < INF:
					label.visible = true
					label.text = "CREW OUTSIDE   REENTRY IN %s%s" % [eva.clock(left), "   WINCHING IN" if left < eva.WINCH_AT else ""] + ("\n" + notice if notice else "")
		return
	if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED and not mission.open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_mark()
	var target_chute := nearby_chute(player.global_position) if not mission.open and not chart.visible and not player.swimming else null
	var repack_hint := _repack_tick(dt, target_chute, Input.is_physical_key_pressed(KEY_R))
	if remote:
		_roam()
		if repack_hint:
			label.text = repack_hint + "\n" + label.text
		return
	var here := rig.to_local(player.position)
	var above := absf(here.z)<.72 and absf(here.x)<1.25
	var riding := above and absf(here.y-deck_height)<.08 and player.velocity.y<=.01
	var nearby := absf(here.x)<2.6 and absf(here.z)<2.1
	var docked := is_equal_approx(deck_height,high)
	var parked := -1
	for uid in levels:
		if is_equal_approx(deck_height,levels[uid]): parked = uid
	var target := _target()
	if not shared_lift:
		_update_levels()
	var exit_level: float = levels.get(exit_uid,high)
	if bridge:
		var on_bridge := here.x< -1.25 and absf(here.z)<.43 and absf(here.y-bridge.position.y)<.08
		if on_bridge and player.velocity.y<=.01:
			player.position.y += exit_level-bridge.position.y
		bridge.position.y = exit_level
		bridge.force_update_transform()
	var motion: float = axis.call(KEY_E,KEY_Q)
	if not nearby or (above and not riding and here.y<deck_height):
		motion = 0.
	if not shared_lift:
		_drive_deck(motion,dt,docked,parked,riding)
	var near := near_seat()
	var prompt := _board_prompt(near) if not near.is_empty() else "Reach the %s hatch" % _noun(target)
	if notice: prompt = notice
	if nearby:
		prompt += "     Q / E   Lower / raise lift     %.1f m" % deck_height
	else:
		prompt += "     Q   Call lift near mast"
	if near_vehicle(): prompt += "     N   Legs"
	label.text = prompt+"\nWASD   Walk     W / S   Climb ladder     Space   Jump"
	if repack_hint:
		label.text = repack_hint + "\n" + label.text
	if player.position.y < -2 or player.position.distance_to(capsule)>maxf(56,high+20):
		place_player()


## Moves the deck one tick: Q/E `motion` (-1..1), docking at the top hatch,
## parking at a hatch and a short pause at lower hatches on the way.
## `docked` / `parked` describe the deck before this tick's level update.
func _drive_deck(motion: float, dt: float, docked: bool, parked: int, riding: bool) -> void:
	# Pause briefly at a lower hatch on the way, then carry on if still held.
	detent = maxf(0,detent-dt) if motion!=0 else 0.0
	if detent>0: motion = 0.
	var next := clampf(deck_height+motion*dt*LIFT_SPEED,DECK_LOW,top())
	if motion<=0: top_stop = false
	if parked>=0 and levels.has(parked) and motion==0: next = levels[parked]
	elif docked and motion==0: next = high
	elif docked and top_stop: next = high
	elif motion>0 and deck_height<high-.001 and next>=high:
		# v19: riding up, the deck stops at the top hatch; let go of E and
		# press it again to climb the last LIFT_EXTRA metres.
		next = high
		top_stop = true
	else:
		for uid in levels:
			var level: float = levels[uid]
			if level<high and motion!=0 and (deck_height-level)*(next-level)<0:
				next = level
				detent = .5
	_move_deck(next,riding)


func _move_deck(next: float, riding: bool) -> void:
	if next!=deck_height:
		if riding: player.position.y += next-deck_height
		deck_height = next
		lift.position.y = deck_height
		# Flush before the rider's move_and_slide queries the deck this tick.
		lift.force_update_transform()


## Highest deck position: LIFT_EXTRA above the top hatch.
func top() -> float:
	return high+LIFT_EXTRA


## v19: the shared pad lift is only there while somebody walks by the rocket
## before launch. With everybody seated (and always after launch) it is hidden
## and has no collisions, so it never catches the rocket on the way up.
func lift_wanted() -> bool:
	if launched:
		return false
	if outside and not remote:
		return true
	return net != null and net.has_method("anyone_outside") and net.anyone_outside()


func _show_lift(on: bool) -> void:
	if not rig or rig.visible==on:
		return
	rig.visible = on
	# v21: the mask too. Layer 0 alone still lets the rocket (layer 1) hit the
	# hidden bridge: Jolt collides when either side's mask has the other's
	# layer. The Hopper's wide tanks touched it 3 m up -> on_ground -> _finish()
	# cut the hop autopilot in co-op (owner's bug, v0.0.20).
	for body in [lift,bridge]:
		if is_instance_valid(body):
			body.collision_layer = 16 if on else 0
			body.collision_mask = 1 if on else 0
	for child in rig.get_children():
		if child is StaticBody3D:
			child.collision_layer = 16 if on else 0
			child.collision_mask = 1 if on else 0


## Online: FlightNet turns the shared pad lift on (see shared_lift).
func share_lift() -> void:
	shared_lift = true


## The shared lift, every tick on every machine. Built on the pad before
## launch at the pilot hatch (pilot first in hatches()), docked at the top
## hatch. Its levels freeze at launch, so it stays on the pad afterwards.
func _shared_lift(dt: float) -> void:
	if not rig:
		if launched or not rocket or not get_world_3d():
			return
		var list := hatches()
		if list.is_empty():
			return
		var anchor: Dictionary = list[0]
		hatch_local = anchor.local
		capsule = anchor.position
		_update_levels()
		deck_height = high
		lift_target = high
		build_lift(anchor.body.stack)
	_show_lift(lift_wanted())
	var docked := is_equal_approx(deck_height,high)
	var parked := -1
	for uid in levels:
		if is_equal_approx(deck_height,levels[uid]): parked = uid
	if not launched:
		_update_levels()
	var mine := 0.0
	var riding := false
	if outside and not remote and player:
		var here := rig.to_local(player.position)
		var above := absf(here.z)<.72 and absf(here.x)<1.25
		riding = above and absf(here.y-deck_height)<.08 and player.velocity.y<=.01
		var nearby := absf(here.x)<2.6 and absf(here.z)<2.1
		mine = axis.call(KEY_E,KEY_Q)
		if not nearby or (above and not riding and here.y<deck_height):
			mine = 0.
	if net.authority():
		_drive_deck(clampf(mine+net.lift_motion(),-1,1),dt,docked,parked,riding)
	else:
		net.lift_input(mine)
		if lift_target<0: lift_target = deck_height
		_move_deck(move_toward(deck_height,clampf(lift_target,DECK_LOW,top()),LIFT_SPEED*2*dt),riding)


func disembark() -> void:
	if outside or (launched and not can_exit()): return
	holding = false
	hold = 0.
	if launched and seat_body()==rocket and not rocket.on_ground:
		wait_release = Input.is_physical_key_pressed(KEY_F)
		if net:
			eva.pending = true
			net.request_eva(true)
		else:
			eva.start(self,eva.hatch(self,-1).uid)
		return
	var exit := {}
	var list := hatches()
	for hatch in list:
		if hatch.uid==seat_uid or (exit.is_empty() and hatch.kind==Seats.PILOT):
			exit = hatch
	if exit.is_empty(): return
	var body: RocketBody = exit.body
	var stack: RocketStack = body.stack
	var left := seat_uid
	exit_uid = exit.uid
	hatch_local = exit.local
	capsule = exit.position
	remote = launched
	outside = true
	seat = ""
	seat_uid = -1
	disembarking.emit()
	player = PLAYER.new()
	player.hall_mode = false
	player.scale = Vector3.ONE*.5
	if remote:
		player.lake_world = rocket.world
		frame = Node3D.new()
		add_child(frame)
		frame.add_child(player)
		player.camera.far = 60000
	elif shared_lift and rig:
		# The shared lift stays where the others left it: step onto its deck.
		_show_lift(true)
		add_child(player)
	else:
		_update_levels()
		deck_height = levels.get(exit_uid,high)
		build_lift(stack)
		add_child(player)
	player.platform_floor_layers = 0
	Jetpack.attach(player)   # v18 jetpack: on the planet only, never in the hangar
	place_player()
	_build_marker()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	label.visible = true
	if net and left>=0:
		net.seat_left(left)
	seat_changed.emit()


## Lift deck heights for every hatch Chubz may use plus the exit hatch.
## `high` is the top one: the lift docks there as before.
func _update_levels() -> void:
	levels.clear()
	for hatch in hatches():
		if hatch.uid==exit_uid or net!=null or hatch.kind==Seats.PILOT or hatch.body.stack.parts[hatch.index].id=="horizon":
			levels[hatch.uid] = maxf(DECK_LOW,hatch.position.y-.48)
	if levels.is_empty():
		levels[exit_uid] = maxf(DECK_LOW,capsule.y-.48)
	high = levels.values().max()


func place_player() -> void:
	if remote:
		_place_frame()
		player.position = Vector3(0,.05,0)
		player.velocity = Vector3.ZERO
		player.rotation = Vector3(0,PI/2,0)
		player.look_x = .32
		player.head.rotation.x = player.look_x
		player.reset_physics_interpolation()
		return
	player.position = rig.to_global(Vector3(-.84,deck_height+.015,0))
	player.velocity = Vector3.ZERO
	player.rotation.y = rig.rotation.y+PI/2
	player.look_x = -.17
	player.head.rotation.x = player.look_x
	player.reset_physics_interpolation()


## F at a hatch. Solo: always the pilot seat, as before. Online: ask the host,
## which answers with enter_seat() or refuse().
func board() -> void:
	if not net:
		var near:=near_seat()
		if not near.is_empty() and near.kind==Seats.PASSENGER:
			enter_seat(near.uid,near.kind)
			return
	if net:
		var hatch := near_seat()
		if hatch.is_empty():
			return
		if taken.has(hatch.uid):
			refuse("Cockpit taken" if hatch.kind==Seats.PILOT else "Crew pod taken")
			return
		net.request_seat(hatch.uid)
		return
	var pilot := -1
	for hatch in hatches():
		if hatch.kind==Seats.PILOT:
			pilot = hatch.uid
			break
	enter_seat(pilot,Seats.PILOT)


## Show a refusal from the host (or a local one) for a moment.
func refuse(text: String) -> void:
	notice = text
	notice_time = 2.5
	flash = 1.2


## Put the local Chubz into a seat. From outside this boards (old board());
## inside it only reassigns the seat, e.g. when the host hands out seats.
func enter_seat(uid: int, kind: String) -> void:
	seat = kind
	seat_uid = uid
	# A network grant can arrive between ticks. Drop the walking text immediately.
	holding = false
	hold = 0.0
	label.hide()
	label.text = ""
	notice = ""
	notice_time = 0.0
	if not outside:
		seat_changed.emit()
		return
	outside = false
	repack_time = 0.0
	repack_target = null
	for node in [player,null if shared_lift else rig,frame,marker]:
		if node:
			node.get_parent().remove_child(node)
			node.queue_free()
	player = null
	if not shared_lift:
		rig = null
		bridge = null
	frame = null
	marker = null
	remote = false
	settle = 0.0
	label.visible = false
	boarded.emit()
	seat_changed.emit()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func block(parent: Node3D, size: Vector3, pos: Vector3, tint: Color, solid := false) -> void:
	SetDressing.box(parent,size,pos,tint)
	if solid:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = size
		shape.position = pos
		parent.add_child(shape)


func build_lift(stack: RocketStack) -> void:
	rig = Node3D.new()
	add_child(rig)
	# Choose the least obstructed side for asymmetric boosters.
	var gap := INF
	for k in 24:
		var axis := Vector3.BACK.rotated(Vector3.UP,k*TAU/24)
		var clearance := .78
		for i in stack.parts.size():
			var offset := stack.positions[i]-Vector3(hatch_local.x,0,hatch_local.z)
			var radius := stack.parts[i].radius
			if absf(offset.dot(axis.cross(Vector3.UP))) < radius+.74:
				clearance = maxf(clearance,offset.dot(axis)+radius+.035)
		if clearance < gap-.0001:
			gap = clearance
			rig.rotation.y = k*TAU/24 - PI/2
	rig.position = Vector3(capsule.x,0,capsule.z)+rig.basis.x*(gap+1.25)
	# On rockets with wide booster clusters, bridge the remaining distance
	# at hatch height rather than moving the lift through the boosters.
	if gap>1.17:
		bridge = StaticBody3D.new()
		bridge.collision_layer = 16
		bridge.position = Vector3(-1.25-(gap-.78)*.5,levels.get(exit_uid,high),0)
		rig.add_child(bridge)
		block(bridge,Vector3(gap-.78,.075,.86),Vector3.DOWN*.038,STEEL,true)
		for side in [-1,1]:
			block(bridge,Vector3(gap-.78,.035,.038),Vector3(0,0,.42*side),EDGE)
	var mast := StaticBody3D.new()
	mast.collision_layer = 16
	rig.add_child(mast)
	var length := top()+2.55
	block(mast,Vector3(.68,.16,1.56),Vector3(1.58,.08,0),GRIP,true)
	for side in [-1,1]:
		block(mast,Vector3(.19,length,.17),Vector3(1.53,length*.5,side*.56),STEEL,true)
		block(mast,Vector3(.05,length,.07),Vector3(1.414,length*.5,side*.56),MINT)
		for j in 4:
			block(mast,Vector3(.23,.045,.206),Vector3(1.53,.22+j*.1,side*.56),EDGE)
	block(mast,Vector3(.48,.22,1.46),Vector3(1.53,length,0),EDGE,true)
	for i in range(1,ceili(length)):
		block(mast,Vector3(.1,.085,1.08),Vector3(1.53,i,0),STEEL,true)
	lift = StaticBody3D.new()
	lift.collision_layer = 16
	lift.position.y = deck_height
	rig.add_child(lift)
	block(lift,Vector3(2.5,.14,1.48),Vector3(0,-.07,0),STEEL,true)
	for j in 12:
		block(lift,Vector3(.055,.007,1.32),Vector3(-1.1+.2*j,0,0),GRIP)
	for side in [-1,1]:
		block(lift,Vector3(2.5,.055,.05),Vector3(0,-.026,side*.725),EDGE)
		for x in [-1.12,-.23,1.15]:
			block(lift,Vector3(.045,.5,.045),Vector3(x,.25,side*.7),STEEL)
		block(lift,Vector3(1.1,.048,.05),Vector3(-.68,.5,side*.7),EDGE,true)
		block(lift,Vector3(.28,.29,.26),Vector3(1.25,.04,side*.56),GRIP)
	block(lift,Vector3(.12,.91,1.27),Vector3(1.2,.455,0),STEEL,true)
	block(lift,Vector3(.045,.5,.92),Vector3(1.12,.54,0),GRIP)
	var sign := Label3D.new()
	sign.text = "CREW LIFT\nQ  DOWN    E  UP"
	sign.rotation.y = -PI/2
	sign.position = Vector3(1.087,.54,0)
	sign.pixel_size = .00135
	sign.font_size = 64
	sign.modulate = Color("#99ffe6")
	lift.add_child(sign)


# --- remote ground -------------------------------------------------------------

## Pick a clear spot beside the hull, preferably facing the camera.
func _place_frame() -> void:
	var exit := {}
	for hatch in hatches():
		if hatch.uid==exit_uid: exit = hatch
	var body: RocketBody = exit.body if not exit.is_empty() else rocket
	var stack := body.stack
	if not exit.is_empty(): hatch_local = exit.local
	capsule = body.to_global(hatch_local)
	var up: Vector3 = rocket.world.up(capsule)
	var east := Vector3.FORWARD.cross(up).normalized()
	if east.is_zero_approx(): east = Vector3.RIGHT
	var space := get_world_3d().direct_space_state
	# Face the installed ladder on exit so swimming back leads to the rungs.
	var has_rail := false
	for rail in get_tree().get_nodes_in_group("chubz_ladder"):
		if body.is_ancestor_of(rail):
			var outward: Vector3 = rail.global_basis.x.slide(up)
			if outward.length()>.5:
				east = outward.normalized()
				has_rail = true
				break
	var side := east
	var foot := capsule
	var best := INF
	for k in 12:
		var dir := east.rotated(up,k*TAU/12)
		var reach: float = (exit.radius if not exit.is_empty() else stack.parts[stack.parts.find(RocketStack.CAPSULE)].radius)+.42
		# Leave a clear vertical path past the wider lander tank on Kryos.
		if body.world.icy: reach = maxf(reach,2.1)
		var candidate := capsule+dir*reach
		var out := PhysicsRayQueryParameters3D.create(capsule,candidate+dir*.3)
		out.collision_mask = 1
		var drop := PhysicsRayQueryParameters3D.create(candidate+up*.2,candidate-up*(ground.agl(candidate)+6))
		drop.collision_mask = 1
		var hit := space.intersect_ray(drop)
		var blocked: bool = not hit.is_empty() and hit.collider==body
		var through := space.intersect_ray(out)
		if not through.is_empty() and through.collider==body and through.position.distance_to(capsule)>reach*.5:
			blocked = true
		# Prefer an unblocked side, then the ladder or the camera.
		var score := (100.0 if blocked else 0.0)-dir.dot((camera.global_position-capsule).slide(up).normalized())
		if k==0 and has_rail:
			score -= 3
		if score<best:
			best = score
			side = dir
			foot = hit.position if not hit.is_empty() and hit.collider!=body else candidate-up*ground.clearance(candidate)
	# A ray through water hits the lake bed. Start at the surface instead.
	foot += up*maxf(0.0,Terrain.SEA-rocket.world.altitude(foot))
	frame.global_transform = Transform3D(Basis(side,up,side.cross(up)),foot)


func _roam() -> void:
	var target := _target()
	if boardable().is_empty():
		marker.visible = false
		label.text = "The rocket is gone. %s watched it from outside.\nWASD   Walk     Esc   Menu" % Session.nick
		return
	var near := near_seat()
	var prompt := _board_prompt(near) if not near.is_empty() else _noun(target).left(1).to_upper()+_noun(target).substr(1)+" hatch"
	var away := player.global_position.distance_to(capsule)
	if near.is_empty():
		prompt += "     %.0f m" % away
	if notice: prompt = notice
	if near_vehicle(): prompt += "     N   Legs"
	var movement := "WASD   Swim" if player.swimming else "WASD   Walk     Space   Jump"
	if not get_tree().get_nodes_in_group("chubz_ladder").is_empty():
		movement += "     W / S   Climb"
	label.text = prompt+"\n"+movement
	var sunk: bool = ground.agl(player.global_position)< -4.0
	if away>ROAM or sunk:
		place_player()
		label.text = "%s found the way back to the rocket.\n" % Session.nick + label.text


func _build_marker() -> void:
	marker = Node3D.new()
	marker.top_level = true
	add_child(marker)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = .27
	torus.outer_radius = .33
	torus.rings = 32
	torus.ring_segments = 6
	ring.mesh = torus
	ring.rotation.x = PI/2
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.no_depth_test = true
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = MINT
	glow.render_priority = 2
	ring.material_override = glow
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.add_child(ring)
	var key := Label3D.new()
	key.text = "F"
	key.font_size = 96
	key.pixel_size = .0032
	key.outline_size = 18
	key.no_depth_test = true
	key.render_priority = 3
	key.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.add_child(key)
	var caption := Label3D.new()
	caption.font_size = 52
	caption.pixel_size = .0026
	caption.outline_size = 14
	caption.no_depth_test = true
	caption.render_priority = 3
	caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	caption.position.y = -.5
	marker.add_child(caption)


## The hatch ring: green and pulsing when F will board, pale with a distance
## when Chubz still has to get there. Drawn through the hull.
func _mark() -> void:
	if not marker or boardable().is_empty():
		return
	var eye: Vector3 = player.camera.global_position
	var ring: MeshInstance3D = marker.get_child(0)
	var key: Label3D = marker.get_child(1)
	var caption: Label3D = marker.get_child(2)
	var ready := near_hatch()
	var distance: float = eye.distance_to(capsule)
	var scale_by := clampf(distance*.16,.55,7.0)
	var pulse := 1.0+(.12*sin(Time.get_ticks_msec()*.008) if ready else 0.0)
	var up: Vector3 = rocket.world.up(capsule)
	var toward: Vector3 = (eye-capsule).normalized()
	if absf(toward.dot(up))>.98: up = player.camera.global_basis.y
	marker.global_transform = Transform3D(Basis.looking_at(-toward,up).scaled(Vector3.ONE*scale_by*pulse),capsule)
	var tint := SetDressing.HATCH_OPEN if ready else Color(MINT,.8)
	ring.material_override.albedo_color = tint
	key.modulate = tint
	key.text = "F" if ready else ""
	caption.modulate = tint
	caption.text = "BOARD" if ready else "HATCH  %.0f m" % distance
