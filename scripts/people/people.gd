extends Node3D
## The people of the stations (launch.gd adds this node as "People"): five on the ground, and
## Latch behind the window of Halfway Station (latch.gd).
## Each stands near the pad of the own station, walks a few steps, looks at whoever comes
## by and talks (talk_window.gd). Figures exist only around the local camera's Chubz and
## nothing here is sent over the network: contracts and reputation come from Contracts,
## the passenger from the "Jobs" node, the rest is local idling.
##
## People keep station coordinates (the local frame of station.sites[i].node), so a
## floating-origin shift needs nothing from them.

const Person := preload("res://scripts/people/person.gd")
const Lines := preload("res://scripts/people/lines.gd")
const Deals := preload("res://scripts/people/deals.gd")
const TalkWindow := preload("res://scripts/people/talk_window.gd")
const Props := preload("res://scripts/props.gd")
const SCALE := .5            # a planet Chubz is half size (boarding.gd)
const MAKE := 2000.0         # metres: figures are built closer than this and freed beyond twice as far
const LIVE := 400.0          # nothing moves farther away
const LOOK := 12.0
const REACH := 2.0           # from the figure's front to the player
const HEAR := 60.0           # captions
const LAYER := 32            # players bump into it, snowballs hit it, rockets do not
const STRIDE := .55          # metres per second
const ROAM := 2.2
## Where each one stands, station frame, and which way (degrees, 180 looks at the pad).
const SPOTS := {&"kettle": [Vector3(-11.5,0,42.6),190.], &"dune": [Vector3(4.6,0,42.6),170.], &"ridge": [Vector3(-9.6,0,43.2),200.],
	&"polar": [Vector3(-13.6,0,43.4),185.], &"volcano": [Vector3(2.2,0,43.0),190.]}
const ORDER := [&"kettle",&"dune",&"ridge",&"polar",&"volcano"]      # on the ground
const EVERYBODY := ORDER+[&"halfway"]

var flight: FlightSession
var crew := {}               # client -> {figure, body, at, yaw, goal, wait, act, act_time, station, seen}
var moved := {}              # client -> station id of a finished passenger contract
var fresh := {}              # client -> {"opened": part ids, "pay", "rep"}: not talked about yet
var greeted := {}            # clients met on this flight
var talk: TalkWindow
var latch := preload("res://scripts/people/latch.gd").new()
var clock := 0.0
var sleeping := true         # nobody of ours is near: only a distance test runs
var passenger: Person        # the client in the Vista cabin, a child of the cockpit interior
var ui := CanvasLayer.new()
var hint: PanelContainer
var hint_text: Label
var caption: PanelContainer
var caption_text: Label
var caption_name: Label
var caption_left := 0.0
var _scan := 0.0
var _landed := true
var _broken := false
var _revision := -1
var _was := ""               # id and state of the contract last seen
var _levels := {}


func _ready() -> void:
	name = "People"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	process_physics_priority = 51     # after the station node has placed its sites
	process_priority = 20             # after the cabin view has placed its interior
	_landed = is_instance_valid(flight.rocket) and flight.rocket.on_ground
	_notice()
	_build_ui()
	talk = TalkWindow.new()
	talk.people = self
	add_child(talk)
	latch.people = self
	latch.flight = flight
	add_child(latch)


func jobs() -> Node:
	var node: Variant = flight.get("jobs")
	return node if node is Node else flight.get_node_or_null("Jobs")


## The client that rides along, &"" for nobody.
func riding() -> StringName:
	var node := jobs()
	return StringName(node.riding) if node else &""


## The local Chubz on its feet, or null.
func walker() -> CharacterBody3D:
	var b = flight.boarding
	return b.player if b.outside and is_instance_valid(b.player) and not b.eva.active else null


func eye() -> Vector3:
	var player := walker()
	if player: return player.global_position
	return flight.rocket.global_position if is_instance_valid(flight.rocket) else Vector3.INF


func site(id: StringName) -> Node3D:
	for s in flight.station.sites:
		if s.station.id==id: return s.node
	return null


