extends Node3D
## v0.0.20: ground stations in flight (FlightSession adds this node as "Station").
##
## - Builds every station of Stations.LIST (StationSite) and keeps it in planet
##   coordinates across floating-origin shifts, like the ground patches.
## - Fuel pump: a Chubz outside holds E at the pump while a rocket stands on the
##   station plateau (within Stations.FLAT): the liquid tanks fill in about
##   FILL_SECONDS, solid S-04 grains are never refilled. Free.
## - Contract: jobs.gd judges it; the objective plate and the banner are here.
## - HUD: objective line, distance and bearing to the station for everybody
##   (pilot included), pump prompt / progress and the CONTRACT COMPLETE banner.
##
## Authority: Solo and the online host pump fuel. Guests
## send "I hold E" (Session.to_host -> station_hold); the host answers with
## Session.station_state (10 Hz) and Session.station_event (completion).

const Props = preload("res://scripts/props.gd")
const World := preload("res://scripts/flight/world.gd")
const FILL_SECONDS := 7.0
const PUMP_REACH := 2.4          # metres from the pump front to a planet Chubz
const HOLD_TIMEOUT := .45        # host: a guest's hold expires without refresh
const STATE_HZ := 10.0
const REST_SPEED := .5           # crates and rockets slower than this are "resting"
const BANNER_SECONDS := 6.0

var flight: FlightSession
var flag := preload("res://scripts/flight/flag_site.gd").new()   # Kryos: the flag is the whole station
var sites: Array = []            # [{station, center (PackedFloat64Array), basis, node}]
var placed_origin: Vector3i = Vector3i(1 << 30, 0, 0)
var clock: float = 0.0
# pump (authority decides, everybody shows)
var holders: Dictionary = {}     # authority: peer -> time of the last hold
var pumping: bool = false
var pump_site: int = -1          # index in sites of the pump in use
var fill: float = 0.0            # liquid fraction of the target, 0..1
var pumper: int = 0              # peer holding E
var pump_note: String = ""       # why nothing flows ("Tanks full", ...)
var target: RocketBody = null
var local_hold: bool = false
var sent_hold: bool = false
var hold_timer: float = 0.0
var state_timer: float = 0.0
var pumped: float = 0.0          # kg pumped this flight (tests, HUD)
# contract
var zone_counts: Dictionary = {}
var banner_left: float = 0.0
var completions: int = 0         # banners shown on this machine (tests)
# HUD
var ui := CanvasLayer.new()
var chip: PanelContainer
var goal_line: Label
var nav_line: Label
var arrow: Control
var bearing_deg: float = 0.0
var heading_deg: float = 0.0
var pump_panel: PanelContainer
var pump_text: Label
var pump_bar: ProgressBar
var banner: PanelContainer
var banner_title: Label
var banner_sub: Label
var banner_pay: Label
var banner_new: Label
var gauges := preload("res://scripts/flight/jobs_hud.gd").new()   # limits and progress of a career job
var hose: MeshInstance3D
var hose_mesh := ImmediateMesh.new()


func _ready() -> void:
	name = "Station"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	process_physics_priority = 50    # after launch.gd's origin shift and the bodies
	for info in Stations.LIST:
		var site := StationSite.new()
		site.build(info)
		add_child(site)
		var dir := Stations.direction(info)
		var r := Terrain.RADIUS + float(info.level)
		var center := PackedFloat64Array([dir.x * r, dir.y * r, dir.z * r])
		sites.append({"station": info, "center": center, "basis": World.tangent(center), "node": site})
	_place()
	add_child(flag)
	var hose_mat := Props.paint(Color("#1d262d"), .5)
	hose_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	hose = Props.mesh(self, hose_mesh, Vector3.ZERO, hose_mat)
	hose.top_level = true
	hose.visible = false
	hose.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_ui()


func _place() -> void:
	position = Vector3.ZERO
	if flight.world.origin == placed_origin:
		return
	placed_origin = flight.world.origin
	for s in sites:
		s.node.transform = Transform3D(s.basis, flight.world.local(s.center))
		s.node.reset_physics_interpolation()


func authority() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- geometry


