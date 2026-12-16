extends SceneTree

const World = preload("res://scripts/flight/world.gd")

func _init():
	for h in range(0,int(World.top)+100,10):
		assert(RocketForces.air(h+10)<=RocketForces.air(h))
	assert(RocketForces.drag(Vector3.RIGHT*1500,World.top,1)==Vector3.ZERO)
	var w := World.new()
	print("Vector3 increment at radius: ",Vector3(0,World.radius+.001,0).y-World.radius)
	for direction in [Vector3.UP,Vector3.DOWN,Vector3.LEFT,Vector3.BACK]:
		var p: Vector3 = direction*(World.radius+80000)-Vector3.UP*World.radius
		assert(absf(w.altitude(p)-80000)<.001)
		assert(w.gravity(p).normalized().dot(direction)<-.99999)
		assert(absf(w.gravity(p).length()-World.mu/pow(World.radius+80000,2))<.00001)
	var local := Vector3(1234.125,850.25,-714)
	var before := w.altitude(local)
	local -= w.shift(local)
	assert(absf(w.altitude(local)-before)<1e-7)
	print("PASS radial coordinates and acceleration")
	quit()
