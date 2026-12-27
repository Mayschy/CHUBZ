extends Node3D
## v0.0.41: Halfway Station on its circular orbit at 160 km, and everything between a ship and
## its port: coming to meet the ship, the pull over the last 150 m, the lines of the crew,
## docking, letting go.
##
## The host owns the orbit (u, w, phase, clock) and the pull. Guests get the orbit now and then
## for the map; near a ship the station's place travels with the flight state (flight_packet.gd)
## and is shown at the same moment as the rocket: at 1.4 km/s a tenth of a second is 140 m.
##
## Frame of the station: origin = face of the port, the port looks to -Y, +Y is the way it
## flies, +Z is up. A docked ship stands in it nose first.

const Model = preload("res://scripts/flight/orbital_model.gd")
const World = preload("res://scripts/flight/world.gd")
const Orbit = preload("res://scripts/flight/orbit.gd")
const TITLE := "Halfway Station"
const HALFWAY := &"halfway"       # Career.CLIENTS, jobs.gd
const ALTITUDE := 160000.0
const PORTS := ["dock"]
const LEAD := 1500.0             # m ahead of a ship it meets
const CATCH := 150.0             # m from nose to port: the pull starts
const CATCH_SPEED := 30.0        # m/s, faster than that it lets pass
const NEAR := 40000.0            # m: exact place for guests, model instead of a star
const MEET_FROM := 100000.0      # m altitude a ship with a port has to reach
const PULL := 5.6                # m/s
const PULL_LINE := 4.0           # times faster with a line of the crew
const HOOK_REACH := 9.0          # m from a hand to a hook
const LET_GO := 170.0            # m, clear of the station again
const UNDOCK_HOLD := .7          # s on Shift: a touch of the key is no farewell
const PUMP := 160.0              # kg/s
const TELL := 1.0                # s between news for the guests

enum {FREE, PULLED, DOCKED, LEAVING}

var flight
var u := Vector3.UP              # where phase 0 is, planet frame
var w := Vector3.RIGHT           # a quarter of an orbit later
var phase := 0.0                 # rad at clock 0; 64 bit, so the place is good to a millimetre
var clock := 0.0                 # game time of the ship as every physics tick finds it
var met := false                 # it has come to the ship and keeps its orbit now
var state := FREE
var line := false                # somebody hooked the ship up
var hook := 0                    # to which of the hooks
var pace := 0.0                  # m/s along the way in
var held := Transform3D()        # ship in the station's frame while it is held
var turn := Quaternion()         # ship's attitude at the port, station frame
var clear := true                # the ship was away since the last visit
var visits := 0                  # dockings of this flight
var docked_for := 0.0
var told_outside := 0.0
var pulling := 0.0               # s the pilot has asked for thrust at the port
var lined := false               # the crew took a line across on this visit
var model: Node3D
var layer := 0
var star: Sprite3D
var rope: MeshInstance3D
var tell := 0.0
var label: Label
var ui := CanvasLayer.new()
var shown_at := PackedFloat64Array()   # guest: planet coordinates beside a ship
var lag := INF                   # guest: this clock less the one the flight states are stamped with


func _ready() -> void:
	name = "Orbital"
	process_physics_priority = 5       # after launch.gd moved the origin, before the camera
	model = Model.new()
	add_child(model)
	model.assemble()
	model.solid.set_meta("orbital",true)
	star = Sprite3D.new()
	star.texture = preload("res://scripts/fx/fx_kit.gd").soft()
	star.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	star.shaded = false
	star.fixed_size = true
	star.pixel_size = .00016
	star.modulate = Color("#ffe9c2")
	add_child(star)
	rope = MeshInstance3D.new()
	rope.mesh = CylinderMesh.new()
	rope.mesh.top_radius = .035
	rope.mesh.bottom_radius = .035
	rope.mesh.height = 1.
	rope.mesh.radial_segments = 8
	rope.material_override = preload("res://scripts/props.gd").paint(Color("#e8a33d"),.7)
	rope.visible = false
	add_child(rope)
	ui.layer = 6
	add_child(ui)
	label = Label.new()
	label.add_theme_font_override("font",SetDressing.font("bold"))
	label.add_theme_font_size_override("font_size",18)
	label.add_theme_color_override("font_outline_color",Color("#071823"))
	label.add_theme_constant_override("outline_size",7)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(420,60)
	label.hide()
	ui.add_child(label)
	# Solid only beside a ship: on the first tick it still stands at the origin, in the pad.
	layer = model.solid.collision_layer
	model.solid.collision_layer = 0
	schedule()
	get_tree().physics_frame.connect(_tick)