## Index of the station whose plateau holds the scene point p, or -1.
func site_at(p: Vector3, reach := Stations.FLAT) -> int:
	var q := flight.world.planet(p)
	var v := Vector3(q[0], q[1], q[2])
	for i in sites.size():
		if Stations.distance(sites[i].station, v) <= reach:
			return i
	return -1


## Great-circle metres from a scene point to station i.
func distance_to(i: int, p: Vector3) -> float:
	var q := flight.world.planet(p)
	return Stations.distance(sites[i].station, Vector3(q[0], q[1], q[2]))


## Station whose pump `body` (a Chubz) can reach, or -1.
func pump_in_reach(body: Node3D, slack := 0.0) -> int:
	if not is_instance_valid(body):
		return -1
	for i in sites.size():
		var local: Vector3 = sites[i].node.to_local(body.global_position)
		var front := StationSite.PUMP + Vector3(1.0, 0, 0)
		if Vector2(local.x - front.x, local.z - front.z).length() < PUMP_REACH + slack and absf(local.y) < 2.0 + slack:
			return i
	return -1


## The rocket the pump of station i would fill, or null with a reason in pump_note.
func fuel_target(i: int) -> RocketBody:
	var bodies: Array = [flight.rocket] + flight.detached
	var best: RocketBody = null
	var note := "Land a rocket on the pad first"
	for body in bodies:
		if not is_instance_valid(body) or body.broken or not body.is_inside_tree():
			continue
		if site_at(body.global_position) != i:
			continue
		if body.liquid_capacity() <= 0.0:
			note = "Solid boosters can't be refuelled"
			continue
		if not body.freeze and (not body.on_ground or body.linear_velocity.length() > REST_SPEED):
			note = "Wait until the rocket stands still"
			continue
		if body.delivered_thrust > 0.0:
			note = "Engines running"
			continue
		if best == null or body == flight.rocket:
			best = body
	pump_note = "" if best else note
	return best


# ---------------------------------------------------------------- frame


func _physics_process(delta: float) -> void:
	var icy: bool = flight.world.icy
	flag.place(flight.world)
	clock += delta
	if not icy:
		_place()
		_local_hold(delta)
	if authority():
		if not icy: _pump(delta)
		if Session.is_host():
			state_timer -= delta
			if state_timer <= 0.0:
				state_timer = 1.0 / STATE_HZ
				Session.send(Callable(Session, "rpc").bind("station_state", _state()), 24)


## Is the local Chubz holding E at a pump? Guests tell the host.
func _local_hold(delta: float) -> void:
	var player: CharacterBody3D = flight.boarding.player if flight.boarding.outside else null
	var free_hands: bool = flight.cargo == null or flight.cargo.focus.is_empty() or flight.cargo.focus.get("action", "") == "drop"
	local_hold = player != null and is_instance_valid(player) and pump_in_reach(player) >= 0 \
		and Input.is_physical_key_pressed(KEY_E) and free_hands \
		and not flight.chart.visible and not flight.mission.open
	if authority():
		if local_hold:
			holders[Session.me()] = clock
		return
	hold_timer -= delta
	if local_hold != sent_hold or (local_hold and hold_timer <= 0.0):
		sent_hold = local_hold
		hold_timer = .2
		Session.to_host(self, "station_hold", [local_hold], 4)


## Host: a guest holds (or let go of) E at a pump.
func station_hold(on: bool) -> void:
	var peer := Session.caller(self)
	if peer == 0:
		return
	if on:
		holders[peer] = clock
	else:
		holders.erase(peer)


## Authority: run the pump while somebody holds E within reach.
func _pump(delta: float) -> void:
	var who := 0
	var at := -1
	for peer in holders.keys():
		if clock - float(holders[peer]) > HOLD_TIMEOUT:
			holders.erase(peer)
			continue
		var body: Node3D = flight.cargo.body_of(peer) if flight.cargo else null
		# A guest's Chubz is shown a little late here: allow some slack. Wait for the
		# avatar before selecting a station, even if a hold arrived early.
		var i := pump_in_reach(body, 0.0 if peer == Session.me() else 1.5) if body else -1
		if i >= 0:
			who = peer
			at = i
			break
	pumper = who
	pump_site = at
	if at < 0:
		pumping = false
		target = null
		pump_note = ""
		return
	target = fuel_target(at)
	if target == null:
		pumping = false
		fill = 0.0
		return
	var capacity := target.liquid_capacity()
	var before := target.liquid_fuel()
	target.rcs.refill(delta * target.rcs.SUPPLY / FILL_SECONDS)
	if before >= capacity - .001 and target.rcs.full():
		pumping = false
		fill = 1.0
		pump_note = "Tanks full"
		return
	var added := target.refuel(capacity / FILL_SECONDS * delta)
	pumped += added
	pumping = added > 0.0 or not target.rcs.full()
	fill = target.liquid_fuel() / capacity


