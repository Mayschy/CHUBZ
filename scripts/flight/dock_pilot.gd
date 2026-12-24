extends "res://scripts/flight/hop_pilot.gd"
## v0.0.41: autopilot of the Courier (data/courier.json), G. From the pad to Halfway Station:
##   Ascent      - pitch program over two stages, cut when the top of the arc touches the orbit.
##   Arc         - engine off, the top is trimmed.
##   Insert      - round orbit at the top.
##   Rendezvous  - flies to the point below the port; at 150 m the station takes over.
## From the port home:
##   Window      - stays docked until the way down ends at the spaceport, then lets go.
##   Clear       - drifts off, turns about.
##   Deorbit     - burns until the predicted impact is the pad.
## and from there it is the hop autopilot's Coast, Descend and Brake.

const Orbit = preload("res://scripts/flight/orbit.gd")
const Orbital = preload("res://scripts/flight/orbital.gd")
const TOP := Orbital.ALTITUDE
const PITCH_FROM := 600.0
static var PITCH_UP := 58000.0       # m where the program ends
static var LEAN := deg_to_rad(80.0)
const HOLD := 120.0             # m in front of the port
const FASTEST := 55.0           # m/s closing
const FALL := 1.75              # rad before the pad where the way down starts
const BURN_LEAD := .02

var trimmed := false
var settled := 0.0
var past := INF              # m the predicted landing lies beyond the pad
var fixing := false


func toggle(f) -> void:
	if mode:
		mode = ""
		status = "Autopilot off"
		return
	var o = f.orbital
	if f.rocket.broken: return
	if o.state==Orbital.DOCKED:
		target = Vector3.UP
		target_level = 0.
		target_name = "Launch pad"
		soft_accel = INF
		mode = "Window"
		status = "Home from the next window"
		return
	if o.state!=Orbital.FREE: return
	if not f.launched:
		var here: Vector3 = f.rocket.world.radial(f.rocket.position).normalized()
		if here.angle_to(Vector3.UP)>.01:
			super(f)
			return
		if f.stage==0: f._ignite()
		target = Vector3.UP
		mode = "Ascent"
		status = Orbital.TITLE
		return
	if f.rocket.on_ground:
		super(f)
		return
	var orbit := Orbit.solve(f.rocket.world.radial(f.rocket.position),f.rocket.linear_velocity)
	if o.able() and orbit.pe>World.top: mode = "Rendezvous"
	elif o.able() and orbit.get("ap",0.)>TOP*.9 and orbit.pe<World.top and f.rocket.altitude()>World.top: mode = "Arc"
	else: status = "Too late for the autopilot"


## Liquid fuel left below the split ring, kg.
func _lower(f) -> float:
	var b: RocketBody = f.rocket
	var cut := -INF
	for row in b.stack.entries:
		if row.id in ["ring","wide_ring","titan_ring"]: cut = maxf(cut,row.pos.y)
	if cut==-INF: return INF
	var left := 0.
	for i in b.stack.entries.size():
		var row: Dictionary = b.stack.entries[i]
		if row.pos.y<cut and not b.stack.parts[i].solid: left += float(row.get("remaining",0.))
	return left


func _solid(b: RocketBody) -> float:
	var left := INF
	for i in b.stack.entries.size():
		if b.stack.parts[i].solid: left = minf(left,float(b.stack.entries[i].get("remaining",0.)))
	return left


func step(f) -> void:
	if not mode in ["Ascent","Arc","Insert","Rendezvous","Window","Clear","Deorbit","Fall"]:
		super(f)
		return
	var b: RocketBody = f.rocket
	if b.broken:
		mode = ""
		return
	var dt := b.get_physics_process_delta_time()
	var r: Vector3 = b.world.radial(b.position+b.basis*b.center_of_mass)
	var up := r.normalized()
	var v: Vector3 = b.linear_velocity
	var h := b.altitude()
	var o := Orbit.solve(r,v)
	var thrust := maxf(max_thrust(b),1.)
	var east := Vector3.RIGHT.slide(up).normalized() if v.slide(up).length()<20. else v.slide(up).normalized()
	var aim := up
	var power := 0.
	match mode:
		"Ascent":
			if f.stage==1 and _solid(b)<=0.: f._ignite()
			elif f.stage==2 and _lower(f)<=1.: f._ignite()
			var k := clampf((f.ground.agl(b.position)-PITCH_FROM)/(PITCH_UP-PITCH_FROM),0.,1.)
			var angle := LEAN*smoothstep(0.,1.,k)
			aim = up*cos(angle)+east*sin(angle)
			power = 1.
			# Ease the last metres of the arc: full thrust would overshoot between two ticks.
			var short: float = TOP-o.get("ap",0.)
			if h>30000. and short<6000.: power = clampf(short/6000.,.12,1.)
			if h>30000. and (short<=0. or o.energy>=0.): 
				mode = "Arc"
				power = 0.
			if b.liquid_fuel()<60.: mode = "Arc"
		"Arc":
			aim = east
			var circular := sqrt(b.world.mu/(World.radius+TOP))
			var need := circular-v.slide(up).length()*r.length()/(World.radius+TOP)
			var burn := need*b.mass/thrust
			status = "%s   burn in %d s" % [Orbital.TITLE,maxi(0,int(o.get("ta",0.)-burn*.5))]
			if o.get("ta",0.)<burn*.5+.5 or v.dot(up)<=0.: mode = "Insert"
			if f.stage==2 and h>World.top and _lower(f)<150.: f._ignite()
		"Insert":
			var need: float = o.circular-v.slide(up).length()
			# Whatever is left of climbing or sinking is taken out on the way.
			var sink := clampf((TOP-h)*.004-v.dot(up),-80.,80.)
			aim = (east*maxf(need,4.)+up*sink).normalized()
			power = clampf(Vector2(need,sink).length()*b.mass/thrust/1.2,.03,1.) if b.basis.y.dot(aim)>.985 else 0.
			if need<1.5 or o.pe>TOP-2500.:
				mode = "Rendezvous"
				power = 0.
		"Rendezvous":
			var got := _rendezvous(f,b,up,thrust,dt)
			aim = got[0]
			power = got[1]
		"Window","Clear","Deorbit","Fall":
			var got := _homeward(f,b,r,up,v,o,thrust)
			if mode=="Coast": return
			aim = got[0]
			power = got[1]
	_steer(b,aim)
	f.throttle_command = power
	b.throttle = power