## Before anything else of a tick, right after the bodies have moved.
func _tick() -> void:
	if authority() and is_inside_tree() and not get_tree().paused: clock += get_physics_process_delta_time()


func authority() -> bool:
	return not flight.net or flight.net.authority()


# ---------------------------------------------------------------- the orbit


static func rate() -> float:
	var r: float = World.SPEC.get_meta("radius")+ALTITUDE
	return sqrt(float(World.SPEC.get_meta("gravity"))*World.SPEC.get_meta("radius")*World.SPEC.get_meta("radius")/(r*r*r))


## The station passes over the ship's launch site so that it is LEAD ahead when an ordinary
## ascent arrives: every launch is a launch window.
func schedule(arrives := 360.0, covers := .46) -> void:
	if met: return
	phase = covers+LEAD/(World.radius+ALTITUDE)-rate()*(clock+arrives)
	tell = 0.


func angle(at: float) -> float:
	return phase+rate()*at


## Planet coordinates at game second `at`, 64 bit.
func coords(at: float) -> PackedFloat64Array:
	var r: float = World.SPEC.get_meta("radius")+ALTITUDE
	var a := angle(at)
	var c := cos(a)*r
	var s := sin(a)*r
	return PackedFloat64Array([u.x*c+w.x*s,u.y*c+w.y*s,u.z*c+w.z*s])


func radial() -> Vector3:
	if not authority() and shown_at: return Vector3(shown_at[0],shown_at[1],shown_at[2])
	var c := coords(clock)
	return Vector3(c[0],c[1],c[2])


func velocity(at: float) -> Vector3:
	var a := angle(at)
	return (w*cos(a)-u*sin(a))*(rate()*(World.SPEC.get_meta("radius")+ALTITUDE))


static func axes(up: Vector3, ahead: Vector3) -> Basis:
	return Basis(ahead.cross(up),ahead,up).orthonormalized()


func frame(at: float) -> Transform3D:
	var c := coords(at)
	var up := Vector3(c[0],c[1],c[2]).normalized()
	return Transform3D(axes(up,velocity(at).normalized()),flight.world.local(c))


# ---------------------------------------------------------------- the ship


## Index of the port part, -1 without one.
func port_of(b: RocketBody) -> int:
	for i in b.stack.entries.size():
		if b.stack.entries[i].id in PORTS: return i
	return -1


## Face of the ship's port in the ship.
func face(b: RocketBody) -> Vector3:
	var i := port_of(b)
	return b.stack.positions[i]+Vector3.UP*b.stack.parts[i].height*.5 if i>=0 else Vector3.UP*b.stack.height


## The station at the moment the bodies are in now.
func here() -> Transform3D:
	return frame(clock) if authority() else global_transform


## m between the two ports.
func gap() -> float:
	var b: RocketBody = flight.rocket
	return (b.global_transform*face(b)).distance_to(here().origin if Engine.is_in_physics_frame() else global_position)


func ship_velocity() -> Vector3:
	return flight.rocket.linear_velocity if authority() else flight.net.main.velocity


## Ship relative to the station, m/s.
func drift() -> Vector3:
	return ship_velocity()-_speed


var _speed := Vector3.ZERO


