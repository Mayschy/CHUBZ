extends Node3D
## The pad's crew lift: mast, deck and, on wide rockets, a bridge to the hatch.
## boarding.gd moves the deck and carries the riders.

const Props = preload("res://scripts/props.gd")
const STEEL := Color("#405666")
const EDGE := Color("#f39230")
const GRIP := Color("#102533")
const MINT := Color("#42d3c4")

# The rider is carried manually. AnimatableBody3D would defer Jolt's
# collision pose to the next step even after force_update_transform().
var deck: StaticBody3D
var bridge: StaticBody3D


## Stands beside `stack`: `hatch_local` in the rocket, `capsule` the same hatch in
## the scene, the deck at `height`, the bridge at `exit_level`, travel to `reach`.
func build(stack: RocketStack, hatch_local: Vector3, capsule: Vector3, height: float, exit_level: float, reach: float) -> void:
	# Choose the least obstructed side for asymmetric boosters.
	var gap := INF
	for k in 24:
		var axis := Vector3.BACK.rotated(Vector3.UP,k*TAU/24)
		var clearance := .78
		for i in stack.parts.size():
			var offset := stack.positions[i]-Vector3(hatch_local.x,0,hatch_local.z)
			var radius := stack.parts[i].radius
			if absf(offset.dot(axis.cross(Vector3.UP))) < radius+.74:
				clearance = maxf(clearance,offset.dot(axis)+radius+.035)
		if clearance < gap-.0001:
			gap = clearance
			rotation.y = k*TAU/24 - PI/2
	position = Vector3(capsule.x,0,capsule.z)+basis.x*(gap+1.25)
	# On rockets with wide booster clusters, bridge the remaining distance
	# at hatch height rather than moving the lift through the boosters.
	if gap>1.17:
		bridge = StaticBody3D.new()
		bridge.collision_layer = 16
		bridge.position = Vector3(-1.25-(gap-.78)*.5,exit_level,0)
		add_child(bridge)
		_block(bridge,Vector3(gap-.78,.075,.86),Vector3.DOWN*.038,STEEL,true)
		for side in [-1,1]:
			_block(bridge,Vector3(gap-.78,.035,.038),Vector3(0,0,.42*side),EDGE)
	var mast := StaticBody3D.new()
	mast.collision_layer = 16
	add_child(mast)
	var length := reach+2.55
	_block(mast,Vector3(.68,.16,1.56),Vector3(1.58,.08,0),GRIP,true)
	for side in [-1,1]:
		_block(mast,Vector3(.19,length,.17),Vector3(1.53,length*.5,side*.56),STEEL,true)
		_block(mast,Vector3(.05,length,.07),Vector3(1.414,length*.5,side*.56),MINT)
		for j in 4:
			_block(mast,Vector3(.23,.045,.206),Vector3(1.53,.22+j*.1,side*.56),EDGE)
	_block(mast,Vector3(.48,.22,1.46),Vector3(1.53,length,0),EDGE,true)
	for i in range(1,ceili(length)):
		_block(mast,Vector3(.1,.085,1.08),Vector3(1.53,i,0),STEEL,true)
	deck = StaticBody3D.new()
	deck.collision_layer = 16
	deck.position.y = height
	add_child(deck)
	_block(deck,Vector3(2.5,.14,1.48),Vector3(0,-.07,0),STEEL,true)
	for j in 12:
		_block(deck,Vector3(.055,.007,1.32),Vector3(-1.1+.2*j,0,0),GRIP)
	for side in [-1,1]:
		_block(deck,Vector3(2.5,.055,.05),Vector3(0,-.026,side*.725),EDGE)
		for x in [-1.12,-.23,1.15]:
			_block(deck,Vector3(.045,.5,.045),Vector3(x,.25,side*.7),STEEL)
		_block(deck,Vector3(1.1,.048,.05),Vector3(-.68,.5,side*.7),EDGE,true)
		_block(deck,Vector3(.28,.29,.26),Vector3(1.25,.04,side*.56),GRIP)
	_block(deck,Vector3(.12,.91,1.27),Vector3(1.2,.455,0),STEEL,true)
	_block(deck,Vector3(.045,.5,.92),Vector3(1.12,.54,0),GRIP)
	var sign := Props.tag(deck,"CREW LIFT\nQ  DOWN    E  UP",Vector3(1.087,.54,0),64,.00135)
	sign.rotation.y = -PI/2
	sign.modulate = Color("#99ffe6")


## Hidden, it has no collisions either and never catches the rocket on the way up.
func show_lift(on: bool) -> void:
	if visible==on:
		return
	visible = on
	# v21: the mask too. Layer 0 alone still lets the rocket (layer 1) hit the
	# hidden bridge: Jolt collides when either side's mask has the other's
	# layer. The Hopper's wide tanks touched it 3 m up -> on_ground -> _finish()
	# cut the hop autopilot in co-op (owner's bug, v0.0.20).
	for child in get_children():
		if child is StaticBody3D:
			child.collision_layer = 16 if on else 0
			child.collision_mask = 1 if on else 0


static func _block(parent: Node3D, size: Vector3, pos: Vector3, tint: Color, solid := false) -> void:
	SetDressing.box(parent,size,pos,tint)
	if solid:
		Props.collider(parent,size,pos)
