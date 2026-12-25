extends RefCounted
## v0.0.20: autopilot of the "Hopper" test rocket (data/hopper.json). G on the
## ground flies to the job site or nearest station and back
## on a ballistic hop:
##   Climb   - straight up, then a pitch program toward the target; the engine
##             is cut when the drag-aware impact prediction reaches the target.
##   Coast   - above the air: small engine burns move the predicted impact onto
##             the target, then the hull turns engine first (retrograde).
##   Descend - falls engine first; the armed parachute opens by itself once
##             slow enough (reentry.gd).
##   Brake   - a last burn so the legs touch down at ~2 m/s.
## It feeds the same stick/throttle a pilot has: any pilot input takes over
## (launch.gd clears `mode`).

const World = preload("res://scripts/flight/world.gd")
const LIFT := 300.0           # m AGL straight up before pitching over
const PITCH_END := 35000.0    # m AGL where the pitch program reaches PITCH
## The big rockets go up steeper: at 48 km they were fast enough to heat the hull to its limit.
static var STEEP := 40000.0
var pitch_end := PITCH_END
const PITCH := deg_to_rad(58.0)
const RESERVE := 420.0        # kg left after the climb, for corrections and the landing
const LANDING_FUEL := 170.0   # kg never spent on corrections
const ON_TARGET := 60.0       # m: predicted impact close enough
const DRIFT := 250.0          # m: once on target, correct again only past this
const FIX_ABOVE := 45000.0    # m AGL: no corrections below, the hull must be
                              # engine first before the air thickens
const TOUCH_SPEED := 2.0      # m/s at the ground
const PREDICT_EVERY := 0.25   # s between impact predictions

var mode: String = ""         # "" | Climb | Coast | Descend | Brake
var target: Vector3 = Vector3.ZERO    # planet-centred unit direction
var target_level: float = 0.0         # plateau level of the target, m
var target_name: String = ""
var status: String = ""
var area: float = 2.24         # drag area (Cd*A), m^2, refined in flight
var predicted: Vector3 = Vector3.ZERO # last predicted impact (unit dir)
var miss: Vector3 = Vector3.ZERO      # target - predicted impact, metres, tangent
var since_predict: float = 1e9
var last_v: Vector3 = Vector3.ZERO
var last_thrust: bool = true
var on_target: bool = false
var g0: float = World.SPEC.get_meta("gravity")
var entry_thrust := 0.0
var entry_flow := 0.0
## A career contract may limit the g on board (jobs.gd): burns stay this far below it.
const GENTLE := .84
const SOFT_BURN := 3.6         # g, when the touchdown matters as well
var soft_accel := INF          # m/s^2 of thrust, INF without such a limit
var cushion := 1.5             # m above the ground where the brake burn is done
const ENTRY_ASL := 70000.0
const ENTRY_SPEED := 620.0
## Propellant to spare goes into a slower, cooler entry: the first of these the tanks allow.
const ENTRY_SPEEDS := [420.0, 470.0, 520.0, 570.0, ENTRY_SPEED]
var entry_speed := ENTRY_SPEED


