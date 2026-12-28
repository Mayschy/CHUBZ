extends RefCounted
## Models of the goods (tools/build_goods.py) with their materials, and the little they do on
## their own: a lamp that blinks, hens that look around, a balloon that sways, steam.

const Props = preload("res://scripts/props.gd")
const Kit = preload("res://scripts/fx/fx_kit.gd")
static var _paints := {}


static func build(kind: String) -> Node3D:
	if kind=="probes": return _rack()
	if kind.ends_with("box"):
		var box := ice_thing(ICE[kind])          # levers and grips stay inside the bay as well
		for part: Node3D in box.get_children(): part.transform = part.transform.scaled(Vector3.ONE*.855).translated(Vector3.DOWN*.035)
		return box
	if ICE.has(kind): return ice_thing(ICE[kind])
	if kind=="drillhead": return _drill_head()
	var node: Node3D = load("res://assets/models/goods/%s.glb" % kind).instantiate()
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			mesh.set_surface_override_material(i,_paint(String(mesh.mesh.surface_get_material(i).resource_name)))
		if mesh.name=="Shine": mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if kind in ["dynamite","lava"]:
		var lamp := Props.lamp(node,Vector3(0,.26,0),Color("ff4a2c") if kind=="dynamite" else Color("ff8a35"),1.6,0. if kind=="dynamite" else .9)
		lamp.name = "Light"
		lamp.shadow_enabled = false
	if kind=="soup": node.add_child(_steam())
	return node


const ICE := {"scanner": "ice_scanner", "drill": "ice_drill_box", "core": "ice_core", "mastbox": "base_mast_box", "domebox": "base_dome_box", "meltbox": "base_melter_box", "shedbox": "base_shed_box", "lightbox": "base_lights_box"}

## The things of the ice search bring their own paint; what shines or lets light through gets it here.
static func ice_thing(id: String) -> Node3D:
	var node: Node3D = load("res://assets/models/%s.glb" % id).instantiate()
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			var name := String(mesh.mesh.surface_get_material(i).resource_name)
			if not name.begins_with("LED"): continue
			if not _paints.has(name):
				var m: StandardMaterial3D
				match name:
					"LED ice":
						m = Props.paint(Color("7fc4e6"),.12)
						m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						m.albedo_color.a = .72
						m.rim_enabled = true
						m.rim = .7
						Props.lit(m,Color("2f8fd0"),.28)
					"LED bar": m = Props.lit(Props.paint(Color("38f0a0"),.4),Color("38f0a0"),2.6)
					_: m = Props.lit(Props.paint(Color("ffa63a"),.3),Color("ff8a1a"),2.2)
				_paints[name] = m
			mesh.set_surface_override_material(i,_paints[name])
	return node


## The upper part of a drill (ice_works.gd), lying on its side.
static func _drill_head() -> Node3D:
	var whole := ice_thing("ice_drill")
	var head := whole.find_child("Head",true,false) as Node3D
	head.owner = null
	for part in head.find_children("*","",true,false): part.owner = null
	head.get_parent().remove_child(head)
	whole.free()
	var node := Node3D.new()
	node.add_child(head)
	head.transform = Transform3D(Basis(Vector3.BACK,PI*.5),Vector3(-.46,-.05,0))
	return node


## Six probes, noses up, in their crate.
static func _rack() -> Node3D:
	var node: Node3D = load("res://assets/models/probe_rack.glb").instantiate()
	for i in 6:
		var slot := node.find_child("Slot%d" % i,true,false) as Node3D
		var probe: Node3D = load("res://assets/models/kryos_probe.glb").instantiate()
		probe.name = "Probe%d" % i
		slot.add_child(probe)
		probe.transform = Transform3D(Basis(Vector3.RIGHT,PI*.5)*Basis(Vector3.BACK,PI*.25)*Basis.from_scale(Vector3.ONE*.78),Vector3.ZERO)
	for part in node.get_children(): part.transform = part.transform.scaled(Vector3.ONE*.95)
	return node


static func _paint(key: String) -> Material:
	if _paints.has(key): return _paints[key]
	var m: Material
	match key:
		"Glass","Ice":
			var glass: StandardMaterial3D = Props.paint(Color("cfe9ee") if key=="Glass" else Color("cdeaf6"),.06 if key=="Glass" else .16)
			glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glass.albedo_color.a = .16 if key=="Glass" else .56
			if key=="Ice":
				glass.rim_enabled = true
				glass.rim = .8
			m = glass
		"GlowRed": m = Props.lit(Props.paint(Color("d8372a"),.3),Color("ff3a20"),.7)
		"Lava": m = Props.lit(Props.paint(Color("d8480c"),.7),Color("ff4a0a"),1.7)
		_:
			m = ShaderMaterial.new()
			m.shader = preload("res://scripts/people/cloth.gdshader")
			m.set_shader_parameter("grain",StationSite.grain())
	_paints[key] = m
	return m


static func _steam() -> GPUParticles3D:
	var p := ParticleProcessMaterial.new()
	p.direction = Vector3.UP
	p.spread = 12
	p.initial_velocity_min = .12
	p.initial_velocity_max = .22
	p.gravity = Vector3.ZERO
	p.scale_min = .5
	p.scale_max = 1.
	p.color_ramp = Kit.ramp(PackedColorArray([Color(1,1,1,0),Color(1,1,1,.3),Color(1,1,1,0)]),PackedFloat32Array([0,.3,1]))
	var puff := Kit.emitter(7,1.6,p,Kit.sprite(Kit.smoke(),false,true),Vector2.ONE*.16)
	puff.name = "Puff"
	puff.position = Vector3(.07,.13,.03)
	puff.local_coords = true
	puff.visibility_range_end = 40
	return puff


## Once a frame for a crate that is seen.
static func live(node: Node3D, kind: String, cond: float, t: float) -> void:
	match kind:
		"dynamite":
			var light: OmniLight3D = node.get_node("Light")
			var fear := 1.-cond
			light.light_energy = 0. if fear<.12 else 2.2*fear*float(sin(t*(5.+26.*fear))>0.)
			light.visible = light.light_energy>0.
		"hens":
			var hens: Node3D = node.get_node("Hens")
			hens.position.y = .012*absf(sin(t*3.1))*float(fmod(t,5.3)<2.2)
			hens.rotation.y = .10*signf(sin(t*.9))*smoothstep(.2,.6,absf(sin(t*.9)))
		"balloon":
			var ball: Node3D = node.get_node("Balloon")
			ball.rotation = Vector3(.05*sin(t*1.3),0,.06*sin(t*1.7+1.))
		"probes":
			for i in 6:
				var probe := node.find_child("Probe%d" % i,true,false) as Node3D
				if probe: probe.visible = i<roundi(cond*6.)
		"soup": node.get_node("Puff").emitting = cond>.35
		"ice":
			var left := .72+.28*clampf(cond,0,1)
			var block: Node3D = node.get_node("Block")
			block.scale = Vector3.ONE*left
			block.position.y = -.257*(1.-left)
