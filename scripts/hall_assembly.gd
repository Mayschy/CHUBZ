extends Node
## Maps Workshop.layout to bodies and resolves snapping, attachment and removal.

signal notice_requested(text: String, tint: Color)
signal selection_requested(index: int)

const RADIAL := RocketPart.RADIAL
const THICKNESS := {"sunbook":1.24,"solar":.45,"drogue":.4,"side_chute":.56,"ladder":.38,"crew_rail":.2,"leg":.40,"big_leg":1.12,"rcs":.56,"lamp":.216,"fin":.184,"wing":.184,"brace":.246,"ejector":.246}
const RAIL_CATCH := 1.1           # rocket metres along the hull
const RAIL_PULL := .45
var hall: HallSession

var joint: PinJoint3D
var hold_time: float = 0.0
var hold_ready: bool = false
var last_capsule: int = -1


# ---------------------------------------------------------------- rocket data

func capsule() -> Dictionary:
	for row in Workshop.layout:
		if row.id in RocketStack.COCKPITS:
			return row
	return {}


## Layout entries that cannot hang (no capsule, or not joined to it) become loose parts.
func sanitize() -> Array:
	var loose := []
	var cap := capsule()
	var keep := []
	if not cap.is_empty():
		for group in Workshop.groups(Workshop.layout):
			if group.any(func(row): return row.uid == cap.uid):
				keep = group
				break
	for row in Workshop.layout.duplicate():
		if not row in keep:
			loose.append(String(row.id))
			Workshop.layout.erase(row)
	if Workshop.layout.is_empty():
		Workshop.stages = 1
	return loose

func local_of(row: Dictionary) -> Vector3:
	return (row.pos - capsule().pos) * hall.K


func tree() -> Dictionary:
	## uid -> {"parent": uid}; the capsule is the root (-1).
	var links := {}
	for port in Workshop.ports(Workshop.layout):
		if port.has("peer"):
			links[port.uid] = links.get(port.uid,[]) + [port.peer.uid]
			links[port.peer.uid] = links.get(port.peer.uid,[]) + [port.uid]
	var result := {}
	var cap := capsule()
	if cap.is_empty():
		return result
	result[cap.uid] = {"parent":-1}
	var queue := [cap.uid]
	while not queue.is_empty():
		var uid: int = queue.pop_front()
		for other in links.get(uid,[]):
			if not result.has(other):
				result[other] = {"parent":uid}
				queue.append(other)
	return result


func is_leaf(uid: int) -> bool:
	if Workshop.layout.size() == 1:
		return true
	var t := tree()
	if t.get(uid,{}).get("parent",0) == -1:
		return false
	for entry in t.values():
		if entry.parent == uid:
			return false
	return true


func index_of(uid: int) -> int:
	for i in Workshop.layout.size():
		if Workshop.layout[i].uid == uid:
			return i
	return -1