func _state() -> Array:
	return [int(pumping), fill, pumper, pump_site, pump_note, zone_counts]


## Guest: the host's pump and contract progress.
func receive_state(data: Array) -> void:
	if data.size() < 6:
		return
	pumping = bool(data[0])
	fill = float(data[1])
	pumper = int(data[2])
	pump_site = int(data[3])
	pump_note = String(data[4])
	zone_counts = data[5] if data[5] is Dictionary else {}
	target = flight.rocket if pumping else null


func receive_event(kind: String, args: Array) -> void:
	if kind == "complete":
		celebrate(args[2] if args.size() > 2 else {})


# ---------------------------------------------------------------- contract


## Great-circle metres from the scene point p to a contract's station, INF on the other world.
func goal_distance(id: StringName, p: Vector3) -> float:
	if flight.world.icy or id == Stations.FLAG.id:
		if not flight.world.icy or id != Stations.FLAG.id: return INF
		var q := flight.world.planet(p)
		return Stations.flag_distance(Vector3(q[0], q[1], q[2]))
	for i in sites.size():
		if sites[i].station.id == id: return distance_to(i, p)
	var spot := Stations.place(id)
	if spot.is_empty(): return INF
	var at := flight.world.planet(p)
	return Stations.distance(spot, Vector3(at[0], at[1], at[2]))


## The contract is done (jobs.gd, or the host said so). `reward`: Contracts.last_reward in Career.
func celebrate(reward := {}) -> void:
	completions += 1
	var c := Contracts.current()
	if c.get("id", &"") == &"ridge_beacon":
		for node in get_tree().get_nodes_in_group("chubz_highlands"): node.quiet = true
	plate("CONTRACT COMPLETE", "%s  ·  %s" % [c.get("title", "Delivery"), c.get("client", "Station")], false)
	if not reward.is_empty():
		banner_left = BANNER_SECONDS + 3.0
		var who: Dictionary = Career.CLIENTS[StringName(reward.client)]
		banner_pay.text = "+ %s   ·   %s  +%d   ·   level %d" % [Career.cash(reward.pay), who.name, reward.rep, reward.level]
		var friends: int = reward.get("friends", 0)
		if friends > 0:
			banner_sub.text += "\nCrew of %d: %d%% more pay, %d%% more reputation" % [friends + 1, roundi(friends * Career.FRIEND_PAY * 100.0), roundi(friends * Career.FRIEND_REP * 100.0)]
		if reward.get("quality", 1.0) < .995:
			banner_sub.text += "\nThe goods had a hard time: %d%% of the pay" % roundi(reward.quality * 100.0)
		banner_pay.show()
		if not reward.opened.is_empty():
			banner_new.text = "Opened:  " + ",  ".join(reward.opened.map(func(id): return Workshop.CATALOG[id].title))
			banner_new.show()
	if Navigation.sound and Navigation.sound.has_method("release_air"):
		Navigation.sound.release_air()


## Big news in the middle of the screen for a few seconds.
func plate(title: String, text: String, bad: bool) -> void:
	banner_left = BANNER_SECONDS
	banner_title.text = title
	banner_title.add_theme_color_override("font_color", SetDressing.ORANGE if bad else SetDressing.HATCH_OPEN)
	(banner.get_theme_stylebox("panel") as StyleBoxFlat).border_color = SetDressing.ORANGE if bad else SetDressing.HATCH_OPEN
	banner_sub.text = text
	banner_pay.hide()
	banner_new.hide()
	banner.reset_size()
	banner.show()


# ---------------------------------------------------------------- HUD and hose


