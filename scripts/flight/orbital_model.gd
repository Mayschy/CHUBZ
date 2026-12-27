class_name OrbitalModel
extends SiteModel
## The orbital station: `OrbitalModel.new().assemble()`. Built by tools/build_orbital.py in
## flight metres. The origin is the centre of the docking face, the port looks towards -y.
## The wheel (node Ring) turns, everything one can bump into stands still.

## Where a friend's cable is hooked: orange rings around the port, tools/build_orbital.py has the same numbers.
const HOOKS: Array[Vector3] = [Vector3(4.066,.72,4.066),Vector3(4.066,.72,-4.066),Vector3(-4.066,.72,-4.066),Vector3(-4.066,.72,4.066)]
## The resident's window and where it looks.
const WINDOW := Vector3(0,.5,-4.3)
const GAZE := Vector3(0,-.574,.819)
## Beyond this the light model takes over.
const FAR := 4000.0
const LIVELY := 160.0          # the resident moves within this distance of the camera
const Person := preload("res://scripts/people/person.gd")
## Tungsten, as in the drawings: colour, glow, energy.
const LIT := {"BeaconWindow": ["5a3410","ffa03c",1.15], "BeaconStrip": ["8a5a24","ffb258",1.7], "Glass": ["e8b98a","000000",0.]}
const BLINK := 2.6            # seconds between two flashes

var ring: Node3D
var far: Node3D
var resident: Person         # Latch
var _flash: Array[StandardMaterial3D] = []
var _clock := 0.0


func assemble() -> OrbitalModel:
	build(&"orbital",Color("#8f979b"))
	var skin := _space_paint()
	for mesh: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		mesh.visibility_range_end = FAR
		# 23 m a tick against a shadow map that is laid out over the world: its texels jump in
		# every frame and the trusses blink. The baked occlusion does without.
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.visibility_range_end_margin = 60
		for i in mesh.mesh.get_surface_count():
			var now := mesh.get_surface_override_material(i)
			if now is ShaderMaterial: mesh.set_surface_override_material(i,skin)
			elif String(mesh.name).ends_with("Blink"):
				if _flash.size()<1+int(mesh.name=="RingBlink"): _flash.append(now.duplicate())
				mesh.set_surface_override_material(i,_flash.back())
	ring = find_child("Ring",true,false)
	var turning := find_child("RingBlink",true,false)
	if turning: turning.reparent(ring)
	# The rim for ships. It turns, but a ring of boxes is the same wherever it stands.
	for i in 40:
		var part := CollisionShape3D.new()
		part.shape = BoxShape3D.new()
		part.shape.size = Vector3(6.3,6.0,4.4)
		part.transform = Transform3D(Basis(Vector3.UP,TAU*i/40.0),Vector3.ZERO)*Transform3D(Basis(),Vector3(0,9.5,37.8))
		part.set_meta("rim",true)
		solid.add_child(part)
	far = _distant(skin)
	add_child(far)
	light(1.)
	_warm()
	_move_in()
	return self


## The resident waves for a while: a ship has docked, somebody drifts past.
func greet(seconds := 4.0) -> void:
	resident.wave(seconds)


func _warm() -> void:
	for mesh: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			var row: Array = LIT.get(String(mesh.mesh.surface_get_material(i).resource_name),[])
			var m := mesh.get_surface_override_material(i) as StandardMaterial3D
			if row.is_empty() or not m: continue
			m.albedo_color = Color(Color(row[0]),m.albedo_color.a*(.15 if row[2]==0. else 1.))
			m.emission = Color(row[1])
			m.emission_energy_multiplier = row[2]
			if row[2]==0.:            # a pane, not a mirror: the sun would hide who sits behind it
				m.roughness = .5
				m.metallic_specular = .12


## Behind the glass, half size like everybody out here.
func _move_in() -> void:
	var cabin := Node3D.new()
	cabin.name = "Cabin"
	cabin.position = WINDOW
	cabin.basis = Basis(Vector3.RIGHT,atan2(-GAZE.y,GAZE.z))
	add_child(cabin)
	resident = Person.new()
	cabin.add_child(resident)
	resident.build(&"halfway")
	resident.position = Vector3(-.12,-.70,-.55)
	resident.scale = Vector3.ONE*.5
	for mesh: MeshInstance3D in resident.meshes(): mesh.visibility_range_end = 400
	_live(0.)


func _live(dt: float) -> void:
	var eye := Vector2.ZERO
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera:
		var to: Vector3 = resident.global_transform.affine_inverse()*camera.global_position-Vector3(0,1.4,0)
		if to.length()*.5>LIVELY and dt>0.: return
		if to.z>0.: eye = Vector2(to.x,to.y)/to.length()
	resident.look = resident.look.lerp(eye,minf(1.,dt*5.))
	resident.animate(dt)


## The model for the map or a far away sight, on its own.
static func distant() -> Node3D:
	return _distant(_space_paint())


static func _distant(skin: Material) -> Node3D:
	var node: Node3D = load("res://assets/models/sites/orbital_far.glb").instantiate()
	node.name = "Far"
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		mesh.visibility_range_begin = FAR
		mesh.visibility_range_begin_margin = 60
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in mesh.mesh.get_surface_count():
			var key := String(mesh.mesh.surface_get_material(i).resource_name)
			var row: Array = GLOWS.get(key,GLOWS.BeaconStrip)
			mesh.set_surface_override_material(i,skin if key=="Paint" else Props.lit(Props.paint(Color(row[0]),.5),Color(row[1]),row[3]*1.5))
	return node


## Nothing settles near a floor that is not there, and nothing runs down the walls.
static func _space_paint() -> ShaderMaterial:
	if not _paints.has("space"):
		var m: ShaderMaterial = paint(Color("#8f979b"),Color.WHITE,0.).duplicate()
		m.set_shader_parameter("dust_height",.01)
		m.set_shader_parameter("grime",.55)
		_paints["space"] = m
	return _paints["space"]


func _process(dt: float) -> void:
	super(dt)
	if resident: _live(dt)
	_clock = fmod(_clock+dt,BLINK)
	for i in _flash.size():
		var t := fmod(_clock+i*BLINK*.5,BLINK)
		_flash[i].emission_energy_multiplier = 6.*exp(-t*7.)+(5.*exp(-(t-.25)*9.) if t>.25 else 0.)+.12
