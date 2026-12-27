extends Node
## v22: time warp in flight, x1 -> x2 -> x4 -> x10 -> x100 (FlightSession adds this node as "Warp").
##
## Keys (inside the rocket only):  .  propose the next step   ,  back to x1 now
##                                  Y / N  agree / decline a proposal (online)
## Solo: . and , act at once. Online the host decides: the proposer counts as
## "yes", everybody else gets a plate for VOTE_SECONDS and raises a hand on the
## crew portraits when agreeing; all yes -> warp, any N or the timeout -> off.
## Any player's , drops to x1 at once, no vote.
##
## Keep 60 Hz game physics through x4. Space warp caps cost at 240 real ticks/s.
## The host (or Solo) stops the warp for everybody, with the reason on the HUD:
## below STOP_AGL while descending, the parachute opening, staging, somebody
## outside, the vehicle lost, touchdown. Leaving the flight resets x1 (_exit_tree,
## Navigation.go).

const STEPS := [1, 2, 4, 10, 100]
const VOTE_SECONDS := 10.0
const STOP_AGL := 2000.0
## v0.0.40: under a fully open canopy the way down may be shortened.
const CANOPY_MAX := 4
const CANOPY_AGL := 70.0
const NOTE_SECONDS := 4.0
const LOW_ORBIT := 10000.0            # m, lowest point of an orbit round Kryos that may run at x10
const BASE_TICKS := 60
const BASE_STEPS := 8

var flight: FlightSession
var factor: int = 1
## {to, by, votes: {peer: true}, until (msec, host clock)}; guests keep "left" (s).
var proposal: Dictionary = {}
var left: float = 0.0                  # seconds the proposal has left (shown)
var note: String = ""
var note_left: float = 0.0             # real seconds
var stage_seen: int = 0
var stops: int = 0                     # automatic stops on this machine (tests)
var reason: String = ""                # the last stop / refusal (tests)
var sent_timer: float = 0.0
var ui := CanvasLayer.new()
var badge: Label
var line: Label
var plate: PanelContainer
var plate_text: Label


## Engine settings of warp `n` (1 = normal). Static: Navigation resets with it.
static func engine(n: int) -> void:
	Engine.time_scale = float(n)
	Engine.physics_ticks_per_second = BASE_TICKS * mini(n,4)
	Engine.max_physics_steps_per_frame = BASE_STEPS * mini(n,4)


func _ready() -> void:
	name = "Warp"
	stage_seen = flight.stage
	_build_ui()
	engine(1)
	Session.roster_changed.connect(_roster)


## Somebody joined or left (or the session ended): back to x1, no vote.
func _roster() -> void:
	if not host() or (factor == 1 and proposal.is_empty()):
		return
	proposal = {}
	_switch(1, "WARP STOPPED   the crew changed")
	_share()


func _exit_tree() -> void:
	engine(1)


func host() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- input


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if flight.boarding.outside or flight.chart.visible:
		return
	match event.physical_keycode:
		KEY_PERIOD:
			ask("yes" if not proposal.is_empty() else "propose")
		KEY_COMMA:
			ask("stop")
		KEY_Y:
			if proposal.is_empty():
				return
			ask("yes")
		KEY_N:
			# N is the legs key: only taken while a proposal waits for this player.
			if proposal.is_empty() or proposal.votes.has(Session.me()):
				return
			ask("no")
		_:
			return
	get_viewport().set_input_as_handled()


## This player's request: "propose", "yes", "no", "stop".
func ask(kind: String) -> void:
	if Session.is_client():
		Session.to_host(self, "warp_ask", [kind], 8)
	else:
		_ask(Session.me(), kind)


## Host: a guest's request (Session.scene_call).
func warp_ask(kind: String) -> void:
	var peer := Session.caller(self)
	if peer != 0 and Session.players.has(peer):
		_ask(peer, kind)


func _ask(peer: int, kind: String) -> void:
	var who := Session.player_name(peer) if Session.online() else Session.nick
	match kind:
		"stop":
			proposal = {}
			if factor > 1:
				_switch(1, "%s stopped the warp" % who)
			else:
				_say("")
		"propose":
			if not proposal.is_empty():
				_ask(peer, "yes")
				return
			if factor >= STEPS[-1]:
				_say("Warp is at its top, ×%d" % factor)
				_share()
				return
			var to: int = STEPS[STEPS.find(factor)+1]
			var why := blocker(to)
			if why != "":
				_say("No warp: %s" % why)
				_share()
				return
			if not Session.online():
				_switch(to, "")
				return
			proposal = {"to": to, "by": peer, "votes": {peer: true}, "until": Time.get_ticks_msec() + int(VOTE_SECONDS * 1000.0)}
			_tally()
		"yes":
			if proposal.is_empty():
				return
			proposal.votes[peer] = true
			_tally()
		"no":
			if proposal.is_empty():
				return
			proposal = {}
			_say("%s declined the warp" % who)
	_share()