func _process(delta: float) -> void:
	if flight.world.icy:
		pump_panel.hide()
		hose.visible = false
		flag.blink(clock)
		_flag_hud()
		_banner(delta)
		return
	for s in sites:
		var elevation := Navigation.solar_dir().dot(s.basis.y)
		s.node.animate(clock, 1.0-smoothstep(-.1,.22,elevation))
	_hose()
	_hud(delta)


## A sagging hose from the pump to the rocket base while fuel flows.
func _hose() -> void:
	if hose.visible: hose_mesh.clear_surfaces()
	if not pumping or pump_site < 0 or pump_site >= sites.size() or not is_instance_valid(target):
		hose.visible = false
		return
	hose.visible = true
	var node: Node3D = sites[pump_site].node
	var a: Vector3 = node.to_global(StationSite.NOZZLE)
	var up: Vector3 = flight.world.up(a)
	var base := target.global_position + up * .5
	var side := (a - base).slide(up)
	var radius := 0.6
	for part in target.stack.parts:
		radius = maxf(radius, part.radius)
	var b := base + (side.normalized() * radius if side.length() > .1 else Vector3.ZERO)
	var span := a.distance_to(b)
	var sag := clampf(span * .08, .3, 3.0)
	var points := PackedVector3Array()
	var n := 32
	for k in n + 1:
		var t := float(k) / n
		var p := a.lerp(b, t) - up * sag * 4.0 * t * (1.0 - t)
		# Lie on the ground rather than through it on a long run.
		var g := flight.ground.agl(p)
		if g < .08:
			p += up * (.08 - g)
		points.append(p)
	hose_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var w := .07
	var eye := get_viewport().get_camera_3d()
	for k in points.size():
		var along := (points[mini(k + 1, n)] - points[maxi(k - 1, 0)]).normalized()
		var toward := (eye.global_position - points[k]).normalized() if eye else up
		var across := along.cross(toward).normalized() * w
		hose_mesh.surface_add_vertex(points[k] - across)
		hose_mesh.surface_add_vertex(points[k] + across)
	hose_mesh.surface_end()


