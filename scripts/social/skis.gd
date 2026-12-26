extends RefCounted
## A pair of skis: one mesh per foot, built here once. The boot's sole stands on the binding,
## the tip points where the Chubz looks (+Z of the suit).

const Kit := preload("res://scripts/social/kit.gd")
const LIFT := .05                     # m from the snow to the sole, model scale
const TAIL := -.62
const TIP := .98
const TOP := Color("ff7a2e")
const BASE := Color("1d2a33")

static var _mesh: ArrayMesh


## Half width, height of the base and thickness along the ski.
static func _shape(z: float) -> Vector3:
	var nose := smoothstep(.62,TIP,z)
	var back := smoothstep(-.50,TAIL,z)
	var wide := .070+.020*pow(absf(z-.12)/.7,2.0)
	wide *= sqrt(maxf(0.0,1.0-pow(nose,3.0)))*.96+.04
	wide *= 1.0-.35*pow(back,3.0)
	return Vector3(wide,.19*nose*nose+.02*back*back,lerpf(.032,.012,nose))


## One layer across the ski: `inset` 0 is the full width, `from`..`to` its part of the thickness.
static func _layer(st: SurfaceTool, a: float, b: float, share: float, low: float, high: float) -> void:
	const STEPS := 26
	var rows := []
	for i in STEPS+1:
		var z := lerpf(a,b,float(i)/STEPS)
		var s := _shape(z)
		rows.append([Vector3(-s.x*share,s.y+s.z*low,z),Vector3(s.x*share,s.y+s.z*low,z),Vector3(s.x*share,s.y+s.z*high,z),Vector3(-s.x*share,s.y+s.z*high,z)])
	for i in STEPS:
		for k in 4:
			var p: Vector3 = rows[i][k]
			var q: Vector3 = rows[i][(k+1)%4]
			var r: Vector3 = rows[i+1][(k+1)%4]
			var s: Vector3 = rows[i+1][k]
			st.set_normal((q-p).cross(s-p).normalized()*-1.0)
			for v in [p,q,r,p,r,s]: st.add_vertex(v)
	for e in [[rows[0],-1.0],[rows[STEPS],1.0]]:
		st.set_normal(Vector3(0,0,e[1]))
		var c: Array = e[0]
		for v in [c[0],c[1],c[2],c[0],c[2],c[3]]: st.add_vertex(v)


static func _paint(color: Color, metal := 0.0, rough := .35) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metal
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func one() -> Node3D:
	if not _mesh:
		_mesh = ArrayMesh.new()
		for row in [[TAIL,TIP,1.0,0.0,.42,_paint(Kit.STEEL,.8,.3)],[TAIL,TIP,.95,.42,1.0,_paint(TOP)],
				[-.5,-.24,.9,1.0,1.12,_paint(Kit.WHITE)],[.34,.40,.9,1.0,1.12,_paint(Kit.WHITE)],[.44,.72,.9,1.0,1.12,_paint(BASE)]]:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			_layer(st,row[0],row[1],row[2],row[3],row[4])
			st.commit(_mesh)
			_mesh.surface_set_material(_mesh.get_surface_count()-1,row[5])
	var out := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = _mesh
	out.add_child(body)
	# Binding: plate, toe piece, heel piece with its lever, the strap over the boot, bolts.
	Kit.bit(out,Vector3(.125,.018,.46),Vector3(0,.040,.02),BASE)
	Kit.bit(out,Vector3(.15,.055,.055),Vector3(0,.066,.215),Kit.STEEL)
	Kit.bit(out,Vector3(.09,.03,.05),Vector3(0,.098,.205),Kit.GOLD)
	Kit.bit(out,Vector3(.12,.085,.05),Vector3(0,.080,-.205),Kit.STEEL)
	Kit.bit(out,Vector3(.05,.02,.11),Vector3(0,.125,-.245),Kit.GOLD).rotation.x = .5
	for x in [-1,1]:
		Kit.bit(out,Vector3(.016,.10,.05),Vector3(x*.082,.085,.10),BASE)
		for z in [-.15,.0,.15]: Kit.bit(out,Vector3(.018,.008,.018),Vector3(x*.045,.052,z),Kit.STEEL,2)
	return out


## Both, side by side, as they lie on the bench.
static func pair() -> Node3D:
	var out := Node3D.new()
	for x in [-1,1]:
		var ski := one()
		ski.position = Vector3(x*.088,0,-.18)
		out.add_child(ski)
	return out


## Under the boots of a suit (chubz.gd). Returns what to free when they come off.
static func wear(suit: Node3D) -> Array:
	var out := []
	for foot in suit.feet:
		var ski := one()
		ski.position = Vector3(0,-.15-LIFT,0)
		foot.add_child(ski)
		out.append(ski)
	suit.skiing = true
	suit.position.y = LIFT
	return out


static func off(suit: Node3D, worn: Array) -> void:
	for ski in worn:
		if is_instance_valid(ski): ski.queue_free()
	suit.skiing = false
	suit.crouch = 0.0
	suit.transform = Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO)