## Host: everybody in the session agreed -> warp.
func _tally() -> void:
	for peer in Session.players:
		if not proposal.votes.has(peer):
			return
	var to: int = proposal.to
	proposal = {}
	var why := blocker(to)
	if why != "":
		_say("Warp vote cancelled: %s" % why)
		return
	_switch(to, "")


func _switch(n: int, why: String) -> void:
	if n == factor and why == "":
		return
	factor = n
	engine(n)
	stage_seen = flight.stage
	if why != "":
		_say(why)
	_share()


func _say(text: String) -> void:
	note = text
	note_left = NOTE_SECONDS if text != "" else 0.0
	reason = text if text != "" else reason


# ---------------------------------------------------------------- rules (host)


func _outside() -> bool:
	if flight.cabin and not flight.cabin.poses.is_empty(): return true
	if flight.eva_busy() or flight.boarding.outside:
		return true
	return flight.net != null and flight.net.anyone_outside()


## Why the warp may not go up now, or "".
func blocker(target: int = 1) -> String:
	var b: RocketBody = flight.rocket
	if b.broken:
		return "the vehicle is lost"
	if not flight.launched:
		return "launch first"
	if b.on_ground or flight.ground.agl(b.position) < 30.0:
		return "on the ground"
	if _outside():
		return "everybody seated first"
	if canopy():
		return "×%d is enough under a parachute" % CANOPY_MAX if target > CANOPY_MAX else "almost down" if flight.ground.agl(b.position) < CANOPY_AGL else ""
	if b.recovery.inflation > 0.0 or b.recovery.chute_state in ["Drogue", "Deploying", "Deployed"]:
		return "parachute opening"
	if flight.ground.agl(b.position) < STOP_AGL and b.linear_velocity.dot(b.up()) < 0.0:
		return "below 2 km"
	return _space_limit(target)


## The main canopy is open and the rocket hangs under it.
func canopy() -> bool:
	var b: RocketBody = flight.rocket
	return b.recovery.chute_state == "Deployed" and b.recovery.inflation > .97 and b.linear_velocity.length() < 25.0


func _space_limit(target: int) -> String:
	var b := flight.rocket
	if flight.orbital.docked(): return ""
	if flight.orbital.busy() or flight.orbital.met and flight.orbital.gap() < 30000.0:
		return "station ahead: x4 maximum" if target > 4 else ""
	if target >= 10 and b.world.icy:
		# Once round Kryos takes a while: x10 on an orbit that holds by itself.
		if target > 10: return "Kryos proximity: x10 maximum"
		if flight.throttle_command > 0 or b.throttle > 0 or b.delivered_thrust > 0: return "cut engines for x10 (X)"
		return "" if steady() else "x10 needs a stable orbit above %d km" % int(LOW_ORBIT*.001)
	if target == 100:
		if b.altitude() < 200000.0:
			return "x100 requires 200 km altitude"
		if flight.throttle_command > 0 or b.throttle > 0 or b.delivered_thrust > 0:
			return "cut engines for x100 (X)"
		for i in b.engines:
			var row: Dictionary = b.stack.entries[i]
			if b.stack.parts[i].solid and row.get("active",false) and row.remaining > 0:
				return "booster burning"
	elif target == 10 and b.altitude() < 70000.0:
		return "x10 requires 70 km altitude"
	return ""


## A closed orbit round Kryos that touches neither the ground nor the thin air.
func steady() -> bool:
	var b := flight.rocket
	var p: PackedFloat64Array = b.world.planet(b.global_position)
	var o := preload("res://scripts/flight/orbit.gd").solve(Vector3(p[0],p[1],p[2]),b.linear_velocity)
	return o.has("ap") and o.pe > LOW_ORBIT and o.ap < 400000.0


## Why a running warp must stop now, or "".
func stop_reason() -> String:
	var b: RocketBody = flight.rocket
	if b.broken:
		return "vehicle lost"
	if b.on_ground:
		return "touchdown"
	if _outside():
		return "somebody is outside"
	if flight.stage != stage_seen:
		return "staging"
	if canopy():
		return "almost down" if flight.ground.agl(b.position) < CANOPY_AGL else "parachute" if factor > CANOPY_MAX else ""
	if b.recovery.inflation > 0.0 or b.recovery.chute_state in ["Drogue", "Deploying", "Deployed"]:
		return "parachute opening"
	if flight.ground.agl(b.position) < STOP_AGL and b.linear_velocity.dot(b.up()) < 0.0:
		return "below 2 km"
	return _space_limit(factor)


func _physics_process(_delta: float) -> void:
	if not host() or not is_instance_valid(flight.rocket):
		return
	if not proposal.is_empty():
		var why := blocker(proposal.to)
		if why != "":
			proposal = {}
			_say("Warp vote cancelled: %s" % why)
			_share()
		elif Time.get_ticks_msec() >= int(proposal.until):
			proposal = {}
			_say("Warp vote ran out")
			_share()
	if factor > 1:
		var why := stop_reason()
		if why != "":
			stops += 1
			_switch(1, "WARP STOPPED   %s" % why)
	else:
		stage_seen = flight.stage


