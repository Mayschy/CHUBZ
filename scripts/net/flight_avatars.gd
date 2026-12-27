extends Node
## Other players' Chubz outside the rocket during an online flight. Poses come
## in planet coordinates (float64, see world.gd) and are shown DELAY seconds in
## the past, interpolated between samples. Scene positions are rebuilt from the
## planet coordinates every frame, so the floating origin can move freely.
## Only the online flight code creates this node; Solo never sees it.

const Props = preload("res://scripts/props.gd")
const Snapshots = preload("res://scripts/net/snapshots.gd")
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
	return Snapshots.now()


## `stamp` (optional): sender time in seconds on any steady clock. Without it
## the local receive time is used.
func update(peer: int, planet: PackedFloat64Array, yaw: float, look: float, emotion: int, outside: bool, stamp := -1.0) -> void:
	if planet.size()<3: return
	var a: Dictionary = avatars[peer] if avatars.has(peer) else _make(peer)
	var t := Snapshots.now()
	if stamp>=0.0:
		a.offset = minf(a.offset,t-stamp) if a.offset!=INF else t-stamp
		t = stamp
	else:
		a.offset = 0.0
	if outside and not a.outside:
		a.history.clear()            # appear at the new spot instead of gliding there
		a.offset = Snapshots.now() - stamp if stamp >= 0.0 else 0.0
	a.outside = outside
	a.emotion = emotion
	if not outside:
		a.frame.visible = false
		return
	Snapshots.push(a.history,[t,planet,yaw,look],HISTORY)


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
	var tag := Props.tag(chubz,Session.player_name(peer),Vector3(0,2.3,0),56,.008,12,BaseMaterial3D.BILLBOARD_ENABLED)
	tag.modulate = Session.player_color(peer)
	var a := {"frame": frame, "body": chubz, "tag": tag, "history": [], "outside": false,
		"emotion": 0, "offset": INF, "speed": Vector3.ZERO}
	avatars[peer] = a
	return a


func _physics_process(delta: float) -> void:
	for peer in avatars:
		var a: Dictionary = avatars[peer]
		if not a.has("rail") or not is_instance_valid(a.rail) or not a.outside: continue
		a.cable.hull.refresh(flight.rocket,a.rail)
		a.cable.drum = EVA.REACH if flight.orbital.state==flight.orbital.PULLED else maxf(EVA.Rope.DRUM,minf(a.cable.drum,a.cable.length))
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
		var pair := Snapshots.around(list,Snapshots.now()-a.offset-DELAY)
		var s: Array = pair[0]
		var e: Array = pair[1]
		var w: float = pair[2]
		var planet := Snapshots.mix(s[1],e[1],w)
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
		chubz.swimming = not a.has("rail") and Terrain.tide()-world.altitude(pos)>Avatar.FLOAT_DEPTH-.04
		if a.emotion>0:
			chubz.emotion = a.emotion
			chubz.mood_time = maxf(chubz.mood_time,.5)
		a.frame.visible = true
