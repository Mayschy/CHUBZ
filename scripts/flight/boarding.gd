extends Node3D
## Crew access. On the pad a temporary service lift; anywhere else, once the
## vehicle has come to rest on solid ground, Pip drops a rope ladder from the
## hatch and can walk around, climb back in and fly on. No player or extra
## physics bodies survive ignition.
const HOLD := .65
const DECK_LOW := .085
const PLAYER = preload("res://scripts/hall_player.gd")
const STEEL := Color("#405666")
const EDGE := Color("#f39230")
const GRIP := Color("#102533")
const MINT := Color("#42d3c4")

@onready var flight = get_parent()
var outside := false
var player: CharacterBody3D
var lift: AnimatableBody3D
var rig: Node3D
var bridge: AnimatableBody3D
var label: Label
var layers := []
var capsule := Vector3.ZERO
var deck_height := 0.
var high := 0.
var hold := 0.
var holding := false
var hatch_local := Vector3.ZERO
var remote := false           # outside away from the pad lift
var frame: Node3D             # level frame under Pip on remote ground
var rope: Node3D
var rope_top := Vector3.ZERO
var marker: Node3D
var settle := 0.0             # seconds the vehicle has been at rest
var flash := 0.0              # a refused exit attempt, for the badge
const ROAM := 1500.0


func _ready():
	var ui := CanvasLayer.new()
	add_child(ui)
	label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size",26)
	label.add_theme_color_override("font_outline_color",Color("#0c202a"))
	label.add_theme_constant_override("outline_size",8)
	ui.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_top = -126
	label.offset_bottom = -18
	label.visible = false


## Why Pip may or may not leave right now: [state, text]. state is "ok",
## "wait" (will open by itself) or "locked".
func exit_state() -> Array:
	var rocket: RocketBody = flight.rocket
	if rocket.broken:
		return ["locked",""]
	if not flight.launched:
		return ["ok","EXIT   hold F"]
	if rocket.wet>.02:
		return ["locked","EXIT LOCKED   water outside"]
	if rocket.delivered_thrust>0:
		return ["locked","EXIT LOCKED   engines running"]
	if not rocket.on_ground:
		return ["locked","EXIT LOCKED   in flight"]
	if settle<.6:
		return ["wait","HOLD ON   still moving"]
	return ["ok","EXIT   hold F"]


func can_exit() -> bool:
	return exit_state()[0]=="ok"


func _input(event):
	if not event is InputEventKey or event.echo or flight.rocket.broken:
		return
	var code: int = event.physical_keycode if event.physical_keycode else event.keycode
	if code == KEY_F:
		if outside:
			if event.pressed and near_hatch() and not flight.rocket.broken:
				board()
			get_viewport().set_input_as_handled()
		elif not event.pressed or flight.chart.visible:
			holding = false
			hold = 0.
			label.visible = false
		elif can_exit():
			holding = true
		elif flight.rocket.on_ground:
			flash = 1.2
	elif outside and event.pressed and code==KEY_N and near_vehicle():
		flight.rocket.toggle_legs()
		get_viewport().set_input_as_handled()


func near_hatch() -> bool:
	if remote:
		var up: Vector3 = flight.world.radial(capsule).normalized()
		var offset: Vector3 = player.global_position+up*.43-capsule
		var reach: float = flight.rocket.stack.parts[flight.rocket.stack.parts.find(RocketStack.CAPSULE)].radius+1.15
		return absf(offset.dot(up))<.9 and offset.slide(up).length()<reach
	var torso := player.position + Vector3.UP*.43
	return absf(torso.y-capsule.y)<.69 and Vector2(torso.x-capsule.x,torso.z-capsule.z).length() < 1.68


func near_vehicle() -> bool:
	var offset: Vector3 = player.global_position-flight.rocket.global_position
	return offset.slide(flight.rocket.up()).length()<4.5