func _hud(delta: float) -> void:
	# Objective and the way to the station (closest one without a contract).
	var contract := Contracts.current()
	var index := 0
	var goal: StringName = flight.jobs.goal()
	for i in sites.size():
		if sites[i].station.id == goal:
			index = i
	if not is_instance_valid(flight.rocket):
		return
	var here: Vector3 = flight.boarding.player.global_position if flight.boarding.outside and is_instance_valid(flight.boarding.player) else flight.rocket.global_position
	var q := flight.world.planet(here)
	var p := Vector3(q[0], q[1], q[2])
	if flight.express != &"" and not Contracts.active():
		for i in sites.size():
			if sites[i].station.id == flight.express: index = i
	elif goal == &"":
		for i in range(1, sites.size()):
			if Stations.distance(sites[i].station, p) < Stations.distance(sites[index].station, p):
				index = i
	var info: Dictionary = sites[index].station
	if goal == CareerJobs.HOME:
		info = {"title": "Spaceport", "dir": Vector3.UP}
	elif goal in [&"crater", &"beacon", &"camp"]:
		info = Stations.place(goal)
	var nearer: Dictionary = flight.puffins.field.target()
	if not nearer.is_empty(): info = nearer
	var metres := Stations.distance(info, p)
	_point(p, Stations.direction(info))
	var title: String = String(info.title).to_upper()
	var line := Contracts.objective()
	var ours: Dictionary = flight.jobs.job()
	if not ours.is_empty():
		line = "%s   ·   %s" % [ours.title.to_upper(), flight.jobs.task()]
	if not flight.launched and Contracts.active() and not contract.need.is_empty() and (ours.is_empty() or ours.kind == "delivery"):
		var aboard := Cargo.loaded(flight.rocket.stack.entries)
		var wanted_crates: int = contract.need.values().reduce(func(a, b): return a + b)
		line = "%s   ·   %d/%d aboard" % [contract.title.to_upper(),aboard,wanted_crates]
		if aboard<wanted_crates: line += "   ·   Hold F to exit and load crates" if not flight.boarding.outside else "   ·   Load %s" % Goods.list(contract.need)
	goal_line.text = line
	goal_line.visible = line != ""
	gauges.refresh(flight)
	nav_line.visible = ours.get("kind", "") != "flight" or ours.station != &""
	if nearer.is_empty() and metres <= float(ours.get("zone", Contracts.ZONE)) and Contracts.active() and not contract.need.is_empty() and goal == contract.station:
		var parts := []
		for kind in contract.need:
			parts.append("%s %d/%d" % [Goods.title(kind), mini(int(zone_counts.get(kind, 0)), int(contract.need[kind])), int(contract.need[kind])])
		nav_line.text = "AT %s   ·   crates in zone   %s" % [title, "   ".join(parts)]
	elif info.get("id", &"") in [&"crater", &"beacon", &"camp"]:
		nav_line.text = "%s   %s   ·   bearing %03d°" % [title, _km(metres) if metres > 1000.0 else "%d m" % metres, roundi(bearing_deg) % 360]
	elif metres <= Stations.PAD * 1.3:
		nav_line.text = "AT %s   ·   on the pad   ·   free fuel at the pump, west edge" % title
	elif metres <= Stations.FLAT:
		nav_line.text = "AT %s   ·   %.0f m to the pad" % [title, metres]
	else:
		nav_line.text = "%s   %s   ·   bearing %03d°" % [title, _km(metres), roundi(bearing_deg) % 360]
	arrow.visible = metres > (25.0 if info.get("id", &"") in [&"crater", &"beacon", &"camp"] else Contracts.ZONE * .5) and nav_line.visible
	arrow.queue_redraw()
	# Halfway Station has no place on the ground.
	var orbital = flight.orbital
	if goal == orbital.HALFWAY or orbital.able() and goal == &"" and flight.express == &"":
		if orbital.docked(): nav_line.text = "AT HALFWAY STATION   ·   refuelled through the port"
		elif orbital.busy(): nav_line.text = "HALFWAY STATION   ·   %d m to the port" % orbital.gap()
		else: nav_line.text = "HALFWAY STATION   ·   %s" % (("%.1f km" % (orbital.gap()*.001) if flight.launched else "160 km up, needs an N-3 port on the nose"))
		arrow.visible = false
	# The flag is on another world: say how to get there instead of a bearing.
	var kryos: bool = Contracts.active() and contract.station == Stations.FLAG.id
	if kryos and metres > Stations.FLAT:
		nav_line.text = "KRYOS FLAG   ·   Kryos Express flies there on G"
		if KryosBase.running(): nav_line.text = "%s ON KRYOS   ·   G flies there" % String(KryosBase.site().title).to_upper()
		arrow.visible = false
	# Navigation only while somebody waits for the crates, on a hop to the
	# station, or close enough to look for the pump.
	var wanted: bool = Contracts.active() or (flight.hopper and flight.express != &"kryos") or metres <= Stations.FLAT
	chip.visible = wanted and not flight.mission.open and not flight.chart.visible
	# Pump prompt and progress: everybody sees a running pump.
	var player: CharacterBody3D = flight.boarding.player if flight.boarding.outside else null
	var near := player != null and is_instance_valid(player) and pump_in_reach(player) >= 0
	var text := ""
	if pumping:
		var who := "" if not flight.boarding.outside or pumper == Session.me() or pumper == 0 else "%s is refuelling   " % Session.player_name(pumper)
		text = "%sREFUELLING   %d%%" % [who, roundi(fill * 100.0)]
	elif near:
		if authority():
			var i := pump_in_reach(player)
			var body := fuel_target(i)
			if body and body.liquid_fuel() >= body.liquid_capacity() - .001:
				pump_note = "Tanks full"
			text = "Hold E   Refuel the rocket (free)" + ("\n" + pump_note if pump_note else "")
		else:
			text = "Hold E   Refuel the rocket (free)" + ("\n" + pump_note if pump_note and local_hold else "")
	pump_text.text = text
	pump_bar.value = fill * 100.0
	pump_bar.visible = pumping or (near and fill > 0.0)
	# In the cabin the navball and crew cameras occupy the ground HUD's pump slot.
	var outside: bool = flight.boarding.outside
	if outside != (pump_panel.anchor_left == .5):
		pump_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM if outside else Control.PRESET_BOTTOM_LEFT)
		_offsets(pump_panel, -215 if outside else -32)
		if not outside:
			pump_panel.offset_left = 22
			pump_panel.offset_right = 422
	pump_panel.visible = text != "" and not flight.mission.open
	var screen_text := ("%d%%" % roundi(fill * 100.0)) if pumping else "FREE\nFUEL"
	for s in sites:
		if s.node.screen.text != screen_text:
			s.node.screen.text = screen_text
	_banner(delta)


