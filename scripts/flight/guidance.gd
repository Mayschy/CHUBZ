extends RefCounted
## Flies the reference orbiter through ordinary pilot commands and stage actions.

const Orbit = preload("res://scripts/flight/orbit.gd")
var mode: String = ""
var peak: float = 0.0

func toggle(f: FlightSession) -> void:
	if mode=="Orbit":
		mode = "Retro"
	elif mode:
		mode = ""
	elif f.stage==0:
		mode = "Climb"
		f._ignite()
	elif f.stage==2 and f.rocket.altitude()>f.world.top:
		mode = "Retro"

# Feed the same limited steering, stage and throttle commands as a pilot.
func step(f: FlightSession) -> void:
	var b: RocketBody = f.rocket
	var up := b.up()
	var east := Vector3.FORWARD.cross(up).normalized()
	var r := b.world.radial(b.position+b.basis*b.center_of_mass)
	var v := b.linear_velocity
	var o := Orbit.solve(r,v)
	var h := b.altitude()
	var vr := v.dot(up)
	var target := up
	var power := 0.0
	match mode:
		"Climb":
			var angle := deg_to_rad(60)*clampf((h-10000)/20000,0,1)
			target = up*cos(angle)+east*sin(angle)
			power = 1
			if f.stage==1 and b.fuel<=1680:
				f._ignite()
				return
			if o.get("ap",0)>90000 and f.stage==2:
				peak = o.ap
				mode = "Coast"
				power = 0
		"Coast":
			target = east
			var burn: float = (o.circular-v.dot(east))*b.mass/26000
			if o.get("ta",0)<burn*.56 or vr<=0: mode = "Insert"
		"Insert":
			var need: float = o.circular-v.dot(east)
			var radial := clampf((peak-h)*.003-vr,-150,150)
			target = (east*maxf(need,15)+up*radial).normalized()
			power = clampf(need*.15,0,1)
			if o.pe>80000 and need<2:
				mode = "Orbit"
				power = 0
		"Orbit": target = east
		"Retro":
			target = -east
			if b.basis.y.dot(target)>.999: power = 1
			if o.pe<12000:
				power = 0
				mode = "Release"
		"Release":
			f._ignite()
			mode = "Entry"
			return
		"Entry":
			target = -v.normalized()
			if h-f.ground.elevation_at(b.position)<700 and v.length()<105 and vr<0:
				b.recovery.arm()
				mode = ""
				return
	var error := b.basis.y.cross(target)
	if b.basis.y.dot(target)<-.98: error = Vector3.FORWARD
	var gain := clampf(b.stack.height*b.stack.height/12,.15,36)
	var torque := error*gain*1.6-b.angular_velocity*(2.5*gain-1.8)
	b.steering = (b.basis.inverse()*torque/2.5).limit_length(1)
	f.throttle_command = power
	b.throttle = power