## The station a client stands at now, &"" when away for this flight.
func whereabouts(client: StringName) -> StringName:
	return moved.get(client,client)


# ---------------------------------------------------------------- figures


## Twice a second: who is worth having. The only cost while everybody is far away.
func _survey() -> void:
	var from := eye()
	sleeping = true
	for client in ORDER:
		var place := &"" if flight.world.icy or riding()==client else whereabouts(client)
		var node := site(place) if place!=&"" else null
		var away := node.global_position.distance_to(from) if node else INF
		if crew.has(client) and (away>MAKE*2. or crew[client].station!=place): _drop(client)
		if away<MAKE and not crew.has(client): _make(client,place,node)
		if crew.has(client):
			crew[client].away = away
			crew[client].figure.visible = away<LIVE*1.5
			if away<LIVE: sleeping = false
	if latch.survey(): sleeping = false


func _make(client: StringName, place: StringName, node: Node3D) -> void:
	var figure := Person.new()
	figure.build(client)
	node.add_child(figure)
	figure.scale = Vector3.ONE*SCALE
	var spot: Array = SPOTS[place]
	var home: Vector3 = spot[0]
	if place!=client: home += Vector3(-2.6,0,-.6)      # a guest at somebody else's station
	var body := StaticBody3D.new()
	body.name = "Bump"
	body.collision_layer = LAYER
	body.collision_mask = 0
	var shape := CapsuleShape3D.new()
	shape.radius = .27
	shape.height = .90
	var holder := CollisionShape3D.new()
	holder.shape = shape
	holder.position.y = .45
	body.add_child(holder)
	node.add_child(body)
	crew[client] = {"figure":figure,"body":body,"home":home,"at":home,"yaw":deg_to_rad(spot[1]),"rest":deg_to_rad(spot[1]),"goal":home,
		"wait":randf_range(3,8),"act":"","act_time":0.,"station":place,"away":0.,"mood":0.}
	_put(crew[client])


func _drop(client: StringName) -> void:
	if talk.client==client: talk.close()
	crew[client].figure.queue_free()
	crew[client].body.queue_free()
	crew.erase(client)


## Feet on the ground the player walks on.
func _put(c: Dictionary) -> void:
	var node: Node3D = c.figure.get_parent()
	var p: Vector3 = node.to_global(Vector3(c.at.x,0,c.at.z))
	c.at.y = -flight.ground.agl(p)
	c.figure.position = c.at
	c.body.position = c.at


func _physics_process(dt: float) -> void:
	position = Vector3.ZERO
	_scan -= dt
	if _scan<=0.:
		_scan = .5
		_survey()
		_notice()
	_events()


func _process(dt: float) -> void:
	clock += dt
	_cabin(dt)
	_captions(dt)
	if sleeping:
		hint.hide()
		return
	for client in crew:
		if crew[client].away<LIVE and not crew[client].has("cabin"): _live(client,crew[client],dt)
	var who := addressed()
	hint.visible = who!=&""
	if who!=&"": hint_text.text = "[ E ]   TALK TO %s" % String(Career.CLIENTS[who].name).to_upper()