func able() -> bool:
	return is_instance_valid(flight.rocket) and not flight.rocket.broken and not flight.world.icy and port_of(flight.rocket)>=0


func docked() -> bool:
	return state==DOCKED


func busy() -> bool:
	return state!=FREE


## The station manoeuvres to meet a ship with a port that is up here: first its plane, then
## its place on the orbit. Close by it holds still, the rest is flying.
func _meet(dt: float) -> void:
	var b: RocketBody = flight.rocket
	if met or not able() or b.altitude()<MEET_FROM or not flight.launched: return
	var o := Orbit.solve(b.world.radial(b.position),b.linear_velocity)
	if o.energy>=0 or o.get("ap",0.)<ALTITUDE*.75: return
	var here := b.world.radial(b.position).normalized()
	var up := radial().normalized()
	var way := here.angle_to(up)*(World.radius+ALTITUDE)
	var normal := u.cross(w).normalized()
	var wanted: Vector3 = o.axis
	var tilt := normal.angle_to(wanted)
	if tilt>1e-4 and way>8000.:
		var axis := normal.cross(wanted)
		axis = axis.normalized() if axis.length()>1e-6 else up
		var spin := Basis(axis,minf(tilt,.02*dt))
		u = (spin*u).normalized()
		w = (spin*w).slide(u).normalized()
		tell = minf(tell,.2)
	# Ahead of the ship by LEAD along its way round.
	normal = u.cross(w).normalized()
	var flat := here.slide(normal).normalized()
	var mine := atan2(flat.dot(w),flat.dot(u))
	var error := wrapf(mine+LEAD/(World.radius+ALTITUDE)-angle(clock),-PI,PI)
	var metres := error*(World.radius+ALTITUDE)
	if o.pe<World.top and absf(metres)<LEAD*2.: return          # still on its way up: it will fall back a little
	phase += clampf(metres/25.,-900.,900.)*dt/(World.radius+ALTITUDE)
	if o.pe>World.top and absf(metres)<400. and tilt<2e-3:
		met = true
		tell = 0.
		flight.jobs.news("orbital",["met"])


# ---------------------------------------------------------------- the pull


## Host: called by RocketBody at the end of its integration while the ship is held.
func tow(body: PhysicsDirectBodyState3D) -> void:
	var b: RocketBody = flight.rocket
	# Called before _tick: the body stands at clock + 1 step and goes to clock + 2.
	var next := frame(clock+2.*body.step)*held
	# Jolt moves the centre of mass, so the arm turns with the hull.
	var spin := (next.basis.get_rotation_quaternion()*body.transform.basis.get_rotation_quaternion().inverse()).normalized()
	if spin.w<0: spin = -spin
	# Not get_angle(): for the twentieth of a milliradian of one tick its acos sees nothing.
	var axis := Vector3(spin.x,spin.y,spin.z)
	var sine := axis.length()
	body.angular_velocity = axis*(2.*atan2(sine,spin.w)/sine/body.step) if sine>1e-9 else Vector3.ZERO
	var com := b.center_of_mass
	body.linear_velocity = (next*com-body.transform*com)/body.step


func _hold(on: bool) -> void:
	for body in [flight.rocket]+flight.detached:
		if is_instance_valid(body) and body!=flight.rocket: body.tow = Callable()
	flight.rocket.tow = tow if on else Callable()
	# The way in is planned around the station, a grazed collar must not wreck a held ship.
	if on: flight.rocket.add_collision_exception_with(model.solid)
	else: flight.rocket.remove_collision_exception_with(model.solid)


func _capture() -> void:
	var b: RocketBody = flight.rocket
	state = PULLED
	clear = false
	line = false
	held = frame(clock).affine_inverse()*b.global_transform
	pace = clampf(-_radial_speed(),.0,8.)
	flight.pilot.mode = ""
	flight.throttle_command = 0
	b.throttle = 0
	b.steering = Vector3.ZERO
	turn = _upright(held.basis.get_rotation_quaternion())
	_hold(true)
	flight.jobs.news("orbital",["pull"])