# ---------------------------------------------------------------- sharing


## Host -> guests: [factor, proposal to, by, voters, seconds left, note].
func _state() -> Array:
	var voters := PackedInt32Array()
	var to := 0
	var by := 0
	var secs := 0.0
	if not proposal.is_empty():
		to = proposal.to
		by = proposal.by
		for peer in proposal.votes:
			voters.append(peer)
		secs = maxf(0.0, (int(proposal.until) - Time.get_ticks_msec()) / 1000.0)
	return [factor, to, by, voters, secs, note if note_left > 0.0 else ""]


func _share() -> void:
	_show_votes()
	if Session.is_host():
		Session.send(Callable(Session, "rpc").bind("warp_state", _state()), 32)


## Guest: the host's warp.
func receive_state(data: Array) -> void:
	if data.size() < 6:
		return
	var n := int(data[0])
	if n != factor:
		factor = n
		engine(n)
		# The copy of the rocket follows the host's clock: start it again.
		if flight.net:
			flight.net.resync_clock()
	if int(data[1]) > 0:
		var votes := {}
		for peer in data[3]:
			votes[int(peer)] = true
		proposal = {"to": int(data[1]), "by": int(data[2]), "votes": votes}
		left = float(data[4])
	else:
		proposal = {}
	var text := String(data[5])
	if text != "" and text != note:
		_say(text)
	_show_votes()


# ---------------------------------------------------------------- HUD


func _process(delta: float) -> void:
	var real := delta / maxf(Engine.time_scale, 1.0)
	note_left = maxf(0.0, note_left - real)
	if host() and not proposal.is_empty():
		left = maxf(0.0, (int(proposal.until) - Time.get_ticks_msec()) / 1000.0)
	elif not proposal.is_empty():
		left = maxf(0.0, left - real)
	if Session.is_host():
		# Late joiners and lost packets: repeat while anything is going on.
		sent_timer -= real
		if sent_timer <= 0.0 and (factor > 1 or not proposal.is_empty()):
			sent_timer = 1.0
			Session.send(Callable(Session, "rpc").bind("warp_state", _state()), 32)
	badge.visible = factor > 1
	badge.text = "WARP  ×%d" % factor
	line.visible = note_left > 0.0
	line.text = note
	plate.visible = not proposal.is_empty()
	if plate.visible:
		var mine: bool = proposal.votes.has(Session.me())
		var who := Session.player_name(int(proposal.by))
		var count := "%d/%d" % [proposal.votes.size(), maxi(Session.players.size(), 1)]
		plate_text.text = ("WARP  ×%d  proposed by %s   ·   waiting for the crew  %s   (%d s)" if mine
			else "WARP  ×%d  proposed by %s   ·   Y agree   N decline   %s   (%d s)") % [proposal.to, who, count, ceili(left)]


## Raised hands on the crew portraits of everybody who said yes.
func _show_votes() -> void:
	var panel = flight.flight_hud.get("crew_panel")
	if panel == null or not panel.has_method("raise_hand"):
		return
	var peers: Array = Session.players.keys() if Session.online() else [Session.me()]
	for peer in peers:
		panel.raise_hand(int(peer), not proposal.is_empty() and proposal.votes.has(int(peer)))


func _build_ui() -> void:
	ui.name = "WarpHud"
	ui.layer = 4
	add_child(ui)
	# Below the objective chip (y 120..~175) and the annunciator strip above it.
	badge = _label(24, SetDressing.PROMPT)
	badge.add_theme_font_override("font", SetDressing.font("heavy"))
	_top(badge, 196)
	line = _label(20, SetDressing.READY)
	_top(line, 240)
	plate = PanelContainer.new()
	var style := SetDressing.surface(SetDressing.PANEL_FILL, 12, SetDressing.PANEL_EDGE, 1)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 8
	style.content_margin_bottom = 9
	plate.add_theme_stylebox_override("panel", style)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(plate)
	_top(plate, 282)
	plate_text = Label.new()
	plate_text.add_theme_font_size_override("font_size", 19)
	plate_text.add_theme_font_override("font", SetDressing.font("bold"))
	plate_text.add_theme_color_override("font_color", SetDressing.TEXT)
	plate.add_child(plate_text)
	plate.hide()
	line.hide()
	badge.hide()


func _label(px: int, tint: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_font_override("font", SetDressing.font("bold"))
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_outline_color", Color("#0c202a"))
	label.add_theme_constant_override("outline_size", 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(label)
	return label


## A box centred on the top edge at `y`, growing around its content.
func _top(box: Control, y: float) -> void:
	box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.offset_left = 0
	box.offset_right = 0
	box.offset_top = y
	box.offset_bottom = y