## An active job takes priority outbound. From a station, aim for home.
func pick(f) -> void:
	var here: Vector3 = f.rocket.world.radial(f.rocket.position).normalized()
	var sites := [{"dir": Vector3.UP, "level": 0.0, "title": "Launch pad"}]
	soft_accel = INF
	cushion = 1.5
	# Legs reach the ground before the hull: a soft landing slows down higher up.
	if f.jobs and (f.jobs.limit("soft") > 0.0 or f.jobs.gentle() > 0.0): cushion = 7.0
	if f.jobs and f.jobs.gentle() > 0.0:
		soft_accel = f.jobs.gentle()*GENTLE*RocketForces.STANDARD_GRAVITY
		# The harder the brake burn, the less exact its last metres.
		if f.jobs.limit("soft") > 0.0: soft_accel = minf(soft_accel,SOFT_BURN*RocketForces.STANDARD_GRAVITY)
	if f.jobs and not f.jobs.job().is_empty():
		# The career sends every rocket where the current leg of the job ends, an Express too.
		var goal: StringName = f.jobs.goal()
		var place := {"title": "Launch pad", "dir": Vector3.UP, "level": 0.0} if goal == CareerJobs.HOME else Stations.place(goal)
		if not place.is_empty() and Stations.distance(place, here) >= 20000.0:
			target = place.get("land", Stations.direction(place))
			target_level = place.level
			target_name = place.title
			return
	if f.get("express") and (not f.jobs or f.jobs.goal() == &"" or f.jobs.job().is_empty()):
		var destination := Stations.by_id(f.express)
		var home := Stations.distance(destination,here) < 20000.0
		target = Vector3.UP if home else Stations.direction(destination)
		target_level = 0.0 if home else destination.level
		target_name = "Launch pad" if home else destination.title
		return
	var job := Contracts.current() if not Contracts.current().has("client_id") else {}
	var departing := not Stations.at(here, 20000.0).is_empty()
	for s in Stations.LIST:
		if Contracts.active() and s.id == job.get("station", &"") and Stations.distance(s, here) >= 20000.0:
			target = Stations.direction(s)
			target_level = s.level
			target_name = s.title
			return
		if departing:
			continue
		sites.append({"dir": Stations.direction(s), "level": float(s.level), "title": s.title})
	var best: Dictionary = {}
	var far := -1.0
	for site in sites:
		var d: float = here.angle_to(site.dir)
		# The site we stand on (or landed short of) is not a destination.
		if d*Terrain.RADIUS < 20000.0:
			continue
		if best.is_empty() or d < far:
			best = site
			far = d
	target = best.get("dir", Vector3.ZERO)
	target_level = best.get("level", 0.0)
	target_name = best.get("title", "")


func toggle(f) -> void:
	if mode:
		mode = ""
		status = "Autopilot off"
		return
	if f.rocket.broken or not (f.rocket.on_ground or not f.launched):
		status = "Hop autopilot starts on the ground"
		return
	if f.faults and f.faults.engine_out():
		status = "Fix the engine first"
		return
	pick(f)
	if target == Vector3.ZERO:
		status = "No destination"
		return
	if Contracts.active() and f.rocket.world.radial(f.rocket.position).normalized().angle_to(target)*Terrain.RADIUS > 250000.0 and f.rocket.stack.parts[0].id == &"heavy":
		status = "Long route: reload Hopper in hangar"
		return
	if f.rocket.fuel < RESERVE*4:
		status = "Not enough fuel - refuel first"
		return
	# v22 (owner: "G home climbs, turns about, opens the chute and hangs AFK"):
	# with too little fuel the Climb ran dry at a few km (b.fuel <= RESERVE),
	# Coast turned the hull about, Descend began in thick air and the armed chute
	# opened at ~9 km: minutes under the canopy, then down far short.
	# Full tanks always go: nothing more to pump, and the estimate is only that.
	var need := minf(plan(f), f.rocket.liquid_capacity()*.995)
	if f.rocket.fuel < need:
		status = "Refuel first: %.0f of %.0f kg for %s" % [f.rocket.fuel, need, target_name]
		return
	if f.stage == 0:
		f._ignite()
	if not f.rocket.gear_down:
		f.rocket.toggle_legs()
	# The unused or repacked chute is armed for the landing.
	# A canopy opens with 6 g: fragile goods land on the engine alone.
	if f.rocket.recovery.chute_state == "Packed" and soft_accel == INF:
		f.rocket.recovery.toggle_arm()
	if not f.ignite_wait.running():      # still spooling up: staging.gd lets go
		f.rocket.freeze = false
		f.launched = true
	mode = "Climb"
	on_target = false
	since_predict = 1e9
	status = "Hop to %s" % target_name


