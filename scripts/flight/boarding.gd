extends Node3D
## Service lift before launch. After landing, only installed ladders provide access.
const ROAM := 1500.0
const PAD_ROAM := 1200.0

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
const CrewLift = preload("res://scripts/flight/crew_lift.gd")
const LiftDrive = preload("res://scripts/flight/lift_drive.gd")
const PAUSE := .4                # seconds at a hatch on the way past
const HatchMarker = preload("res://scripts/flight/hatch_marker.gd")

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
var lift: StaticBody3D            # the deck of `rig`
var rig: CrewLift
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
var marker: HatchMarker
var settle: float = 0.0             # seconds the vehicle has been at rest
var flash: float = 0.0              # a refused exit attempt, for the badge
## Seats. A seat is the layout uid of its capsule (pilot) or passenger pod.
var seat: String = Seats.PILOT     # "pilot" | "passenger" | "chair" | "" (outside or spectator)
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
var lift_rate: float = 0.0            # clients: the host deck's speed and the age of that news
var lift_age: float = 0.0
var drive := LiftDrive.new()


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


## Solo may board Horizon and the jump seat directly from outside. Other pods remain multiplayer seats.
func boardable() -> Array:
	var list := hatches()
	if net:
		return list
	return list.filter(func(h): return h.kind in [Seats.PILOT,Seats.CHAIR] or h.body.stack.parts[h.index].id=="horizon")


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
	if get_parent().get("cabin") and get_parent().cabin.walking(): return ["locked",""]
	var body := seat_body()
	if body.broken:
		return ["locked",""]
	if not launched:
		return ["ok","EXIT   hold F"]
	if seat==Seats.CHAIR and not body.on_ground and (body!=rocket or body.altitude()<(11000 if rocket.world.icy else 60000)): return ["locked","STRAPPED IN"]
	if not body.on_ground and body==rocket and body.altitude()>=(11000 if rocket.world.icy else 60000) and not outside:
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
	if outside and chart.visible: return     # F and the rest belong to the map
	if eva.active:
		var people: Node = get_parent().people
		if people and (people.talking() or code==KEY_E and people.latch.addressed()): return     # E talks at the window of the station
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
	return _nearest(boardable().filter(_reaches))


## A free seat wins over a taken one at the same distance, and of two free ones the seat this
## Chubz got up from: both doors of a Duo or a Vista count as one place.
func _nearest(list: Array) -> Dictionary:
	var best := {}
	var gap := INF
	for hatch in list:
		var d: float = player.global_position.distance_to(hatch.position)
		if d<gap or (is_equal_approx(d,gap) and not taken.has(hatch.uid) and (taken.has(best.uid) or hatch.uid==exit_uid)):
			gap = d
			best = hatch
	return best


func _reaches(hatch: Dictionary) -> bool:
	var spot: Vector3 = hatch.position
	if hatch.kind==Seats.CHAIR:       # it comes down the rail for whoever stands below
		if not hatch.body.on_ground and launched: return false
		var aside: Vector3 = player.global_position-spot
		var above: float = aside.dot(rocket.world.up(spot))
		return above<1.2 and aside.slide(rocket.world.up(spot)).length()<2.3
	if remote:
		var up: Vector3 = rocket.world.up(spot)
		var offset: Vector3 = player.global_position+up*.43-spot
		var reach: float = hatch.radius+1.15
		return absf(offset.dot(up))<.9 and offset.slide(up).length()<reach
	var torso := player.position + Vector3.UP*.43
	return absf(torso.y-spot.y)<.69 and Vector2(torso.x-spot.x,torso.z-spot.z).length() < maxf(1.68,hatch.radius+1.0)


## The hatch the marker points at: the one in reach (`near`), else the nearest of
## the boardable `list`, else the exit hatch. Also refreshes `capsule`.
func _target(list: Array, near: Dictionary) -> Dictionary:
	var doors := list.filter(func(h): return h.kind!=Seats.CHAIR)      # the way home is a hatch
	var best := near if not near.is_empty() else _nearest(doors if doors else list)
	if best.is_empty():
		for hatch in hatches():
			if hatch.uid==exit_uid:
				best = hatch
	if not best.is_empty():
		capsule = best.position
	return best


func _noun(hatch: Dictionary) -> String:
	return "crew pod" if hatch.get("kind","")==Seats.PASSENGER else "jump seat" if hatch.get("kind","")==Seats.CHAIR else "capsule"


func _board_prompt(hatch: Dictionary) -> String:
	if taken.has(hatch.uid):
		return "Cockpit taken" if hatch.kind==Seats.PILOT else "Jump seat taken" if hatch.kind==Seats.CHAIR else "Crew pod taken"
	return "F   Board %s" % _noun(hatch)