## Rebuild the hanging rocket from Workshop.layout. `reset` puts it straight under the hook.
func rebuild(reset := false) -> void:
	hall.rig.legs.clear()
	var loose := sanitize()
	for child in hall.rocket.get_children():
		hall.rocket.remove_child(child)
		child.queue_free()
	if joint:
		joint.free()
		joint = null
	var cap := capsule()
	hall.hanging = not cap.is_empty()
	hall.rocket.visible = hall.hanging
	if not hall.hanging:
		hall.rocket.freeze = true
		hall.rocket.collision_layer = 0
		hall.rocket.global_position = Vector3(0,-20,0)
		after_rebuild(loose)
		return
	for entry in Workshop.layout:
		var part := Workshop.part(entry)
		var local := local_of(entry)
		var holder := Node3D.new()
		holder.position = local
		holder.basis = RocketPart.orientation(entry)
		holder.set_meta("uid",entry.uid)
		var model := part.model.instantiate() as Node3D
		model.scale = Vector3.ONE * hall.K
		holder.add_child(model)
		hall.rig.dress(model,entry,Workshop.layout)
		if part.is_leg(): hall.rig.install(hall.rocket,model,holder.transform,hall.K,entry)
		SetDressing.lights(model,part.id)
		hall.rocket.add_child(holder)
		var collider := CollisionShape3D.new()
		collider.shape = shape_for(entry.id)
		collider.position = local
		collider.basis = holder.basis
		collider.set_meta("uid",entry.uid)
		hall.rocket.add_child(collider)
	var mass := weigh()
	var load_factor := sqrt(mass/1500.)
	hall.rocket.angular_damp = minf(6.,1.35+1.25*load_factor)
	hall.rocket.linear_damp = minf(2.,.36+.44*load_factor)
	hall.rocket.collision_layer = hall.ATTACHED_LAYER
	if reset or hall.rocket.freeze or cap.uid != last_capsule:
		var need := hall.crane.needed_hook()
		if need > hall.hook_y:
			hall.hook_y = minf(need,hall.HOOK_MAX)
			hall.hook_goal = hall.hook_y
			hall.hook.position.y = hall.hook_y
		hall.rocket.global_transform = Transform3D(Basis(),hall.hook.global_position - Vector3(0,hall.SLING,0))
		if cap.uid != last_capsule:
			hall.selected = -1
		hall.rocket.linear_velocity = Vector3.ZERO
		hall.rocket.angular_velocity = Vector3.ZERO
	last_capsule = cap.uid
	hall.rocket.freeze = false
	joint = PinJoint3D.new()
	hall.add_child(joint)
	joint.global_position = hall.hook.global_position
	joint.node_a = joint.get_path_to(hall.hook)
	joint.node_b = joint.get_path_to(hall.rocket)
	after_rebuild(loose)


## Mass and balance of the hanging rocket, crates included.
func weigh() -> float:
	var mass := 0.0
	var moment := Vector3.ZERO
	var chairs := RocketStack.chair_loads(Workshop.layout)
	for entry in Workshop.layout:
		var wet: float = Cargo.wet_mass(Workshop.part(entry),entry)+chairs.get(int(entry.uid),0.)
		mass += wet
		moment += local_of(entry) * wet
	if mass > 0.0:
		hall.rocket.mass = mass
		hall.rocket.center_of_mass = moment / mass
	return mass


func after_rebuild(loose: Array) -> void:
	for id in loose:
		var body := spawn_part(id,Vector3(randf_range(-6,6),0,randf_range(5,9)))
		body.position.y += 1.0
	if hall.info:
		hall.staging.draw_stages()
	selection_requested.emit(hall.selected if hall.selected < Workshop.layout.size() else -1)
	hall.snap_hit = {}
	hall.crane.update_cables()


func shape_for(id: StringName) -> Shape3D:
	var part: RocketPart = Workshop.CATALOG[id]
	if id in RADIAL:
		var box := BoxShape3D.new()
		box.size = Vector3(part.radius * 2,part.height,THICKNESS[id]) * hall.K
		return box
	var cyl := CylinderShape3D.new()
	cyl.radius = part.radius * hall.K
	cyl.height = part.height * hall.K
	return cyl

func uid_from(hit: Dictionary) -> int:
	if hit.is_empty() or hit.collider != hall.rocket:
		return -1
	var owner := hall.rocket.shape_find_owner(hit.shape)
	var node := hall.rocket.shape_owner_get_owner(owner)
	return node.get_meta("uid",-1) if node else -1


# ---------------------------------------------------------------- free parts

func spawn_all() -> void:
	for row in hall.STOCK:
		if not Career.is_open(row[0]): continue
		var body := spawn_part(row[0],row[1])
		if row[0]=="lamp": body.rotation.y = PI          # glass to the visitor, screws to the wall


