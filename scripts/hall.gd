extends Node3D
## Walkable assembly hall with a bay crane and a mobile stair.
## Workshop.layout stays the single source of truth. The assembled rocket is ONE
## RigidBody3D hanging from the crane hook (PinJoint3D at the hook), so it swings.
## The capsule is the root: hook the capsule first, then add parts under/around it.
## Parts are shown K times their data size (data and flight stay 1:1).

const HALL_MODEL := "res://assets/models/assembly_hall.glb"
const Gantry := preload("res://scripts/hall_gantry.gd")
const K := 2.0
const INNER := 35.2               # inner wall line for collisions
const HOOK_MIN := 3.0
const HOOK_MAX := 43.0
const BEAM_Y := 46.0
const SLING := 3.0                # hook point above the capsule centre
const CRANE_SPEED := 3.0
const REACH := 8.0
const SNAP := 3.2                 # world metres
const DETACH_TIME := .6
const FLOOR_LAYER := 1
const ATTACHED_LAYER := 2
const FREE_LAYER := 4
const RAIL_LAYER := 16
const GANTRY_LAYER := 32
const RADIAL := ["lamp","fin","wing","brace","ejector","ladder","leg"]
const THICKNESS := {"ladder":.38,"leg":.40,"lamp":.216,"fin":.184,"wing":.184,"brace":.246,"ejector":.246}
const ROWS := [["engine","heavy","tank","wide","adapter"],["capsule","chute","shield","ring","wide_ring"],
	["brace","ejector","fin","wing","lamp"]]
const ROW_Z := [-14.0,-22.0,-29.5]
const PANEL := Vector3(12.8,0,-3.6)
const CONSOLE := Vector3(17,0,10)
## Static obstacles of the Blender hall (Godot coordinates): [centre, size]
const SOLIDS := [
	[Vector3(-10,23,0),Vector3(1.9,46,1.9)],[Vector3(10,23,0),Vector3(1.9,46,1.9)],
	[Vector3(-10,.6,0),Vector3(1.6,1.2,4.6)],[Vector3(10,.6,0),Vector3(1.6,1.2,4.6)],
	[Vector3(-28,4.4,29),Vector3(12.4,8.8,9.4)],
	[Vector3(-33.8,.5,22),Vector3(.9,1,2.4)],[Vector3(-33.8,.5,16),Vector3(.9,1,2.4)],
	[Vector3(-33.8,.5,2),Vector3(.9,1,2.4)],[Vector3(-33.8,.5,-4),Vector3(.9,1,2.4)],
	[Vector3(33.8,.5,20.5),Vector3(.9,1,2.4)],[Vector3(33.8,.5,14.5),Vector3(.9,1,2.4)],
	[Vector3(33.8,.5,.5),Vector3(.9,1,2.4)],[Vector3(33.8,.5,-5.5),Vector3(.9,1,2.4)],
	[Vector3(-34,.6,7.3),Vector3(.7,1.2,2.6)],[Vector3(34,.6,7.3),Vector3(.7,1.2,2.6)],
	[Vector3(30,1.4,20),Vector3(1.2,2.8,1.0)],[Vector3(31.5,1.4,24),Vector3(1.2,2.8,1.0)],
	[Vector3(-31,1.4,-6),Vector3(1.2,2.8,1.0)],[Vector3(-31,1.4,-30),Vector3(1.2,2.8,1.0)],
	[Vector3(31,1.4,-32.5),Vector3(1.2,2.8,1.0)],[Vector3(31,1.4,-24),Vector3(1.2,2.8,1.0)],
	[Vector3(-32.7,.45,-34.3),Vector3(1.3,.9,1.3)],[Vector3(32.5,.45,-9.3),Vector3(1.3,.9,1.3)],
	[Vector3(26,.8,33.8),Vector3(2.2,1.6,.7)],
]

var player = preload("res://scripts/hall_player.gd").new()
var gantry := Gantry.new()
var hook := AnimatableBody3D.new()
var rocket := RigidBody3D.new()
var rig := preload("res://scripts/parts/hardware.gd").new()
var joint: PinJoint3D
var hook_y := 12.0
var hook_goal := 12.0
var crane_input := 0.0            # test hook: -1 / +1 overrides Q / E at the panel
var gantry_input := 0.0           # test hook for the stair height
var cable := MeshInstance3D.new()
var slings: Array[MeshInstance3D] = []
var free_parts := Node3D.new()
var ghost := Node3D.new()
var site: Node
var selected := -1
var carried: RigidBody3D
var carry_distance := 2.3
var contacts := [Vector3.ZERO,Vector3.ZERO]
var grip_yaw := 0.0
const TOSS_TIME := .48
var toss := 0.0
var toss_flip := false
var caught := false
var pending_turn := 0
var release_points := []
var grip_centre := Vector3.ZERO
var snap_hit := {}
var snap_blocked := ""
var towing := false
var tow_offset := Transform3D()
var hold_uid := -1
var hold_time := 0.0
var hold_ready := false
var console_open := false
var orders = preload("res://scripts/hall_orders.gd").new()
var display: Label3D
var readout: Label3D
var switches: Array[MeshInstance3D] = []
var message_time := 0.0
var highlight := StandardMaterial3D.new()
var ghost_good := StandardMaterial3D.new()
var info: Label
var status: Label
var launch: Button
var staging := preload("res://scripts/staging.gd").new()
var console_ui: Array = []
var hint: Label
var target_label: Label
var notice: Label
var ring := Ring.new()
var cross: Control
var help_box: VBoxContainer
var save_path := Workshop.SAVE
var tests := false
var hanging := false
var last_capsule := -1


class Ring extends Control:
	var progress := 0.0
	var color := Color("#4df0df")

	func _draw() -> void:
		var center := size / 2
		if progress<=0: return
		if progress > 0.0:
			draw_arc(center,38,-PI/2,-PI/2 + TAU*progress,48,color,7.0,true)


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	site = SetDressing.sky(self,true,2.2,HALL_MODEL)
	for material in [highlight,ghost_good]:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	highlight.albedo_color = Color(.1,.95,.9,.33)
	ghost_good.albedo_color = Color(.3,1,.45,.36)
	build_collisions()
	build_lights()
	add_child(free_parts)
	add_child(ghost)
	ghost.visible = false
	build_dressing()
	build_console_model()
	build_crane()
	gantry.position = Vector3(-12.5,0,7)
	add_child(gantry)
	sanitize()
	hook_y = clampf(needed_hook(),12.0,HOOK_MAX)
	hook_goal = hook_y
	hook.position = Vector3(0,hook_y,0)
	rebuild(true)
	spawn_all()
	add_child(player)
	player.respawn()
	add_child(preload("res://scripts/hall_mirror.gd").new())
	build_hud()
	build_console_ui()
	add_child(orders)
	capture()