## On the cable: another free way in within reach, a hatch or a jump seat, or {}.
func eva_door() -> Dictionary:
	if not eva.active or eva.held: return {}
	var at := player.global_position+player.global_basis*Vector3(0,.78,0)
	return _nearest(boardable().filter(func(h):
		if h.body!=rocket or h.uid==eva.home_uid or taken.has(h.uid) or eva.shut(self,h.uid)!="" or get_parent().jobs.seat_uid==h.uid: return false
		if h.kind==Seats.PILOT and net and Session.is_client(): return false
		return at.distance_to(h.position+eva.outward(h)*h.radius)<1.0))


func eva_board() -> void:
	var door := eva_door()
	if door.is_empty(): return
	var chairs = get_parent().chairs
	if net: net.request_eva(false)
	else: eva.finish(self)
	chairs.leaves(eva.home_uid,eva.home_kind,door.kind)      # the cockpit waits, see there
	if net: net.request_seat(door.uid)
	else: enter_seat(door.uid,door.kind)


## Kind of the seat of `peer`, "" on foot.
func seat_kind(peer: int) -> String:
	if not net: return seat
	return net.kind_of(net.my_seat_of(peer))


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
			if body.stack.parts[i].id in ["chute","side_chute","drogue"]:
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
			var hatch_name := _noun({"kind":seat})
			label.text = "Leaving %s    %d%%" % [hatch_name,mini(100,roundi(100*hold/HOLD))]
			if hold>=HOLD: disembark()
	if eva.active: return
	if shared_lift:
		_shared_lift(dt)
	if not outside:
		if not holding:
			label.visible = not notice.is_empty() and not body.broken
			label.text = notice
			# v0.0.25: whoever sits inside sees the reentry clock while somebody is outside.
			var crew_out: bool = net != null and not net.eva_crew.is_empty()
			if crew_out and not body.broken:
				label.visible = true
				label.text = eva.watch(self) + ("\n" + notice if notice else "")
		return
	var people: Variant = get_parent().get("people")
	if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED and not mission.open and not chart.visible and not (people and people.talking()):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Finding the hatches walks every part of every body: once per tick is enough.
	var list := boardable()
	var near := _nearest(list.filter(_reaches))
	if marker and not list.is_empty():
		marker.point(capsule,rocket.world.up(capsule),player.camera,not near.is_empty())
	var target_chute := nearby_chute(player.global_position) if not mission.open and not chart.visible and not player.swimming else null
	var repack_hint := _repack_tick(dt, target_chute, Input.is_physical_key_pressed(KEY_R))
	if remote:
		_roam(list,near)
		if repack_hint:
			label.text = repack_hint + "\n" + label.text
		return
	if launched:
		_left_behind()
		return
	var here := rig.to_local(player.position)
	var above := absf(here.z)<.72 and absf(here.x)<1.25
	var riding := above and absf(here.y-deck_height)<.08 and player.velocity.y<=.01
	var nearby := absf(here.x)<2.6 and absf(here.z)<2.1
	var docked := is_equal_approx(deck_height,high)
	var parked := _parked()
	var target := _target(list,near)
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
	near = _nearest(list.filter(_reaches))   # the deck may have carried the rider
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
	# v0.0.40: the whole spaceport may be walked, it used to end 56 m from the hatch.
	var wheels = get_parent().get("puffins")
	if wheels and wheels.riding>=0: return
	if ground.agl(player.global_position)< -4.0 or player.position.distance_to(capsule)>PAD_ROAM and (not wheels or not wheels.within(player.global_position)):
		place_player()


## Hatch the deck stands at, or -1.
func _parked() -> int:
	var found := -1
	for uid in levels:
		if is_equal_approx(deck_height,levels[uid]): found = uid
	return found


## Moves the deck one tick: Q/E `motion` (-1..1), docking at the top hatch,
## parking at a hatch and a short pause at lower hatches on the way.
## `docked` / `parked` describe the deck before this tick's level update.
func _drive_deck(motion: float, dt: float, docked: bool, parked: int, riding: bool) -> void:
	# Somebody stands under the deck: it stays where it is.
	if drive.speed<0 and _underneath(): drive.halt()
	# Pause briefly at a lower hatch on the way, then carry on if still held.
	detent = maxf(0,detent-dt) if motion!=0 else 0.0
	if detent>0: motion = 0.
	var next := deck_height
	var still := motion==0 and drive.speed==0
	if motion<=0: top_stop = false
	if parked>=0 and levels.has(parked) and still: next = levels[parked]   # legs raise the hatch
	elif docked and still: next = high
	elif docked and top_stop: next = high
	else:
		next = clampf(drive.step(deck_height,motion,stops(),dt),DECK_LOW,top())
		if drive.docked and motion!=0:
			# v19: riding up, the deck stops at the top hatch; let go of E and
			# press it again to climb the last LIFT_EXTRA metres.
			if is_equal_approx(next,high): top_stop = motion>0
			elif next<high and next>DECK_LOW: detent = PAUSE
	_move_deck(next,riding)


