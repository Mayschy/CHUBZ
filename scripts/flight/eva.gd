extends RefCounted
## EVA lives in the rail's frame. Orbital velocity, floating-origin changes and
## guest snapshot interpolation are inherited exactly once from the rocket.
const Hardware = preload("res://scripts/flight/eva_hardware.gd")
const Orbit = preload("res://scripts/flight/orbit.gd")
const World = preload("res://scripts/flight/world.gd")
const Rope = preload("res://scripts/flight/eva_rope.gd")
const Hatch = preload("res://scripts/flight/eva_hatch.gd")
const LIMIT := 45.0           # m along the cable around the hull, stretch included
const REACH := 200.0          # m of cable while the station pulls the ship in
const WINCH_SPEED := 3.8
const REST := Hatch.REST
const EXIT := Hardware.GUIDE+Vector3.BACK*.023
const BELT := Hatch.BELT
const FLAG := 1 << 16
## v0.0.25 suborbital EVA: allowed at 80 km+ while the air (60 km) is more
## than START_MARGIN away; the winch pulls everybody in at WINCH_AT and the
## crew is sat back down at BOARD_AT seconds before reentry.
const START_MARGIN := 60.0
const WINCH_AT := 30.0
const BOARD_AT := 10.0
const GRIP := 1 << 17
const WIND := 1 << 18         # winch pulling: others keep the tether tight

var active := false
var pending := false
var held := false
var winding := false
var drift := Vector3.ZERO
var home_uid := -1
var home_kind := ""
var rail: Node3D
var cable: Rope
var pace := 0.0
var best := INF              # shortest cable of this pull, and the time without progress
var stall := 0.0
var rescues := 0
var direct := false
var station: Node3D           # Halfway, solid for the suit too
var test_thrust := Vector3.ZERO    # checks: a push along the hull's axes instead of the keys


static func outward(h: Dictionary) -> Vector3:
	if h.has("out"): return h.out             # a jump seat
	var rows: Array = h.body.stack.entries
	return Hatch.outward(rows[h.index],h.uid) if h.index<rows.size() else Vector3.BACK


## The hatch of seat `uid`, {} when that seat has left the rocket.
static func hatch(b, uid: int) -> Dictionary:
	for h in b.hatches():
		if h.uid==uid and h.body==b.rocket: return h
	return {}


## Why nobody gets out of seat `uid`, "" when the way is clear.
static func shut(b, uid: int) -> String:
	var h := hatch(b,uid)
	if h.is_empty(): return "no hatch here"
	if h.kind=="chair": return "hood closed" if b.get_parent().chairs.of(uid).closed else ""
	var stack: RocketStack = b.rocket.stack
	var by := Hatch.blocker(stack.entries,stack.parts,stack.positions,h.index,uid)
	return "" if by<0 else "hatch blocked by %s" % Hatch.noun(stack.parts[by].title)


## Seconds until the rocket falls back into the air (World.top) on its current
## vacuum trajectory, INF on a stable orbit (periapsis above the air).
static func reentry_time(b) -> float:
	var r: RocketBody = b.rocket
	if r.broken or r.on_ground:
		return 0.0
	var guest: bool = b.net!=null and not b.net.authority()
	var v: Vector3 = b.net.main.velocity if guest else r.linear_velocity
	var p: Vector3 = r.world.radial(r.position)
	var orbit := Orbit.solve(p,v)
	if orbit.energy<0 and orbit.pe>=r.world.top:
		return INF
	var floor_r: float = World.radius+r.world.top
	if p.length()<=floor_r:
		return 0.0
	var mu: float = World.mu
	var t := 0.0
	var dt := .5
	for i in 4000:
		v -= p.normalized()*mu/p.length_squared()*dt
		p += v*dt
		t += dt
		if p.length()<=floor_r:
			return t
	return INF


## "m:ss" for the HUD.
static func clock(seconds: float) -> String:
	var s := maxi(0,ceili(seconds))
	return "%d:%02d" % [s/60,s%60]