# ---------------------------------------------------------------- world

func solid(body: StaticBody3D,center: Vector3,size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = center
	body.add_child(shape)


func build_collisions() -> void:
	var body := StaticBody3D.new()
	body.name = "Floor"
	body.collision_layer = FLOOR_LAYER
	add_child(body)
	solid(body,Vector3(0,-3,0),Vector3(80,6,80))
	for side in [-1,1]:
		solid(body,Vector3(side * (INNER + .5),26,0),Vector3(1,52,80))
		solid(body,Vector3(0,26,side * (INNER + .5)),Vector3(80,52,1))
	for item in SOLIDS:
		solid(body,item[0],item[1])
	solid(body,CONSOLE + Vector3(0,.62,0),Vector3(2.0,1.24,5.0))
	solid(body,CONSOLE + Vector3(.35,2.04,0),Vector3(1,1.6,4.7))
	solid(body,PANEL + Vector3(0,.7,0),Vector3(.9,1.4,.9))
	# mezzanines along both long walls with a stair down to the floor
	for side in [-1,1]:
		var x: float = side * 33.7
		solid(body,Vector3(x,9.94,0),Vector3(3.6,.12,70))
		solid(body,Vector3(side * 31.0,9.94,-2.2),Vector3(1.9,.12,2.4))
		var stair := CollisionShape3D.new()
		stair.shape = BoxShape3D.new()
		Gantry.slab(stair,Vector3(side * 30.9,0,8.2),Vector3(side * 30.9,10,-1.0),1.4,.2)
		body.add_child(stair)
		for z in [-.7,.7]:
			var rail := CollisionShape3D.new()
			rail.shape = BoxShape3D.new()
			Gantry.slab(rail,Vector3(side * 30.9 + z,1.0,8.2),Vector3(side * 30.9 + z,11.0,-1.0),.08,1.0)
			body.add_child(rail)
		for range_z in [[4.0,35.0],[-35.0,-4.0]]:
			solid(body,Vector3(side * 31.9,10.55,(range_z[0] + range_z[1]) / 2),Vector3(.1,1.1,range_z[1] - range_z[0]))


func build_lights() -> void:
	for x in [-18.0,18.0]:
		for z in [-18.0,0.0,18.0]:
			var light := SpotLight3D.new()
			light.position = Vector3(x,43.5,z)
			light.rotation.x = -PI / 2
			light.spot_range = 60.0
			light.spot_angle = 52.0
			light.light_energy = 4.5
			light.shadow_enabled = z==0 and Navigation.options.shadows>0
			light.shadow_bias = .035
			light.spot_attenuation = .6
			light.light_color = Color("#fff3df")
			add_child(light)
	var stair_light := SpotLight3D.new()
	stair_light.position = Vector3(-18,13,14)
	add_child(stair_light)
	stair_light.look_at(Vector3(-12,1,6))
	stair_light.spot_range = 28
	stair_light.spot_angle = 43
	stair_light.shadow_enabled = Navigation.options.shadows>0
	stair_light.shadow_bias = .028
	stair_light.light_energy = 9
	stair_light.light_color = Color("#ffe4be")
	var key := SpotLight3D.new()
	key.position = Vector3(5,25,11)
	key.rotation.x = deg_to_rad(-65)
	key.spot_range = 55.0
	key.spot_angle = 52.0
	key.light_energy = 14.0
	key.shadow_bias = .025
	key.shadow_normal_bias = .6
	key.shadow_enabled = true
	key.light_color = Color("#fff8ea")
	add_child(key)
	site.environment.fog_density = .00135
	for x in [-26,26]:
		var fill := SpotLight3D.new()
		fill.position = Vector3(x,16,-5)
		add_child(fill)
		fill.look_at(Vector3(0,0,-8))
		fill.light_color = Color("#91d7ff")
		fill.light_energy = 11
		fill.spot_range = 48
		fill.spot_angle = 49
		fill.shadow_enabled = Navigation.options.shadows>=2
		fill.shadow_bias = .035


func build_dressing() -> void:
	var pallet := StandardMaterial3D.new()
	pallet.albedo_color = Color("#a77b4c")
	pallet.roughness = .85
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color("#2c3c46")
	frame.metallic = .5
	frame.roughness = .45
	var supports := StaticBody3D.new()
	supports.collision_layer = FLOOR_LAYER
	add_child(supports)
	for r in ROWS.size():
		for i in ROWS[r].size():
			for copy in 2:
				var x := slot_x(i,copy)
				var size := Vector3(5.2,.16,5.2) if r < 2 else Vector3(4.2,.16,4.2)
				solid(supports,Vector3(x,.1475,ROW_Z[r]),Vector3(size.x,.295,size.z))
				for k in 5:
					var plank := MeshInstance3D.new()
					var pm := BoxMesh.new()
					pm.size = Vector3(size.x,.05,size.z / 5 - .12)
					plank.mesh = pm
					plank.position = Vector3(x,.27,ROW_Z[r] - size.z / 2 + size.z / 10 + k * size.z / 5)
					plank.material_override = pallet
					add_child(plank)
				for k in 3:
					var runner := MeshInstance3D.new()
					var rm := BoxMesh.new()
					rm.size = Vector3(.18,.22,size.z)
					runner.mesh = rm
					runner.position = Vector3(x - size.x / 2 + .2 + k * (size.x - .4) / 2,.12,ROW_Z[r])
					runner.material_override = frame
					add_child(runner)
			var sign := Label3D.new()
			var id: String = ROWS[r][i]
			sign.text = Workshop.CATALOG[id].title
			sign.font_size = 96
			sign.pixel_size = .005
			sign.visibility_range_end = 19
			sign.visibility_range_end_margin = 3
			sign.outline_size = 14
			sign.position = Vector3(slot_x(i,0.5),(Workshop.CATALOG[id].height * K + 1.8) if r < 2 else 4.2,ROW_Z[r])
			sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			add_child(sign)


func slot_x(i: int,copy: float) -> float:
	return (i - 2) * 13.0 + (copy - .5) * 6.2


func slot_position(row: int,i: int,copy: int) -> Vector3:
	return Vector3(slot_x(i,copy),.3,ROW_Z[row])


func legend(parent: Node3D, at: Vector3, caption: String, size: float, color := Color("#94ffdf")) -> Label3D:
	var text := Label3D.new()
	text.position = at
	text.text = caption
	text.modulate = color
	text.font_size = 72
	text.pixel_size = size/72
	text.outline_size = 0
	parent.add_child(text)
	return text


func build_console_model() -> void:
	var desk := preload("res://assets/models/dispatch.glb").instantiate()
	desk.position = CONSOLE
	desk.rotation.y = -PI/2
	add_child(desk)
	legend(desk,Vector3(0,2.32,.137),"ASSEMBLY   /   01",.205)
	display = legend(desk,Vector3(0,2.01,.137),"",.123)
	legend(desk,Vector3(0,1.71,.137),"[ E ]    STAGES    /    LAUNCH",.104,Color("#ffbc60"))


func build_hoist() -> void:
	var station := preload("res://assets/models/hoist.glb").instantiate()
	add_child(station)
	station.position = PANEL
	readout = legend(station,Vector3(0,1.326,.328),"",.059)
	for i in 2:
		var button := MeshInstance3D.new()
		var cap := CylinderMesh.new()
		cap.top_radius = .091
		cap.bottom_radius = .102
		cap.height = .076
		button.mesh = cap
		button.position = Vector3((i*2-1)*.201,1.076,.41)
		button.rotation.x = PI/2
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color("#008577") if i else Color("#bc3923")
		paint.emission_enabled = true
		paint.emission = paint.albedo_color
		paint.emission_energy_multiplier = .38
		button.material_override = paint
		station.add_child(button)
		switches.append(button)
		var key := legend(button,Vector3(0,.039,0),"E  +" if i else "Q  -",.058,Color.WHITE)
		key.rotation.x = -PI/2


func build_crane() -> void:
	var yellow := StandardMaterial3D.new()
	yellow.albedo_color = Color("#ffad38")
	yellow.metallic = .3
	yellow.roughness = .45
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("#2a3640")
	steel.metallic = .7
	steel.roughness = .35
	# hook block (kinematic, the rocket hangs from it)
	hook.sync_to_physics = true
	hook.collision_layer = 0
	hook.collision_mask = 0
	var dot := CollisionShape3D.new()
	var tiny := SphereShape3D.new()
	tiny.radius = .1
	dot.shape = tiny
	hook.add_child(dot)
	var block := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.4,1.1,.7)
	block.mesh = bm
	block.position.y = 1.0
	block.material_override = yellow
	hook.add_child(block)
	var alloy := StandardMaterial3D.new()
	alloy.albedo_color = Color("#a6bac2")
	alloy.metallic = .72
	for paint in [yellow,steel,alloy]:
		site.finish_surface(paint)
		paint.uv1_world_triplanar = false
		paint.uv1_scale = Vector3.ONE*.65
	for side in [-1,1]:
		for i in 5:
			var band := MeshInstance3D.new()
			band.mesh = BoxMesh.new()
			band.mesh.size = Vector3(.126,.38,.014)
			band.position = Vector3((i-2)*.253,.69,side*.356)
			band.rotation.z = -.48
			band.material_override = steel
			hook.add_child(band)
		for radius in [.34,.19,.085]:
			var hub := MeshInstance3D.new()
			hub.mesh = CylinderMesh.new()
			hub.mesh.top_radius = radius
			hub.mesh.bottom_radius = radius
			hub.mesh.height = .98-radius*.4
			hub.rotation.x = PI/2
			hub.position.y = 1.4
			hub.material_override = yellow if radius==.19 else alloy
			hook.add_child(hub)
	var sheave := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = .45
	sm.bottom_radius = .45
	sm.height = .8
	sheave.mesh = sm
	sheave.rotation.x = PI / 2
	sheave.position.y = 1.4
	sheave.material_override = steel
	hook.add_child(sheave)
	var shank := MeshInstance3D.new()
	var shm := CylinderMesh.new()
	shm.top_radius = .1
	shm.bottom_radius = .1
	shm.height = .5
	shank.mesh = shm
	shank.position.y = .25
	shank.material_override = steel
	hook.add_child(shank)
	var curl := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = .14
	tm.outer_radius = .3
	curl.mesh = tm
	curl.rotation.x = PI / 2
	curl.position.y = -.1
	curl.material_override = steel
	hook.add_child(curl)
	hook.position = Vector3(0,hook_y,0)
	add_child(hook)
	for mesh in [cable] as Array[MeshInstance3D]:
		var cm := CylinderMesh.new()
		cm.top_radius = .05
		cm.bottom_radius = .05
		cm.height = 1.0
		mesh.mesh = cm
		mesh.material_override = steel
		add_child(mesh)
	for i in 2:
		var line := MeshInstance3D.new()
		var lm := CylinderMesh.new()
		lm.top_radius = .035
		lm.bottom_radius = .035
		lm.height = 1.0
		line.mesh = lm
		line.material_override = steel
		add_child(line)
		slings.append(line)
	build_hoist()
	# the hanging rocket body
	rocket.collision_layer = ATTACHED_LAYER
	rocket.collision_mask = FLOOR_LAYER | FREE_LAYER | GANTRY_LAYER
	rocket.continuous_cd = true
	rocket.linear_damp = .25
	rocket.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	rocket.can_sleep = false
	add_child(rocket)