## Velocity to the point in front of the port, square root law, one engine and patience.
func _rendezvous(f, b: RocketBody, up: Vector3, thrust: float, _dt: float) -> Array:
	var s = f.orbital
	var port: Transform3D = s.here()
	var tip: Vector3 = b.global_transform*s.face(b)
	var to: Vector3 = port*Vector3(0,-HOLD,0)-tip
	var far := to.length()
	status = "%s   %.1f km" % [Orbital.TITLE,far*.001]
	var a := thrust/b.mass
	var speed := minf(FASTEST+far*.004,minf(far/9.,sqrt(2.*minf(a,8.)*.18*far)))
	if not s.met and far>30000.: speed = 0.        # it is still coming to meet us
	var wish: Vector3 = to.normalized()*speed-s.drift()
	# Beside the straight line gravity pulls the two apart a little: part of the wish.
	var off := wish.length()
	if off<maxf(.35,speed*.035): 
		settled = 1.
		return [port.basis.y if far<900. else to.normalized(),0.]
	var aim := wish.normalized()
	var lined := b.basis.y.dot(aim)
	return [aim,clampf(off*b.mass/thrust/1.1,.01,1.) if lined>.985 else 0.]


func _homeward(f, b: RocketBody, r: Vector3, up: Vector3, v: Vector3, o: Dictionary, thrust: float) -> Array:
	var s = f.orbital
	var ahead: Vector3 = v.slide(up).normalized()
	# Angle still to fly to the pad, measured along the orbit.
	var flat := target.slide(up.cross(ahead)).normalized()
	var way := fposmod(atan2(flat.dot(ahead),flat.dot(up)),TAU)
	match mode:
		"Window":
			var wait: float = fposmod(way-FALL-.075,TAU)/Orbital.rate()
			status = "Home in %d:%02d" % [int(wait)/60,int(wait)%60]
			if b.liquid_fuel()<b.liquid_capacity()*.6: status = "Refuelling for the way home"
			elif wait<3. or wait>TAU/Orbital.rate()-20.:
				s.undock()
				mode = "Clear"
			return [b.basis.y,0.]
		"Clear":
			status = "Clear of the station"
			if s.state==Orbital.FREE and way<=FALL+BURN_LEAD: mode = "Deorbit"
			return [-ahead if s.state==Orbital.FREE else b.basis.y,0.]
	status = "Down to %s" % target_name
	# The engine brakes the entry down to ENTRY_SPEED, the prediction knows.
	entry_thrust = thrust
	entry_flow = thrust/(_isp(b)*RocketForces.STANDARD_GRAVITY)
	since_predict += b.get_physics_process_delta_time()
	if since_predict>.2:
		since_predict = 0.
		var hit: Array = impact(r,v,b.mass) if o.pe<45000. else [Vector3.ZERO]
		past = INF
		if hit[0]!=Vector3.ZERO:
			var there: Vector3 = hit[0]
			past = wrapf(atan2(there.dot(ahead),there.dot(up))-way,-PI,PI)*Terrain.RADIUS
	if mode=="Deorbit":
		if past<=0.: mode = "Fall"
		var slow := clampf(past/150000.,.1,1.) if past<INF else 1.
		return [-ahead,minf(1.,6.*slow*b.mass/thrust) if b.basis.y.dot(-ahead)>.99 else 0.]
	# On the way down small burns along the path keep the end of it at the pad.
	if b.altitude()<92000.:
		mode = "Coast"
		since_predict = 1e9
		if not b.gear_down: b.toggle_legs()
		if b.recovery.chute_state=="Packed": b.recovery.toggle_arm()
		f.throttle_command = 0
		b.throttle = 0
		return []
	if absf(past)<600.: fixing = false
	elif absf(past)>2500.: fixing = true
	var aim := -ahead if past>0. else ahead
	if not fixing: return [-v.normalized(),0.]
	return [aim,clampf(absf(past)/90000.,.01,.4)*minf(1.,6.*b.mass/thrust) if b.basis.y.dot(aim)>.985 else 0.]


func _isp(b: RocketBody) -> float:
	var best := 1.
	for i in b.engines:
		if not b.stack.parts[i].solid and b.stack.entries[i].get("active",false): best = maxf(best,b.stack.parts[i].specific_impulse)
	return best