## On Kryos: the way to the flag, and the crates of its contract.
func _flag_hud() -> void:
	if not is_instance_valid(flight.rocket): return
	var here: Vector3 = flight.boarding.player.global_position if flight.boarding.outside and is_instance_valid(flight.boarding.player) else flight.rocket.global_position
	var q := flight.world.planet(here)
	var p := Vector3(q[0], q[1], q[2])
	var metres := Stations.flag_distance(p)
	_point(p, Stations.direction(Stations.FLAG))
	var ours: bool = Contracts.active() and Contracts.current().station == Stations.FLAG.id
	var job: Dictionary = flight.jobs.job()
	goal_line.text = Contracts.objective() if job.is_empty() and not KryosBase.running() else "%s   ·   %s" % [Contracts.current().title.to_upper(), flight.jobs.task()]
	goal_line.visible = goal_line.text != ""
	gauges.refresh(flight)
	nav_line.show()
	if KryosBase.chosen():
		var to: Dictionary = flight.ice.target(p)
		_point(p, to.dir)
		nav_line.text = "%s   %s" % [to.title.to_upper(), _km(to.metres)]
		arrow.visible = to.metres > 6.0
		arrow.queue_redraw()
		chip.visible = not flight.mission.open and not flight.chart.visible
		return
	if ours and metres <= Contracts.ZONE:
		nav_line.text = "AT THE FLAG   ·   crates in zone   %s" % "   ".join(Contracts.current().need.keys().map(func(kind): return "%s %d/%d" % [Goods.title(kind), mini(int(zone_counts.get(kind, 0)), int(Contracts.current().need[kind])), int(Contracts.current().need[kind])]))
	elif metres < 12.0:
		nav_line.text = "THE FLAG   ·   somebody was here before you"
	else:
		nav_line.text = "KRYOS FLAG   %s   ·   bearing %03d°" % [_km(metres), roundi(bearing_deg) % 360]
	arrow.visible = metres > 12.0
	# Nobody told them what is out here: past the flag the arrow turns to what is still unseen.
	var next: Dictionary = flight.lands.target() if not ours else {}
	if not next.is_empty() and (flight.boarding.outside or next.has("site")):
		_point(p, next.dir)
		nav_line.text = "%s   %s   ·   bearing %03d°" % [next.title.to_upper(), _km(next.metres) if next.metres > 1000.0 else "%d m" % next.metres, roundi(bearing_deg) % 360]
		arrow.visible = true
	arrow.queue_redraw()
	chip.visible = (flight.boarding.outside or ours) and not flight.mission.open and not flight.chart.visible


## Bearing to `goal` (unit direction) from planet point p, and where the camera looks.
func _point(p: Vector3, goal: Vector3) -> void:
	var up := p.normalized()
	var north := (Vector3(0, 0, 1) - up * up.z)
	if north.length() < .01:
		north = Vector3(1, 0, 0) - up * up.x
	north = north.normalized()
	var east := up.cross(north)
	var to := (goal - up * up.dot(goal))
	bearing_deg = fposmod(rad_to_deg(atan2(to.dot(east), to.dot(north))), 360.0)
	var cam := get_viewport().get_camera_3d()
	if cam:
		var look := -cam.global_basis.z
		look = look - up * up.dot(look)
		if look.length() > .01:
			heading_deg = fposmod(rad_to_deg(atan2(look.dot(east), look.dot(north))), 360.0)


func _banner(delta: float) -> void:
	if banner_left > 0.0:
		banner_left = maxf(0.0, banner_left - delta)
		banner.modulate.a = clampf(banner_left / .8, 0.0, 1.0)
		if banner_left <= 0.0:
			banner.hide()


static func _km(m: float) -> String:
	return "%.1f km" % (m / 1000.0) if m >= 1000.0 else "%d m" % roundi(m)