func update_cables() -> void:
	var trolley := Vector3(0,BEAM_Y + 1.6,0)
	var block := hook.global_position + Vector3(0,1.4,0)
	place_line(cable,block,trolley)
	var cap := capsule()
	for i in 2:
		slings[i].visible = hanging
		if hanging and not cap.is_empty():
			var side := Vector3((i * 2 - 1) * Workshop.part(cap).radius * K * .72,.25,0)
			place_line(slings[i],hook.global_position + Vector3(0,-.25,0),rocket.to_global(side))


func place_line(mesh: MeshInstance3D,a: Vector3,b: Vector3) -> void:
	var length := a.distance_to(b)
	if length < .01:
		mesh.visible = false
		return
	var up := (b - a) / length
	var side := up.cross(Vector3.FORWARD if absf(up.z) < .9 else Vector3.RIGHT).normalized()
	mesh.global_transform = Transform3D(Basis(side,up,side.cross(up)).scaled(Vector3(1,length,1)),(a + b) / 2)


# ---------------------------------------------------------------- rocket data

func capsule() -> Dictionary:
	for row in Workshop.layout:
		if row.id == "capsule":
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


func needed_hook() -> float:
	var cap := capsule()
	if cap.is_empty():
		return HOOK_MIN + SLING
	var low := 0.0
	for row in Workshop.layout:
		low = minf(low,(row.pos.y - Workshop.part(row).height / 2 - cap.pos.y) * K)
	return SLING - low + 1.2


