extends Node3D
## Maintains shared height-map collision patches around moving bodies.
## Samples terrain off the main thread and places patches relative to the floating origin.

const SIDE := 64              # samples per side (power of two for Jolt height fields)
const SPACING := 4.0
const REACH := 260.0          # AGL below which a body must have ground
const PREPARE := 480.0        # AGL below which ground is prepared in the background
const KEEP := 74.0            # start a replacement beyond this offset from the centre
const COVER := 112.0          # beyond this the old patch no longer covers the body
var R: float:
	get: return world.radius

const World = preload("res://scripts/flight/world.gd")
var world: World
var shaper := Terrain.new()   # worker-thread instance
var patches: Array = []             # {body, center(PackedFloat64Array), basis, idle}
var task: int = -1
var job: Dictionary = {}
var built: int = 0
var placed_origin: Vector3i = Vector3i(1<<30,0,0)


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF


func _exit_tree() -> void:
	if task>=0:
		WorkerThreadPool.wait_for_task_completion(task)
		task = -1


## Never install a completed tile from the previous gravity frame.
func reset_frame() -> void:
	if task>=0:
		WorkerThreadPool.wait_for_task_completion(task)
		task = -1
	job = {}
	for patch in patches:
		patch.body.queue_free()
	patches.clear()


## Surface height above the datum below a scene point.
func elevation_at(p: Vector3) -> float:
	var q := world.planet(p)
	return Terrain.main().elevation(q[0],q[1],q[2])


## Height above the ground (not the datum) of a scene point.
func agl(p: Vector3) -> float:
	return world.altitude(p)-elevation_at(p)


## Height above whichever is higher, the ground or the lake surface.
func clearance(p: Vector3) -> float:
	return world.altitude(p)-maxf(elevation_at(p),Terrain.tide())


## Level direction out of a cliff at `p`: down the slope of the heights around it, as long as the
## slope is steep (metres of fall per metre).
func away(p: Vector3) -> Vector3:
	var b := World.tangent(world.planet(p))
	var out := b.x*(elevation_at(p-b.x*6.0)-elevation_at(p+b.x*6.0))+b.z*(elevation_at(p-b.z*6.0)-elevation_at(p+b.z*6.0))
	return out/12.0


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
		var best := _nearest(at)
		var best_offset := _offset(patches[best],at) if best>=0 else INF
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
			patch.body.position = world.local(patch.center)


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
	var d: Vector3 = at-world.local(patch.center)
	return d.slide(patch.basis.y).length()


func _make(at: Vector3, deferred: bool) -> int:
	var q := world.planet(at)
	var k := R/sqrt(q[0]*q[0]+q[1]*q[1]+q[2]*q[2])
	var e := Terrain.main().elevation(q[0],q[1],q[2])
	var center := PackedFloat64Array([q[0]*k*(R+e)/R,q[1]*k*(R+e)/R,q[2]*k*(R+e)/R])
	var basis := World.tangent(center)
	var order := {"radius":R,"center":center,"basis":basis}
	if deferred:
		job = order
		task = WorkerThreadPool.add_task(_heights.bind(order),false,"Chubterra ground")
		return -1
	order.heights = _heights_now(order,Terrain.main())
	return _install(order)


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
			var k := (float(order.radius)+e)/sqrt(x*x+y*y+z*z)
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
	body.transform = Transform3D(order.basis,world.local(order.center))
	patches.append({"body":body,"center":order.center,"basis":order.basis,"idle":0})
	built += 1
	return patches.size()-1
