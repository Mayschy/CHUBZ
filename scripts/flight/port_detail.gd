extends Node3D
## Visual detail on the range model. All coordinates use the original pad datum.
const STEEL := Color("#304252")
const PAINT := Color("#fff1cc")
const SAFETY := Color("#ffad32")
const CONCRETE := Color("#8c9291")
const BLUE := Color("#17637a")
var batches := {}


func _box(at: Vector3, size: Vector3, color: Color, yaw := 0.0, lit := false) -> void:
	var key := [color,lit]
	if not batches.has(key):
		batches[key] = []
	batches[key].append(Transform3D(Basis(Vector3.UP,yaw).scaled_local(size),at))


func _ready() -> void:
	for i in 32:
		var angle := TAU*i/32
		var radial := Vector3.BACK.rotated(Vector3.UP,angle)
		# Concrete joints, perimeter paint and recessed guidance lamps.
		_box(radial*10.51+Vector3.UP*.009,Vector3(.034,.004,4.91),STEEL,angle)
		_box(radial*12.69+Vector3.UP*.014,Vector3(2.42,.005,.14),PAINT,angle)
		_box(radial*12.4+Vector3.UP*.014,Vector3(2.36,.005,.23),SAFETY if i%2==0 else STEEL,angle)
		if i%2==1:
			_box(radial*11.7+Vector3.UP*.022,Vector3(.82,.035,.28),STEEL,angle)
			_box(radial*11.7+Vector3.UP*.046,Vector3(.62,.016,.13),Color("#72edff"),angle,true)
		if i%8 in [1,2,6,7]:
			_box(radial*9.56+Vector3.UP*.016,Vector3(1.63,.011,.64),STEEL,angle)
			for j in 7:
				var p := Vector3((j-3)*.214,.025,9.56).rotated(Vector3.UP,angle)
				_box(p,Vector3(.082,.01,.57),CONCRETE,angle+.23)
	for side in [-1,1]:
		for z in [-10,10]:
			_box(Vector3(side*11,.38,z),Vector3(.87,.76,.87),STEEL)
			_box(Vector3(side*11,.67,z),Vector3(.9,.16,.9),SAFETY)
		for z in [-26,-64]:
			_box(Vector3(side*3.65,.011,z),Vector3(.13,.01,24 if z==-26 else 36),PAINT)
		for z in range(-80,-14,8):
			_box(Vector3(side*4.42,.16,z),Vector3(.3,.32,.52),STEEL)
			_box(Vector3(side*4.42,.36,z),Vector3(.27,.1,.43),SAFETY,0,true)
		_box(Vector3(side*44,-.055,-35.7),Vector3(58,.116,5.55),CONCRETE)
		_box(Vector3(side*44,.012,-37.9),Vector3(58,.008,.14),SAFETY)
		for i in 4:
			var x := float(side*(25+14*i))
			_box(Vector3(x,6.54,-26),Vector3(4.2,.6,3),CONCRETE)
			for k in 6:
				_box(Vector3(x-1.6+k*.64,6.86,-26),Vector3(.41,.1,2.52),STEEL)
			for dx in [-5.7,5.7]:
				_box(Vector3(x+dx,3,-18.9),Vector3(.32,6,.37),STEEL)
				_box(Vector3(x+dx,1,-18.68),Vector3(.33,.4,.12),SAFETY)
			_box(Vector3(x-2,3.68,-18.52),Vector3(5.5,.18,1.2),BLUE)
			_box(Vector3(x-2,3.55,-18.12),Vector3(4.6,.09,.13),PAINT,0,true)
			for k in 6:
				_box(Vector3(x-2,.35+k*.53,-18.89),Vector3(4.85,.055,.06),CONCRETE)
			var sign := Label3D.new()
			sign.text = ("A" if side<0 else "B")+"-%02d"%(i+1)
			sign.position = Vector3(x+1.9,5.56,-18.78)
			sign.font = SetDressing.font("bold")
			sign.font_size = 84
			sign.pixel_size = .012
			sign.modulate = STEEL
			sign.outline_size = 0
			add_child(sign)
		for i in 3:
			var x := float(side*(29+i*7))
			_box(Vector3(x,2,-53.8),Vector3(.33,4,.34),BLUE)
			_box(Vector3(x,4,-53.8),Vector3(.48,.35,.47),SAFETY)
		_box(Vector3(side*36,.55,-53.7),Vector3(15,.33,.33),STEEL)
	for key in batches:
		var material := StandardMaterial3D.new()
		material.albedo_color = key[0]
		material.roughness = .86
		if key[1]:
			material.emission_enabled = true
			material.emission = key[0]
			material.emission_energy_multiplier = 2.3
		var mesh := BoxMesh.new()
		mesh.material = material
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = batches[key].size()
		for i in batch.instance_count:
			batch.set_instance_transform(i,batches[key][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.visibility_range_end = 2000
		add_child(node)
	batches.clear()