func _live(client: StringName, c: Dictionary, dt: float) -> void:
	var figure: Person = c.figure
	var node: Node3D = figure.get_parent()
	var friend := _nearest(figure)
	var face: float = c.rest
	figure.walk = 0.
	figure.look = figure.look.lerp(Vector2.ZERO,minf(1.,dt*3.))
	c.act_time -= dt
	c.mood -= dt
	if c.mood<=0. and figure.cheering<=0.: figure.mood = "IDLE"
	if friend:
		var to: Vector3 = node.to_local(friend.global_position)-c.at
		face = atan2(to.x,to.z)
		var turn := wrapf(face-c.yaw,-PI,PI)
		figure.look = figure.look.lerp(Vector2(clampf(turn*1.4,-1,1),clampf((to.y+.05)/maxf(.6,Vector2(to.x,to.z).length())*1.2,-.6,.6)),minf(1.,dt*7.))
		if absf(turn)<.5: face = c.yaw      # the eyes are enough
		c.goal = c.at
		c.act = ""
	else:
		var way: Vector3 = c.goal-c.at
		way.y = 0
		if way.length()>.06:
			face = atan2(way.x,way.z)
			if absf(wrapf(face-c.yaw,-PI,PI))<.6:
				figure.walk = STRIDE/SCALE
				c.at += way.normalized()*minf(STRIDE*dt,way.length())
				_put(c)
		else:
			c.wait -= dt
			if c.wait<=0.: _idle(client,c)
	c.yaw += clampf(wrapf(face-c.yaw,-PI,PI),-dt*2.6,dt*2.6)
	figure.rotation.y = c.yaw
	_act(client,c)
	var env: Node = flight.camera_rig.weather
	figure.wind = .35+(clampf(env.storm+env.blizzard+env.sand,0,1.2) if env else 0.)
	figure.animate(dt)


## Something to do while nobody is around: a few steps or the own business.
func _idle(client: StringName, c: Dictionary) -> void:
	c.wait = randf_range(5,12)
	if randf()<.5:
		c.act = "work"
		c.act_time = randf_range(3,6)
		return
	var a := randf()*TAU
	var goal: Vector3 = c.home+Vector3(sin(a),0,cos(a))*randf_range(.6,ROAM)
	if _open(c,goal): c.goal = goal


## No wall, crate or player on the straight way there.
func _open(c: Dictionary, goal: Vector3) -> bool:
	var node: Node3D = c.figure.get_parent()
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := SphereShape3D.new()
	shape.radius = .34
	query.shape = shape
	query.collision_mask = 1|2|4|8|16|256
	var lift := Vector3.UP*.5
	query.transform = Transform3D(Basis(),node.to_global(c.at+lift))
	query.motion = node.to_global(Vector3(goal.x,c.at.y,goal.z)+lift)-query.transform.origin
	return get_world_3d().direct_space_state.cast_motion(query)[0]>=1.


func _act(client: StringName, c: Dictionary) -> void:
	var figure: Person = c.figure
	figure.reach = null
	if c.act=="" or c.act_time<=0.:
		c.act = ""
		return
	var t: float = clock
	match client:
		&"kettle": figure.look = Vector2(.4*sin(t*1.7),-.5)              # tastes, thinks
		&"dune": figure.look = Vector2(.7,-.25+.15*sin(t*2.))            # reads the scales
		&"ridge":                                                       # up there
			figure.look = Vector2(-.35,.8)
			figure.reach = Vector3(-.78,1.72+.03*sin(t*2.),.55)
		&"polar": figure.look = Vector2(signf(sin(t*1.3))*.9,.05)        # checks that nobody is here
		&"volcano":
			figure.look = Vector2(.55,.45)
			figure.reach = Vector3(.30,1.02,.80+.05*absf(sin(t*4.)))     # pats the wrench


## The closest Chubz within LOOK metres, own or a friend's.
func _nearest(figure: Node3D) -> Node3D:
	var best: Node3D = null
	var gap := LOOK
	var bodies := [walker()]
	if flight.net and flight.net.avatars:
		for peer in flight.net.avatars.avatars: bodies.append(flight.social.body(peer))
	for b in bodies:
		if not is_instance_valid(b): continue
		var d: float = b.global_position.distance_to(figure.global_position)
		if d<gap:
			gap = d
			best = b
	return best


# ---------------------------------------------------------------- what they notice


func _events() -> void:
	var r := flight.rocket
	if not is_instance_valid(r): return
	var down: bool = r.on_ground
	if r.broken and not _broken: _witness("crash",r.global_position)
	elif down and not _landed and not r.broken and flight.launched: _witness("landed",r.global_position)
	_broken = r.broken
	_landed = down


func _witness(what: String, at: Vector3) -> void:
	if sleeping: return
	for client in crew:
		var c: Dictionary = crew[client]
		if c.away>LIVE or c.figure.global_position.distance_to(at)>300.: continue
		if what=="landed": c.figure.wave(3.2)
		say(client,what)