## Heights the deck docks at: every hatch and both ends of the mast.
func stops() -> Array:
	return levels.values()+[DECK_LOW,top()]


## The local Chubz is below the deck, close enough to be hit.
func _underneath() -> bool:
	if not outside or remote or not player: return false
	var here := rig.to_local(player.position)
	return absf(here.z)<.95 and absf(here.x)<1.45 and here.y<deck_height-.08 and here.y+1.25>deck_height


func _move_deck(next: float, riding: bool) -> void:
	rig.run(next,drive.speed)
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
	return net != null and net.anyone_outside()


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
	rig.show_lift(lift_wanted())
	var docked := is_equal_approx(deck_height,high)
	var parked := _parked()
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
		lift_age += dt
		_move_deck(clampf(drive.follow(deck_height,clampf(lift_target,DECK_LOW,top()),lift_rate,lift_age,stops(),dt),DECK_LOW,top()),riding)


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
			eva.start(self,seat_uid)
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
		rig.show_lift(true)
		add_child(player)
	else:
		_update_levels()
		deck_height = levels.get(exit_uid,high)
		drive.halt()
		build_lift(stack)
		add_child(player)
	player.platform_floor_layers = 0
	Jetpack.attach(player)   # v18 jetpack: on the planet only, never in the hangar
	place_player()
	marker = HatchMarker.new()
	add_child(marker)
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
		if hatch.kind==Seats.CHAIR: continue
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
	# Out of a jump seat he steps down where it stands, not onto the lift.
	var chairs = get_parent().get("chairs")
	if chairs and not chairs.of(exit_uid).is_empty():
		player.position = chairs.step_off(chairs.of(exit_uid))
		player.rotation.y = 0.
		player.look_x = 0.
		player.head.rotation.x = 0.
		player.reset_physics_interpolation()
		return
	player.rotation.y = rig.rotation.y+PI/2
	player.look_x = -.17
	player.head.rotation.x = player.look_x
	player.reset_physics_interpolation()


## F at a hatch. Solo: always the pilot seat, as before. Online: ask the host,
## which answers with enter_seat() or refuse().
func board() -> void:
	if not net:
		var near:=near_seat()
		if not near.is_empty() and near.kind in [Seats.PASSENGER,Seats.CHAIR]:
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


func build_lift(stack: RocketStack) -> void:
	rig = CrewLift.new()
	add_child(rig)
	rig.build(stack,hatch_local,capsule,deck_height,levels.get(exit_uid,high),top())
	lift = rig.deck
	bridge = rig.bridge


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
		var reach: float = (exit.radius if not exit.is_empty() else stack.parts[stack.cockpit()].radius)+.42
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
	foot += up*maxf(0.0,Terrain.tide()-rocket.world.altitude(foot))
	frame.global_transform = Transform3D(Basis(side,up,side.cross(up)),foot)


## The rocket went off while this Chubz stood on the pad or on the lift: from now on it walks
## on the planet like after a landing. Placing it beside the climbing hatch again, as before
## v0.0.40, threw it into the air, and 500 m under the ground with every shift of the origin.
func _left_behind() -> void:
	remote = true
	var up := rocket.world.up(player.global_position)
	var here := player.global_transform
	frame = Node3D.new()
	add_child(frame)
	frame.global_transform = Transform3D(rocket.world.tangent(rocket.world.planet(here.origin)),here.origin-up*ground.clearance(here.origin))
	player.reparent(frame)
	player.lake_world = rocket.world
	player.camera.far = 60000
	player.reset_physics_interpolation()


func _roam(list: Array, near: Dictionary) -> void:
	var target := _target(list,near)
	if list.is_empty():
		marker.visible = false
		label.text = "The rocket is gone. %s watched it from outside.\nWASD   Walk     Esc   Menu" % Session.nick
		return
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
	# At a cliff the height under his feet and the wall beside him differ by metres.
	var sunk: bool = ground.agl(player.global_position)<(-14.0 if rocket.world.icy else -4.0)
	# Never after a rocket that flies: see crew_watch.gd.
	var wheels = get_parent().get("puffins")      # beside a Puffin the whole planet is in reach
	if wheels and wheels.riding>=0: return
	if sunk or (away>(6000.0 if rocket.world.icy else ROAM) and rocket.on_ground and (not wheels or not wheels.within(player.global_position))):
		place_player()
		label.text = "%s found the way back to the rocket.\n" % Session.nick + label.text