func _build_ui() -> void:
	ui.name = "StationHud"
	ui.layer = 3
	ui.set_meta("keep_outside", true)
	add_child(ui)
	chip = PanelContainer.new()
	var style := SetDressing.surface(SetDressing.PANEL_FILL, 12, SetDressing.PANEL_EDGE, 1)
	style.content_margin_left = 18
	style.content_margin_right = 22
	style.content_margin_top = 6
	style.content_margin_bottom = 7
	chip.add_theme_stylebox_override("panel", style)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(chip)
	chip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	chip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	# v0.0.21: below the annunciator plate (y 12..76) and its warning strip (..112).
	_offsets(chip, 120)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	chip.add_child(row)
	arrow = Control.new()
	arrow.custom_minimum_size = Vector2(40, 40)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrow.draw.connect(_draw_arrow)
	row.add_child(arrow)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 0)
	row.add_child(lines)
	goal_line = _ui_label(lines, 19, SetDressing.PROMPT)
	nav_line = _ui_label(lines, 17, SetDressing.TEXT)
	lines.add_child(gauges)
	pump_panel = PanelContainer.new()
	pump_panel.add_theme_stylebox_override("panel", style.duplicate())
	pump_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(pump_panel)
	pump_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	pump_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pump_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_offsets(pump_panel, -215)   # above the jetpack gauge and the boarding prompt
	var stack := VBoxContainer.new()
	pump_panel.add_child(stack)
	pump_text = _ui_label(stack, 22, SetDressing.READY)
	pump_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pump_bar = ProgressBar.new()
	pump_bar.custom_minimum_size = Vector2(360, 14)
	pump_bar.show_percentage = false
	pump_bar.add_theme_stylebox_override("background", SetDressing.surface(Color("#06151d"), 6, SetDressing.PANEL_EDGE, 1))
	pump_bar.add_theme_stylebox_override("fill", SetDressing.surface(SetDressing.TEAL, 6))
	stack.add_child(pump_bar)
	pump_panel.hide()
	banner = PanelContainer.new()
	var loud := SetDressing.surface(Color("#0b2a22ee"), 18, SetDressing.HATCH_OPEN, 3)
	loud.content_margin_left = 48
	loud.content_margin_right = 48
	loud.content_margin_top = 18
	loud.content_margin_bottom = 20
	banner.add_theme_stylebox_override("panel", loud)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(banner)
	banner.set_anchors_preset(Control.PRESET_CENTER)
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.grow_vertical = Control.GROW_DIRECTION_END       # below the votes, whatever it says
	# v22: well below the objective chip (y 120..~175) and the strip above it,
	# above the middle of the screen; nothing else lives there.
	_offsets(banner, -206)
	var inside := VBoxContainer.new()
	banner.add_child(inside)
	banner_title = _ui_label(inside, 54, SetDressing.HATCH_OPEN)
	banner_title.text = "CONTRACT COMPLETE"
	banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_sub = _ui_label(inside, 24, SetDressing.TEXT)
	banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_pay = _ui_label(inside, 30, SetDressing.PROMPT)
	banner_pay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_new = _ui_label(inside, 22, SetDressing.READY)
	banner_new.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.hide()


## A zero-size box on its anchor point that grows around its content.
static func _offsets(box: Control, y: float) -> void:
	box.offset_left = 0
	box.offset_right = 0
	box.offset_top = y
	box.offset_bottom = y


func _ui_label(parent: Control, px: int, tint: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_font_override("font", SetDressing.font("bold"))
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_shadow_color", SetDressing.SHADOW)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


## Arrow toward the station relative to where the camera looks (up = ahead).
func _draw_arrow() -> void:
	var c := arrow.size * .5
	var a := deg_to_rad(bearing_deg - heading_deg)
	var d := Vector2(sin(a), -cos(a))
	var side := d.orthogonal()
	arrow.draw_circle(c, 18, Color(0, 0, 0, .35))
	arrow.draw_arc(c, 18, 0, TAU, 32, Color(SetDressing.TEAL, .6), 1.5, true)
	var tri := PackedVector2Array([c + d * 15, c - d * 8 + side * 9, c - d * 3, c - d * 8 - side * 9])
	arrow.draw_colored_polygon(tri, SetDressing.PROMPT)
