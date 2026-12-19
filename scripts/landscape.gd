extends Node3D
## Places repeatable groups of trees, shrubs and grass around the launch site.

var rng := RandomNumberGenerator.new()
## Placement per group, kept for tools/check_flora.gd.
var poses: Dictionary = {}


func _ready() -> void:
	rng.seed = 15298
	var trunks := []
	var crowns := []
	var shrubs := []
	var blades := []
	for i in 3600:
		var pos := Vector3(rng.randf_range(-145,145),0,rng.randf_range(-145,145))
		if pos.length() < 23 or absf(pos.x)<6 or (pos.z < -8 and pos.z > -90 and absf(pos.x)<84):
			continue
		var size := rng.randf_range(.62,1.39)
		if i % 3 == 0:
			trunks.append(Transform3D(Basis.from_scale(Vector3.ONE*size),pos+Vector3.UP*size))
			crowns.append(Transform3D(Basis.from_scale(Vector3.ONE*size),pos+Vector3.UP*3.1*size))
		else:
			shrubs.append(Transform3D(Basis.from_scale(Vector3(1,.63,.77)*size),pos+Vector3.UP*.43*size))
	for i in 4200:
		var point := Vector3(rng.randf_range(-39,39),0,rng.randf_range(-15,36))
		if point.length()<13 or absf(absf(point.x)-19)<1.2:
			continue
		var scale_factor := rng.randf_range(.45,1.28)
		blades.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale_factor),point+Vector3.UP*.14*scale_factor))
	poses = {"trunks":trunks,"crowns":crowns,"shrubs":shrubs,"blades":blades}
	_scatter(trunks,.17,.22,2,Color("#594739"),250)
	_scatter(crowns,.03,1.28,4.55,Color("#295340"),250)
	_scatter(shrubs,.36,.91,1.47,Color("#537337"),136)
	_scatter(blades,.005,.047,.21,Color("#90a757"),70)


func _scatter(poses: Array, top: float, base: float, height: float, tint: Color, distance: float) -> void:
	var model := CylinderMesh.new()
	model.radial_segments = 9
	model.rings = 0
	model.top_radius = top
	model.bottom_radius = base
	model.height = height
	var surface := StandardMaterial3D.new()
	surface.albedo_color = tint
	surface.roughness = .92
	model.material = surface
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D

	batch.mesh = model
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i,poses[i])
	var trees := MultiMeshInstance3D.new()
	trees.multimesh = batch
	trees.visibility_range_end = distance
	trees.visibility_range_end_margin = 8
	if distance < 150:
		trees.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trees)
	trees.add_to_group("foliage")
