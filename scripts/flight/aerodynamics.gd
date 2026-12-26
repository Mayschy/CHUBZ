extends RefCounted
## A small set of pressure centres, rebuilt only when a stage changes.
## Areas include drag coefficients. All vectors are in vehicle space.

var frontal := 0.0
var rear := 0.0
var broadside := 0.0
var front_moment := Vector3.ZERO
var rear_moment := Vector3.ZERO
var side_moment := Vector3.ZERO
var shield_area := 0.0
var fins: Array[Vector3] = []
var fin_areas: Array[float] = []
var torque := Vector3.ZERO


func _init(stack: RocketStack) -> void:
	# Stacked parts shield each other along the axis. Parallel stacks do not.
	var columns := {}
	for i in stack.parts.size():
		var part := stack.parts[i]
		var pos := stack.positions[i]
		var area := part.height*part.radius*2.0
		if not stack.entries.is_empty() and RocketPart.lying(stack.entries[i]):
			# On its side it is a wall in the wind from below and from above.
			_add_face(pos,area*.9,area*.9)
			area = (area+PI*part.radius*part.radius)*.5
			broadside += area
			side_moment += pos*area
			continue
		match part.id:
			&"crew_rail": continue      # a friend costs the pilot nothing
			&"fin", &"wing":
				fins.append(pos)
				fin_areas.append(.34 if part.id=="wing" else .13)
				_add_face(pos,fin_areas.back()*.2,fin_areas.back()*.2)
				continue
			&"lamp","solar","sunbook","drogue","side_chute", &"ladder", &"leg", &"big_leg", &"rcs", &"brace", &"ejector":
				area *= .55
				_add_face(pos,area*.25,area*.25)
			_:
				var key := Vector2i(roundi(pos.x*1000),roundi(pos.z*1000))
				var column: Dictionary = columns.get(key,{"top":i,"area":0.0})
				if pos.y>stack.positions[column.top].y: column.top = i
				column.area = maxf(column.area,1.65 if part.radius>1.0 else .75)
				columns[key] = column
				if part.ablative(): shield_area = maxf(shield_area,PI*part.radius*part.radius)
				if part.id in ["fairing","capsule","duo","big_booster","engine","heavy","quad"]: area *= .7
		broadside += area
		side_moment += pos*area
	for column in columns.values():
		var top: int = column.top
		var nose := stack.parts[top].id
		var forward: float = column.area
		if nose in ["fairing","big_booster"]: forward *= .45
		elif nose in ["tank","wide","booster","passenger","cargo","ring","wide_ring","titan","titan_ring","lounge","horizon","hold","garage","shoulder","dock"]: forward *= 1.1 if nose=="dock" else 1.25
		_add_face(stack.positions[top],forward,column.area)
	if broadside>0: side_moment /= broadside


func _add_face(pos: Vector3, forward: float, backward: float) -> void:
	frontal += forward
	rear += backward
	front_moment += pos*forward
	rear_moment += pos*backward


func solve(velocity: Vector3, spin: Vector3, com: Vector3, density: float, mass: float) -> Vector3:
	torque = Vector3.ZERO
	var q := .5*density*velocity.length_squared()
	if q<.0001: return Vector3.ZERO
	var flow := velocity.normalized()
	var facing := smoothstep(-.2,.2,flow.y)
	var axial := lerpf(rear,frontal,facing)
	var shield := maxf(0,shield_area-axial)*smoothstep(.35,.95,-flow.y)
	var side := flow.slide(Vector3.UP)
	var crossflow := side.length_squared()
	var area := lerpf(axial+shield,maxf(broadside,axial),crossflow)
	var force := -flow*q*area
	# Axial drag on an offset booster yaws the craft. Side pressure acts
	# through the projected hull centroid and follows the changing fuel mass.
	var moment := rear_moment.lerp(front_moment,facing)-com*axial
	torque = moment.cross(Vector3.DOWN)*flow.y*q*(1.0-crossflow)
	var arm := side_moment-com
	torque += arm.cross(-side)*q*broadside*(.018+.12*crossflow)
	for i in fins.size():
		arm = fins[i]-com
		var normal := -side*q*fin_areas[i]
		force += normal
		torque += arm.cross(normal)
	# Bound angular response at high dynamic pressure for manual control.
	torque -= spin*minf(q*.012,mass*.6)
	torque = torque.limit_length(mass*3.5)
	return force
