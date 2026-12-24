extends RefCounted
## Whether a seat's own hatch is free. One test for the flight (eva.gd) and for the hall,
## which warns about it while the rocket is still on the crane.
const REST := Vector3(0,-.43,.44)      # feet of a Chubz holding the bar, in the rail's frame
const BELT := Vector3(0,.39,0)
const DOOR := Vector3(0,-.43,.33)      # flat things on the hatch itself; a ladder is flatter still
const BAR := .16                       # the bar stands this far off the part's radius


static func outward(row: Dictionary, uid: int) -> Vector3:
	var turn := RocketPart.orientation(row)
	# A cabin on its side may have its door in the roof: the crew leaves by the wall instead.
	var way := turn.z if absf(turn.z.y)<.5 else turn.x
	return -way if uid & RocketStack.OPPOSITE else way


## Index of the part in front of the hatch of seat `uid` in row `index`, -1 when it is clear.
## Conservative rail-local bounds leave room for the helmet and boots at REST.
static func blocker(rows: Array, parts: Array, positions: Array, index: int, uid: int) -> int:
	var z := outward(rows[index],uid) if index<rows.size() else Vector3.BACK
	var basis := Basis(Vector3.UP.cross(z),Vector3.UP,z).transposed()
	var anchor: Vector3 = positions[index]+z*(parts[index].radius+BAR)
	for i in parts.size():
		if i==index: continue
		var part: RocketPart = parts[i]
		var center: Vector3 = basis*(positions[i]-anchor)-BELT
		var half := Vector3(part.radius,part.height*.5,part.radius)
		if RocketPart.lying(rows[i]):
			var axis := (basis*RocketPart.orientation(rows[i]).y).abs()
			for k in 3: half[k] = axis[k]*part.height*.5+sqrt(maxf(0.,1.-axis[k]*axis[k]))*part.radius
		half += Vector3(.25,.52,.25)
		if center.z+half.z<=.32: continue
		var box := AABB(center-half,2.*half)
		if box.has_point(REST) or box.has_point(DOOR): return i
	return -1


## One line for every seat part of a layout that keeps its crew inside.
static func warnings(rows: Array) -> PackedStringArray:
	var lines := PackedStringArray()
	var parts := rows.map(func(row): return Workshop.part(row))
	var positions := rows.map(func(row): return row.pos)
	for i in rows.size():
		var seats := RocketStack.seat_rows([rows[i]])
		var shut := []
		for seat in seats:
			var by := blocker(rows,parts,positions,i,seat.uid)
			if by>=0: shut.append(noun(parts[by].title))
		if shut.is_empty(): continue
		var name: String = parts[i].title.get_slice(" ",0)
		var by: String = " and ".join(shut) if shut.size()>1 and shut[0]!=shut[1] else shut[0]
		lines.append("Hatch blocked by %s: %s the %s" % [by,"nobody gets out of" if shut.size()==seats.size() else "one stays inside",name])
	return lines


## "S-6 Solar Array" -> "a solar array"
static func noun(title: String) -> String:
	var words := title.substr(title.find(" ")+1).to_lower()
	return ("an " if words.left(1) in ["a","e","i","o","u"] else "a ")+words