func local_of(row: Dictionary) -> Vector3:
	return (row.pos - capsule().pos) * K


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
	rig.legs.clear()
	var loose := sanitize()
	for child in rocket.get_children():
		rocket.remove_child(child)
		child.queue_free()
	if joint:
		joint.free()
		joint = null
	var cap := capsule()
	hanging = not cap.is_empty()
	rocket.visible = hanging
	if not hanging:
		rocket.freeze = true
		rocket.collision_layer = 0
		rocket.global_position = Vector3(0,-20,0)
		after_rebuild(loose)
		return
	var mass := 0.0
	var moment := Vector3.ZERO
	for entry in Workshop.layout:
		var part := Workshop.part(entry)
		var local := local_of(entry)
		var holder := Node3D.new()
		holder.position = local
		holder.basis = RocketPart.orientation(entry)
		holder.set_meta("uid",entry.uid)
		var model := part.model.instantiate() as Node3D
		model.scale = Vector3.ONE * K
		holder.add_child(model)
		rig.dress(model,entry,Workshop.layout)
		if entry.id=="leg": rig.install(rocket,model,holder.transform,K,entry)
		SetDressing.lights(model,part.id)
		rocket.add_child(holder)
		var collider := CollisionShape3D.new()
		collider.shape = shape_for(entry.id)
		collider.position = local
		collider.basis = holder.basis
		collider.set_meta("uid",entry.uid)
		rocket.add_child(collider)
		var wet := part.dry_mass + part.propellant
		mass += wet
		moment += local * wet
	rocket.mass = mass
	var load_factor := sqrt(mass/1500.)
	rocket.angular_damp = minf(6.,1.35+1.25*load_factor)
	rocket.linear_damp = minf(2.,.36+.44*load_factor)
	rocket.center_of_mass = moment / mass
	rocket.collision_layer = ATTACHED_LAYER
	if reset or rocket.freeze or cap.uid != last_capsule:
		var need := needed_hook()
		if need > hook_y:
			hook_y = minf(need,HOOK_MAX)
			hook_goal = hook_y
			hook.position.y = hook_y
		rocket.global_transform = Transform3D(Basis(),hook.global_position - Vector3(0,SLING,0))
		if cap.uid != last_capsule:
			selected = -1
		rocket.linear_velocity = Vector3.ZERO
		rocket.angular_velocity = Vector3.ZERO
	last_capsule = cap.uid
	rocket.freeze = false
	joint = PinJoint3D.new()
	add_child(joint)
	joint.global_position = hook.global_position
	joint.node_a = joint.get_path_to(hook)
	joint.node_b = joint.get_path_to(rocket)
	after_rebuild(loose)


func after_rebuild(loose: Array) -> void:
	for id in loose:
		var body := spawn_part(id,Vector3(randf_range(-6,6),0,randf_range(5,9)))
		body.position.y += 1.0
	if info:
		staging.draw_stages()
	select_part(selected if selected < Workshop.layout.size() else -1)
	snap_hit = {}
	update_cables()


func shape_for(id: StringName) -> Shape3D:
	var part: RocketPart = Workshop.CATALOG[id]
	if id in RADIAL:
		var box := BoxShape3D.new()
		box.size = Vector3(part.radius * 2,part.height,THICKNESS[id]) * K
		return box
	var cyl := CylinderShape3D.new()
	cyl.radius = part.radius * K
	cyl.height = part.height * K
	return cyl


func select_part(index: int) -> void:
	selected = index
	var uid: int = Workshop.layout[index].uid if index >= 0 and index < Workshop.layout.size() else -999
	for holder in rocket.get_children():
		if holder is CollisionShape3D:
			continue
		for mesh in holder.find_children("*","MeshInstance3D",true,false):
			mesh.material_overlay = highlight if holder.get_meta("uid",-1) == uid else null
	refresh()


func record(_snapshot: Array) -> void:
	pass


func focus() -> void:
	pass


func uid_from(hit: Dictionary) -> int:
	if hit.is_empty() or hit.collider != rocket:
		return -1
	var owner := rocket.shape_find_owner(hit.shape)
	var node := rocket.shape_owner_get_owner(owner)
	return node.get_meta("uid",-1) if node else -1


# ---------------------------------------------------------------- free parts

func spawn_all() -> void:
	for r in ROWS.size():
		for i in ROWS[r].size():
			for copy in 2:
				spawn_part(ROWS[r][i],slot_position(r,i,copy))


func spawn_part(id: String,base: Vector3) -> RigidBody3D:
	var part: RocketPart = Workshop.CATALOG[id]
	var body := RigidBody3D.new()
	body.collision_layer = FREE_LAYER
	body.collision_mask = FLOOR_LAYER | ATTACHED_LAYER | FREE_LAYER | RAIL_LAYER | GANTRY_LAYER | 8
	body.axis_lock_angular_x = true
	body.axis_lock_angular_z = true
	body.mass = part.dry_mass+part.propellant
	body.linear_damp = 1.2
	body.angular_damp = 6.0
	body.continuous_cd = true
	body.set_meta("id",id)
	body.set_meta("home",base)
	body.set_meta("flipped",false)
	body.set_meta("turn",0.0)
	var model := part.model.instantiate()
	model.scale = Vector3.ONE * K
	body.add_child(model)
	var collider := CollisionShape3D.new()
	collider.shape = shape_for(id)
	body.add_child(collider)
	free_parts.add_child(body)
	body.position = base + Vector3(0,part.height * K / 2 + .05,0)
	return body


func free_count() -> int:
	return free_parts.get_child_count()


# ---------------------------------------------------------------- carrying and snapping

# Only refine the broad physics hit on button-down. Both contacts live
# in body space so neither glove slides when the body trails a turn.
func surface_contacts(body: Node3D, hit: Vector3) -> Array:
	var origin: Vector3 = player.camera.global_position
	var side: Vector3 = player.camera.global_basis.x
	var targets := [hit,hit+side*.36,hit-side*.36,hit+side*.18,hit-side*.18]
	var nearest := [INF,INF,INF,INF,INF]
	var points := targets.duplicate()
	for mesh in body.find_children("*","MeshInstance3D",true,false):
		var faces: PackedVector3Array = mesh.mesh.get_faces()
		var start: Vector3 = mesh.to_local(origin)
		for j in targets.size():
			if j>1 and nearest[j-1]<INF and points[j-1].distance_to(points[0])<.65:
				break
			var dir: Vector3 = (mesh.to_local(targets[j])-start).normalized()
			for k in range(0,faces.size(),3):
				var point = Geometry3D.ray_intersects_triangle(start,dir,faces[k],faces[k+1],faces[k+2])
				if point != null:
					var world: Vector3 = mesh.to_global(point)
					var distance := origin.distance_squared_to(world)
					if distance < nearest[j]:
						nearest[j] = distance
						points[j] = world
	for j in [1,2,3,4]:
		if nearest[j] < INF and points[j].distance_to(points[0]) < .65:
			return [body.to_local(points[j]),body.to_local(points[0])] if j%2==1 else [body.to_local(points[0]),body.to_local(points[j])]
	# On very narrow handles stack the second mitt behind the first.
	var support: Vector3 = points[0].move_toward(origin,.19)+side*.11
	return [body.to_local(support),body.to_local(points[0])]

