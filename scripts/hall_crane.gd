extends Node
## Builds the hoist and advances the crane and the scissor lift controls.

const Props = preload("res://scripts/props.gd")
const BEAM_Y := 66.0

var hall: HallSession
var cable := MeshInstance3D.new()
var slings: Array[MeshInstance3D] = []
var readout: Label3D
var rest_warned: bool = false          # v19: told once per lowering that the rocket sits on something


func build_hoist() -> void:
	var station := SiteModel.new().build("hoist",Color("#5b646b"))
	hall.add_child(station)
	station.position = hall.PANEL
	readout = hall.legend(station,Vector3(0,1.34,.385),"",.07)
	for i in 2:
		var tint := Color("#008577") if i else Color("#bc3923")
		var button := Props.mesh(station,Props.tube(.102,.091,.076),Vector3((i*2-1)*.201,1.076,.41),Props.lit(Props.paint(tint),tint,.38))
		button.rotation.x = PI/2
		hall.switches.append(button)
		var key := hall.legend(button,Vector3(0,.039,0),"E  +" if i else "Q  -",.058,Color.WHITE)
		key.rotation.x = -PI/2


func build_crane() -> void:
	var yellow := Props.paint(Color("#e8742c"),.48,.1)
	var steel := Props.paint(Color("#1c3344"),.45,.3)
	# hook block (kinematic, the rocket hangs from it)
	hall.hook.sync_to_physics = true
	hall.hook.collision_layer = 0
	hall.hook.collision_mask = 0
	var dot := CollisionShape3D.new()
	var tiny := SphereShape3D.new()
	tiny.radius = .1
	dot.shape = tiny
	hall.hook.add_child(dot)
	Props.box(hall.hook,Vector3(1.4,1.1,.7),Vector3(0,1,0),yellow)
	var alloy := Props.paint(Color("#a6bac2"),1.0,.72)
	for paint in [yellow,steel,alloy]:
		hall.site.finish_surface(paint)
		paint.uv1_world_triplanar = false
		paint.uv1_scale = Vector3.ONE*.65
	for side in [-1,1]:
		for i in 5:
			Props.box(hall.hook,Vector3(.126,.38,.014),Vector3((i-2)*.253,.69,side*.356),steel).rotation.z = -.48
		for radius in [.34,.19,.085]:
			Props.drum(hall.hook,radius,.98-radius*.4,Vector3(0,1.4,0),yellow if radius==.19 else alloy).rotation.x = PI/2
	Props.drum(hall.hook,.45,.8,Vector3(0,1.4,0),steel).rotation.x = PI/2   # sheave
	Props.drum(hall.hook,.1,.5,Vector3(0,.25,0),steel)                      # shank
	var curl := TorusMesh.new()
	curl.inner_radius = .14
	curl.outer_radius = .3
	Props.mesh(hall.hook,curl,Vector3(0,-.1,0),steel).rotation.x = PI/2
	hall.hook.position = Vector3(0,hall.hook_y,0)
	hall.add_child(hall.hook)
	cable.mesh = Props.tube(.05,.05,1.0)
	cable.material_override = steel
	hall.add_child(cable)
	for i in 2:
		slings.append(Props.drum(hall,.035,1.0,Vector3.ZERO,steel))
	build_hoist()
	# the hanging rocket body
	hall.rocket.collision_layer = hall.ATTACHED_LAYER
	hall.rocket.collision_mask = hall.FLOOR_LAYER | hall.FREE_LAYER | hall.GANTRY_LAYER
	hall.rocket.continuous_cd = true
	hall.rocket.linear_damp = .25
	hall.rocket.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	hall.rocket.can_sleep = false
	hall.add_child(hall.rocket)


func update_cables() -> void:
	var trolley := Vector3(0,BEAM_Y + 1.6,0)
	var block := hall.hook.global_position + Vector3(0,1.4,0)
	place_line(cable,block,trolley)
	var cap := hall.assembly.capsule()
	for i in 2:
		slings[i].visible = hall.hanging
		if hall.hanging and not cap.is_empty():
			var side := Vector3((i * 2 - 1) * Workshop.part(cap).radius * hall.K * .72,.25,0)
			place_line(slings[i],hall.hook.global_position + Vector3(0,-.25,0),hall.rocket.to_global(side))


func place_line(mesh: MeshInstance3D,a: Vector3,b: Vector3) -> void:
	var length := a.distance_to(b)
	if length < .01:
		mesh.visible = false
		return
	var up := (b - a) / length
	var side := up.cross(Vector3.FORWARD if absf(up.z) < .9 else Vector3.RIGHT).normalized()
	mesh.global_transform = Transform3D(Basis(side,up,side.cross(up)).scaled(Vector3(1,length,1)),(a + b) / 2)