func _physics_process(dt):
	var rocket: RocketBody = flight.rocket
	var resting: bool = rocket.on_ground and rocket.linear_velocity.length()<.35 and rocket.angular_velocity.length()<.25
	settle = settle+dt if resting else 0.0
	flash = maxf(0,flash-dt)
	# F held through "still moving" starts the exit as soon as it is allowed.
	if not holding and not outside and flight.launched and can_exit() and not flight.chart.visible and Input.is_physical_key_pressed(KEY_F):
		holding = true
	if holding:
		if not can_exit() or flight.chart.visible or not Input.is_physical_key_pressed(KEY_F):
			holding = false
			hold = 0.
			label.visible = false
		else:
			hold += dt
			label.visible = true
			label.text = "Leaving capsule    %d%%" % mini(100,roundi(100*hold/HOLD))
			if hold>=HOLD: disembark()
	if not outside: return
	if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED and not flight.mission.open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_mark()
	if remote:
		_roam()
		return
	var here := rig.to_local(player.position)
	var above := absf(here.z)<.72 and absf(here.x)<1.25
	var riding := above and absf(here.y-deck_height)<.08 and player.velocity.y<=.01
	var nearby := absf(here.x)<2.6 and absf(here.z)<2.1
	var docked := is_equal_approx(deck_height,high)
	capsule = flight.rocket.to_global(hatch_local)
	high = maxf(DECK_LOW,capsule.y-.48)
	if bridge:
		var on_bridge := here.x< -1.25 and absf(here.z)<.43 and absf(here.y-bridge.position.y)<.08
		if on_bridge and player.velocity.y<=.01:
			player.position.y += high-bridge.position.y
		bridge.position.y = high
	var motion: float = flight._axis(KEY_E,KEY_Q)
	if not nearby or (above and not riding and here.y<deck_height):
		motion = 0.
	var next := clampf(deck_height+motion*dt*2.7,DECK_LOW,high)
	if docked and motion>=0: next = high
	if next!=deck_height:
		if riding: player.position.y += next-deck_height
		deck_height = next
		lift.position.y = deck_height
	var prompt := "F   Board capsule" if near_hatch() else "Reach the capsule hatch"
	if nearby:
		prompt += "     Q / E   Lower / raise lift     %.1f m" % deck_height
	else:
		prompt += "     Q   Call lift near mast"
	if near_vehicle(): prompt += "     N   Legs"
	label.text = prompt+"\nWASD   Walk     W / S   Climb ladder     Space   Jump"
	if player.position.y < -2 or player.position.distance_to(capsule)>maxf(56,high+20):
		place_player()


func disembark():
	if outside or (flight.launched and not can_exit()): return
	holding = false
	hold = 0.
	var stack: RocketStack = flight.rocket.stack
	var index := stack.parts.find(RocketStack.CAPSULE)
	if index<0: return
	hatch_local = stack.positions[index]
	capsule = flight.rocket.to_global(hatch_local)
	remote = flight.launched
	outside = true
	flight.pilot.mode = ""
	for node in flight.get_children():
		if node is CanvasLayer and node.visible and not node.has_meta("keep_outside"):
			node.hide()
			layers.append(node)
	player = PLAYER.new()
	player.hall_mode = false
	player.scale = Vector3.ONE*.5
	if remote:
		frame = Node3D.new()
		add_child(frame)
		hang_rope()
		frame.add_child(player)
		player.camera.far = 60000
	else:
		high = maxf(DECK_LOW,capsule.y-.48)
		deck_height = high
		build_lift(stack)
		add_child(player)
	player.platform_floor_layers = 0
	place_player()
	_build_marker()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	label.visible = true


