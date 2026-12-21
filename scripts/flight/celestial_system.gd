extends RefCounted
## Circular orbits in the Chubterra-centred flight frame, metres and game seconds.
const HOME_MU := 9.81*300000.0*300000.0
const SOI := 270000.0

static func velocity(seconds: float) -> Vector3:
	var t := period(KRYOS)
	return position(KRYOS,seconds+t*.25)*(TAU/t)

const KRYOS = preload("res://data/kryos.tres")

static func period(body: Resource) -> float:
	var a: float = body.get_meta("orbit_radius")
	return TAU * sqrt(a*a*a / HOME_MU)

static func position(body: Resource, seconds: float) -> Vector3:
	var t := period(body)
	var phase := deg_to_rad(float(body.get_meta("phase"))) + TAU*fposmod(seconds,t)/t
	var tilt := deg_to_rad(float(body.get_meta("inclination")))
	return Vector3(sin(phase)*cos(tilt), cos(phase), sin(phase)*sin(tilt))*float(body.get_meta("orbit_radius"))
