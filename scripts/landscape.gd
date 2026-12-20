extends Node3D
## Places repeatable groups of trees, shrubs and grass around the launch site.
## v0.0.22 flora: the spots, sizes and turns are the pre-v22 ones (same seed,
## same draws, tools/check_flora.gd); only the models changed (scripts/flight/flora.gd).

var rng := RandomNumberGenerator.new()
## Placement per group, kept for tools/check_flora.gd.
var poses: Dictionary = {}


func _ready() -> void:
	rng.seed = 15298
	var trunks := []
	var crowns := []
	var shrubs := []
	var blades := []
	var sizes := []
	for i in 3600:
		var pos := Vector3(rng.randf_range(-145,145),0,rng.randf_range(-145,145))
		if pos.length() < 23 or absf(pos.x)<6 or (pos.z < -8 and pos.z > -90 and absf(pos.x)<84):
			continue
		var size := rng.randf_range(.62,1.39)
		if i % 3 == 0:
			trunks.append(Transform3D(Basis.from_scale(Vector3.ONE*size),pos+Vector3.UP*size))
			crowns.append(Transform3D(Basis.from_scale(Vector3.ONE*size),pos+Vector3.UP*3.1*size))
			sizes.append(size)
		else:
			shrubs.append(Transform3D(Basis.from_scale(Vector3(1,.63,.77)*size),pos+Vector3.UP*.43*size))
	for i in 4200:
		var point := Vector3(rng.randf_range(-39,39),0,rng.randf_range(-15,36))
		if point.length()<13 or absf(absf(point.x)-19)<1.2:
			continue
		var scale_factor := rng.randf_range(.45,1.28)
		blades.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale_factor),point+Vector3.UP*.14*scale_factor))
	poses = {"trunks":trunks,"crowns":crowns,"shrubs":shrubs,"blades":blades}
	# v22 flora: the look of each spot comes from a second, independent stream.
	var look := RandomNumberGenerator.new()
	look.seed = 7071
	var groups := {}
	for i in trunks.size():
		var size: float = sizes[i]
		var ground: Vector3 = trunks[i].origin-Vector3.UP*size
		var r := look.randf()
		var kind := "spruce" if r < .5 else ("fir" if r < .8 else ("broadleaf" if r < .94 else "birch"))
		var fit := .84 if kind in ["spruce","fir"] else .98
		var stretch := look.randf_range(.92,1.1)
		var b := Basis(Vector3.UP,look.randf()*TAU)*_lean(look,.05)*Basis.from_scale(Vector3(1,stretch,1)*size*fit)
		_add(groups,kind,Transform3D(b,ground-Vector3.UP*.1),_tint(look,.07))
	for t: Transform3D in shrubs:
		var size := t.basis.x.x
		var ground := t.origin-Vector3.UP*.43*size
		var r := look.randf()
		var kind := "bush" if r < .7 else ("bush_berry" if r < .85 else "hummock")
		var shape := Vector3(1,.9,.8) if kind != "hummock" else Vector3.ONE*1.2
		var b := Basis(Vector3.UP,look.randf()*TAU)*Basis.from_scale(shape*size)
		_add(groups,kind,Transform3D(b,ground-Vector3.UP*.05),_tint(look,.06))
	for t: Transform3D in blades:
		var scale_factor := t.basis.get_scale().x
		var kind := "tuft_flower" if look.randf() < .08 else "tuft"
		var ground := t.origin-Vector3.UP*.14*scale_factor
		# Keep the original seeded patches, moving stray tufts to the verge.
		if Terrain.port_paving(ground.x,ground.z):
			ground.z = 16.0+absf(ground.z)*.67
		_add(groups,kind,Transform3D(t.basis,ground),_tint(look,.05))
	for kind in groups:
		var distance := 250.0
		if kind in ["bush","bush_berry","hummock"]:
			distance = 136.0
		elif kind in ["tuft","tuft_flower"]:
			distance = 70.0
		_scatter(kind,groups[kind],distance)


static func _tint(look: RandomNumberGenerator, hue: float) -> Color:
	var k := look.randf_range(.92,1.08)
	var h := look.randf_range(-hue,hue)
	return Color(k*(1.0+h),k*(1.0+h*.25),k*(1.0-h*.9))


static func _lean(look: RandomNumberGenerator, most: float) -> Basis:
	var ang := look.randf()*TAU
	return Basis(Vector3(cos(ang),0,sin(ang)),look.randf_range(0,most))


static func _add(groups: Dictionary, kind: String, t: Transform3D, tint: Color) -> void:
	if not groups.has(kind):
		groups[kind] = [[],[]]
	groups[kind][0].append(t)
	groups[kind][1].append(tint)


func _scatter(kind: String, group: Array, distance: float) -> void:
	var list: Array = group[0]
	var tints: Array = group[1]
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = Flora.mesh(kind)
	batch.instance_count = list.size()
	for i in list.size():
		batch.set_instance_transform(i,list[i])
		batch.set_instance_color(i,tints[i])
	var trees := MultiMeshInstance3D.new()
	trees.name = "Flora_"+kind
	trees.multimesh = batch
	trees.visibility_range_end = distance
	trees.visibility_range_end_margin = 8
	if distance < 150:
		trees.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trees)
	trees.add_to_group("foliage")
