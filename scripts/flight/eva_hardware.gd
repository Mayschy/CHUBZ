extends RefCounted
## Local +Z points away from the hull. The root sits at the centre of the grab bar.
const Props = preload("res://scripts/props.gd")
const STEEL := Color("#405666")
const EDGE := Color("#f39230")
const GRIP := Color("#102533")
const MINT := Color("#42d3c4")
const ALLOY := Color("#b5c8cf")
const CORD := Color("#ffcd59")
const GUIDE := Vector3(0,-.214,.052)


## `sunk`: how far the shell of a tapered hull lies behind its radius; brackets bridge it.
static func mount(parent: Node3D, anchor: Vector3, outward: Vector3, sunk := 0.0) -> Node3D:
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
		if sunk>0:
			SetDressing.box(rail,Vector3(.06,.09,sunk),Vector3(x,-.02,-.27-sunk*.5),GRIP)
			SetDressing.box(rail,Vector3(.06,.09,sunk*.6),Vector3(side*.16,-.23,-.24-sunk*.3),GRIP)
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
	var cylinder := Props.tube(radius,radius,length,12)
	cylinder.rings = 0
	var paint := Props.paint(color,.44,.21)
	if color == MINT:
		Props.lit(paint,MINT)
	Props.mesh(parent,cylinder,pos,paint).rotation = (Vector3.RIGHT if front else Vector3.FORWARD)*PI*.5