## Says a line of `moment`; shown as a caption to whoever stands close.
func say(client: StringName, moment: String) -> void:
	if not crew.has(client): return
	var c: Dictionary = crew[client]
	var line := Lines.pick(client,moment)
	c.figure.talk(Lines.length(line))
	c.figure.mood = Lines.mood(moment)
	c.mood = 3.
	if talk.client==client: talk.speak(line)
	elif (c.away<HEAR+60. or c.has("cabin")) and (c.has("cabin") or c.figure.global_position.distance_to(eye())<HEAR):
		caption_name.text = String(Career.CLIENTS[client].name).to_upper()
		caption_text.text = line
		caption_left = Lines.length(line)+1.6
		caption.show()


## Contract finished, or reputation moved: works the same for the host and a guest.
func _notice() -> void:
	if Contracts.revision==_revision: return
	_revision = Contracts.revision
	var now := Contracts.current()
	var state := "%s %s" % [now.get("id",""),Contracts.status()]
	var before := _levels.duplicate()
	for client in EVERYBODY: _levels[client] = Career.level(client)
	var done := Contracts.status()==Contracts.COMPLETE and _was=="%s %s" % [now.id,Contracts.ACTIVE]
	_was = state
	if not done: return
	var rider := StringName(now.get("passenger",&""))
	if rider!=&"" and rider in ORDER: moved[rider] = StringName(now.get("station",&""))
	var client := Deals.client_of(now)
	if not client in EVERYBODY: return
	var opened := []
	if Session.career:
		for n in range(int(before.get(client,0))+1,int(_levels[client])+1): opened.append_array(Career.CLIENTS[client].opens[n])
	fresh[client] = {"title":now.title,"opened":opened,"pay":int(now.get("pay",0)),"rep":int(now.get("rep",0))}
	if crew.has(client) and crew[client].away<LIVE:
		crew[client].figure.cheer(4.)
		say(client,"done")


## Snowballs (scripts/social/actions.gd): negative numbers, players are positive.
func targets() -> Dictionary:
	var out := {}
	if not sleeping:
		for client in crew:
			if crew[client].away<LIVE and client in ORDER: out[-1-ORDER.find(client)] = crew[client].figure
	return out


func snowed(number: int, push: Vector3) -> void:
	var client: StringName = ORDER[-1-number]
	if not crew.has(client): return
	crew[client].figure._swing_speed += Vector2(push.x,push.z)*.4
	say(client,"snow")


# ---------------------------------------------------------------- talking


## Whoever the local player could talk to right now. E belongs to a crate, the pump and
## a repair first.
func addressed() -> StringName:
	if latch.addressed(): return latch.ID
	var player := walker()
	if not player or talk.client!=&"" or sleeping or Navigation.page!="" or flight.chart.visible or player.swimming: return &""
	if not player.active or flight.social.wheel: return &""
	if flight.cargo and (not flight.cargo.focus.is_empty() or flight.cargo.carried_by(Session.me())): return &""
	if flight.faults and not flight.faults.job.is_empty(): return &""
	if flight.station.pump_in_reach(player)>=0: return &""
	var best := &""
	var gap := REACH
	for client in crew:
		if crew[client].has("cabin"): continue
		var to: Vector3 = crew[client].figure.global_position-player.global_position
		var d := to.length()
		if d<gap and (d<.7 or -player.global_basis.z.normalized().dot(to/d)>.45):
			gap = d
			best = client
	return best


## The one in the window is still within earshot.
func with_us(client: StringName) -> bool:
	if client==latch.ID: return latch.within()
	var player := walker()
	return player!=null and crew.has(client) and player.global_position.distance_to(crew[client].figure.global_position)<=6.


func talking() -> bool:
	return talk!=null and talk.client!=&""