func spawn_part(id: String,base: Vector3) -> RigidBody3D:
	var part: RocketPart = Workshop.CATALOG[id]
	var body := RigidBody3D.new()
	body.collision_layer = hall.FREE_LAYER
	body.collision_mask = hall.FLOOR_LAYER | hall.ATTACHED_LAYER | hall.FREE_LAYER | hall.RAIL_LAYER | hall.GANTRY_LAYER | 8
	body.axis_lock_angular_x = true
	body.axis_lock_angular_z = true
	body.mass = maxf(1.,part.dry_mass+part.propellant)
	body.linear_damp = 1.2
	body.angular_damp = 6.0
	body.continuous_cd = true
	body.set_meta("id",id)
	body.set_meta("home",base)
	body.set_meta("flipped",false)
	body.set_meta("tilt",0)
	body.set_meta("roll",0)
	body.set_meta("turn",0.0)
	var model := part.model.instantiate()
	model.scale = Vector3.ONE * hall.K
	body.add_child(model)
	var collider := CollisionShape3D.new()
	collider.shape = shape_for(id)
	body.add_child(collider)
	hall.free_parts.add_child(body)
	body.position = base + Vector3(0,part.height * hall.K / 2 + .05,0)
	return body


func free_count() -> int:
	return hall.free_parts.get_child_count()

func best_snap(body: Node3D) -> Dictionary:
	var id: String = body.get_meta("id")
	var part: RocketPart = Workshop.CATALOG[id]
	var flipped: bool = body.get_meta("flipped",false)
	var tilt: int = body.get_meta("tilt",0)
	var roll: int = body.get_meta("roll",0)
	var rotation_step: float = body.get_meta("turn",0.)
	hall.snap_blocked = ""
	if not hall.hanging:
		if id in RocketStack.COCKPITS and body.global_position.distance_to(hall.crane.hook_slot()) < hall.SNAP * 1.5:
			return {"hook":true,"pos":Vector3.ZERO,"turn":rotation_step,"flipped":flipped}
		if not id in RocketStack.COCKPITS and body.global_position.distance_to(hall.crane.hook_slot()) < hall.SNAP * 1.5:
			hall.snap_blocked = "Hang a capsule on the hook first"
		return {}
	var cap := capsule()
	var here = hall.rocket.to_local(body.global_position) / hall.K + cap.pos
	var best := {}
	var best_distance := hall.SNAP / hall.K
	var by_kind := free_ports_by_kind()
	var turns := [rotation_step]
	if id in RADIAL or tilt:
		turns = []
		by_kind = {"mount": by_kind.get("mount", [])}
		for k in RocketPart.RAIL_COUNT:
			turns.append(k * 4.0 / RocketPart.RAIL_COUNT)
	for turn in turns:
		var entry := {"id":id,"pos":Vector3.ZERO,"turn":turn,"flipped":flipped,"tilt":tilt,"roll":roll,"uid":-99,"limit":100,"stage":0,"stop":-1}
		for port in part.sockets(entry):
			# The outward clamp must stay available for the booster.
			if port.kind=="clamp": continue
			for f in _candidates(by_kind, port):
				if not RocketPart.compatible(f,port):
					continue
				var pos := RocketPart.align(f,port,here)
				var pull := 0.0
				if id=="crew_rail":
					var line := _in_line(pos,f,port)
					pos = line.pos
					pull = line.pull
				var distance := pos.distance_to(here)-pull
				if distance >= best_distance:
					continue
				var test := entry.duplicate()
				test.pos = pos
				if overlaps(test):
					continue
				var world := hall.rocket.to_global((pos - cap.pos) * hall.K)
				if world.y - part.half(entry) * hall.K < .05:
					hall.snap_blocked = "No room under the rocket: raise the crane (panel, E)"
					continue
				best_distance = distance
				best = {"pos":pos,"turn":turn,"flipped":flipped,"tilt":tilt,"roll":roll}
				if f.kind=="mount":
					best.offset = pos.y-f.pos.y
	if not best.is_empty():
		hall.snap_blocked = ""
	return best


## Workshop.ports() pairs every socket with every other (O(n^2)); best_snap runs
## each physics tick while carrying, so cache it until the design changes.
var _ports: Array = []
var _ports_key: int = 0


