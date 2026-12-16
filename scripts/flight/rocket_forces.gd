class_name RocketForces
extends RefCounted

const STANDARD_GRAVITY := 9.80665
const SEA_LEVEL_DENSITY := 1.225
const SCALE_HEIGHT := 8500.0


static func fuel_burn(thrust: float, isp: float, fuel: float, step: float) -> float:
	return minf(fuel, thrust * step / (isp * STANDARD_GRAVITY))


static func drag(velocity: Vector3, altitude: float, effective_area: float) -> Vector3:
	var density := SEA_LEVEL_DENSITY * exp(-maxf(0.0, altitude) / SCALE_HEIGHT)
	return -0.5 * density * effective_area * velocity.length() * velocity
