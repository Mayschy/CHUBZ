extends RefCounted
## Powered rendezvous. All translation comes from staged engines and gravity.
const System = preload("res://scripts/flight/celestial_system.gd")
var mode := ""
var status := "Fly to Kryos"
var returning := false
var hold_until := 0.0
var pole := Vector3.FORWARD
var resume := ""

func toggle(f: FlightSession) -> void:
	if mode:
		status = "Resume"
		f.throttle_command = 0
		f.rocket.throttle = 0
		mode = ""
		return
	if f.net and f.net.anyone_outside():
		status = "Board the crew first"
		return
	if f.finished and not f.world.icy:
		status = "Relaunch for a new trip"
		return
	if f.rocket.on_ground and f.faults and f.faults.engine_out():
		status = "Fix the engine first"
		return
	if f.rocket.bus.capacity<=0:
		status="Battery required"
		return
	if f.rocket.on_ground and f.rocket.bus.charge<120:
		f.rocket.bus.opened=true
		status="Charge battery before launch"
		return
	if f.stage==0: f._ignite()
	if f.rocket.on_ground or not f.airborne:
		returning = f.world.icy
		mode = "Kryos ascent" if returning else "Launch"
		f.rocket.freeze = false
		f.finished = false
		var aim := -System.position(System.KRYOS,Navigation.world_seconds).normalized() if returning else Vector3.RIGHT
		pole = f.rocket.up().cross(aim).normalized()
		if pole.length()<.5: pole = Vector3.BACK
	else:
		if f.world.icy and not returning and resume in ["Kryos transfer","Departure window"]:
			resume = "Capture"
			pole = f.rocket.up().cross(f.rocket.linear_velocity).normalized()
		mode = resume if resume else "Launch"
		if mode=="Kryos orbit": mode = "Flag approach"
	status = "Resume"


func _stages() -> int:
	return Workshop.stages


## The solid boosters are empty.
func _burnt(b: RocketBody) -> bool:
	for row in b.stack.entries:
		if row.id in ["booster","big_booster"] and row.remaining>0.0: return false
	return true


## Propellant above the plasma engine: what is left when the lower tanks run dry.
static func upper(b: RocketBody) -> float:
	var floor_y := INF
	var sum := 0.0
	for i in b.stack.entries.size():
		if b.stack.entries[i].id=="aurora": floor_y = b.stack.positions[i].y
	for i in b.stack.entries.size():
		if b.stack.positions[i].y>floor_y and not b.stack.parts[i].solid: sum += b.stack.parts[i].propellant
	return sum


func _burn(f: FlightSession, accel: Vector3) -> void:
	var b := f.rocket
	var amount := accel.length()
	var axis := b.basis.y
	var target := accel.normalized() if amount>.025 else axis
	var turn := axis.cross(target)
	if turn.length_squared()<.000001 and axis.dot(target)<0: turn = b.basis.x
	var rate := minf(1.05,axis.angle_to(target)*4.0)
	b.angular_velocity = turn.normalized()*rate
	b.steering = Vector3.ZERO
	var available := 360000.0*(RocketForces.aurora_limit(b.altitude()) if f.stage>=_stages() else 1.0)
	var power := clampf(amount*b.mass/available,0,1)*smoothstep(.88,.999,axis.dot(target))
	if amount<.025: power = 0
	f.throttle_command = power
	b.throttle = power


func _track(f: FlightSession, desired: Vector3, tau: float, curve := Vector3.ZERO) -> void:
	var b := f.rocket
	_burn(f,(desired-b.linear_velocity)/tau-b.world.gravity(b.position)+curve)


func _approach(distance: float, speed: float, brake: float, tau: float) -> float:
	return signf(distance)*minf(speed,minf(absf(distance)/tau,sqrt(2*brake*absf(distance))))