func fixed_ports() -> Array:
	var key := Workshop.layout.hash()
	if key != _ports_key or _ports.is_empty():
		_ports = Workshop.ports(Workshop.layout)
		_ports_key = key
	return _ports


## Free fixed sockets of the design, grouped by kind (cached with fixed_ports).
var _free_by_kind: Dictionary = {}
var _free_key: int = 0


func free_ports_by_kind() -> Dictionary:
	var ports := fixed_ports()
	if _free_key != _ports_key or _free_by_kind.is_empty():
		_free_by_kind = {}
		for f in ports:
			if f.occupied:
				continue
			if not _free_by_kind.has(f.kind):
				_free_by_kind[f.kind] = []
			_free_by_kind[f.kind].append(f)
		_free_key = _ports_key
	return _free_by_kind


func _candidates(by_kind: Dictionary, port: Dictionary) -> Array:
	var list := []
	for kind in port.accepts:
		list.append_array(by_kind.get(kind, []))
	return list


func overlaps(test: Dictionary) -> bool:
	for row in Workshop.layout:
		if Workshop.overlap(test,row):
			return true
	return false


## A rail section near the end of another one in the same column closes up to it, and
## `pull` makes that column win over its neighbours 15 degrees to the side.
func _in_line(pos: Vector3, fixed: Dictionary, port: Dictionary) -> Dictionary:
	# Never below the engine bell: the rocket would stand on its rail.
	var low := INF
	for row in Workshop.layout:
		if not row.id in RADIAL: low = minf(low,row.pos.y-Workshop.part(row).height*.5)
	var bottom: float = low+Workshop.CATALOG.crew_rail.height*.5
	pos.y = maxf(pos.y,bottom)
	var best := pos
	var near := RAIL_CATCH
	for row in Workshop.layout:
		if row.id!="crew_rail" or Vector2(row.pos.x-pos.x,row.pos.z-pos.z).length()>RocketPart.RAIL_PLAY: continue
		for side in [-1,1]:
			var spot := Vector3(row.pos.x,row.pos.y+side*Workshop.CATALOG.crew_rail.height,row.pos.z)
			if spot.y>bottom-.001 and absf(spot.y-pos.y)<near and RocketPart.rail_rests(fixed,spot+port.pos):
				near = absf(spot.y-pos.y)
				best = spot
	return {"pos":best,"pull":RAIL_PULL if near<RAIL_CATCH else 0.0}


func attach(body: RigidBody3D,hit: Dictionary) -> void:
	var id: String = body.get_meta("id")
	var row := Workshop.item(id,hit.pos,hit.turn)
	if hit.get("flipped",false): row.flipped = true
	if hit.get("tilt",0):
		row.tilt = hit.tilt
		if hit.roll: row.roll = hit.roll
	if Workshop.stages < 256 and Workshop.part(row).action()=="Split":
		row.stage = Workshop.stages
		Workshop.stages += 1
	var first := not hall.hanging
	Workshop.layout.append(row)
	hall.free_parts.remove_child(body)
	body.queue_free()
	hall.selected = Workshop.layout.size() - 1
	rebuild(first)
	notice_requested.emit("%s %s" % [Workshop.part(row).title,"hooked to the crane" if first else "attached"],SetDressing.READY)


func detach(uid: int) -> bool:
	if hall.net and hall.net.forward_detach(uid):
		return true
	var index := index_of(uid)
	if index < 0:
		return false
	if not is_leaf(uid):
		notice_requested.emit("Remove the parts attached to it first",SetDressing.BLOCKED)
		return false
	var row: Dictionary = Workshop.layout[index]
	var world := hall.rocket.global_transform * Transform3D(Basis(Vector3.UP,row.turn * PI / 2),local_of(row))
	var part := Workshop.part(row)
	Workshop.layout.remove_at(index)
	hall.selected = -1
	rebuild()
	if hall.cargo: hall.cargo.spill(row,world.origin)   # v21: its crates drop out (no hangar stock)
	var body := spawn_part(String(row.id),Vector3(world.origin.x,0,world.origin.z))
	body.global_position = world.origin + Vector3(0,.3,0)
	body.rotation.y = world.basis.get_euler().y
	body.set_meta("turn",row.turn)
	if RocketPart.lying(row): body.set_meta("turn",0.)     # that was the side of the hull
	body.set_meta("flipped",row.get("flipped",false))
	body.set_meta("tilt",row.get("tilt",0))
	body.set_meta("roll",row.get("roll",0))
	hall.grip.settle(body)
	body.linear_velocity = Vector3(0,1.0,0)
	notice_requested.emit("%s detached" % part.title,SetDressing.WARNING)
	return true


