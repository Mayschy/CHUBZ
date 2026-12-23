extends RefCounted
## Seats of a vehicle. The capsule is the pilot seat, every passenger pod one
## passenger seat. A seat is the layout row uid of its part; after staging it is
## found in whichever body currently holds that row.

const PILOT := "pilot"
const PASSENGER := "passenger"
const SEAT_PARTS := ["capsule","passenger","lounge","horizon"]


## The body that holds the seat part and the part's index in its stack, or {}.
## Broken bodies are included so the caller can see that its seat is gone.
static func locate(bodies: Array, uid: int) -> Dictionary:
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
	return result


static func _hatch(uid: int, kind: String, where: Dictionary) -> Dictionary:
	var body: RocketBody = where.body
	var local: Vector3 = body.stack.positions[where.index]
	return {"uid":uid,"kind":kind,"position":body.to_global(local),"body":body,
		"index":where.index,"local":local,"radius":body.stack.parts[where.index].radius}
