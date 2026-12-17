extends Node3D
## Collision for the relief. Each patch is a HeightMapShape3D sampled from
## `Terrain` in the tangent frame of its centre and shared by every body near
## it (rocket, spent stages, debris, Pip). A patch is rebuilt on a worker thread
## while its predecessor still covers the body, so walking and low flight do not
## hitch. Patches are placed from double-precision planet coordinates each tick.

const SIDE := 64              # samples per side (power of two for Jolt height fields)
const SPACING := 4.0
const REACH := 260.0          # AGL below which a body must have ground
const PREPARE := 480.0        # AGL below which ground is prepared in the background
const KEEP := 74.0            # start a replacement beyond this offset from the centre
const COVER := 112.0          # beyond this the old patch no longer covers the body
const R := Terrain.RADIUS

var world
var shaper := Terrain.new()   # worker-thread instance
var patches := []             # {body, center(PackedFloat64Array), basis, idle}
var task := -1
var job := {}
var shelf := StaticBody3D.new()
var shelf_on := false
var built := 0
var placed_origin := Vector3i(1<<30,0,0)


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	# Pip wades instead of walking along lake beds. Only the player collides with it.
	shelf.collision_layer = 32
	shelf.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(36,1,36)
	shape.position.y = -.5
	shelf.add_child(shape)
	add_child(shelf)
	shelf.process_mode = Node.PROCESS_MODE_DISABLED


func _exit_tree() -> void:
	if task>=0:
		WorkerThreadPool.wait_for_task_completion(task)
		task = -1


func planet(p: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([float(world.origin.x)+p.x,float(world.origin.y)+R+p.y,float(world.origin.z)+p.z])


func local(c: PackedFloat64Array) -> Vector3:
	return Vector3(c[0]-float(world.origin.x),c[1]-float(world.origin.y)-R,c[2]-float(world.origin.z))


## Surface height above the datum below a scene point.
func elevation_at(p: Vector3) -> float:
	var q := planet(p)
	return Terrain.main().elevation(q[0],q[1],q[2])


## Height above the ground (not the datum) of a scene point.
func agl(p: Vector3) -> float:
	return world.altitude(p)-elevation_at(p)


## Height above whichever is higher, the ground or the lake surface.
func clearance(p: Vector3) -> float:
	return world.altitude(p)-maxf(elevation_at(p),Terrain.SEA)


## Call every physics tick with all bodies that may touch the ground.
func track(bodies: Array, player: Node3D = null) -> void:
	position = Vector3.ZERO
	if task>=0 and WorkerThreadPool.is_task_completed(task):
		WorkerThreadPool.wait_for_task_completion(task)
		task = -1
		_install(job)
	var used := {}
	var all := bodies.duplicate()
	if player: all.append(player)
	for body in all:
		if not is_instance_valid(body) or not body.is_inside_tree():
			continue
		var at: Vector3 = body.global_position
		var height := agl(at)
		if height>PREPARE:
			continue
		var best := -1
		var best_offset := INF
		for i in patches.size():
			var offset := _offset(patches[i],at)
			if offset<best_offset:
				best_offset = offset
				best = i
		if best<0 or best_offset>COVER:
			# Prefer the worker; build here only if the body is about to need it.
			if task<0:
				_make(at,true)
			elif height<REACH:
				WorkerThreadPool.wait_for_task_completion(task)
				task = -1
				_install(job)
				if _offset(patches[-1],at)>COVER:
					_make(at,false)
			if height<REACH:
				best = _nearest(at)
		elif best_offset>KEEP and task<0:
			_make(at,true)
		if best>=0:
			used[best] = true
	var moved: bool = world.origin!=placed_origin
	placed_origin = world.origin
	for i in range(patches.size()-1,-1,-1):
		var patch: Dictionary = patches[i]
		patch.idle = 0 if used.has(i) else patch.idle+1
		if patch.idle>90:
			patch.body.queue_free()
			patches.remove_at(i)
		elif moved:
			patch.body.position = local(patch.center)
	_wade(player)


func _nearest(at: Vector3) -> int:
	var best := -1
	var best_offset := INF
	for i in patches.size():
		var offset := _offset(patches[i],at)
		if offset<best_offset:
			best_offset = offset
			best = i
	return best


func _offset(patch: Dictionary, at: Vector3) -> float:
	var d: Vector3 = at-local(patch.center)
	return d.slide(patch.basis.y).length()


func _wade(player: Node3D) -> void:
	var deep := false
	if player and is_instance_valid(player):
		var at := player.global_position
		var floor_e := elevation_at(at)
		var level := Terrain.SEA-.45
		if floor_e<level and world.altitude(at)>floor_e-1.0:
			deep = true
			var up: Vector3 = world.radial(at).normalized()
			shelf.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,up)),at-up*(world.altitude(at)-level))
	if deep!=shelf_on:
		shelf_on = deep
		shelf.process_mode = Node.PROCESS_MODE_INHERIT if deep else Node.PROCESS_MODE_DISABLED