func show_ghost(id: String,hit: Dictionary) -> void:
	if hall.ghost.get_meta("preview_id","") != id:
		hall.ghost.set_meta("preview_id",id)
		for child in hall.ghost.get_children():
			hall.ghost.remove_child(child)
			child.queue_free()
		var model := Workshop.CATALOG[id].model.instantiate() as Node3D
		model.scale = Vector3.ONE * hall.K
		hall.ghost.add_child(model)
		for mesh in model.find_children("*","MeshInstance3D",true,false):
			mesh.material_overlay = hall.ghost_good
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if hit.has("hook"):
		hall.ghost.global_transform = Transform3D(RocketPart.orientation(hit),hall.crane.hook_slot())
	else:
		var local := Transform3D(RocketPart.orientation(hit),(hit.pos - capsule().pos) * hall.K)
		hall.ghost.global_transform = hall.rocket.global_transform * local
	hall.ghost.visible = true


func rescue_lost_parts() -> void:
	for body in hall.free_parts.get_children():
		var spec: RocketPart = Workshop.CATALOG[body.get_meta("id")]
		var floor_y: float = (spec.radius if hall.grip.tilt_of(body)%2 else spec.height*.5)*hall.K
		if body.global_position.y<floor_y-.035:
			body.global_position.y = floor_y+.005
			body.linear_velocity.y = maxf(0,body.linear_velocity.y)
		if absf(body.global_position.x) > 40 or absf(body.global_position.z) > 40:
			body.global_position = body.get_meta("home") + Vector3(0,3,0)
			body.linear_velocity = Vector3.ZERO

func start_hold() -> void:
	var hit: Dictionary = hall.player.ray(hall.ATTACHED_LAYER,hall.REACH + 4.0)
	var uid := uid_from(hit)
	if uid < 0:
		return
	hall.hold_uid = uid
	hold_time = 0.0
	hold_ready = is_leaf(hall.hold_uid)
	selection_requested.emit(index_of(hall.hold_uid))
	if not hold_ready:
		notice_requested.emit("Remove the parts attached to it first",SetDressing.BLOCKED)
		hall.ring.color = SetDressing.BLOCKED
	else:
		hall.ring.color = SetDressing.HOLD_RING


func stop_hold() -> void:
	hall.hold_uid = -1
	hold_time = 0.0
	hall.ring.progress = 0.0
	hall.ring.queue_redraw()


func hold_step(delta: float) -> void:
	if hall.hold_uid < 0:
		return
	if uid_from(hall.player.ray(hall.ATTACHED_LAYER,hall.REACH + 4.0)) != hall.hold_uid:
		stop_hold()
		return
	if not hold_ready:
		hall.ring.progress = 1.0
		hall.ring.queue_redraw()
		return
	hold_time += delta
	hall.ring.progress = clampf(hold_time / hall.DETACH_TIME,0.0,1.0)
	hall.ring.queue_redraw()
	if hold_time >= hall.DETACH_TIME:
		var uid := hall.hold_uid
		stop_hold()
		detach(uid)


func toggle_legs() -> void:
	if hall.rig.legs.is_empty():
		notice_requested.emit("Attach landing legs to a side rail first",Color.WHITE)
		return
	var down := not bool(hall.rig.legs[0].row.get("deployed",false))
	for leg in hall.rig.legs: leg.row.deployed = down
	notice_requested.emit("Landing legs extending" if down else "Landing legs folding",Color.WHITE)
