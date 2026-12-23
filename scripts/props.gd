extends RefCounted
## Builders for props made in code: paints, primitive meshes, box colliders,
## 3D captions and lamps. Everything returns the node so callers can adjust it.


static func paint(color: Color, rough := 1.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


## `m` glowing in `color`.
static func lit(m: StandardMaterial3D, color: Color, energy := 1.0) -> StandardMaterial3D:
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


static func mesh(parent: Node, shape: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = shape
	node.position = at
	node.material_override = material
	parent.add_child(node)
	return node


static func box(parent: Node, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return mesh(parent,shape,at,material)


static func tube(bottom: float, top: float, height: float, segments := 64) -> CylinderMesh:
	var shape := CylinderMesh.new()
	shape.bottom_radius = bottom
	shape.top_radius = top
	shape.height = height
	shape.radial_segments = segments
	return shape


static func drum(parent: Node, radius: float, height: float, at: Vector3, material: Material) -> MeshInstance3D:
	return mesh(parent,tube(radius,radius,height),at,material)


static func collider(parent: Node, size: Vector3, at := Vector3.ZERO) -> CollisionShape3D:
	var holder := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	holder.shape = shape
	holder.position = at
	parent.add_child(holder)
	return holder


## Caption in the world: `px` font size, `pixel` metres per pixel.
static func tag(parent: Node, text: String, at: Vector3, px: int, pixel: float, outline := 12,
		facing := BaseMaterial3D.BILLBOARD_DISABLED) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = px
	label.pixel_size = pixel
	label.outline_size = outline
	label.billboard = facing
	label.position = at
	parent.add_child(label)
	return label


static func lamp(parent: Node, at: Vector3, color: Color, reach: float, energy := 1.0) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.omni_range = reach
	light.light_energy = energy
	parent.add_child(light)
	return light
