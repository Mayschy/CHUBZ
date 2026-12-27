extends Node
## Snowballs in flight and the ones stuck to whatever they hit. Every peer flies its
## own copies. `struck` fires for a hit player; the host alone acts on it.
signal struck(peer: int, push: Vector3)

const Kit := preload("res://scripts/social/kit.gd")
const AIR := 7.0            # s before a ball that meets nothing is dropped
const STUCK := 3.0          # s a splat stays
const SOLID := 1|2|4|16|32|256   # ground, rocket, structures, crates; not the players
const REACH := .8           # m behind a collider in which its drawn surface is looked for
const SIZE := .5

var scene
var flying: Array = []      # {node, at (planet), speed, by, age, icy}
var stuck: Array = []       # {node, left, at (planet) or null when it rides on a node}


## Walking bodies that can be hit: peer -> CharacterBody3D.
func throw(at: PackedFloat64Array, speed: Vector3, by: int) -> void:
	var ball := Kit.prop(3)
	scene.add_child(ball)
	ball.scale = Vector3.ONE*SIZE
	ball.global_position = scene.world.local(at)
	flying.append({"node":ball,"at":at,"speed":speed,"by":by,"age":0.0,"icy":scene.world.icy})


func step(dt: float, targets: Dictionary) -> void:
	for i in range(flying.size()-1,-1,-1):
		if _fly(flying[i],dt,targets): flying.remove_at(i)
	for i in range(stuck.size()-1,-1,-1):
		var s: Dictionary = stuck[i]
		s.left -= dt
		if s.left<=0 or not is_instance_valid(s.node) or s.icy!=scene.world.icy:
			if is_instance_valid(s.node): s.node.queue_free()
			stuck.remove_at(i)
			continue
		if s.at!=null: s.node.global_position = scene.world.local(s.at)
		# A quick splat, then it melts away in the last third of a second.
		s.node.scale = s.size*smoothstep(0.,.35,s.left)*(1.+.35*exp(-(STUCK-s.left)*14.))


## True when the ball is done flying.
func _fly(b: Dictionary, dt: float, targets: Dictionary) -> bool:
	var world = scene.world
	b.age += dt
	if b.age>AIR or b.icy!=world.icy:
		b.node.queue_free()
		return true
	var from: Vector3 = world.local(b.at)
	b.speed += world.gravity(from)*dt
	var to: Vector3 = from+b.speed*dt
	for peer in targets:
		if peer==b.by or b.age<.4 and scene.get("puffins") and scene.puffins.mates(peer,b.by): continue
		var core := _core(targets[peer],from,to)
		if core==Vector3.INF: continue
		var push: Vector3 = b.speed.normalized()
		var meshes: Array = targets[peer].suit.body_meshes+targets[peer].suit.limb_meshes
		var hit := surface(meshes,from,to+push*REACH)
		if hit.is_empty(): hit = surface(meshes,from,core)
		if hit.is_empty(): hit = {"node":targets[peer].suit.torso,"at":from,"normal":(from-core).normalized()}
		_stick(b,hit)
		struck.emit(peer,push)
		return true
	var ray := PhysicsRayQueryParameters3D.create(from,to,SOLID)
	var wall: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(ray)
	if wall:
		var hit := {"node":wall.collider,"at":wall.position,"normal":wall.normal}
		if wall.collider is RocketBody:
			# Hull colliders are plain cylinders: look for the painted surface behind them.
			hit = surface(wall.collider.find_children("*","MeshInstance3D",true,false),from,wall.position+b.speed.normalized()*REACH)
		if not hit.is_empty():
			_stick(b,hit)
			return true
	if scene.ground.agl(to)<.05:
		_stick(b,{"node":null,"at":to,"normal":world.up(to)})
		return true
	b.at = world.planet(to)
	b.node.global_position = to
	return false


## The point on the axis of a Chubz that the step from-to comes close to, or INF.
static func _core(body: Node3D, from: Vector3, to: Vector3) -> Vector3:
	if not is_instance_valid(body): return Vector3.INF
	var up := body.global_basis.y.normalized()
	var near := Geometry3D.get_closest_points_between_segments(from,to,body.global_position+up*.16,body.global_position+up*.77)
	return near[1] if near[0].distance_to(near[1])<.32 else Vector3.INF


## Nearest drawn triangle on the way: {node, at, normal} or {}.
static func surface(meshes: Array, from: Vector3, to: Vector3) -> Dictionary:
	var best := {}
	var nearest := INF
	for m: MeshInstance3D in meshes:
		if not m.mesh or not m.is_visible_in_tree(): continue
		var into := m.global_transform.affine_inverse()
		var a := into*from
		var b := into*to
		if m.get_aabb().grow(.01).intersects_segment(a,b)==null: continue
		var hit := m.mesh.generate_triangle_mesh().intersect_segment(a,b)
		if hit.is_empty(): continue
		var at := m.global_transform*(hit.position as Vector3)
		if at.distance_to(from)<nearest:
			nearest = at.distance_to(from)
			best = {"node":m,"at":at,"normal":(into.basis.transposed()*(hit.normal as Vector3)).normalized()}
	return best


func _stick(b: Dictionary, hit: Dictionary) -> void:
	var ball: Node3D = b.node
	var out: Vector3 = hit.normal
	if out.dot(b.speed)>0: out = -out
	var side := out.cross(Vector3.UP if absf(out.y)<.9 else Vector3.RIGHT).normalized()
	ball.global_transform = Transform3D(Basis(side,out,side.cross(out)),hit.at+out*.015)
	var at = null
	if hit.node:
		ball.reparent(hit.node)
		# On the own suit it hides from the wearer together with the suit.
		if hit.node is MeshInstance3D and hit.node.layers!=1:
			for m in ball.get_children(): m.layers = hit.node.layers
	else: at = scene.world.planet(ball.global_position)
	var unit: Vector3 = Vector3.ONE*SIZE/ball.get_parent_node_3d().global_basis.get_scale()
	stuck.append({"node":ball,"left":STUCK,"at":at,"icy":b.icy,"size":Vector3(1.1,.42,1.1)*unit})
	ball.scale = stuck[-1].size
