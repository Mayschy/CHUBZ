extends RefCounted
## Local +Z points away from the hull. The root sits at the centre of the grab bar.
const STEEL := Color("#405666")
const EDGE := Color("#f39230")
const GRIP := Color("#102533")
const MINT := Color("#42d3c4")
const ALLOY := Color("#b5c8cf")
const CORD := Color("#ffcd59")
const GUIDE := Vector3(0,-.214,.052)


static func mount(parent: Node3D, anchor: Vector3, outward: Vector3) -> Node3D:
	var rail := Node3D.new()
	rail.name = "EVA Handrail"
	var z := outward.normalized()
	rail.transform = Transform3D(Basis(Vector3.UP.cross(z),Vector3.UP,z),anchor)
	parent.add_child(rail)
	# Ribbed handholds and bolted standoffs. The feet extend into curved hulls.
	_axle(rail,Vector3.ZERO,.031,.62,EDGE)
	for side in [-1,1]:
		var x: float = side*.275
		SetDressing.box(rail,Vector3(.108,.17,.19),Vector3(x,0,-.185),STEEL)
		SetDressing.box(rail,Vector3(.067,.07,.124),Vector3(x,0,-.051),EDGE)
		for y in [-.058,.058]:
			_axle(rail,Vector3(x,y,-.086),.012,.013,ALLOY,true)
		_axle(rail,Vector3(x,0,0),.044,.076,EDGE)
		_axle(rail,Vector3(side*.316,0,0),.023,.01,GRIP)
		_axle(rail,Vector3(side*.154,0,0),.035,.152,GRIP)
		for i in 4:
			_axle(rail,Vector3(side*(.10+i*.036),0,0),.037,.008,STEEL)
	_axle(rail,Vector3.ZERO,.033,.052,MINT)
	# Recessed reel, side flanges, gearbox and a central fairlead.
	SetDressing.box(rail,Vector3(.42,.215,.145),Vector3(0,-.214,-.18),STEEL)
	_axle(rail,Vector3(0,-.214,-.087),.071,.234,CORD)
	for i in range(-4,5):
		_axle(rail,Vector3(i*.024,-.214,-.087),.074,.008,EDGE)
	for side in [-1,1]:
		_axle(rail,Vector3(side*.128,-.214,-.087),.101,.023,GRIP)
		_axle(rail,Vector3(side*.171,-.214,-.087),.081,.065,ALLOY)
		_axle(rail,Vector3(side*.207,-.214,-.087),.048,.019,STEEL)
		SetDressing.box(rail,Vector3(.039,.042,.116),Vector3(side*.146,-.214,-.028),STEEL)
	SetDressing.box(rail,Vector3(.326,.064,.03),Vector3(0,-.214,.026),STEEL)
	_axle(rail,GUIDE,.048,.036,ALLOY,true)
	_axle(rail,GUIDE+Vector3.BACK*.019,.033,.009,GRIP,true)
	return rail


static func outlet(rail: Node3D) -> Vector3:
	return rail.to_global(GUIDE+Vector3.BACK*.023)


static func _axle(parent: Node3D, pos: Vector3, radius: float, length: float, color: Color, front := false) -> void:
	var part := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 12
	cylinder.rings = 0
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = length
	part.mesh = cylinder
	part.position = pos
	part.rotation = (Vector3.RIGHT if front else Vector3.FORWARD)*PI*.5
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.metallic = .21
	paint.roughness = .44
	if color == MINT:
		paint.emission_enabled = true
		paint.emission = MINT
	part.material_override = paint
	parent.add_child(part)


static func line(parent: Node3D) -> MeshInstance3D:
	var cable := MeshInstance3D.new()
	cable.name = "EVA Tether"
	var cord := CylinderMesh.new()
	cord.radial_segments = 8
	cord.rings = 0
	cord.height = 1.
	cord.top_radius = .014
	cord.bottom_radius = .014
	cable.mesh = cord
	var braid := StandardMaterial3D.new()
	braid.albedo_color = CORD
	braid.emission_enabled = true
	braid.emission = EDGE
	braid.emission_energy_multiplier = .45
	cable.material_override = braid
	cable.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cable.top_level = true
	cable.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cable.hide()
	parent.add_child(cable)
	return cable


static func connect_line(mesh: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var span := b-a
	if span.length_squared()<.000001:
		mesh.hide()
		return
	var y := span.normalized()
	var x := y.cross(Vector3.RIGHT if absf(y.z)>.95 else Vector3.BACK).normalized()
	mesh.transform = Transform3D(Basis(x,span,x.cross(y)),a+span*.5)
	mesh.show()
