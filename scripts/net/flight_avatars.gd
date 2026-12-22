extends Node
## Other players' Chubz outside the rocket during an online flight. Poses come
## in planet coordinates (float64, see world.gd) and are shown DELAY seconds in
## the past, interpolated between samples. Scene positions are rebuilt from the
## planet coordinates every frame, so the floating origin can move freely.
## Only the online flight code creates this node; Solo never sees it.

const Avatar := preload("res://scripts/hall_player.gd")
const World := preload("res://scripts/flight/world.gd")
const Jetpack := preload("res://scripts/flight/jetpack.gd")   # v18 jetpack
const DELAY := .1                 # same as hall_net
const HISTORY := 24
const SCALE := .5                 # outside Chubz are half size (boarding.gd)

var flight: FlightSession
var avatars: Dictionary = {}      # peer -> {frame, body, tag, history, outside, emotion, offset, last, speed}


## Pose of a local outside Chubz in the shared form: [planet, yaw, look].
## yaw is measured around the local up from World.tangent(planet), so it does
## not depend on the arbitrary heading of boarding's level frame.
static func pose_of(world: World, body: Node3D) -> Array:
	var planet := world.planet(body.global_position)
	var forward: Vector3 = World.tangent(planet).transposed()*body.global_basis.z
	var look: float = body.get("look_x") if body.get("look_x") != null else 0.0
	return [planet, atan2(forward.x,forward.z), look]


func now() -> float:
	return Time.get_ticks_usec()/1000000.0


## `stamp` (optional): sender time in seconds on any steady clock. Without it
## the local receive time is used.
func update(peer: int, planet: PackedFloat64Array, yaw: float, look: float, emotion: int, outside: bool, stamp := -1.0) -> void:
	if planet.size()<3: return
	var a: Dictionary = avatars[peer] if avatars.has(peer) else _make(peer)
	var t := now()
	if stamp>=0.0:
		a.offset = minf(a.offset,t-stamp) if a.offset!=INF else t-stamp
		t = stamp
	else:
		a.offset = 0.0
	if outside and not a.outside:
		a.history.clear()            # appear at the new spot instead of gliding there
		a.offset = now() - stamp if stamp >= 0.0 else 0.0
	a.outside = outside
	a.emotion = emotion
	if not outside:
		a.frame.visible = false
		return
	var list: Array = a.history
	if not list.is_empty() and list.back()[0]>=t: return
	list.append([t,planet,yaw,look])
	if list.size()>HISTORY: list.pop_front()


const EVA = preload("res://scripts/flight/eva.gd")


func clear_eva(peer: int) -> void:
	var a: Dictionary = avatars[peer]
	if a.has("rail"):
		if is_instance_valid(a.rail): a.rail.queue_free()
		a.erase("rail")
		a.history.clear()
		a.body.holding_rail = false
		a.body.cargo_hands = []
		a.frame.hide()


func eva_pose(peer: int, uid: int, planet: PackedFloat64Array, grip: bool, winding: bool) -> void:
	var a: Dictionary = avatars[peer]
	if not a.has("rail"):
		var rail := EVA.mount(flight.boarding,uid)
		if not rail: return
		a.rail = rail
		# Every client swings its own rope from the poses it receives.
		a.belt = Vector3(planet[0],planet[1],planet[2])+EVA.BELT
		a.cable = EVA.Rope.string(rail,flight.rocket,a.belt,EVA.EXIT)
		a.cable.set_process(false)
		a.cable.hide()
	a.grip = grip
	a.winding = winding


func remove(peer: int) -> void:
	if not avatars.has(peer): return
	clear_eva(peer)
	var a: Dictionary = avatars[peer]
	a.frame.get_parent().remove_child(a.frame)
	a.frame.queue_free()
	avatars.erase(peer)


func body(peer: int) -> CharacterBody3D:
	return avatars[peer].body if avatars.has(peer) else null


func _ready() -> void:
	if not Session.roster_changed.is_connected(refresh_tags):
		Session.roster_changed.connect(refresh_tags)


func refresh_tags() -> void:
	for peer in avatars:
		avatars[peer].tag.text = Session.player_name(peer)
		avatars[peer].tag.modulate = Session.player_color(peer)