func hand_point(index: int) -> Vector3:
	var point: Vector3 = (carried if carried else gantry).to_global(contacts[index])
	if toss <= 0: return point
	var t := toss/TOSS_TIME
	var spread := sin(PI*t)
	var palm: Vector3 = player.camera.to_global(Vector3((1-2*index)*(.34+.31*spread),-.38-.23*spread,-1.03))
	if t<.5:
		return release_points[index].lerp(palm,smoothstep(.04,.37,t))
	if caught: point.y += carried.get_child(0).position.y
	return palm.lerp(point,smoothstep(.76,1.,t))


func start_toss(flip: bool) -> void:
	if not carried: return
	if toss>0:
		pending_turn = 2 if flip else 1
		return
	release_points = [hand_point(0),hand_point(1)]
	grip_centre = (contacts[0]+contacts[1])*.5
	toss_flip = flip
	caught = false
	toss = .0001
	ghost.visible = false
	snap_hit = {}


func finish_turn() -> void:
	if caught: return
	caught = true
	if toss_flip:
		carried.set_meta("flipped",not carried.get_meta("flipped"))
	else:
		carried.set_meta("turn",fposmod(carried.get_meta("turn")+1.,4.))
		grip_yaw += PI/2
		carried.rotation.y += PI/2
	var model: Node3D = carried.get_child(0)
	model.rotation = Vector3(PI if carried.get_meta("flipped") else 0.,0,0)
	model.position = Vector3.ZERO


func toss_step(dt: float) -> void:
	toss = minf(toss+dt,TOSS_TIME)
	var t := toss/TOSS_TIME
	var model: Node3D = carried.get_child(0)
	if not caught:
		var spin := smoothstep(.16,.76,t)
		var pitch := PI if carried.get_meta("flipped") else 0.
		model.rotation = Vector3(pitch+PI*spin if toss_flip else pitch,0. if toss_flip else PI*.5*spin,0.)
		if t>=.76:
			finish_turn()
			# Recast from the player's side after rotation, avoiding crossed arms.
			var aim := carried.global_position
			aim.y += grip_centre.y
			contacts = surface_contacts(carried,aim)
			grip_centre = (contacts[0]+contacts[1])*.5
	model.position.y = .76*4*t*(1.-t)-.15*sin(PI*minf(1.,t/.22))
	if t>=1.:
		toss = 0.
		model.position = Vector3.ZERO
		if pending_turn:
			var flip := pending_turn==2
			pending_turn = 0
			start_toss(flip)

func begin_carry(body: RigidBody3D,hit := Vector3.INF) -> void:
	if carried:
		end_carry()
	carried = body
	body.gravity_scale = 0.0
	body.linear_velocity = Vector3.ZERO
	body.collision_mask = FLOOR_LAYER | FREE_LAYER | ATTACHED_LAYER | GANTRY_LAYER | RAIL_LAYER | 8
	contacts = surface_contacts(body,hit) if hit.is_finite() else [Vector3.ZERO,Vector3.ZERO]
	grip_yaw = body.rotation.y-player.rotation.y
	carry_distance = 1.85

func end_carry() -> void:
	if not carried:
		return
	if toss>0:
		finish_turn()
		carried.get_child(0).position = Vector3.ZERO
		toss = 0.
		pending_turn = 0
	var body := carried
	carried = null
	ghost.visible = false
	body.gravity_scale = 1.0
	body.collision_mask = FLOOR_LAYER | ATTACHED_LAYER | FREE_LAYER | RAIL_LAYER | GANTRY_LAYER | 8
	var hit := best_snap(body)
	if not hit.is_empty():
		attach(body,hit)
	elif snap_blocked != "":
		show_notice(snap_blocked,Color("#ffc574"))


func hook_slot() -> Vector3:
	return hook.global_position - Vector3(0,SLING,0)


func best_snap(body: Node3D) -> Dictionary:
	var id: String = body.get_meta("id")
	var part: RocketPart = Workshop.CATALOG[id]
	var flipped: bool = body.get_meta("flipped",false)
	var rotation_step: float = body.get_meta("turn",0.)
	snap_blocked = ""
	if not hanging:
		if id == "capsule" and body.global_position.distance_to(hook_slot()) < SNAP * 1.5:
			return {"hook":true,"pos":Vector3.ZERO,"turn":rotation_step,"flipped":flipped}
		if id != "capsule" and body.global_position.distance_to(hook_slot()) < SNAP * 1.5:
			snap_blocked = "Hang a capsule on the hook first"
		return {}
	var cap := capsule()
	var here = rocket.to_local(body.global_position) / K + cap.pos
	var best := {}
	var best_distance := SNAP / K
	var fixed := Workshop.ports(Workshop.layout)
	var turns := [rotation_step]
	if id in RADIAL:
		turns = []
		fixed = fixed.filter(func(socket): return socket.kind=="mount")
		for k in RocketPart.RAIL_COUNT:
			turns.append(k * 4.0 / RocketPart.RAIL_COUNT)
	for turn in turns:
		var entry := {"id":id,"pos":Vector3.ZERO,"turn":turn,"flipped":flipped,"uid":-99,"limit":100,"stage":0,"stop":-1}
		for port in part.sockets(entry):
			# The outward clamp must stay available for the booster.
			if port.kind=="clamp": continue
			for f in fixed:
				if f.occupied or not RocketPart.compatible(f,port):
					continue
				var pos := RocketPart.align(f,port,here)
				var distance := pos.distance_to(here)
				if distance >= best_distance:
					continue
				var test := entry.duplicate()
				test.pos = pos
				if overlaps(test):
					continue
				var world := rocket.to_global((pos - cap.pos) * K)
				if world.y - part.height * K / 2 < .05:
					snap_blocked = "No room under the rocket: raise the crane (panel, E)"
					continue
				best_distance = distance
				best = {"pos":pos,"turn":turn,"flipped":flipped}
				if f.kind=="mount":
					best.offset = pos.y-f.pos.y
	if not best.is_empty():
		snap_blocked = ""
	return best