func step(f: FlightSession) -> void:
	var b := f.rocket
	var r := b.world.radial(b.position+b.basis*b.center_of_mass)
	var up := r.normalized()
	var h := r.length()-b.world.radius
	if not b.bus.panels.is_empty():
		b.bus.opened=h>(8500 if b.world.icy else 65000)
	var v := b.linear_velocity
	var side := v.slide(up)
	var east := pole.cross(up).normalized()
	var icy := f.world.icy
	var k := System.position(System.KRYOS,Navigation.world_seconds)
	var kv := System.velocity(Navigation.world_seconds)
	var target := (-k.normalized()*1450.0-kv) if returning else (k-r).normalized()*1450.0+kv
	var speed := sqrt(f.world.mu/r.length())
	var curve := -up*side.length_squared()/r.length()
	resume = mode
	match mode:
		"Launch":
			# Colossus drops its four Stampedes first, then all of them let go of the lower tanks.
			if f.stage<_stages() and (_burnt(b) if f.stage<_stages()-1 else b.fuel<=upper(b)+10.0):
				f._ignite()
				return
			if f.stage<_stages() or h<34000:
				_burn(f,up*36.0-side*.05)
			else:
				mode = "Parking orbit"
		"Kryos ascent":
			_track(f,up*175.0,3)
			if h>5200: mode = "Parking orbit"
		"Parking orbit":
			var height := 17500.0 if icy else 108000.0
			var climb := _approach(height-h,260 if icy else 750,4 if icy else 7,24)
			var tangent := sqrt(f.world.mu/(f.world.radius+height))
			_track(f,up*climb+east*tangent,6,curve+east*v.dot(up)*side.length()/r.length())
			if absf(height-h)<1200 and absf(speed-side.length())<10 and absf(v.dot(up))<5:
				mode = "Departure window"
		"Departure window":
			_burn(f,Vector3.ZERO)
			if stranded(f): return
			if up.dot(target.normalized())>.28 and (east.dot(target)>0 or up.dot(target.normalized())>.8):
				mode = "Home transfer" if icy else "Kryos transfer"
		"Kryos transfer","Home transfer":
			if icy!=returning:
				mode = "Home approach" if returning else "Capture"
				# Choose the capture plane through the flag: the orbit then carries us there.
				var plane := up.cross(up if returning else Stations.direction(Stations.FLAG))
				pole = plane.normalized() if plane.length()>.05 else up.cross(side).normalized() if side.length()>5 else up.cross(Vector3.RIGHT).normalized()
				return
			_track(f,target,7)
		"Capture":
			var radial := _approach(92000-r.length(),1450,6,17)
			_track(f,up*radial+east*sqrt(f.world.mu/92000.0),4,curve+east*v.dot(up)*side.length()/r.length())
			if absf(h-17000)<120 and absf(v.dot(up))<10:
				var orbit := preload("res://scripts/flight/orbit.gd").solve(r,v)
				if orbit.pe>11000 and orbit.get("ap",INF)<23000:
					mode = "Kryos orbit"
					hold_until = f.duration+90
		"Kryos orbit":
			_burn(f,Vector3.ZERO)
			if Contracts.active() and Contracts.current().get("map",false) and not Contracts.mapped():
				# The probes go out from here: the engine off, the way out free, until somebody presses G.
				b.angular_velocity = Vector3.ZERO
				mode = ""
				status = "In orbit   Time for the probes   G lands"
				return
			if stranded(f):
				hold_until = maxf(hold_until,f.duration+10)
				return
			var ahead := up.angle_to(Stations.direction(Stations.FLAG))*r.length()
			if f.duration>=hold_until or (ahead<34000 and side.dot(Stations.direction(Stations.FLAG))>0 and f.duration>=hold_until-75): mode = "Flag approach"
		"Flag approach":
			var goal := Stations.flag_point(Stations.FLAG_SPOT).normalized()
			var gap := up.angle_to(goal)*r.length()
			var horizontal := goal.slide(up).normalized()*_approach(gap,480,3.2,14)
			var hold := _approach(92000-r.length(),200,3,14)
			_track(f,up*hold+horizontal,4,-up*horizontal.length_squared()/r.length())
			if gap<120 and side.length()<14: mode = "Ice descent"
		"Home approach":
			var goal := Vector3.UP
			var gap := up.angle_to(goal)*r.length()
			var horizontal := goal.slide(up).normalized()*_approach(gap,1450,6,15)
			var radial := _approach(407000-r.length(),1450,6,20)
			_track(f,up*radial+horizontal,5,curve+horizontal*radial/r.length())
			if gap<200 and absf(h-107000)<1000 and side.length()<25: mode = "Home descent"
		"Ice descent","Home descent":
			if not b.gear_down: b.toggle_legs()
			var agl := f.ground.agl(b.position)+b.stack.hardware.lowest_y()
			var down := minf(icy_speed(agl,icy),maxf(1.35,agl*.30))
			var lateral := Vector3.ZERO
			var spot := Stations.flag_point(Stations.FLAG_SPOT).normalized() if icy else Vector3.UP
			if not icy or up.angle_to(spot)*r.length()<900:
				lateral = spot.slide(up)*r.length()*.065
				lateral = lateral.limit_length(9 if icy else 22)
			var tau := clampf(agl*.001,.38,3)
			_track(f,lateral-up*down,tau,curve)
			if agl<(.8 if icy else .48):
				_burn(f,Vector3.ZERO)
				status = "Return to Chubterra" if icy else "Home"


## Waits on the safe orbit while the engine is broken (career mode).
func stranded(f: FlightSession) -> bool:
	if not f.faults or not f.faults.engine_out(): return false
	status = "Engine offline"
	return true


func icy_speed(h: float, icy: bool) -> float:
	var limit := 200.0 if icy else clampf(95+h*.008,95,680)
	return minf(limit,sqrt(maxf(2,2*(.9 if icy else 2.0)*h)))