func _input(event: InputEvent) -> void:
	if not event is InputEventKey: return
	var code: int = event.physical_keycode if event.physical_keycode else event.keycode
	if talking():
		# The keyboard belongs to the window; releases still reach whoever saw the press.
		if event.pressed:
			if code==KEY_ESCAPE and not event.echo: talk.close()
			get_viewport().set_input_as_handled()
	elif code==KEY_E and event.pressed and not event.echo:
		var who := addressed()
		if who!=&"":
			talk.open(who)
			get_viewport().set_input_as_handled()


## Which greeting fits: never met, night, storm, or by how well you know each other.
func greeting(client: StringName) -> String:
	if client==latch.ID:
		var special: String = latch.moment()
		if special!="": return special
	if Contracts.active() and Deals.client_of(Contracts.current())==client and Session.career: return "waiting"
	if fresh.has(client): return "opened" if fresh[client].opened else "done"
	if not greeted.has(client):
		greeted[client] = true
		if not Session.career or Career.rep(client)==0: return "first"
	var node := site(crew[client].station) if crew.has(client) else null
	if node and randf()<.45:
		var env: Node = flight.camera_rig.weather
		if env and env.storm+env.blizzard+env.sand>.35: return "storm"
		var phase := Navigation.local_phase(node.global_basis.y)      # 0 sunrise, .5 sunset
		if phase>.51 and phase<.98: return "night"
		if phase<.07 or phase>.98: return "dawn"
	if not Session.career: return "chat"
	return Lines.by_level(Career.level(client))


# ---------------------------------------------------------------- the passenger seat


## Seen from the other Vista seat, like any seat mate (cockpit_view.gd).
func _cabin(dt: float) -> void:
	var node := jobs()
	var view = flight.cockpit
	var who := riding()
	var there: bool = who!=&"" and view.active and view.kind=="lounge" and is_instance_valid(view.interior) \
		and int(node.seat_uid)==(flight.boarding.seat_uid ^ RocketStack.OPPOSITE)
	if is_instance_valid(passenger) and (not there or passenger.client!=who or passenger.get_parent()!=view.interior):
		passenger.queue_free()
		passenger = null
	if not there: return
	if not is_instance_valid(passenger):
		passenger = Person.new()
		passenger.seated = true
		passenger.build(who)
		view.interior.add_child(passenger)
		passenger.transform = view.opposite.transform
		for mesh in passenger.meshes(): mesh.layers = 1|view.INTERIOR_LAYER
	view.opposite.hide()
	var face: Node = flight.portrait
	passenger.mood = face.mood if face.mood in Person.Chubz.MOODS else "IDLE"
	passenger.look = Vector2(.25*sin(clock*.31),.12*sin(clock*.53))
	passenger.animate(dt)


# ---------------------------------------------------------------- screen


func _captions(dt: float) -> void:
	if caption_left<=0.: return
	caption_left -= dt
	caption.modulate.a = clampf(caption_left/.4,0,1)
	if caption_left<=0. or talking(): caption.hide()


func _build_ui() -> void:
	ui.name = "PeopleHud"
	ui.layer = 3
	ui.set_meta("keep_outside",true)
	add_child(ui)
	hint = _plate(-345)            # above the kit bar
	hint_text = _label(hint,22,SetDressing.READY)
	caption = _plate(-405)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",16)
	caption.add_child(row)
	caption_name = _label(row,18,SetDressing.PROMPT)
	caption_text = _label(row,21,SetDressing.TEXT)


func _plate(y: float) -> PanelContainer:
	var box := PanelContainer.new()
	var style := SetDressing.surface(SetDressing.PANEL_FILL,12,SetDressing.PANEL_EDGE,1)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 7
	style.content_margin_bottom = 8
	box.add_theme_stylebox_override("panel",style)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(box)
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_left = 0
	box.offset_right = 0
	box.offset_top = y
	box.offset_bottom = y
	box.hide()
	return box


func _label(parent: Node, px: int, tint: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size",px)
	label.add_theme_font_override("font",SetDressing.font("bold"))
	label.add_theme_color_override("font_color",tint)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label
