extends Node3D
## A temporary service lift. No player or extra physics bodies survive ignition.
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


func _input(event):
	if not event is InputEventKey or event.echo or flight.launched or flight.finished:
		return
	var code: int = event.physical_keycode if event.physical_keycode else event.keycode
	if code == KEY_F:
		if outside:
			if event.pressed and near_hatch():
				board()
			get_viewport().set_input_as_handled()
		elif not event.pressed or flight.chart.visible:
			holding = false
			hold = 0.
			label.visible = false
		else:
			holding = true
	elif outside and event.pressed and code==KEY_N and near_vehicle():
		flight.rocket.toggle_legs()
		get_viewport().set_input_as_handled()


func near_hatch() -> bool:
	var torso := player.position + Vector3.UP*.43
	return absf(torso.y-capsule.y)<.69 and Vector2(torso.x-capsule.x,torso.z-capsule.z).length() < 1.68


func near_vehicle() -> bool:
	var offset: Vector3 = player.position-flight.rocket.position
	return Vector2(offset.x,offset.z).length()<4.5


func _physics_process(dt):
	if holding:
		if flight.launched or flight.chart.visible or not Input.is_physical_key_pressed(KEY_F):
			holding = false
			hold = 0.
			label.visible = false
		else:
			hold += dt
			label.visible = true
			label.text = "Leaving capsule    %d%%" % mini(100,roundi(100*hold/HOLD))
			if hold>=HOLD: disembark()
	if not outside: return
	if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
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
	if outside or flight.launched or flight.finished: return
	holding = false
	hold = 0.
	var stack: RocketStack = flight.rocket.stack
	var index := stack.parts.find(RocketStack.CAPSULE)
	if index<0: return
	hatch_local = stack.positions[index]
	capsule = flight.rocket.to_global(hatch_local)
	high = maxf(DECK_LOW,capsule.y-.48)
	deck_height = high
	outside = true
	flight.pilot.mode = ""
	for node in flight.get_children():
		if node is CanvasLayer and node.visible:
			node.hide()
			layers.append(node)
	build_lift(stack)
	player = PLAYER.new()
	player.hall_mode = false
	player.scale = Vector3.ONE*.5
	add_child(player)
	player.platform_floor_layers = 0
	place_player()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	label.visible = true


func place_player():
	player.position = rig.to_global(Vector3(-.84,deck_height+.015,0))
	player.velocity = Vector3.ZERO
	player.rotation.y = rig.rotation.y+PI/2
	player.look_x = -.17
	player.head.rotation.x = player.look_x
	player.reset_physics_interpolation()


func board():
	outside = false
	for node in [player,rig]:
		remove_child(node)
		node.queue_free()
	player = null
	rig = null
	bridge = null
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
