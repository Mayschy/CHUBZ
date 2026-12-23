extends RefCounted
## Coast prediction of the map: the conic ahead of the ship without thrust or
## drag, down to the surface. Everything in planet coordinates.

const World = preload("res://scripts/flight/world.gd")

## Points of the predicted path, ship first.
var track: PackedVector3Array = PackedVector3Array()
var impact: Vector3 = Vector3.ZERO     # ZERO: no impact ahead
var impact_time: float = -1.0
var swept: float = 0.0                 # angle covered by `track`
var nu_now: float = 0.0                # true anomaly of the ship


func predict(o: Dictionary, r: Vector3) -> void:
	track.clear()
	impact = Vector3.ZERO
	impact_time = -1
	swept = 0
	track.append(r)
	if o.momentum>1:
		nu_now = anomaly(o,r.normalized())
		for i in range(1,361):
			var dir := r.normalized().rotated(o.axis,deg_to_rad(i))
			var distance := _distance(o,dir)
			if distance<0 or distance>World.radius*100: break
			if distance<World.radius:
				var lo := float(i-1)
				var hi := float(i)
				for k in 18:
					var mid := (lo+hi)*.5
					var d := _distance(o,r.normalized().rotated(o.axis,deg_to_rad(mid)))
					if d>=0 and d>World.radius: lo = mid
					else: hi = mid
				impact = r.normalized().rotated(o.axis,deg_to_rad(lo))*World.radius
				impact_time = time_to(o,nu_now,anomaly(o,impact.normalized()))
				swept = deg_to_rad(lo)
				track.append(impact)
				break
			track.append(dir*distance)
			swept = deg_to_rad(i)
	elif o.has("ap"):
		track.append(r.normalized()*(World.radius+o.ap))


## True when the apoapsis lies on the drawn arc.
func reaches_apoapsis() -> bool:
	return fposmod(PI-nu_now,TAU)<=swept+.01 or impact==Vector3.ZERO


static func anomaly(o: Dictionary, dir: Vector3) -> float:
	return atan2(o.axis.dot(o.peri.cross(dir)),o.peri.dot(dir))


## Seconds from the current position to true anomaly `nu` on an ellipse.
static func time_to(o: Dictionary, from: float, nu: float) -> float:
	var e: float = o.e
	if not o.has("period") or e>=1:
		return -1
	var k := sqrt((1-e)/(1+e))
	var m := func(a: float) -> float:
		var ecc := 2*atan(k*tan(a*.5))
		return ecc-e*sin(ecc)
	return fposmod(m.call(nu)-m.call(from),TAU)/TAU*o.period


static func _distance(o: Dictionary, dir: Vector3) -> float:
	var denom: float = 1+o.e*dir.dot(o.peri)
	return -1.0 if denom<=0 else o.p/denom