## Why EVA may not start (starting) or must end (not starting), "" when fine.
## Suborbital EVA is allowed with time to spare before reentry.
static func unsafe(b, starting := true) -> String:
	var r: RocketBody = b.rocket
	var f = b.get_parent()
	if not b.launched or r.broken or r.on_ground or (starting and r.altitude()<(11000 if World.icy else 80000)):
		return "11 km required" if World.icy else "80 km required"
	if Engine.time_scale!=1.0:
		return "set time to 1x"
	if r.delivered_thrust>0 or r.throttle>0 or f.throttle_command>0 or f.pilot.mode:
		return "cut engines (X)"
	var guest: bool = b.net!=null and not b.net.authority()
	var spin: float = b.net.main.spin if guest else r.angular_velocity.length()
	if spin>.05 and not f.orbital.busy():         # the station turns the ship gently on the way in
		return "reduce spin"
	var v: Vector3 = b.net.main.velocity if guest else r.linear_velocity
	var orbit := Orbit.solve(r.world.radial(r.position),v)
	if orbit.energy>=0:
		return "escape trajectory"
	var left := reentry_time(b)
	if starting and left<START_MARGIN:
		return "reentry in %s - too soon" % clock(left)
	if not starting and left<=BOARD_AT:
		return "reentry"
	return ""


func status(b) -> Array:
	if pending: return ["wait","EVA   awaiting crew"]
	if b.net and b.seat=="": return ["locked",""]      # a spectator has no hatch
	var why := shut(b,b.seat_uid)
	if why=="": why = unsafe(b)
	return ["locked","EVA   "+why] if why else ["ok","EVA   hold F to exit"]


static func mount(b, uid: int) -> Node3D:
	if shut(b,uid)!="": return null
	var h := hatch(b,uid)
	var normal := outward(h)
	return Hardware.mount(b.rocket,h.local+normal*(h.radius+Hatch.BAR),normal,.17 if h.kind=="pilot" else 0.)


func start(b, uid: int) -> void:
	pending = false
	if active or b.outside: return
	rail = mount(b,uid)
	if not rail: return
	active = true
	home_uid = b.seat_uid
	home_kind = b.seat
	b.exit_uid = uid
	b.outside = true
	b.seat = ""
	b.seat_uid = -1
	b.disembarking.emit()
	b.frame = rail
	var p = b.PLAYER.new()
	b.player = p
	p.hall_mode = false
	p.scale = Vector3.ONE*.5
	rail.add_child(p)
	p.set_physics_process(false)
	p.collision_mask = 0
	p.collision_layer = 0
	p.camera.far = 220000
	b.Jetpack.attach(p).hint_time = 0.0
	cable = Rope.string(rail,b.rocket,REST+BELT,EXIT)
	rescues = 0
	grip(p)
	p.reset_physics_interpolation()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	b.seat_changed.emit()
	draw(b)


func finish(b) -> void:
	pending = false
	if not active: return
	active = false
	winding = false
	held = false
	b.enter_seat(home_uid,home_kind)
	rail = null
	cable = null


func reel() -> void:
	if winding: return
	winding = true
	pace = 0.
	best = INF
	stall = 0.
	direct = false


func near(p) -> bool:
	return p.position.distance_to(REST)<.85


static func hands(p, _bar: Node3D) -> void:
	p.holding_rail = true


func grip(p) -> void:
	held = true
	winding = false
	drift = Vector3.ZERO
	p.position = REST
	if cable.length>3.: cable.lay(EXIT,REST+BELT)      # let go of a loop around the ship
	p.rotation.y = 0
	p.look_x = -.52
	p.head.rotation.x = p.look_x
	hands(p,rail)


func key(b, code: int) -> void:
	if b.mission.open: return
	var p = b.player
	match code:
		KEY_F:
			if near(p):
				if b.net: b.net.request_eva(false)
				else: finish(b)
			else: b.eva_board()
		KEY_E:
			var orbital = b.get_parent().orbital
			var hook: int = orbital.hook_near(p.global_position)
			if hook>=0: orbital.take_line(hook)
			elif held:
				held = false
				p.holding_rail = false
			elif near(p): grip(p)
			else: b.eva_board()
		KEY_R:
			if not held: reel()


func move(p, dt: float, thrust: Vector3) -> void:
	var pack = p.jetpack
	pack.step(dt,true,not thrust.is_zero_approx() and not held and not winding)
	if held:
		p.rotation.y = clampf(p.rotation.y,-1.25,1.25)
		hands(p,rail)
	elif winding:
		_wind(p,dt)
	else:
		if pack.burning:
			drift = (drift+thrust.limit_length()*pack.choke*dt*(3.5 if cable.drum<=Rope.DRUM else 9.)).limit_length(4. if cable.drum<=Rope.DRUM else 15.)
		# Past the end of the drum the cable is a spring that tires the swing.
		var over: float = cable.length-cable.drum
		if over>0:
			var pull: Vector3 = cable.tug()
			drift += pull*((3.*over+2.*over*over*over)*dt-drift.dot(pull)*minf(1.,1.6*dt))
		var next: Vector3 = p.position+BELT+drift*dt
		var free: Vector3 = cable.hull.body(next)
		if free!=next:
			# Slide along the hull: only the speed into it is lost.
			var n := (free-next).normalized()
			drift -= n*minf(0.,drift.dot(n))
		p.position = _off_station(p,free)-BELT
	cable.step(p.position+BELT,dt,winding,held)