func _make(at: Vector3, deferred: bool) -> int:
	var q := planet(at)
	var k := R/sqrt(q[0]*q[0]+q[1]*q[1]+q[2]*q[2])
	var e := Terrain.main().elevation(q[0],q[1],q[2])
	var center := PackedFloat64Array([q[0]*k*(R+e)/R,q[1]*k*(R+e)/R,q[2]*k*(R+e)/R])
	var basis := _tangent(center)
	var order := {"center":center,"basis":basis}
	if deferred:
		job = order
		task = WorkerThreadPool.add_task(_heights.bind(order),false,"Chubterra ground")
		return -1
	order.heights = _heights_now(order,Terrain.main())
	return _install(order)


static func _tangent(c: PackedFloat64Array) -> Basis:
	var up := Vector3(c[0],c[1],c[2]).normalized()
	var east := Vector3.RIGHT-up*up.x
	if east.length()<.1:
		east = Vector3.FORWARD-up*up.z
	east = east.normalized()
	return Basis(east,up,east.cross(up))


func _heights(order: Dictionary) -> void:
	order.heights = _heights_now(order,shaper)


static func _heights_now(order: Dictionary, terrain: Terrain) -> PackedFloat32Array:
	var c: PackedFloat64Array = order.center
	var b: Basis = order.basis
	var data := PackedFloat32Array()
	data.resize(SIDE*SIDE)
	var half := (SIDE-1)*.5
	for j in SIDE:
		for i in SIDE:
			var u := (i-half)*SPACING
			var v := (j-half)*SPACING
			var x := c[0]+b.x.x*u+b.z.x*v
			var y := c[1]+b.x.y*u+b.z.y*v
			var z := c[2]+b.x.z*u+b.z.z*v
			var e := terrain.elevation(x,y,z)
			var k := (R+e)/sqrt(x*x+y*y+z*z)
			# Height of the true surface point above the tangent plane at the centre.
			var h := (x*k-c[0])*b.y.x+(y*k-c[1])*b.y.y+(z*k-c[2])*b.y.z
			data[j*SIDE+i] = h/SPACING
	return data


func _install(order: Dictionary) -> int:
	if not order.has("heights"):
		return -1
	var body := StaticBody3D.new()
	body.name = "Ground"
	var map := HeightMapShape3D.new()
	map.map_width = SIDE
	map.map_depth = SIDE
	map.map_data = order.heights
	var shape := CollisionShape3D.new()
	shape.shape = map
	shape.scale = Vector3.ONE*SPACING
	body.add_child(shape)
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.friction = .9
	add_child(body)
	body.transform = Transform3D(order.basis,local(order.center))
	patches.append({"body":body,"center":order.center,"basis":order.basis,"idle":0})
	built += 1
	return patches.size()-1