## Closing speed along the line between the ports, m/s, negative = coming.
func _radial_speed() -> float:
	var b: RocketBody = flight.rocket
	var to := (b.global_transform*face(b)-(here().origin if Engine.is_in_physics_frame() else global_position)).normalized()
	return drift().dot(to)


## The nearest attitude with the nose in the port: the ship only leans over, it does not roll.
static func _upright(q: Quaternion) -> Quaternion:
	var nose := q*Vector3.UP
	if nose.dot(Vector3.UP)<-.999: return Quaternion(Vector3.RIGHT,PI)*q
	return (Quaternion(nose,Vector3.UP)*q).normalized()


func _pull(dt: float) -> void:
	var b: RocketBody = flight.rocket
	var tip := face(b)
	var nose := held*tip
	var fast := PULL_LINE if line else 1.
	# Beside or behind the port: first around to its front, well clear of the ring.
	var side := Vector3(nose.x,0,nose.z)
	var goal := Vector3.ZERO
	var rest := nose.length()
	if nose.y>-25. and side.length()>4.:
		goal = side.normalized()*maxf(side.length(),75.)+Vector3.DOWN*60. if nose.y>-10. else Vector3(0,-40,0)
		rest = nose.distance_to(goal)+60.
	elif side.length()>1.5 or nose.y<-14.: goal = Vector3(0,-minf(12.,maxf(0.,-nose.y-2.)),0)
	var limit := minf(PULL*fast,.35+(.22*rest)*(1.+.9*(fast-1.)))
	pace = move_toward(pace,limit,dt*(1.6*fast if limit>pace else 6.*fast))
	nose = nose.move_toward(goal,pace*dt)
	var q := held.basis.get_rotation_quaternion()
	var left := q.angle_to(turn)
	if left>1e-5: q = q.slerp(turn,minf(1.,dt*(.12*fast+.05)/left*(1.+2.*left))).normalized()
	held.basis = Basis(q)
	held.origin = nose-held.basis*tip
	if nose.length()<.01 and left<.01:
		held.basis = Basis(turn)
		held.origin = -(held.basis*tip)
		state = DOCKED
		docked_for = 0.
		visits += 1
		lined = line
		line = false
		flight.jobs.news("orbital",["docked"])


## Docked: propellant and nitrogen come through the port.
func _serve(dt: float) -> void:
	var b: RocketBody = flight.rocket
	if docked_for<1.5: return
	b.refuel(PUMP*dt)
	b.rcs.refill(dt*6.)


## Lets the ship go. The station pushes it clear: its own engine would push it into the port.
func undock() -> void:
	if state!=DOCKED or not authority(): return
	if flight.eva_busy():
		if told_outside<=0.: flight.social.note("Somebody is still outside")
		told_outside = 4.
		return
	state = LEAVING
	pace = 0.
	flight.jobs.news("orbital",["leave"])


func _leave(dt: float) -> void:
	var b: RocketBody = flight.rocket
	pace = move_toward(pace,9.,dt*1.2)
	held.origin.y -= pace*dt
	if gap()>90.:
		state = FREE
		_hold(false)
		b.linear_velocity = velocity(clock)-frame(clock).basis.y*pace
		b.angular_velocity = Vector3.ZERO


## A crew member at a hook. Host only.
func hooked(by: int, which: int) -> void:
	if state!=PULLED or line: return
	line = true
	hook = clampi(which,0,Model.HOOKS.size()-1)
	flight.jobs.news("orbital",["line",by,hook])


## Guest: the hand is at the hook (Session.scene_call).
func ask_hook(which: int) -> void:
	var peer := Session.caller(self)
	if peer and flight.net.eva_crew.has(peer): hooked(peer,which)


## The local Chubz on the cable pressed E at hook `which`.
func take_line(which: int) -> void:
	if Session.is_client(): Session.to_host(self,"ask_hook",[which],8)
	else: hooked(Session.me(),which)


