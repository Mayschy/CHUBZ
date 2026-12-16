extends SceneTree

const World = preload("res://scripts/flight/world.gd")
const Orbit = preload("res://scripts/flight/orbit.gd")

func _init():
	run.call_deferred()

func run():
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f := current_scene
	var b: RocketBody = f.rocket
	var radius := World.radius+80000
	b.position.y = 80000-b.center_of_mass.y
	b.freeze = false
	b.linear_velocity = Vector3.RIGHT*sqrt(World.mu/radius)
	var first := Orbit.solve(Vector3.UP*radius,b.linear_velocity)
	assert(absf(first.circular-1524)<1 and absf(first.pe-80000)<1)
	assert(not Orbit.solve(Vector3.UP*radius,Vector3.RIGHT*2400).has("ap"))
	var energy := 0.0
	var momentum := 0.0
	var drift := 0.0
	var turns := 0
	var before := b.world.origin
	for i in ceili(first.period*60)+2:
		await physics_frame
		if before!=b.world.origin:
			turns += 1
			before = b.world.origin
		if i%30: continue
		var r := b.world.radial(b.position+b.basis*b.center_of_mass)
		var now := Orbit.solve(r,b.linear_velocity)
		energy = maxf(energy,absf(now.energy/first.energy-1))
		momentum = maxf(momentum,absf(now.momentum/first.momentum-1))
		drift = maxf(drift,absf(r.length()-radius))
	print("Jolt orbit ",first.circular," period ",first.period," max dE ",energy," dH ",momentum," dr ",drift," shifts ",turns," end ",b.up())
	quit(int(drift>200 or turns<1000 or b.up().y<.999 or b.broken))