func overlaps(test: Dictionary) -> bool:
	for row in Workshop.layout:
		if Workshop.overlap(test,row):
			return true
	return false


func attach(body: RigidBody3D,hit: Dictionary) -> void:
	var id: String = body.get_meta("id")
	var row := Workshop.item(id,hit.pos,hit.turn)
	if hit.get("flipped",false): row.flipped = true
	if Workshop.stages < 256 and Workshop.part(row).action() in ["Split","Arm"]:
		row.stage = Workshop.stages
		Workshop.stages += 1
	var first := not hanging
	Workshop.layout.append(row)
	free_parts.remove_child(body)
	body.queue_free()
	selected = Workshop.layout.size() - 1
	rebuild(first)
	show_notice("%s %s" % [Workshop.part(row).title,"hooked to the crane" if first else "attached"],Color("#81ead8"))


func detach(uid: int) -> bool:
	var index := index_of(uid)
	if index < 0:
		return false
	if not is_leaf(uid):
		show_notice("Remove the parts attached to it first",Color("#ff8a70"))
		return false
	var row: Dictionary = Workshop.layout[index]
	var world := rocket.global_transform * Transform3D(Basis(Vector3.UP,row.turn * PI / 2),local_of(row))
	var part := Workshop.part(row)
	Workshop.layout.remove_at(index)
	selected = -1
	rebuild()
	var body := spawn_part(String(row.id),Vector3(world.origin.x,0,world.origin.z))
	body.global_position = world.origin + Vector3(0,.3,0)
	body.rotation.y = world.basis.get_euler().y
	body.set_meta("turn",row.turn)
	if row.get("flipped",false):
		body.set_meta("flipped",true)
		body.get_child(0).rotation.x = PI
	body.linear_velocity = Vector3(0,1.0,0)
	show_notice("%s detached" % part.title,Color("#ffc574"))
	return true


static func pull_velocity(offset: Vector3, mass_kg: float) -> Vector3:
	var effort := clampf(sqrt(mass_kg/1500.0),0,1)
	return (offset*lerpf(16,10,effort)).limit_length(lerpf(22,10,effort))

func carry_step(dt: float) -> void:
	if not carried:
		return
	var camera: Camera3D = player.camera
	var part: RocketPart = Workshop.CATALOG[carried.get_meta("id")]
	var effort := clampf(sqrt(carried.mass/1500.0),0,1)
	var yaw := wrapf(player.rotation.y+grip_yaw-carried.rotation.y,-PI,PI)
	var rate := lerpf(23,13,effort)
	var spin := lerpf(carried.angular_velocity.y,clampf(yaw*10,-6,6),1-exp(-rate*dt))
	carried.angular_velocity = Vector3.UP*spin
	if toss>0: toss_step(dt)
	var centre: Vector3 = grip_centre if toss>0 else (contacts[0]+contacts[1])*.5
	var target := camera.global_position-camera.global_basis.z*carry_distance-camera.global_basis.y*.38
	target -= carried.global_basis*centre
	target.y = maxf(target.y,part.height*K/2+.12)
	var wish := pull_velocity(target-carried.global_position,carried.mass)
	carried.linear_velocity = carried.linear_velocity.lerp(wish,1-exp(-rate*dt))
	if toss>0: return
	snap_hit = best_snap(carried)
	ghost.visible = false
	if not snap_hit.is_empty():
		show_ghost(String(carried.get_meta("id")),snap_hit)


func show_ghost(id: String,hit: Dictionary) -> void:
	if ghost.get_meta("preview_id","") != id:
		ghost.set_meta("preview_id",id)
		for child in ghost.get_children():
			ghost.remove_child(child)
			child.queue_free()
		var model := Workshop.CATALOG[id].model.instantiate() as Node3D
		model.scale = Vector3.ONE * K
		ghost.add_child(model)
		for mesh in model.find_children("*","MeshInstance3D",true,false):
			mesh.material_overlay = ghost_good
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if hit.has("hook"):
		ghost.global_transform = Transform3D(RocketPart.orientation(hit),hook_slot())
	else:
		var local := Transform3D(RocketPart.orientation(hit),(hit.pos - capsule().pos) * K)
		ghost.global_transform = rocket.global_transform * local
	ghost.visible = true


func rescue_lost_parts() -> void:
	for body in free_parts.get_children():
		var floor_y: float = Workshop.CATALOG[body.get_meta("id")].height*K*.5
		if body.global_position.y<floor_y-.035:
			body.global_position.y = floor_y+.005
			body.linear_velocity.y = maxf(0,body.linear_velocity.y)
		if absf(body.global_position.x) > 40 or absf(body.global_position.z) > 40:
			body.global_position = body.get_meta("home") + Vector3(0,3,0)
			body.linear_velocity = Vector3.ZERO


# ---------------------------------------------------------------- stair (gantry)

func begin_tow(hit := Vector3.INF) -> void:
	if on_gantry():
		show_notice("Step off the stair to pull it",Color("#ffc574"))
		return
	towing = true
	var grip: Vector3 = gantry.to_local(hit) if hit.is_finite() else Vector3.ZERO
	contacts = [grip,grip-gantry.global_basis.inverse()*player.camera.global_basis.x*.32]
	tow_offset = player.global_transform.affine_inverse() * gantry.global_transform


func end_tow() -> void:
	towing = false


func tow_step() -> void:
	if not towing:
		return
	if player.global_position.distance_to(gantry.global_position) > 20.0:
		end_tow()
		return
	var goal: Transform3D = player.global_transform * tow_offset
	var delta := goal.origin - gantry.global_position
	delta.y = 0.0
	gantry.linear_velocity = Vector3(delta.x * 7.0,gantry.linear_velocity.y,delta.z * 7.0).limit_length(9.0)
	var yaw := wrapf(goal.basis.get_euler().y - gantry.rotation.y,-PI,PI)
	gantry.angular_velocity = Vector3(0,yaw * 5.0,0)
	gantry.sleeping = false


func on_gantry() -> bool:
	return gantry.carries(player.global_position + Vector3(0,.05,0))


func gantry_step(delta: float) -> void:
	var dir := gantry_input
	if dir == 0.0 and player.active and not console_open and on_gantry():
		dir = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	if dir == 0.0:
		return
	var before: float = gantry.height
	var riding: bool = gantry.over_deck(player.global_position + Vector3(0,.1,0))
	gantry.set_height(before + dir * 1.6 * delta)
	if riding:
		player.position.y += gantry.height - before
	gantry.sleeping = false