func place_player():
	if remote:
		player.position = Vector3(.4,.05,0)
		player.velocity = Vector3.ZERO
		player.rotation = Vector3(0,PI/2,0)
		player.look_x = .32
		player.head.rotation.x = player.look_x
		player.reset_physics_interpolation()
		return
	player.position = rig.to_global(Vector3(-.84,deck_height+.015,0))
	player.velocity = Vector3.ZERO
	player.rotation.y = rig.rotation.y+PI/2
	player.look_x = -.17
	player.head.rotation.x = player.look_x
	player.reset_physics_interpolation()


func board():
	outside = false
	for node in [player,rig,frame,marker]:
		if node:
			node.get_parent().remove_child(node)
			node.queue_free()
	player = null
	rig = null
	bridge = null
	frame = null
	rope = null
	marker = null
	remote = false
	settle = 0.0
	for layer in layers: layer.show()
	layers.clear()
	label.visible = false
	flight.camera.current = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func block(parent: Node3D, size: Vector3, pos: Vector3, tint: Color, solid := false):
	SetDressing.box(parent,size,pos,tint)
	if solid:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = size
		shape.position = pos
		parent.add_child(shape)


func build_lift(stack: RocketStack):
	rig = Node3D.new()
	add_child(rig)
	# Choose the least obstructed side for asymmetric boosters.
	var gap := INF
	for k in 24:
		var axis := Vector3.BACK.rotated(Vector3.UP,k*TAU/24)
		var clearance := .78
		for i in stack.parts.size():
			var offset := stack.positions[i]
			var radius := stack.parts[i].radius
			if absf(offset.dot(axis.cross(Vector3.UP))) < radius+.74:
				clearance = maxf(clearance,offset.dot(axis)+radius+.035)
		if clearance < gap-.0001:
			gap = clearance
			rig.rotation.y = k*TAU/24 - PI/2
	rig.position = Vector3(capsule.x,0,capsule.z)+rig.basis.x*(gap+1.25)
	# On rockets with wide booster clusters, bridge the remaining distance
	# at hatch height rather than moving the lift through the boosters.
	if gap>1.17:
		bridge = AnimatableBody3D.new()
		bridge.sync_to_physics = false
		bridge.collision_layer = 16
		bridge.position = Vector3(-1.25-(gap-.78)*.5,high,0)
		rig.add_child(bridge)
		block(bridge,Vector3(gap-.78,.075,.86),Vector3.DOWN*.038,STEEL,true)
		for side in [-1,1]:
			block(bridge,Vector3(gap-.78,.035,.038),Vector3(0,0,.42*side),EDGE)
	var mast := StaticBody3D.new()
	mast.collision_layer = 16
	rig.add_child(mast)
	var length := high+2.55
	block(mast,Vector3(.68,.16,1.56),Vector3(1.58,.08,0),GRIP,true)
	for side in [-1,1]:
		block(mast,Vector3(.19,length,.17),Vector3(1.53,length*.5,side*.56),STEEL,true)
		block(mast,Vector3(.05,length,.07),Vector3(1.414,length*.5,side*.56),MINT)
		for j in 4:
			block(mast,Vector3(.23,.045,.206),Vector3(1.53,.22+j*.1,side*.56),EDGE)
	block(mast,Vector3(.48,.22,1.46),Vector3(1.53,length,0),EDGE,true)
	for i in range(1,ceili(length)):
		block(mast,Vector3(.1,.085,1.08),Vector3(1.53,i,0),STEEL,true)
	lift = AnimatableBody3D.new()
	lift.sync_to_physics = false
	lift.collision_layer = 16
	lift.position.y = high
	rig.add_child(lift)
	block(lift,Vector3(2.5,.14,1.48),Vector3(0,-.07,0),STEEL,true)
	for j in 12:
		block(lift,Vector3(.055,.007,1.32),Vector3(-1.1+.2*j,0,0),GRIP)
	for side in [-1,1]:
		block(lift,Vector3(2.5,.055,.05),Vector3(0,-.026,side*.725),EDGE)
		for x in [-1.12,-.23,1.15]:
			block(lift,Vector3(.045,.5,.045),Vector3(x,.25,side*.7),STEEL)
		block(lift,Vector3(1.1,.048,.05),Vector3(-.68,.5,side*.7),EDGE,true)
		block(lift,Vector3(.28,.29,.26),Vector3(1.25,.04,side*.56),GRIP)
	block(lift,Vector3(.12,.91,1.27),Vector3(1.2,.455,0),STEEL,true)
	block(lift,Vector3(.045,.5,.92),Vector3(1.12,.54,0),GRIP)
	var sign := Label3D.new()
	sign.text = "CREW LIFT\nQ  DOWN    E  UP"
	sign.rotation.y = -PI/2
	sign.position = Vector3(1.087,.54,0)
	sign.pixel_size = .00135
	sign.font_size = 64
	sign.modulate = Color("#99ffe6")
	lift.add_child(sign)


