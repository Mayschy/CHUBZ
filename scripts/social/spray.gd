extends RefCounted
## White powder out of the extinguisher: in the hand, on the cable and at the jump seat.
const Kit = preload("res://scripts/fx/fx_kit.gd")
const NOZZLE := Vector3(0,.02,.40)      # of extinguisher.glb, tools/build_extinguisher.py
const KICK := 1.3                       # m/s² it pushes whoever floats


## Emitter below `parent`, blowing along `way` in its frame.
static func cloud(parent: Node3D, at: Vector3, way: Vector3, size := 1.0) -> GPUParticles3D:
	var powder := ParticleProcessMaterial.new()
	powder.direction = way
	powder.spread = 13
	powder.initial_velocity_min = 3.*size
	powder.initial_velocity_max = 5.*size
	powder.damping_min = 3.*size
	powder.damping_max = 5.*size
	powder.gravity = Vector3.ZERO
	powder.scale_min = .25
	powder.lifetime_randomness = .5
	powder.scale_max = 1.
	var growth := Curve.new()
	growth.add_point(Vector2(0,.10))
	growth.add_point(Vector2(1,1))
	var grown := CurveTexture.new()
	grown.curve = growth
	powder.scale_curve = grown
	var fade := Gradient.new()
	fade.set_color(0,Color(1,1,1,.5))
	fade.set_color(1,Color(1,1,1,0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	powder.color_ramp = ramp
	var spray := Kit.emitter(110,.7,powder,Kit.sprite(Kit.smoke(),false,true,false),Vector2(.5,.5)*size)
	spray.name = "Spray"
	spray.local_coords = true
	spray.emitting = false
	parent.add_child(spray)
	spray.position = at
	return spray