# ---------------------------------------------------------------- crane

func near_panel() -> bool:
	return Vector2(player.position.x - PANEL.x,player.position.z - PANEL.z).length() < 3.5


func crane_step(delta: float) -> void:
	var dir := crane_input
	if dir == 0.0 and player.active and not console_open and near_panel():
		dir = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	if dir != 0.0:
		hook_goal = clampf(hook_y + dir * CRANE_SPEED * delta * 1.01,HOOK_MIN,HOOK_MAX)
	for i in 2:
		var pressed := dir*(i*2-1)>0
		switches[i].position.z = move_toward(switches[i].position.z,.378 if pressed else .41,delta*.48)
	var speed := CRANE_SPEED
	if hanging:
		# A drum under load slows down. Never drive the sling through the slab.
		speed *= clampf(1.09/sqrt(1.+rocket.mass/2400.),.42,1.)
		hook_goal = minf(HOOK_MAX,maxf(hook_goal,maxf(needed_hook()-1.14,SLING-rig.lowest_y()+.06)))
	hook_y = move_toward(hook_y,hook_goal,speed * delta)
	readout.text = "HOIST   /   %04.1f m" % hook_y
	hook.position = Vector3(0,hook_y,0)


func move_crane(step: float) -> void:
	hook_goal = clampf(hook_goal + step,HOOK_MIN,HOOK_MAX)


# ---------------------------------------------------------------- input and frame loop

func capture() -> void:
	player.active = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and console_open:
			close_console()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_E and not console_open and orders.nearby():
			orders.open()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_E and not console_open and near_console() and not on_gantry():
			open_console()
			get_viewport().set_input_as_handled()
		elif event.keycode==KEY_N and not console_open and player.active:
			toggle_legs()
		elif event.keycode == KEY_L and not console_open:
			Workshop.toggle_lights()
		elif event.keycode in [KEY_R,KEY_T] and carried and player.active:
			start_toss(event.keycode==KEY_T)


func _unhandled_input(event: InputEvent) -> void:
	if console_open or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				click()
			else:
				end_carry()
				end_tow()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				start_hold()
			else:
				stop_hold()
		elif event.pressed and carried and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			carry_distance = minf(carry_distance + .8,REACH + 3.0)
		elif event.pressed and carried and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			carry_distance = maxf(carry_distance - .8,1.15)


func click() -> void:
	var hit: Dictionary = player.ray(FREE_LAYER | ATTACHED_LAYER | GANTRY_LAYER,REACH + 2.0)
	if hit.is_empty():
		return
	var collider = hit.collider
	if collider is RigidBody3D and collider.get_parent() == free_parts:
		begin_carry(collider,hit.position)
	elif collider == gantry:
		begin_tow(hit.position)
	elif collider == rocket:
		select_part(index_of(uid_from(hit)))


func start_hold() -> void:
	var hit: Dictionary = player.ray(ATTACHED_LAYER,REACH + 4.0)
	var uid := uid_from(hit)
	if uid < 0:
		return
	hold_uid = uid
	hold_time = 0.0
	hold_ready = is_leaf(hold_uid)
	select_part(index_of(hold_uid))
	if not hold_ready:
		show_notice("Remove the parts attached to it first",Color("#ff8a70"))
		ring.color = Color("#ff8a70")
	else:
		ring.color = Color("#4df0df")


func stop_hold() -> void:
	hold_uid = -1
	hold_time = 0.0
	ring.progress = 0.0
	ring.queue_redraw()


func hold_step(delta: float) -> void:
	if hold_uid < 0:
		return
	if uid_from(player.ray(ATTACHED_LAYER,REACH + 4.0)) != hold_uid:
		stop_hold()
		return
	if not hold_ready:
		ring.progress = 1.0
		ring.queue_redraw()
		return
	hold_time += delta
	ring.progress = clampf(hold_time / DETACH_TIME,0.0,1.0)
	ring.queue_redraw()
	if hold_time >= DETACH_TIME:
		var uid := hold_uid
		stop_hold()
		detach(uid)


func toggle_legs() -> void:
	if rig.legs.is_empty():
		show_notice("Attach landing legs to a tank first")
		return
	var down := not bool(rig.legs[0].row.get("deployed",false))
	for leg in rig.legs: leg.row.deployed = down
	show_notice("Landing legs extending" if down else "Landing legs folding")


func near_console() -> bool:
	return Vector2(player.position.x - CONSOLE.x,player.position.z - CONSOLE.z).length() < 4.5


func _physics_process(delta: float) -> void:
	if not console_open:
		carry_step(delta)
		hold_step(delta)
		tow_step()
	rig.step(delta)
	crane_step(delta)
	gantry_step(delta)
	rescue_lost_parts()
	if hanging and rocket.global_position.y < -30.0:
		rebuild(true)


func _process(delta: float) -> void:
	if Navigation.page == "" and not console_open and not tests and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		capture()
	update_cables()
	message_time = maxf(message_time - delta,0.0)
	notice.modulate.a = clampf(message_time,0.0,1.0)
	var line := ""
	if not console_open:
		if orders.nearby():
			line = "E  order parts"
		elif near_console() and not on_gantry():
			line = "E  open the console"
		elif player.reachable_ladder():
			line = "W / S  climb ladder     Space  jump off"
		elif near_panel():
			line = "CRANE   hold Q lower  /  E raise     hook %.1f m" % hook_y
		elif on_gantry():
			line = "STAIR   hold Q lower  /  E raise     deck %.1f m" % gantry.height
		elif towing:
			line = "Pulling the stair   (release LMB to let go)"
	hint.text = line
	var text := ""
	if not console_open and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not carried and not towing:
		var hit: Dictionary = player.ray(FREE_LAYER | ATTACHED_LAYER | GANTRY_LAYER,REACH + 4.0)
		if not hit.is_empty():
			var uid := uid_from(hit)
			if uid >= 0 and index_of(uid) >= 0:
				text = "%s   (hold RMB to detach)" % Workshop.part(Workshop.layout[index_of(uid)]).title
			elif hit.collider == gantry:
				text = "Mobile stair   (hold LMB to pull)"
			elif hit.collider.has_meta("id"):
				text = "%s   (hold LMB to grab)" % Workshop.CATALOG[hit.collider.get_meta("id")].title
	if carried:
		var what: String = Workshop.CATALOG[carried.get_meta("id")].title
		if toss>0:
			text = "Catch!" if caught else "Heads up!"
		elif not snap_hit.is_empty():
			text = "%s   release to %s" % [what,"hook it" if snap_hit.has("hook") else "attach"]
			if snap_hit.has("offset"):
				text = "%s   %03d°    %+.2f m from tank centre    Release to attach" % [what,roundi(snap_hit.turn*90),snap_hit.offset]
		elif snap_blocked != "":
			text = "%s   %s" % [what,snap_blocked]
		elif not hanging:
			text = "%s   %s" % [what,"bring it under the crane hook" if carried.get_meta("id") == "capsule" else "hook a capsule first"]
		else:
			text = "%s   bring it close to a free socket   R turn / T flip / wheel distance" % what
	target_label.text = text
	cross.visible = not console_open
	help_box.visible = not console_open


