extends RefCounted
## EVA lives in the rail's frame. Orbital velocity, floating-origin changes and
## guest snapshot interpolation are inherited exactly once from the rocket.
const Hardware = preload("res://scripts/flight/eva_hardware.gd")
const Orbit = preload("res://scripts/flight/orbit.gd")
const World = preload("res://scripts/flight/world.gd")
const Rope = preload("res://scripts/flight/eva_rope.gd")
const LIMIT := 45.0           # m along the cable around the hull, stretch included
const WINCH_SPEED := 3.8
const REST := Vector3(0,-.43,.44)
const EXIT := Hardware.GUIDE+Vector3.BACK*.023
const BELT := Vector3(0,.39,0)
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


static func outward(h: Dictionary) -> Vector3:
	var row: Dictionary = h.body.stack.entries[h.index]
	return RocketPart.orientation(row)*(Vector3.FORWARD if h.uid & RocketStack.OPPOSITE else Vector3.BACK)


# Conservative rail-local bounds leave room for the helmet and boots at REST.
static func clearance(h: Dictionary) -> Array[AABB]:
	var stack: RocketStack = h.body.stack
	var z := outward(h)
	var basis := Basis(Vector3.UP.cross(z),Vector3.UP,z)
	var anchor: Vector3 = h.local+z*(h.radius+.16)
	var bounds: Array[AABB] = []
	for i in stack.parts.size():
		if i==h.index: continue
		var part: RocketPart = stack.parts[i]
		var center: Vector3 = basis.transposed()*(stack.positions[i]-anchor)-BELT
		var half := Vector3(part.radius+.25,part.height*.5+.52,part.radius+.25)
		if center.z+half.z>.32:
			bounds.append(AABB(center-half,2.*half))
	return bounds


static func hatch(b, uid: int) -> Dictionary:
	for h in b.hatches():
		if h.body==b.rocket and h.kind=="passenger" and (uid==h.uid or uid<0 and not b.net):
			if not clearance(h).any(func(box): return box.has_point(REST)):
				return h
	return {}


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
	if spin>.05:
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
	if b.net and b.seat!="passenger":
		return ["locked","EVA   crew pod only"]
	if hatch(b,b.seat_uid if b.net else -1).is_empty():
		return ["locked","EVA   no clear crew hatch"]
	var why := unsafe(b)
	return ["locked","EVA   "+why] if why else ["ok","EVA   hold F to exit"]


static func mount(b, uid: int) -> Node3D:
	var h := hatch(b,uid)
	if h.is_empty(): return null
	var normal := outward(h)
	return Hardware.mount(b.rocket,h.local+normal*(h.radius+.16),normal)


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
		KEY_E:
			if held:
				held = false
				p.holding_rail = false
			elif near(p): grip(p)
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
			drift = (drift+thrust.limit_length()*pack.choke*dt*3.5).limit_length(4.)
		# Past the end of the drum the cable is a spring that tires the swing.
		var over: float = cable.length-Rope.DRUM
		if over>0:
			var pull: Vector3 = cable.tug()
			drift += pull*((3.*over+2.*over*over*over)*dt-drift.dot(pull)*minf(1.,1.6*dt))
		var next: Vector3 = p.position+BELT+drift*dt
		var free: Vector3 = cable.hull.body(next)
		if free!=next:
			# Slide along the hull: only the speed into it is lost.
			var n := (free-next).normalized()
			drift -= n*minf(0.,drift.dot(n))
		p.position = free-BELT
	cable.step(p.position+BELT,dt,winding,held)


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
		p.position = cable.hull.body(cable.haul(pace*dt))-BELT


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
	var thrust := Vector3.ZERO
	if not b.mission.open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var d: Vector2 = p.direction()
		thrust = (p.basis*p.head.basis).orthonormalized()*Vector3(d.x,0,d.y)
		thrust.y += float(Input.is_physical_key_pressed(KEY_SPACE))-float(Input.is_physical_key_pressed(KEY_CTRL))
	move(p,dt,thrust)
	draw(b)


func draw(b) -> void:
	var p = b.player
	var action := "E   Release" if held else "E   Grab rail" if near(p) else "R   Winch"
	if winding: action = "Winching..."
	if near(p): action += "     F   Board"
	b.label.visible = not b.mission.open
	b.label.text = "EVA    %.1f / %d m      %s" % [minf(cable.length,LIMIT),LIMIT,action]
	var left := reentry_time(b)
	if left<INF:
		b.label.text = "REENTRY IN %s%s\n" % [clock(left),"     WINCH PULLING YOU IN" if left<WINCH_AT else ""]+b.label.text
	if not held and not winding: b.label.text += "\nWASD   Jetpack     Space / Ctrl   Up / Down"