## m from `hand` to the nearest hook while there is something to hook up, INF otherwise.
func to_hook(hand: Vector3) -> float:
	var best := INF
	var at := here()
	if state==PULLED and not line:
		for h in Model.HOOKS: best = minf(best,(at*h).distance_to(hand))
	return best


## EVA: `belt` (scene) moved out of the station. The boxes and drums of its collision are read
## here by hand: at 23 m a tick no query of the physics engine finds them where they are drawn.
func outside(belt: Vector3, grow: float) -> Vector3:
	var at := here()
	if belt.distance_to(at.origin)>300.0: return belt
	if walls.is_empty():
		for c in model.solid.get_children():
			if c is CollisionShape3D and c.shape and not c.has_meta("rim"): walls.append([c.transform,c.transform.affine_inverse(),c.shape,_span(c.shape)])
	var p := at.affine_inverse()*belt
	for turn in 3:
		var moved := false
		var wheel := _off_wheel(p,grow)
		if wheel!=p:
			p = wheel
			moved = true
		for w in walls:
			var q: Vector3 = w[1]*p
			if q.length()>w[3]+grow: continue
			var way := _way_out(q,w[2],grow)
			if way==Vector3.ZERO: continue
			p = w[0]*(q+way)
			moved = true
		if not moved: break
	return at*p


## The turning wheel: the rim is a ring with a square section, the rest boxes that go round with it.
func _off_wheel(p: Vector3, grow: float) -> Vector3:
	var y := p.y-HUB
	if absf(y)>4.0+grow: return p
	var flat := Vector2(p.x,p.z)
	var far := flat.length()
	if far>66.0: return p
	var way := _way_out(Vector3(far-37.8,y,0),RIM,grow)
	if way!=Vector3.ZERO:
		var n := flat/far
		return p+Vector3(n.x*way.x,way.y,n.y*way.x)
	var pose := Transform3D(model.ring.basis.orthonormalized(),Vector3(0,HUB,0))
	var q := pose.affine_inverse()*p
	for i in 4:
		var turn := Basis(Vector3.UP,i*PI*.5)
		for row in SPARS:
			if row[3]>=0 and row[3]!=i%2: continue
			var arm := Transform3D(turn*Basis(Vector3.UP,deg_to_rad(row[2])),Vector3.ZERO)
			var box := BoxShape3D.new() if not _boxes.has(row) else _boxes[row] as BoxShape3D
			box.size = row[1]
			_boxes[row] = box
			var off := _way_out(arm.affine_inverse()*q-row[0],box,grow)
			if off!=Vector3.ZERO: return p+pose.basis*(arm.basis*off)
	return p


const HUB := 9.5                 # height of the wheel, build_orbital.py
## Middle and size before the turn by so many degrees; on every spoke (-1), the tall or the slim ones.
const SPARS := [[Vector3(0,0,22.3),Vector3(5.9,4.4,26.5),0.0,-1],[Vector3(0,0,43.2),Vector3(6.0,4.8,4.8),0.0,0],[Vector3(0,0,49.5),Vector3(5.6,5.6,8.4),0.0,0],
	[Vector3(0,0,47.0),Vector3(3.7,3.7,12.0),0.0,1],[Vector3(0,0,57.0),Vector3(4.3,4.3,8.0),0.0,1],
	[Vector3(0,0,34.0),Vector3(8.6,4.7,3.2),33.0,-1],[Vector3(0,0,34.0),Vector3(8.6,4.7,3.2),57.0,-1]]
static var RIM: BoxShape3D = _rim()
var _boxes := {}


static func _rim() -> BoxShape3D:
	var s := BoxShape3D.new()
	s.size = Vector3(5.2,6.3,1000)
	return s


var walls: Array = []            # [pose, its inverse, shape, reach] of the model's colliders


static func _span(s: Shape3D) -> float:
	return s.size.length()*.5 if s is BoxShape3D else Vector2(s.radius,s.height*.5).length()