## Halfway is as solid for the suit as the ship is. `belt` in the rail's frame.
func _off_station(p, belt: Vector3) -> Vector3:
	if not is_instance_valid(station) or not station.visible: return belt
	var pose: Transform3D = p.get_parent_node_3d().global_transform
	var there: Vector3 = station.outside(pose*belt,Rope.Hull.GIRTH+.2)
	var way := (pose.affine_inverse()*there-belt).limit_length(1.)
	if way.length()<.0001: return belt
	var n := way.normalized()
	drift -= n*minf(0.,drift.dot(n))
	return belt+way


## Reels Chubz in along the cable as it lies around the ship.
func _wind(p, dt: float) -> void:
	drift = Vector3.ZERO
	pace = minf(move_toward(pace,WINCH_SPEED,dt*7.),1.2+cable.length*1.3)
	if cable.length<best-.15:
		best = cable.length
		stall = 0.
	stall += dt
	if stall>1.5 and stall-dt<=1.5:
		# Never expected. A fresh route, then straight home: reentry will not wait.
		rescues += 1
		cable.lay(EXIT,p.position+BELT)
		best = cable.length
	direct = direct or stall>3.
	if cable.length<1. or direct:
		p.position = p.position.move_toward(REST,pace*dt)
		if p.position.is_equal_approx(REST): grip(p)
	else:
		var to: Vector3 = cable.hull.body(cable.haul(pace*dt))
		p.position = (_off_station(p,to) if stall<1. else to)-BELT      # the winch wins in the end


func tick(b, dt: float) -> void:
	if not b.net:
		var why := unsafe(b,false)
		if why:
			finish(b)
			b.refuse("Back inside   reentry ahead" if why=="reentry" else "EVA ended   automatic recovery")
			return
		if reentry_time(b)<WINCH_AT and not held:
			reel()
	var p = b.player
	cable.hull.refresh(b.rocket,rail)
	var orbital = b.get_parent().orbital
	station = orbital
	cable.drum = REACH if orbital.state==orbital.PULLED else maxf(Rope.DRUM,minf(cable.drum,cable.length))
	var thrust := Vector3.ZERO
	if not b.mission.open and not b.chart.visible and not b.get_parent().people.talking():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var d: Vector2 = p.direction()
		thrust = (p.basis*p.head.basis).orthonormalized()*Vector3(d.x,0,d.y)
		thrust.y += float(Input.is_physical_key_pressed(KEY_SPACE))-float(Input.is_physical_key_pressed(KEY_CTRL))
	move(p,dt,thrust if test_thrust==Vector3.ZERO else test_thrust)
	draw(b)


## For those inside while somebody is out.
static func watch(b) -> String:
	var left := reentry_time(b)
	var text := "CREW OUTSIDE"
	if left<INF: text += "   REENTRY IN "+clock(left)
	if left<WINCH_AT: return text+"   WINCHING IN"
	return text+"     R   Recall crew" if b.seat!="" else text


func draw(b) -> void:
	var p = b.player
	var action := "E   Release" if held else "E   Grab rail" if near(p) else "R   Winch"
	if winding: action = "Winching..."
	var to_hook: float = b.get_parent().orbital.to_hook(p.global_position)
	if to_hook<b.get_parent().orbital.HOOK_REACH: action = "E   Hook the ship up"
	elif to_hook<INF: action = "Line to an orange ring at the port: %d m     " % to_hook+action
	if near(p): action += "     F   Board"
	elif not winding and not b.eva_door().is_empty(): action = "F   Take the jump seat" if b.eva_door().kind=="chair" else "F   Board here"
	b.label.visible = not b.mission.open
	b.label.text = "EVA    %.1f / %d m      %s" % [cable.length,cable.drum+LIMIT-Rope.DRUM,action]
	var left := reentry_time(b)
	if left<INF:
		b.label.text = "REENTRY IN %s%s\n" % [clock(left),"     WINCH PULLING YOU IN" if left<WINCH_AT else ""]+b.label.text
	if not held and not winding: b.label.text += "\nWASD   Jetpack     Space / Ctrl   Up / Down"
