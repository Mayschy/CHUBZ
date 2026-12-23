extends Node3D
## White puffs and the hiss of the R-4 blocks. Reads `rcs.glow`, which the host
## computes and guests receive, so everybody sees the same nozzles fire.
const Kit = preload("res://scripts/fx/fx_kit.gd")
const PUFF = preload("res://scripts/fx/rcs_puff.gdshader")
const LENGTH := 1.75
static var _cone: ArrayMesh
static var _grain: NoiseTexture2D

var rcs: RefCounted
var puffs: Array[MeshInstance3D] = []
var hiss := AudioStreamPlayer3D.new()
var gain := 0.0
var sound: Node
var _paint: ShaderMaterial


func _ready() -> void:
	_paint = ShaderMaterial.new()
	_paint.shader = PUFF
	if not _grain:
		var noise := FastNoiseLite.new()
		noise.frequency = .035
		noise.fractal_octaves = 3
		_grain = NoiseTexture2D.new()
		_grain.width = 128
		_grain.height = 128
		_grain.seamless = true
		_grain.noise = noise
	_paint.set_shader_parameter("grain",_grain)
	_paint.set_shader_parameter("tint",Color.WHITE.lerp(Kit.daylight(),.5))
	for n in rcs.kicks.size():
		var puff := MeshInstance3D.new()
		puff.mesh = cone()
		puff.material_override = _paint
		puff.transform = rcs.mouth(n)
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		puff.set_instance_shader_parameter("seed",n*.37)
		puff.hide()
		add_child(puff)
		puffs.append(puff)
	sound = get_node("/root/Navigation").get("sound")
	if sound: hiss.stream = sound.jet_sample("hiss")
	hiss.unit_size = 14
	hiss.max_distance = 400
	add_child(hiss)


func _process(delta: float) -> void:
	var most := 0.0
	for n in puffs.size():
		var power: float = 0. if get_parent().broken else rcs.glow[n]
		most = maxf(most,power)
		puffs[n].visible = power>.01
		if power>.01: puffs[n].set_instance_shader_parameter("power",power)
	gain = move_toward(gain,most,delta/(.03 if most>gain else .16))
	if not sound or sound.muted_driver: return
	if gain>.005:
		hiss.volume_linear = gain*.34*sound.effects*.01
		if not hiss.playing: hiss.play(randf())
	elif hiss.playing:
		hiss.stop()


## Two nested cones around +Y, one unit of UV.y long.
static func cone() -> ArrayMesh:
	if _cone: return _cone
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 14
	const STEPS := 5
	for wide in [.50,.24]:
		for i in SIDES:
			for k in STEPS:
				for corner in [[0,0],[1,0],[1,1],[0,0],[1,1],[0,1]]:
					var a: float = TAU*(i+corner[0])/SIDES
					var v: float = float(k+corner[1])/STEPS
					var r := lerpf(.05,wide,pow(v,.75))
					var out := Vector3(cos(a),0,sin(a))
					tool.set_normal((out-Vector3.UP*wide/LENGTH).normalized())
					tool.set_uv(Vector2(float(i+corner[0])/SIDES,v))
					tool.add_vertex(out*r+Vector3.UP*v*LENGTH)
	_cone = tool.commit()
	return _cone