## Fuel for the hop with the slowest entry the tanks have propellant for (the big rockets).
func plan(f) -> float:
	var need := INF
	for speed in ENTRY_SPEEDS:
		entry_speed = speed
		need = fuel_needed(f)*(1.0 if speed == ENTRY_SPEED else 1.06)
		if entry_thrust <= 0.0 or need <= f.rocket.fuel: break
	if entry_thrust <= 0.0: entry_speed = ENTRY_SPEED
	elif f.jobs == null or f.jobs.limit("soft") <= 0.0: cushion = maxf(cushion, 5.0)
	return need


## v22: fuel this hop needs: the Climb of step() flown by a point mass (full
## throttle, the same pitch program, drag with `area`) until the predicted
## impact reaches the target, plus RESERVE for the corrections and the landing
## and MARGIN for the real hull's steering. INF if it never gets there.
const MARGIN := 1.02
func fuel_needed(f) -> float:
	var b: RocketBody = f.rocket
	# Every liquid engine, lit or not yet (G ignites the first stage after this).
	var thrust := 0.0
	var isp := 0.0
	for i in b.engines:
		var part = b.stack.parts[i]
		if not part.solid:
			thrust += part.thrust*b.stack.entries[i].limit/100.0
			isp = maxf(isp, part.specific_impulse)
	if thrust <= 0.0 or isp <= 0.0:
		return INF
	var flow := thrust/(isp*RocketForces.STANDARD_GRAVITY)
	# XL reaches higher speeds on the longer arcs. Plan a powered entry
	# in both the targeting simulation and the actual flight.
	entry_thrust = thrust if b.stack.parts[0].id == &"quad" else 0.0
	pitch_end = STEEP if entry_thrust > 0.0 else PITCH_END
	entry_flow = flow
	var mu: float = g0*Terrain.RADIUS*Terrain.RADIUS
	var r: Vector3 = b.world.radial(b.position+b.basis*b.center_of_mass)
	var ground_r: float = r.length()-f.ground.agl(b.position)
	var v := Vector3.ZERO
	var mass: float = b.mass
	var burned := 0.0
	var dt := .5
	var t := 0.0
	while t < 600.0:
		var up := r.normalized()
		var agl: float = r.length()-ground_r
		var toward := (target-up*target.dot(up)).normalized()
		var k := clampf((agl-LIFT)/(pitch_end-LIFT), 0.0, 1.0)
		var angle := PITCH*smoothstep(0.0, 1.0, k)
		var aim := up*cos(angle)+toward*sin(angle)
		var push := minf(thrust, soft_accel*mass)
		var a := aim*push/mass-up*mu/r.length_squared()
		var rho := RocketForces.air(r.length()-Terrain.RADIUS)
		if rho > 0.0:
			a -= v*(.5*rho*area*v.length()/mass)
		v += a*dt
		r += v*dt
		mass -= flow*dt*push/thrust
		burned += flow*dt*push/thrust
		t += dt
		# Nothing carries more than that; looking further cost 22 s of standing still.
		if burned > f.rocket.liquid_capacity(): return INF
		if agl > 2000.0 and fmod(t, 2.0) < dt*.5:
			var hit: Array = impact(r, v, mass)
			if hit[0] != Vector3.ZERO:
				var miss_now: Vector3 = target*(Terrain.RADIUS+target_level)-hit[0]*(Terrain.RADIUS+target_level)
				if miss_now.dot(toward) <= 0.0:
					return (burned + float(hit[2]))*MARGIN+RESERVE
	return INF


func max_thrust(b: RocketBody) -> float:
	var total := 0.0
	for i in b.stack.parts.size():
		var part = b.stack.parts[i]
		var row: Dictionary = b.stack.entries[i]
		if part.thrust > 0 and not part.solid and row.get("active", false):
			total += part.thrust*row.limit/100.0
	return total


