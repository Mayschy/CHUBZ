class_name SiteModel
extends Node3D
## A place built by tools/build_port.py: the model, its materials, collisions, lamps,
## steam and the parts that turn. Used by the spaceport (daylight.gd) and the stations.

const Props = preload("res://scripts/props.gd")
const Kit = preload("res://scripts/fx/fx_kit.gd")
const GLOWS := {"BeaconWindow": ["28556b","ffcf8a",.0,1.5], "BeaconStrip": ["fff1cd","ffe9c0",.35,3.2],
	"BeaconAmber": ["ff8a3a","ff7a2a",.9,4.0], "Skylight": ["9fc4d6","b4def2",1.15,.03],
	"Glass": ["8fd0dc","ffc6e6",.0,.35]}   # colour, glow, by day, by night

static var _paints := {}
var spinners: Array = []      # [node, radians per second, axis]
var lamps: Array = []         # [light, energy at night]
var glows: Array = []         # [material, by day, by night]
var solid := StaticBody3D.new()
var data: Dictionary


## `dust`: colour of the ground around; `cover`: what lies on the roofs and how much.
func build(id: String, dust := Color("#8f8a72"), cover := Color.WHITE, amount := 0.0) -> SiteModel:
	name = id.capitalize()
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/sites/%s.json" % id))
	var model: Node3D = load("res://assets/models/sites/%s.glb" % id).instantiate()
	add_child(model)
	var skin := paint(dust,cover,amount)
	var own := {}
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		mesh.visibility_range_end = 5000
		# The occlusion is baked into the vertices: the engine's own simplification smeared it over
		# the pads in grey patches that jumped with the distance.
		mesh.lod_bias = 1000.
		mesh.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		if mesh.name=="Glazing": mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in mesh.mesh.get_surface_count():
			var key := String(mesh.mesh.surface_get_material(i).resource_name)
			if key=="Paint":
				mesh.set_surface_override_material(i,skin)
				continue
			if key.ends_with(" baked"): continue      # brings its own painted atlas
			if not own.has(key):
				own[key] = _glow(key)
				if key=="BeaconStrip" and id=="hall": _ribbed(own[key])
			mesh.set_surface_override_material(i,own[key])
	add_child(solid)
	solid.name = "Solid"
	solid.physics_material_override = PhysicsMaterial.new()
	solid.physics_material_override.friction = .9
	for row in data.boxes:
		Props.collider(solid,_v(row[1]),_v(row[0])).rotation.y = deg_to_rad(row[2])
	for row in data.get("ramps",[]):      # a walkable slab from one point up to another
		var slope := CollisionShape3D.new()
		slope.shape = BoxShape3D.new()
		solid.add_child(slope)
		_slab(slope,_v(row[0]),_v(row[1]),row[2],row[3])
	for row in data.drums:
		var drum := CylinderShape3D.new()
		drum.radius = row[1]
		drum.height = row[2]
		var holder := CollisionShape3D.new()
		holder.shape = drum
		holder.position = _v(row[0])
		solid.add_child(holder)
	for row in data.lamps:
		var lamp := Props.lamp(self,_v(row[0]),Color(String(row[1])),row[2],0.)
		lamp.visible = false
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 160
		lamp.distance_fade_length = 60
		lamps.append([lamp,float(row[3])])
	for row in data.spin:
		var node := model.find_child(row[0],true,false) as Node3D
		if node and row[1]: spinners.append([node,float(row[1])*TAU/60.,Vector3.BACK if String(row[0]).begins_with("Rotor") else Vector3.UP])
	for row in data.smoke: add_child(_puff(_v(row[0]),String(row[1]),float(row[2])))
	return self


static func _slab(shape: CollisionShape3D, a: Vector3, b: Vector3, width: float, thick: float) -> void:
	var dir := (b-a).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir)
	(shape.shape as BoxShape3D).size = Vector3((b-a).length(),thick,width)
	shape.transform = Transform3D(Basis(dir,up,side),(a+b)*.5-up*thick*.5)


static func _v(a: Array) -> Vector3:
	return Vector3(a[0],a[1],a[2])


static func paint(dust: Color, cover: Color, amount: float) -> ShaderMaterial:
	var key := [dust,cover,amount]
	if not _paints.has(key):
		var m := ShaderMaterial.new()
		m.shader = preload("res://scripts/fx/site.gdshader")
		m.set_shader_parameter("grain",StationSite.grain())
		m.set_shader_parameter("dust",dust)
		m.set_shader_parameter("cover",cover)
		m.set_shader_parameter("cover_amount",amount)
		_paints[key] = m
	return _paints[key]


static var _cover: ImageTexture

## The lamps of the hall: a prismatic cover over two tubes instead of a plain white face.
static func _ribbed(m: StandardMaterial3D) -> void:
	if not _cover:
		var image := Image.create(64,64,true,Image.FORMAT_RGB8)
		for y in 64:
			for x in 64:
				var a := absf(fposmod(x/16.0,1.0)-.5)*2.0
				var b := absf(fposmod(y/16.0,1.0)-.5)*2.0
				var v := (.62+.38*(1.0-maxf(a,b)))*(.55 if maxf(a,b)>.86 else 1.0)
				if x<3 or y<3: v = .30
				image.set_pixel(x,y,Color(v,v*.985,v*.95))
		image.generate_mipmaps()
		_cover = ImageTexture.create_from_image(image)
	m.albedo_texture = _cover
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	m.emission_texture = _cover
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE*1.6


func _glow(key: String) -> StandardMaterial3D:
	var row: Array = GLOWS.get(key,GLOWS.BeaconStrip)
	var m := Props.lit(Props.paint(Color(row[0]),.12 if key in ["BeaconWindow","Glass"] else .5,.35 if key=="BeaconWindow" else 0.),Color(row[1]),row[2])
	if key=="Glass":
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = .24
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	glows.append([m,row[2],row[3],key=="Skylight"])
	return m


## Steam from a vent, ash or embers from the ground.
func _puff(at: Vector3, kind: String, size: float) -> GPUParticles3D:
	var p := ParticleProcessMaterial.new()
	p.direction = Vector3(.25,1,0)
	p.spread = 9
	p.initial_velocity_min = .7*size
	p.initial_velocity_max = 1.3*size
	p.gravity = Vector3(.18,.12,0)
	p.scale_min = .5*size
	p.scale_max = 1.1*size
	p.scale_curve = Kit.curve([[0.,.25],[.4,.75],[1.,1.25]])
	p.angle_min = -180
	p.angle_max = 180
	var tint := Color("#4b4648") if kind=="ash" else Color("#ffb066") if kind=="hot" else Color("#f4f8fa")
	p.color_ramp = Kit.ramp(PackedColorArray([Color(tint,0),Color(tint,.34),Color(tint,0)]),PackedFloat32Array([0,.22,1]))
	var puff := Kit.emitter(14,4.2,p,Kit.sprite(Kit.smoke(),false,kind!="hot"),Vector2.ONE*1.5)
	puff.position = at
	puff.preprocess = 4.
	puff.visibility_range_end = 700
	return puff


## night 0..1: lamps, windows and beacons. `burning`: indoors the lamps never go out.
func light(night: float, burning := 0.0) -> void:
	var lit := maxf(night,burning)
	for row in lamps:
		row[0].light_energy = row[1]*lit
		row[0].visible = lit>.04
	for row in glows: row[0].emission_energy_multiplier = lerpf(row[1],row[2],night if row[3] else lit)


func _process(dt: float) -> void:
	for row in spinners: row[0].rotate(row[2],row[1]*dt)