func show_notice(text: String,color := Color.WHITE) -> void:
	notice.text = text
	notice.add_theme_color_override("font_color",color)
	message_time = 2.6


# ---------------------------------------------------------------- UI

func build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 20
	add_child(canvas)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)
	cross = Control.new()
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)
	var dot := ColorRect.new()
	dot.color = Color(1,1,1,.85)
	dot.size = Vector2(6,6)
	dot.position = Vector2(-3,-3)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.add_child(dot)
	ring.size = Vector2(100,100)
	ring.position = Vector2(-50,-50)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross.add_child(ring)
	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	column.grow_horizontal = Control.GROW_DIRECTION_BOTH
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_bottom = -52
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(column)
	target_label = SetDressing.label(column,"",26)
	hint = SetDressing.label(column,"",26)
	notice = SetDressing.label(column,"",30)
	notice.modulate.a = 0.0
	for label in [target_label,hint,notice]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_outline_color",Color.BLACK)
		label.add_theme_constant_override("outline_size",6)
	help_box = VBoxContainer.new()
	help_box.position = Vector2(24,1040)
	root.add_child(help_box)
	var help := SetDressing.label(help_box,"WASD move   Shift run   Space jump   LMB hold: grab / pull stair   R turn  T flip  Wheel: distance   RMB hold: detach   Q/E: crane or stair   E: terminals   N legs  1-4 emotions  Esc menu",20)
	help.add_theme_color_override("font_outline_color",Color.BLACK)
	help.add_theme_constant_override("outline_size",5)


func build_console_ui() -> void:
	var left := SetDressing.console(self,Vector2(32,32))
	SetDressing.label(left,"CHUBZ   /   ASSEMBLY CONSOLE",30)
	info = SetDressing.label(left,"",22)
	status = SetDressing.label(left,"",20)
	launch = SetDressing.button(left,"Go to launch pad",_launch)
	for pair in [[["Crane  ▲  2 m",move_crane.bind(2.0)],["Crane  ▼  2 m",move_crane.bind(-2.0)]],
			[["Save",save_design],["Load",load_design]],[["Dismantle all",dismantle_all],["Close  (Esc)",close_console]]]:
		var line := HBoxContainer.new()
		left.add_child(line)
		for action in pair:
			var button := SetDressing.button(line,action[0],action[1])
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := SetDressing.console(self,Vector2(1465,32))
	right.add_child(staging)
	staging.setup(self)
	for rows in [left,right]:
		console_ui.append(rows.get_parent().get_parent())
	for canvas in console_ui:
		canvas.visible = false
	refresh()


func open_console() -> void:
	console_open = true
	player.active = false
	if carried:
		end_carry()
	end_tow()
	stop_hold()
	for canvas in console_ui:
		canvas.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	refresh()


func close_console() -> void:
	orders.hide_ui()
	console_open = false
	for canvas in console_ui:
		canvas.visible = false
	capture()


func refresh() -> void:
	if not info:
		return
	staging.properties()
	var mass := 0.0
	var fuel := 0.0
	var thrust := 0.0
	var liftoff := 0.0
	var moment := Vector3.ZERO
	for entry in Workshop.layout:
		var part := Workshop.part(entry)
		var wet := part.dry_mass + part.propellant
		moment += entry.pos * wet
		mass += wet
		fuel += part.propellant
		thrust += part.thrust * entry.limit / 100.0
		if entry.stage == 0:
			liftoff += part.thrust * entry.limit / 100.0 * (-1 if entry.get("flipped",false) else 1)
	var twr := liftoff / (mass * RocketForces.STANDARD_GRAVITY) if fuel else 0.0
	display.text = "%02d PARTS      %d kg      TWR %.2f" % [Workshop.layout.size(),mass,twr]
	info.text = "%s\nMass   %.0f kg    Fuel   %.0f kg\nTotal   %.1f kN    Pad TWR   %.2f\nParts on crane   %d    Hook   %.1f m" % [
		Workshop.part(Workshop.layout[selected]).title if selected >= 0 and selected < Workshop.layout.size() else "All parts",
		mass,fuel,thrust/1000,twr,Workshop.layout.size(),hook_y]
	launch.disabled = not Workshop.valid()
	status.text = "Needs capsule, engine, tank, all joined" if launch.disabled else "Ready" if twr > 1 else "Too heavy for lift-off"
	status.modulate = Color("#ffc574") if launch.disabled or twr <= 1 else Color("#81ead8")


func _launch() -> void:
	if Workshop.valid():
		Navigation.go(Navigation.PAD)


func dismantle_all() -> void:
	var cap := capsule()
	for row in Workshop.layout:
		var world := rocket.global_transform * local_of(row) if not cap.is_empty() else Vector3.ZERO
		var body := spawn_part(String(row.id),Vector3(world.x + randf_range(-1,1),0,world.z + randf_range(-1,1)))
		body.global_position = Vector3(clampf(world.x,-30,30),maxf(world.y,1.0) + .5,clampf(world.z,-30,30))
	Workshop.layout = []
	Workshop.stages = 1
	selected = -1
	rebuild()
	status.text = "Everything is back on the floor"


func save_design(path := "") -> void:
	path = path if path != "" else save_path
	var file := FileAccess.open(path + ".tmp",FileAccess.WRITE)
	status.text = "Save failed"
	if file:
		file.store_string(Workshop.encode())
		file.flush()
		var result := file.get_error()
		file.close()
		if result == OK and DirAccess.rename_absolute(path + ".tmp",path) == OK:
			status.text = "Design saved"


func load_design(path := "") -> void:
	path = path if path != "" else save_path
	if not FileAccess.file_exists(path) or not Workshop.decode(FileAccess.get_file_as_string(path)):
		status.text = "Missing or invalid design"
		return
	selected = -1
	rebuild(true)
	status.text = "Design loaded"