## The shortest shift that takes a ball of radius `grow` out of a box or an upright drum.
static func _way_out(q: Vector3, s: Shape3D, grow: float) -> Vector3:
	var near: Vector3
	if s is BoxShape3D:
		var h: Vector3 = s.size*.5
		near = q.clamp(-h,h)
		if near==q:
			var gap := h-q.abs()
			var axis := gap.min_axis_index()
			var out := Vector3.ZERO
			out[axis] = (gap[axis]+grow)*(1.0 if q[axis]>=0.0 else -1.0)
			return out
	else:
		var flat := Vector2(q.x,q.z)
		var rim := flat.limit_length(s.radius)
		near = Vector3(rim.x,clampf(q.y,-s.height*.5,s.height*.5),rim.y)
		if near==q:
			var beside: float = s.radius-flat.length()
			var above: float = s.height*.5-absf(q.y)
			if above<beside: return Vector3(0,(above+grow)*(1.0 if q.y>=0.0 else -1.0),0)
			var n := flat.normalized() if flat.length()>.001 else Vector2.RIGHT
			return Vector3(n.x,0,n.y)*(beside+grow)
	var off := q-near
	var far := off.length()
	return Vector3.ZERO if far>=grow or far<.00001 else off/far*(grow-far)


## For the EVA: hook in reach of `hand` (scene), -1 without one.
func hook_near(hand: Vector3) -> int:
	if state!=PULLED or line: return -1
	var best := -1
	var near := HOOK_REACH
	var at := here()
	for i in Model.HOOKS.size():
		var far: float = (at*Model.HOOKS[i]).distance_to(hand)
		if far<near:
			near = far
			best = i
	return best


## Every machine.
func receive_event(kind: String, args: Array) -> void:
	match kind:
		"met": flight.social.note("%s is %.1f km ahead of you" % [TITLE,gap()*.001])
		"pull":
			state = PULLED
			flight.social.note("%s has you. Hands off, or take a line across to go faster" % TITLE)
			Navigation.sound.alarm(false)
		"line":
			line = true
			hook = args[1]
			flight.social.note("%s hooked the ship up" % ("You" if args[0]==Session.me() else Session.player_name(args[0])))
			Navigation.sound.strike(Navigation.sound.clank,.5,1.3)
		"docked":
			state = DOCKED
			line = false
			docked_for = 0.
			flight.social.note("Docked at %s" % TITLE)
			Navigation.sound.strike(Navigation.sound.clank,.9,.7)
		"leave":
			state = LEAVING
			flight.social.note("Clear of the port. The engine works again in a moment")
			Navigation.sound.strike(Navigation.sound.clank,.5,1.3)


# ---------------------------------------------------------------- every tick


func _physics_process(dt: float) -> void:
	if not is_instance_valid(flight.rocket): return
	if authority(): _host(dt)
	else: _guest(dt)
	visible = not flight.world.icy and flight.launched
	var far: float = global_position.distance_to(flight.rocket.global_position)
	model.visible = far<NEAR
	model.solid.collision_layer = layer if visible and far<3000. else 0
	star.visible = far>3000.
	star.modulate.a = clampf(far/9000.-.3,0.,1.)*clampf(2.-far/200000.,0.,1.)
	docked_for += dt if state==DOCKED else 0.


