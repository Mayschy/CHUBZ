extends RefCounted
## Seats of a vehicle. The capsule is the pilot seat, every passenger pod one
## passenger seat. A seat is the layout row uid of its part; after staging it is
## found in whichever body currently holds that row.

const PILOT := "pilot"
const PASSENGER := "passenger"
const CHAIR := "chair"             # jump seat on a crew rail, crew_chairs.gd
const SEAT_PARTS := ["capsule","duo","passenger","lounge","horizon"]

## Jump seats of this flight: seat uid -> {section (uid of the rail part under it now), local (belt, in the body),
## out (away from the hull)}.
static var riding := {}


## The body that holds the seat part and the part's index in its stack, or {}.
## Broken bodies are included so the caller can see that its seat is gone.
static func locate(bodies: Array, uid: int) -> Dictionary:
	if riding.has(uid): uid = riding[uid].section
	for body in bodies:
		if not is_instance_valid(body) or body.stack==null:
			continue
		var stack: RocketStack = body.stack
		if stack.entries.is_empty():
			# A stack built without layout rows has one anonymous capsule.
			if uid<0 and stack.parts.has(RocketStack.CAPSULE):
				return {"body":body,"index":stack.parts.find(RocketStack.CAPSULE)}
			continue
		for i in stack.entries.size():
			if int(stack.entries[i].uid)==(uid & ~RocketStack.OPPOSITE):
				return {"body":body,"index":i}
	return {}


## Every seat on an intact body: [{uid, kind, position (global), body, index,
## local (in the body), radius (of the seat part)}], pilot first.
static func hatches(bodies: Array) -> Array:
	var found := {}
	var entries := []
	var anonymous := {}
	for body in bodies:
		if not is_instance_valid(body) or body.broken or body.stack==null:
			continue
		var stack: RocketStack = body.stack
		if stack.entries.is_empty():
			if anonymous.is_empty() and stack.parts.has(RocketStack.CAPSULE):
				anonymous = {"body":body,"index":stack.parts.find(RocketStack.CAPSULE)}
			continue
		for i in stack.entries.size():
			var row: Dictionary = stack.entries[i]
			if row.id=="crew_rail": found[int(row.uid)] = {"body":body,"index":i}
			if row.id in SEAT_PARTS:
				found[int(row.uid)] = {"body":body,"index":i}
				entries.append(row)
	var result := []
	if not anonymous.is_empty():
		result.append(_hatch(-1,PILOT,anonymous))
	for seat in RocketStack.seat_rows(entries):
		var part_uid: int = seat.uid & ~RocketStack.OPPOSITE
		if found.has(part_uid):
			result.append(_hatch(seat.uid,seat.kind,found[part_uid]))
	for uid in riding:
		var chair: Dictionary = riding[uid]
		if not found.has(chair.section): continue
		var hatch := _hatch(uid,CHAIR,found[chair.section])
		hatch.local = chair.local
		hatch.position = hatch.body.to_global(chair.local)
		hatch.radius = .55
		hatch.out = chair.out
		result.append(hatch)
	return result


static func _hatch(uid: int, kind: String, where: Dictionary) -> Dictionary:
	var body: RocketBody = where.body
	var local: Vector3 = body.stack.positions[where.index]
	return {"uid":uid,"kind":kind,"position":body.to_global(local),"body":body,
		"index":where.index,"local":local,"radius":body.stack.parts[where.index].radius}