func _make(peer: int) -> Dictionary:
	var keep := get_viewport().get_camera_3d()
	var frame := Node3D.new()
	frame.name = "Outside_%d" % peer
	frame.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	frame.visible = false
	add_child(frame)
	var chubz := Avatar.new()
	chubz.name = "Chubz_%d" % peer
	chubz.hall_mode = false
	chubz.active = false
	chubz.puppet = true
	chubz.scale = Vector3.ONE*SCALE
	frame.add_child(chubz)
	chubz.collision_layer = 0
	chubz.collision_mask = 0
	chubz.camera.current = false
	if keep and is_instance_valid(keep): keep.current = true
	for mesh in chubz.suit.find_children("*","MeshInstance3D",true,false):
		mesh.layers = 1
	Jetpack.attach(chubz,false)   # v18 jetpack: flame and sound from the owner's pose flags
	var tag := Label3D.new()
	tag.text = Session.player_name(peer)
	tag.modulate = Session.player_color(peer)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 56
	tag.pixel_size = .008
	tag.outline_size = 12
	tag.position.y = 2.3
	chubz.add_child(tag)
	var a := {"frame": frame, "body": chubz, "tag": tag, "history": [], "outside": false,
		"emotion": 0, "offset": INF, "speed": Vector3.ZERO}
	avatars[peer] = a
	return a


func _physics_process(delta: float) -> void:
	for peer in avatars:
		var a: Dictionary = avatars[peer]
		if not a.has("rail") or not is_instance_valid(a.rail) or not a.outside: continue
		a.cable.hull.refresh(flight.rocket,a.rail)
		if a.grip and a.cable.length>3.0: a.cable.lay(EVA.EXIT,a.belt)
		a.cable.step(a.belt,delta,a.winding,a.grip)


func _process(delta: float) -> void:
	if not flight: return
	var world: World = flight.world
	for peer in avatars:
		var a: Dictionary = avatars[peer]
		var list: Array = a.history
		if not a.outside or list.is_empty():
			a.frame.visible = false
			continue
		if a.offset!=0.0: a.offset += delta*.01   # creep back after one early packet
		var pair := _around(list,now()-a.offset-DELAY)
		var s: Array = pair[0]
		var e: Array = pair[1]
		var w: float = pair[2]
		var planet := _mix(s[1],e[1],w)
		var pos := world.local(planet)
		var chubz: CharacterBody3D = a.body
		if a.has("rail") and is_instance_valid(a.rail):
			var rail: Node3D = a.rail
			var pose := rail.get_global_transform_interpolated()
			var relative := EVA.REST if a.grip else Vector3(planet[0],planet[1],planet[2])
			a.frame.global_transform = pose*Transform3D(Basis.IDENTITY,relative)
			a.belt = relative+EVA.BELT
			a.cable.paint_at(Engine.get_physics_interpolation_fraction(),a.belt)
			a.cable.show()
			chubz.cargo_hands = [pose*Vector3.RIGHT*.154,pose*Vector3.LEFT*.154] if a.grip else []
			chubz.holding_rail = false
		else:
			a.frame.global_transform = Transform3D(World.tangent(planet),pos)
		chubz.rotation = Vector3(0,0.0 if a.get("grip",false) and a.has("rail") else lerp_angle(s[2],e[2],w),0)
		chubz.look_x = lerpf(s[3],e[3],w)
		chubz.head.rotation.x = chubz.look_x
		# The slope of the current pair is in sender seconds. Render delta can
		# differ (warp, hitches) and tiny steps at a remote origin lose precision.
		var speed := Vector3.ZERO
		if e[0] > s[0]:
			speed = Vector3(e[1][0]-s[1][0], e[1][1]-s[1][1], e[1][2]-s[1][2]) / (e[0]-s[0])
			if speed.length()>60: speed = Vector3.ZERO      # a teleport, not a walk
		a.speed = a.speed.lerp(speed,1.0-exp(-12.0*delta))
		chubz.velocity = Vector3.ZERO if a.has("rail") else a.speed
		chubz.swimming = not a.has("rail") and Terrain.SEA-world.altitude(pos)>Avatar.FLOAT_DEPTH-.04
		if a.emotion>0:
			chubz.emotion = a.emotion
			chubz.mood_time = maxf(chubz.mood_time,.5)
		a.frame.visible = true


## [a, b, weight] around time t; a == b outside the samples.
static func _around(list: Array, t: float) -> Array:
	if t<=list[0][0]: return [list[0],list[0],0.0]
	for k in range(list.size()-1,-1,-1):
		if list[k][0]<=t:
			if k==list.size()-1: return [list[k],list[k],0.0]
			var a: Array = list[k]
			var b: Array = list[k+1]
			return [a,b,(t-a[0])/maxf(b[0]-a[0],.0001)]
	return [list[0],list[0],0.0]


static func _mix(a: PackedFloat64Array, b: PackedFloat64Array, w: float) -> PackedFloat64Array:
	return PackedFloat64Array([a[0]+(b[0]-a[0])*w,a[1]+(b[1]-a[1])*w,a[2]+(b[2]-a[2])*w])