func _host(dt: float) -> void:
	var b: RocketBody = flight.rocket
	if b.broken and state!=FREE:
		state = FREE
		_hold(false)
	_meet(dt)
	_speed = velocity(clock)
	# It is carried, not driven: what touches it has to know how fast it goes.
	model.solid.constant_linear_velocity = _speed
	match state:
		FREE:
			var away := gap()
			if not clear and away>LET_GO*1.3: clear = true
			if clear and able() and flight.launched and not b.on_ground and away<CATCH and drift().length()<CATCH_SPEED: _capture()
		PULLED: _pull(dt)
		LEAVING: _leave(dt)
		DOCKED: _serve(dt)
	told_outside -= dt
	if state!=FREE:
		if not b.tow.is_valid(): _hold(true)
		# The command is cut in every tick, so it never grows: it is the key that counts.
		pulling = pulling+dt if state==DOCKED and flight.throttle_command>0. else 0.
		if pulling>UNDOCK_HOLD: undock()
		flight.throttle_command = 0
		b.throttle = 0
		b.steering = Vector3.ZERO
		b.push = Vector3.ZERO
	# The node of a rigid body, and so the picture, stands where the body was BEFORE this tick's
	# step; drawn one step ahead the port hung 23 m away from the ship docked to it. Only the
	# solver gets the walls where the ship will find them.
	global_transform = frame(clock)
	model.solid.global_transform = frame(clock+dt)
	if flight.net and flight.launched:
		tell -= dt/maxf(1.,Engine.time_scale)
		if tell<=0.:
			tell = TELL
			Session.to_peers(self,flight.net.ready_peers,"orbit_is",[u,w,phase,clock,clock-flight.net.clock-dt,met,state,line],68)


@rpc("authority","unreliable_ordered")
func orbit_is(first: Vector3, second: Vector3, start: float, now: float, behind: float, has_met: bool, what: int, hooked_up: bool) -> void:
	u = first
	w = second
	phase = start
	clock = now
	lag = behind
	met = has_met
	state = what
	line = hooked_up


func _guest(dt: float) -> void:
	clock += dt
	if lag==INF: _stand()


## Guest: called by flight_replay.gd when it has put the ship where it was at host time `shown`.
## Doing it here a little earlier in the tick left the station 23 m behind.
func follow(place: PackedFloat64Array, shown: float) -> void:
	shown_at = place
	if lag<INF: clock = shown+lag
	_stand()


func _stand() -> void:
	_speed = velocity(clock)
	if shown_at:
		var up := Vector3(shown_at[0],shown_at[1],shown_at[2]).normalized()
		var ahead := u.cross(w).cross(up).normalized()
		_speed = ahead*_speed.length()
		global_transform = Transform3D(axes(up,ahead),flight.world.local(shown_at))
	else: global_transform = frame(clock)


## Host: does the place belong into the flight state?
func beside() -> bool:
	return flight.launched and not flight.world.icy and global_position.distance_to(flight.rocket.global_position)<NEAR


func _process(_dt: float) -> void:
	var b: RocketBody = flight.rocket
	rope.visible = line and is_instance_valid(b) and state==PULLED
	if rope.visible:
		var pose := get_global_transform_interpolated()
		var a: Vector3 = pose*Model.HOOKS[hook]
		var z: Vector3 = b.get_global_transform_interpolated()*face(b)
		var along := z-a
		if along.length()>.05:
			rope.top_level = true
			rope.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			var y := along.normalized()
			var x := y.cross(Vector3.RIGHT if absf(y.x)<.9 else Vector3.UP).normalized()
			rope.global_transform = Transform3D(Basis(x,along,x.cross(y)),(a+z)*.5)
	_mark()


## Name, distance and speed at the station while it matters.
func _mark() -> void:
	var cam := get_viewport().get_camera_3d()
	label.hide()
	if not cam or not visible or state==DOCKED or flight.chart.visible or Navigation.page!="" or not able(): return
	if flight.rocket.altitude()<60000.: return
	var spot := get_global_transform_interpolated().origin
	var far := gap()
	if cam.is_position_behind(spot): return
	var closing := -_radial_speed()
	label.text = TITLE.to_upper()+"\n"+("%.1f km" % (far*.001) if far>2000. else "%d m" % far)
	if far<60000.: label.text += "   %s %.0f m/s" % ["closing" if closing>=0. else "opening",absf(closing)]
	if state==PULLED: label.text += "   being pulled in"+(", line on" if line else "")
	label.position = cam.unproject_position(spot)+Vector2(-210,18)
	label.show()
