class_name RocketForces
extends RefCounted
## Computes the atmosphere, drag and propellant use shared by flight and instruments.

const STANDARD_GRAVITY := 9.80665
const SEA_LEVEL_DENSITY := 1.225
const World = preload("res://scripts/flight/world.gd")
static var SCALE_HEIGHT: float = World.SPEC.get_meta("scale_height")

static func air(h: float) -> float:
	if World.icy: return .036*exp(-maxf(h,0)/1800.0)*(1.0-smoothstep(6500,8500,h))
	return SEA_LEVEL_DENSITY*exp(-maxf(0,h)/SCALE_HEIGHT)*(1-smoothstep(World.top*.75,World.top,h))

## Back pressure limits plasma discharge and propellant flow together.
static func aurora_limit(height: float) -> float:
	var pressure := clampf(air(height)/SEA_LEVEL_DENSITY,0,1)
	return 1.0-.80*pow(pressure,.40)


static func layer(h: float) -> String:
	if World.icy: return "Kryos sky" if h<World.top else "Kryos orbit"
	var edges: PackedFloat64Array = World.SPEC.get_meta("layers")
	var names := ["Troposphere","Stratosphere","Upper Atmosphere"]
	for i in edges.size():
		if h<edges[i]: return names[i]
	return "Edge of Space" if h<World.top else "Space"


static func fuel_burn(thrust: float, isp: float, fuel: float, step: float) -> float:
	return minf(fuel, thrust * step / (isp * STANDARD_GRAVITY))


static func drag(velocity: Vector3, altitude: float, effective_area: float) -> Vector3:
	var density := air(altitude)
	return -0.5 * density * effective_area * velocity.length() * velocity