## Impact of a planet-centred point mass (gravity + drag with `area`) on the
## target plateau. Returns [unit direction, seconds, entry fuel in kg].
func impact(r: Vector3, v: Vector3, mass: float) -> Array:
	var initial_mass := mass
	var mu: float = g0*Terrain.RADIUS*Terrain.RADIUS
	var floor_r := Terrain.RADIUS+target_level
	var p := r
	var q := v
	var t := 0.0
	for i in 3000:
		var h := p.length()-Terrain.RADIUS
		var rho := RocketForces.air(h)
		var dt := 2.0 if rho < 1e-4 else (.5 if h > 3000 else .25)
		var a := -p.normalized()*mu/p.length_squared()
		if entry_thrust > 0 and h >= ENTRY_ASL and q.dot(p) < 0:
			# Resolve the start of the burn without skipping up to two
			# seconds of thrust between successive coast predictions.
			dt = minf(dt,maxf(.01,(h-ENTRY_ASL)/maxf(1,-q.dot(p.normalized()))))
		elif entry_thrust > 0 and h < ENTRY_ASL and q.dot(p) < 0:
			dt = .25
			var burn := clampf((q.length()-entry_speed)*mass/entry_thrust,0,minf(1.0,soft_accel*mass/entry_thrust))
			a -= q.normalized()*burn*entry_thrust/mass
			mass -= burn*entry_flow*dt
		if rho > 0:
			a -= q*(.5*rho*area*q.length()/mass)
		q += a*dt
		p += q*dt
		t += dt
		if p.length() <= floor_r and q.dot(p) < 0:
			return [p.normalized(), t, initial_mass-mass]
	return [Vector3.ZERO, 0.0, 0.0]


func step(f) -> void:
	var b: RocketBody = f.rocket
	if b.broken:
		mode = ""
		status = "Rocket lost"
		return
	var dt := b.get_physics_process_delta_time()
	var r: Vector3 = b.world.radial(b.position+b.basis*b.center_of_mass)
	var up := r.normalized()
	var v: Vector3 = b.linear_velocity
	var agl: float = f.ground.agl(b.position)
	var vr := v.dot(up)
	var g := g0*pow(Terrain.RADIUS/r.length(), 2)
	var toward := (target-up*target.dot(up)).normalized()
	var range_left := up.angle_to(target)*Terrain.RADIUS
	var thrust := maxf(max_thrust(b), 1.0)
	_learn_drag(b, v, up, g, dt, agl)
	since_predict += dt
	if since_predict >= PREDICT_EVERY and mode in ["Climb", "Coast", "Descend"]:
		since_predict = 0.0
		var hit: Array = impact(r, v, b.mass)
		predicted = hit[0]
		if predicted != Vector3.ZERO:
			var ground_target := target*(Terrain.RADIUS+target_level)
			var ground_hit := predicted*(Terrain.RADIUS+target_level)
			miss = ground_target-ground_hit
			miss -= up*miss.dot(up)
	var aim_dir := up
	var power := 0.0
	var push := minf(thrust, soft_accel*b.mass)
	match mode:
		"Climb":
			var t := clampf((agl-LIFT)/(pitch_end-LIFT), 0.0, 1.0)
			var angle := PITCH*smoothstep(0.0, 1.0, t)
			aim_dir = up*cos(angle)+toward*sin(angle)
			# A tank that leaks makes the rocket light and fast: ease off before the hull gives in.
			power = clampf((1.0-b.recovery.heat_load)/.18, .2, 1.0)
			# Cut once the predicted impact reaches the target (or beyond).
			if agl > 2000 and predicted != Vector3.ZERO and miss.dot(toward) <= 0:
				mode = "Coast"
			if b.fuel <= RESERVE:
				mode = "Coast"
		"Coast":
			aim_dir = -v.normalized()
			# Above the air, nudge the impact onto the target.
			var fixing := _correct(b, agl)
			if not fixing.is_empty():
				aim_dir = fixing[0]
				power = fixing[1]
			if vr < 0 and agl < (86000 if entry_thrust > 0 else 30000):
				mode = "Descend"
		"Descend":
			# No corrections in the air: a hull turned broadside loses far more
			# range to drag than the burn fixes (measured: 5 km miss).
			aim_dir = -v.normalized() if v.length() > 3 else up
			if entry_thrust > 0 and r.length()-Terrain.RADIUS < ENTRY_ASL and b.fuel > LANDING_FUEL:
				power = clampf((v.length()-entry_speed)*b.mass/thrust,0,1)
				# Trim the entry burn without turning broadside. The slower
				# sustaining burn needs a larger angle for the same impulse.
				if agl > 28000 and power > .01:
					var trim := (miss/5000.0/maxf(power*4.0,1.0)).limit_length(.09)
					aim_dir = (aim_dir+trim).normalized()
			var a_max := push/b.mass-g
			var stop := vr*vr/(2.0*maxf(a_max*.7, .4))
			var canopy: bool = b.recovery.chute_state in ["Deploying", "Deployed"]
			if vr < -1 and stop*1.15 >= agl-(4.0 if canopy else 15.0):
				mode = "Brake"
			if b.on_ground:
				_landed(range_left)
		"Brake":
			var a_max := push/b.mass-g
			var vz_want := -maxf(TOUCH_SPEED, sqrt(2.0*maxf(a_max, .5)*.6*maxf(agl-cushion, 0.0)))
			var vh := v-up*vr
			var acc: Vector3 = up*(g+(vz_want-vr)*2.5)-vh*.6
			var vert := maxf(acc.dot(up), 0.0)
			var hor := (acc-up*acc.dot(up)).limit_length(vert*tan(deg_to_rad(20)))
			acc = up*vert+hor
			aim_dir = acc.normalized() if acc.length() > .01 else up
			power = clampf(acc.length()*b.mass/thrust, 0.0, 1.0)
			if b.on_ground or agl < .4:
				_landed(range_left)
				power = 0.0
	_steer(b, aim_dir)
	power = minf(power, push/thrust)
	f.throttle_command = power
	b.throttle = power
	last_thrust = power > 0
	last_v = v