# --- remote ground -------------------------------------------------------------

## Hang a rope ladder from beside the hatch straight down to the ground, on the
## first side whose drop is not blocked by the vehicle itself.
func hang_rope() -> void:
	var rocket: RocketBody = flight.rocket
	var stack := rocket.stack
	capsule = rocket.to_global(hatch_local)
	var up: Vector3 = flight.world.radial(capsule).normalized()
	var east := Vector3.FORWARD.cross(up).normalized()
	if east.is_zero_approx(): east = Vector3.RIGHT
	var widest := 0.0
	for part in stack.parts:
		widest = maxf(widest,part.radius)
	var space := get_world_3d().direct_space_state
	var side := east
	var top := capsule
	var foot := capsule
	var best := INF
	for k in 12:
		var dir := east.rotated(up,k*TAU/12)
		var reach: float = stack.parts[stack.parts.find(RocketStack.CAPSULE)].radius+.42
		var candidate := capsule+dir*reach
		var out := PhysicsRayQueryParameters3D.create(capsule,candidate+dir*.3)
		out.collision_mask = 1
		out.exclude = []
		var drop := PhysicsRayQueryParameters3D.create(candidate+up*.2,candidate-up*(flight.ground.agl(candidate)+6))
		drop.collision_mask = 1
		var hit := space.intersect_ray(drop)
		var blocked: bool = not hit.is_empty() and hit.collider==rocket
		var through := space.intersect_ray(out)
		if not through.is_empty() and through.collider==rocket and through.position.distance_to(capsule)>reach*.5:
			blocked = true
		# Prefer an unblocked side, then the one facing the camera.
		var score := (100.0 if blocked else 0.0)-dir.dot((flight.camera.global_position-capsule).slide(up).normalized())
		if score<best:
			best = score
			side = dir
			top = candidate
			foot = hit.position if not hit.is_empty() and hit.collider!=rocket else candidate-up*flight.ground.agl(candidate)
	rope_top = top
	var height := maxf(.4,(top-foot).dot(up))
	frame.global_transform = Transform3D(Basis(side,up,side.cross(up)),foot)
	if rope:
		rope.queue_free()
	rope = Node3D.new()
	frame.add_child(rope)
	var cord := StandardMaterial3D.new()
	cord.albedo_color = Color("#c98a3c")
	cord.roughness = .8
	var rung := StandardMaterial3D.new()
	rung.albedo_color = EDGE
	for z in [-.17,.17]:
		var line := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = .014
		mesh.bottom_radius = .014
		mesh.height = height+.25
		mesh.radial_segments = 5
		mesh.material = cord
		line.mesh = mesh
		line.position = Vector3(0,(height+.25)*.5,z)
		rope.add_child(line)
	var steps := int(height/.3)
	var bar := BoxMesh.new()
	bar.size = Vector3(.034,.028,.36)
	bar.material = rung
	for i in range(1,steps+1):
		var step := MeshInstance3D.new()
		step.mesh = bar
		step.position = Vector3(0,i*.3,0)
		rope.add_child(step)
	var hook := MeshInstance3D.new()
	hook.mesh = BoxMesh.new()
	hook.mesh.size = Vector3(.22,.08,.5)
	hook.material_override = rung
	hook.position = Vector3(-.08,height+.22,0)
	rope.add_child(hook)
	# Climbable sections, measured like the mounted L-3 ladder.
	var y := .9
	while y<height+1.2:
		var hold_point := Node3D.new()
		hold_point.position = Vector3(0,y,0)
		hold_point.add_to_group("chubz_ladder")
		rope.add_child(hold_point)
		y += 1.4


