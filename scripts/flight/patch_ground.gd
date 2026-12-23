extends RefCounted
## Ground points on a tangent patch: metres (u, v) from an anchor on the planet,
## along the columns x and z of its frame. Used by the relief worker thread.

var shaper := Terrain.new()   # owned by the worker thread
var radius := Terrain.RADIUS


## [x, y, z, elevation] in planet coordinates, `lift` metres above the ground.
func point(a: PackedFloat64Array, f: Basis, u: float, v: float, lift: float) -> PackedFloat64Array:
	var x := a[0]+f.x.x*u+f.z.x*v
	var y := a[1]+f.x.y*u+f.z.y*v
	var z := a[2]+f.x.z*u+f.z.z*v
	var e := shaper.elevation(x,y,z)
	if lift==0.0 and e==0.0:
		e = -.035   # visual only: let pad aprons and decals win the depth test
	elif lift==0.0 and Stations.on_pad(x,y,z,e):
		e -= .035   # v20 station: same for the asphalt of a station pad
	var k := (radius+e+lift)/sqrt(x*x+y*y+z*z)
	return PackedFloat64Array([x*k,y*k,z*k,e])