## Small burn moving the predicted impact onto the target: [direction, power]
## or [] when on target, too low or short of fuel.
func _correct(b: RocketBody, agl: float) -> Array:
	if miss.length() <= ON_TARGET:
		on_target = true
	elif miss.length() > DRIFT:
		on_target = false
	if on_target or b.fuel <= LANDING_FUEL or agl < FIX_ABOVE:
		return []
	var fix := miss.normalized()
	var power := clampf(miss.length()/5000.0, .05, .5) if b.basis.y.dot(fix) > .97 else 0.0
	return [fix, power]


func _landed(range_left: float) -> void:
	mode = ""
	status = "Landed %s from %s" % [("%.0f m" % range_left) if range_left < 2000 else ("%.1f km" % (range_left/1000.0)), target_name]


## Measured drag while coasting refines the drag area used by the predictor.
func _learn_drag(b: RocketBody, v: Vector3, up: Vector3, g: float, dt: float, agl: float) -> void:
	# Only falling engine first and unpowered: the attitude the prediction assumes.
	if mode != "Descend" or last_thrust or dt <= 0 or last_v == Vector3.ZERO or b.recovery.inflation > 0:
		return
	if b.basis.y.dot(-v.normalized()) < .97:
		return
	var rho := RocketForces.air(b.altitude())
	var q := .5*rho*v.length_squared()
	if q < 1500 or agl < 2000:
		return
	var accel := (v-last_v)/dt+up*g
	var along := -accel.dot(v.normalized())
	if along <= 0:
		return
	var measured := along*b.mass/q
	area = lerpf(area, clampf(measured, .3, 8.0), .05)


func _steer(b: RocketBody, want: Vector3) -> void:
	var error: Vector3 = b.basis.y.cross(want)
	if b.basis.y.dot(want) < -.98: error = b.basis.x
	var gain := clampf(b.stack.height*b.stack.height/12, .15, 36)
	var torque: Vector3 = error*gain*1.6-b.angular_velocity*(2.5*gain-1.8)
	b.steering = (b.basis.inverse()*torque/2.5).limit_length(1)
