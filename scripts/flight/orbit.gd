extends RefCounted
## Derives orbital elements and apsides from a planet-relative position and velocity.

const World = preload("res://scripts/flight/world.gd")

static func solve(r: Vector3,v: Vector3) -> Dictionary:
	var mu := World.mu
	var d := r.length()
	var axis := r.cross(v)
	var momentum := axis.length()
	var energy := .5*v.length_squared()-mu/d
	var ecc := v.cross(axis)/mu-r/d
	var e := ecc.length()
	var p := momentum*momentum/mu
	var pe := p/(1+e)-World.radius
	var out := {"energy":energy,"momentum":momentum,"e":e,"pe":pe,"p":p,
		"axis":axis.normalized(),"peri":ecc.normalized() if e>1e-6 else r.normalized(),
		"circular":sqrt(mu/d),"status":"UNSTABLE TRAJECTORY" if d>World.radius+100 else ""}
	if momentum>1:
		out.inc = rad_to_deg(acos(clampf(-axis.z/momentum,-1,1)))
		out.Pe = distance_label(pe)
	if energy>=0:
		out.status = "ESCAPE"
		return out
	var a := -mu/(2*energy)
	var ap := a*(1+e)-World.radius
	var period := TAU*sqrt(a*a*a/mu)
	out.ap = ap
	out.period = period
	out.Ap = distance_label(ap)
	if e>1e-6:
		var anomaly := atan2(r.dot(v)/sqrt(mu*a),1-d/a)
		var elapsed := (anomaly-e*sin(anomaly))*period/TAU
		out.ta = fposmod(period*.5-elapsed,period)
		out.tp = fposmod(-elapsed,period)
		out.Ap += "    %ds"%out.ta
		if momentum>1: out.Pe += "    %ds"%out.tp
	if pe>World.top: out.status = "STABLE ORBIT"
	elif ap>World.top: out.status = "SUBORBITAL FLIGHT"
	return out

static func distance_label(m: float) -> String:
	return "%.2f km"%(m*.001)