func _roam() -> void:
	var rocket: RocketBody = flight.rocket
	capsule = rocket.to_global(hatch_local)
	if rocket.broken:
		marker.visible = false
		label.text = "The rocket is gone. Pip watched it from outside.\nWASD   Walk     Tab   Mission"
		return
	# The hull may settle or topple while Pip is out: re-hang the rope.
	if capsule.distance_to(rope_top)>.9+rocket.stack.parts[rocket.stack.parts.find(RocketStack.CAPSULE)].radius:
		var keep := player.global_transform
		hang_rope()
		player.global_transform = keep
	var prompt := "F   Board capsule" if near_hatch() else "Climb the rope ladder to the hatch"
	var away := player.global_position.distance_to(capsule)
	if not near_hatch():
		prompt += "     %.0f m" % away
	if near_vehicle(): prompt += "     N   Legs"
	label.text = prompt+"\nWASD   Walk     W / S   Climb     Space   Jump     Tab   Mission"
	var sunk: bool = flight.ground.agl(player.global_position)< -4.0
	if away>ROAM or sunk:
		place_player()
		label.text = "Pip found the way back to the rocket.\n"+label.text


func _build_marker() -> void:
	marker = Node3D.new()
	marker.top_level = true
	add_child(marker)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = .27
	torus.outer_radius = .33
	torus.rings = 32
	torus.ring_segments = 6
	ring.mesh = torus
	ring.rotation.x = PI/2
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.no_depth_test = true
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = MINT
	glow.render_priority = 2
	ring.material_override = glow
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.add_child(ring)
	var key := Label3D.new()
	key.text = "F"
	key.font_size = 96
	key.pixel_size = .0032
	key.outline_size = 18
	key.no_depth_test = true
	key.render_priority = 3
	key.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.add_child(key)
	var caption := Label3D.new()
	caption.font_size = 52
	caption.pixel_size = .0026
	caption.outline_size = 14
	caption.no_depth_test = true
	caption.render_priority = 3
	caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	caption.position.y = -.5
	marker.add_child(caption)


## The hatch ring: green and pulsing when F will board, pale with a distance
## when Pip still has to get there. Drawn through the hull.
func _mark() -> void:
	if not marker or flight.rocket.broken:
		return
	var eye: Vector3 = player.camera.global_position
	var ring: MeshInstance3D = marker.get_child(0)
	var key: Label3D = marker.get_child(1)
	var caption: Label3D = marker.get_child(2)
	var ready := near_hatch()
	var distance: float = eye.distance_to(capsule)
	var scale_by := clampf(distance*.16,.55,7.0)
	var pulse := 1.0+(.12*sin(Time.get_ticks_msec()*.008) if ready else 0.0)
	var up: Vector3 = flight.world.radial(capsule).normalized()
	var toward: Vector3 = (eye-capsule).normalized()
	if absf(toward.dot(up))>.98: up = player.camera.global_basis.y
	marker.global_transform = Transform3D(Basis.looking_at(-toward,up).scaled(Vector3.ONE*scale_by*pulse),capsule)
	var tint := Color("#5dff9a") if ready else Color(MINT,.8)
	ring.material_override.albedo_color = tint
	key.modulate = tint
	key.text = "F" if ready else ""
	caption.modulate = tint
	caption.text = "BOARD" if ready else "HATCH  %.0f m" % distance