func needed_hook() -> float:
	if hall.assembly.capsule().is_empty():
		return hall.HOOK_MIN + hall.SLING
	return hall.SLING - stack_low() + 1.2


## Bottom of the stack below the capsule centre (world metres, <= 0).
func stack_low() -> float:
	var cap := hall.assembly.capsule()
	var low := 0.0
	if cap.is_empty():
		return low
	for row in Workshop.layout:
		low = minf(low,(row.pos.y - Workshop.part(row).height / 2 - cap.pos.y) * hall.K)
	return low


## v19: the hanging rocket sits on something under its bottom (a crate, a part,
## the lift deck). Lowering further would crush it into the floor.
## A shape query, not contact_monitor: reporting contacts on the hanging rocket
## changed how carried parts slide past it (check_net fin case).
func resting_below() -> bool:
	if not hall.hanging:
		return false
	var cap := hall.assembly.capsule()
	var low := stack_low()
	var space := hall.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = hall.FREE_LAYER | hall.GANTRY_LAYER
	query.exclude = [hall.rocket.get_rid()]
	for row in Workshop.layout:
		var part := Workshop.part(row)
		# Only the parts at the bottom of the stack can sit on something.
		if (row.pos.y - part.height / 2 - cap.pos.y) * hall.K > low + .3:
			continue
		query.shape = hall.assembly.shape_for(row.id)
		var local := Transform3D(RocketPart.orientation(row),hall.assembly.local_of(row))
		query.transform = (hall.rocket.global_transform * local).translated(Vector3.DOWN * .12)
		if not space.intersect_shape(query,1).is_empty():
			return true
	return false

func hook_slot() -> Vector3:
	return hall.hook.global_position - Vector3(0,hall.SLING,0)

func on_gantry() -> bool:
	return hall.gantry.carries(hall.player.global_position + Vector3(0,.05,0))


## Q / E move the lift: from its deck, or from the pedestal on its chassis.
func at_lift() -> bool:
	return hall.gantry.controls(hall.player.global_position + Vector3(0,.05,0)) and not hall.towing and not (near_panel() and not on_gantry())


func gantry_step(delta: float) -> void:
	if hall.net and Session.is_client():
		return                    # the host drives, its snapshots carry the pose
	var dir := hall.gantry_input
	if dir == 0.0 and hall.player.active and not hall.console_open and at_lift():
		dir = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	var riders: Array = [hall.player]
	if hall.net:
		riders.append_array(hall.net.avatars.values())
	var told: String = hall.gantry.stopped_by
	hall.gantry.drive(dir,delta,riders)
	if hall.gantry.stopped_by != "" and told == "":
		hall.show_notice(hall.gantry.stopped_by,SetDressing.WARNING)
		if hall.net:
			hall.net.tell_riders(hall.gantry.stopped_by)


# ---------------------------------------------------------------- crane

func near_panel() -> bool:
	return Vector2(hall.player.position.x - hall.PANEL.x,hall.player.position.z - hall.PANEL.z).length() < 3.5


func crane_step(delta: float) -> void:
	var dir := hall.crane_input
	if dir == 0.0 and hall.player.active and not hall.console_open and near_panel():
		dir = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	if dir != 0.0:
		hall.hook_goal = clampf(hall.hook_y + dir * hall.CRANE_SPEED * delta * 1.01,hall.HOOK_MIN,hall.HOOK_MAX)
	for i in 2:
		var pressed := dir*(i*2-1)>0
		hall.switches[i].position.z = move_toward(hall.switches[i].position.z,.378 if pressed else .41,delta*.48)
	var speed := hall.CRANE_SPEED
	if hall.hanging:
		# A drum under load slows down. Never drive the sling through the slab.
		speed *= clampf(1.09/sqrt(1.+hall.rocket.mass/2400.),.42,1.)
		hall.hook_goal = minf(hall.HOOK_MAX,maxf(hall.hook_goal,maxf(needed_hook()-1.14,hall.SLING-hall.rig.lowest_y()+.06)))
		# v19: the slings go slack on whatever is under the rocket: stop lowering.
		if hall.hook_goal < hall.hook_y - .001 and resting_below():
			hall.hook_goal = hall.hook_y
			if not rest_warned:
				rest_warned = true
				hall.show_notice("The rocket sits on something: clear the floor under it",SetDressing.WARNING)
		elif hall.hook_goal >= hall.hook_y:
			rest_warned = false
	hall.hook_y = move_toward(hall.hook_y,hall.hook_goal,speed * delta)
	readout.text = "HOIST   /   %04.1f m" % hall.hook_y
	hall.hook.position = Vector3(0,hall.hook_y,0)


func move_crane(step: float) -> void:
	hall.hook_goal = clampf(hall.hook_goal + step,hall.HOOK_MIN,hall.HOOK_MAX)
