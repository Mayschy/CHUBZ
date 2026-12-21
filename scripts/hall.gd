class_name HallSession
extends Node3D
## Coordinates first-person assembly, controls and interaction in the physical hall.
## Workshop.layout owns the design. One rigid assembly hangs from the crane.

const HALL_MODEL := "res://assets/models/assembly_hall.glb"
const Gantry := preload("res://scripts/hall_gantry.gd")
const K := 2.0
const INNER := 35.2               # inner wall line for collisions
const HOOK_MIN := 3.0
const HOOK_MAX := 43.0
const SLING := 3.0                # hook point above the capsule centre
const CRANE_SPEED := 3.0
const TOSS_TIME := .48
const REACH := 8.0
const SNAP := 3.2                 # world metres
const DETACH_TIME := .6
const FLOOR_LAYER := 1
const ATTACHED_LAYER := 2
const FREE_LAYER := 4
const RAIL_LAYER := 16
const GANTRY_LAYER := 32
const ROWS := [["engine","heavy","tank","wide","adapter","booster"],["capsule","passenger","chute","shield","ring","wide_ring"],
	["brace","ejector","fin","wing","lamp","fairing"]]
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

var player := preload("res://scripts/hall_player.gd").new()
var gantry := Gantry.new()
var hook := AnimatableBody3D.new()
var rocket := RigidBody3D.new()
var rig := preload("res://scripts/parts/hardware.gd").new()
var hook_y: float = 12.0
var hook_goal: float = 12.0
var crane_input: float = 0.0            # test hook: -1 / +1 overrides Q / E at the panel
var gantry_input: float = 0.0           # test hook for the stair height
var free_parts := Node3D.new()
var ghost := Node3D.new()
var site: Node
var selected: int = -1
var carried: RigidBody3D
var carry_distance: float = 2.3
var contacts := [Vector3.ZERO,Vector3.ZERO]
var toss: float = 0.0
var caught: bool = false
var snap_hit: Dictionary = {}
var snap_blocked: String = ""
var towing: bool = false
var hold_uid: int = -1
var console_open: bool = false
var orders := preload("res://scripts/hall_orders.gd").new()
var switches: Array[MeshInstance3D] = []
var message_time: float = 0.0
var highlight := StandardMaterial3D.new()
var ghost_good := StandardMaterial3D.new()
var info: Label
var status: Label
var launch: Button
var staging := preload("res://scripts/staging.gd").new()
var hint: Label
var target_label: Label
var notice: Label
var ring := Ring.new()
var cross: Control
var help_box: VBoxContainer
var tests: bool = false
var hanging: bool = false
## Online play only (scripts/net/hall_net.gd); null in Solo.
var net: Node = null
## v18 cargo: crates, the cargo corner and the G-01 doors and beams (scripts/cargo/cargo_yard.gd).
var cargo: Node = null

var grip := preload("res://scripts/hall_grip.gd").new()
var crane := preload("res://scripts/hall_crane.gd").new()
var assembly := preload("res://scripts/hall_assembly.gd").new()
var console_panel := preload("res://scripts/hall_console_panel.gd").new()


## Draws the hold-to-detach progress around the reticle.
class Ring extends Control:
	var progress := 0.0
	var color := SetDressing.HOLD_RING

	func _draw() -> void:
		var center := size / 2
		if progress<=0: return
		if progress > 0.0:
			draw_arc(center,38,-PI/2,-PI/2 + TAU*progress,48,color,7.0,true)


var social

func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	site = SetDressing.sky(self,true,2.2,HALL_MODEL)
	for component in [grip, crane, assembly, console_panel]:
		component.hall = self
		add_child(component)
	grip.notice_requested.connect(show_notice)
	assembly.notice_requested.connect(show_notice)
	assembly.selection_requested.connect(select_part)
	console_panel.capture_requested.connect(capture)
	orders.hall = self
	orders.notice_requested.connect(show_notice)
	orders.close_requested.connect(close_console)
	gantry.site = site
	player.grip = grip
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
	console_panel.build_console_model()
	crane.build_crane()
	gantry.position = Vector3(-12.5,0,7)
	add_child(gantry)
	assembly.sanitize()
	hook_y = clampf(crane.needed_hook(),12.0,HOOK_MAX)
	hook_goal = hook_y
	hook.position = Vector3(0,hook_y,0)
	assembly.rebuild(true)
	assembly.spawn_all()
	add_child(player)
	player.respawn()
	var mirror := preload("res://scripts/hall_mirror.gd").new()
	mirror.player = player
	add_child(mirror)
	build_hud()
	console_panel.build_console_ui()
	add_child(orders)
	cargo = preload("res://scripts/cargo/cargo_yard.gd").new()
	cargo.hall = self
	add_child(cargo)
	capture()
	if Session.online():
		net = preload("res://scripts/net/hall_net.gd").new()
		net.hall = self
		add_child(net)
	social = preload("res://scripts/social/actions.gd").new()
	add_child(social)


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
	# Planks and runners of every pallet: two MultiMeshes instead of ~240 nodes
	# (each was a draw call, again in every shadow-casting light's pass).
	var planks: Array[Transform3D] = []
	var runners: Array[Transform3D] = []
	for r in ROWS.size():
		for i in ROWS[r].size():
			for copy in 2:
				var x := slot_x(i,copy,r)
				var size := Vector3(5.2,.16,5.2) if r < 2 else Vector3(4.2,.16,4.2)
				# Rows with six bays use narrower pallets so every bay keeps a walkway gap.
				size.x = minf(size.x,bay_width(r) - 2 * copy_offset(r) - 1.2)
				solid(supports,Vector3(x,.1475,ROW_Z[r]),Vector3(size.x,.295,size.z))
				for k in 5:
					planks.append(Transform3D(Basis.from_scale(Vector3(size.x,.05,size.z / 5 - .12)),
						Vector3(x,.27,ROW_Z[r] - size.z / 2 + size.z / 10 + k * size.z / 5)))
				for k in 3:
					runners.append(Transform3D(Basis.from_scale(Vector3(.18,.22,size.z)),
						Vector3(x - size.x / 2 + .2 + k * (size.x - .4) / 2,.12,ROW_Z[r])))
			var sign := Label3D.new()
			var id: String = ROWS[r][i]
			sign.text = Workshop.CATALOG[id].title
			sign.font_size = 96
			sign.pixel_size = .005
			sign.visibility_range_end = 19
			sign.visibility_range_end_margin = 3
			sign.outline_size = 14
			sign.position = Vector3(slot_x(i,0.5,r),(Workshop.CATALOG[id].height * K + 1.8) if r < 2 else 4.2,ROW_Z[r])
			sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			add_child(sign)
	for batch in [[planks,pallet],[runners,frame]]:
		var list: Array = batch[0]
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = BoxMesh.new()
		multi.instance_count = list.size()
		for n in list.size():
			multi.set_instance_transform(n,list[n])
		var view := MultiMeshInstance3D.new()
		view.multimesh = multi
		view.material_override = batch[1]
		add_child(view)


## Five bays per row are 13 m apart; a row with more bays shares the same 65 m span.
func bay_width(row: int) -> float:
	return 65.0 / ROWS[row].size()


func copy_offset(row: int) -> float:
	return 3.1 if ROWS[row].size() <= 5 else 2.6


func slot_x(i: int,copy: float,row := 0) -> float:
	return (i - (ROWS[row].size() - 1) / 2.0) * bay_width(row) + (copy - .5) * 2 * copy_offset(row)


func slot_position(row: int,i: int,copy: int) -> Vector3:
	return Vector3(slot_x(i,copy,row),.3,ROW_Z[row])


func legend(parent: Node3D, at: Vector3, caption: String, size: float, color := SetDressing.SIGN_TEXT) -> Label3D:
	var text := Label3D.new()
	text.position = at
	text.text = caption
	text.modulate = color
	text.font_size = 72
	text.pixel_size = size/72
	text.outline_size = 0
	parent.add_child(text)
	return text


func select_part(index: int) -> void:
	selected = index
	var uid: int = Workshop.layout[index].uid if index >= 0 and index < Workshop.layout.size() else -999
	for holder in rocket.get_children():
		if holder is CollisionShape3D:
			continue
		for mesh in holder.find_children("*","MeshInstance3D",true,false):
			mesh.material_overlay = highlight if holder.get_meta("uid",-1) == uid else null
	console_panel.refresh()


func record(_snapshot: Array) -> void:
	pass


func focus() -> void:
	pass


# ---------------------------------------------------------------- input and frame loop


func capture() -> void:
	player.active = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if net and net.client_event(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and console_open:
			console_panel.close_console()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_E and not console_open and orders.nearby():
			orders.open()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_E and not console_open and console_panel.near_console() and not crane.on_gantry():
			console_panel.open_console()
			get_viewport().set_input_as_handled()
		elif event.keycode==KEY_N and not console_open and player.active:
			assembly.toggle_legs()
		elif event.keycode == KEY_L and not console_open:
			Workshop.toggle_lights()
		elif event.keycode in [KEY_R,KEY_T] and carried and player.active:
			grip.start_toss(event.keycode==KEY_T)


func _unhandled_input(event: InputEvent) -> void:
	if console_open or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				click()
			else:
				grip.end_carry()
				grip.end_tow()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				assembly.start_hold()
			else:
				assembly.stop_hold()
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
		grip.begin_carry(collider,hit.position)
	elif collider == gantry:
		grip.begin_tow(hit.position)
	elif collider == rocket:
		select_part(assembly.index_of(assembly.uid_from(hit)))


func _physics_process(delta: float) -> void:
	if not console_open:
		grip.carry_step(delta)
		assembly.hold_step(delta)
		grip.tow_step()
	rig.step(delta)
	crane.crane_step(delta)
	crane.gantry_step(delta)
	assembly.rescue_lost_parts()
	if hanging and rocket.global_position.y < -30.0:
		assembly.rebuild(true)


func _process(delta: float) -> void:
	if Navigation.page == "" and not console_open and not tests and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not (net and net.waiting()):
		capture()
	crane.update_cables()
	message_time = maxf(message_time - delta,0.0)
	notice.modulate.a = clampf(message_time,0.0,1.0)
	var line := ""
	if not console_open:
		if orders.nearby():
			line = "E  order parts"
		elif console_panel.near_console() and not crane.on_gantry():
			line = "E  open the console"
		elif player.reachable_ladder():
			line = "W / S  climb ladder     Space  jump off"
		elif crane.near_panel():
			line = "CRANE   hold Q lower  /  E raise     hook %.1f m" % hook_y
		elif crane.on_gantry():
			line = "STAIR   hold Q lower  /  E raise     deck %.1f m" % gantry.height
		elif towing:
			line = "Pulling the stair   (release LMB to let go)"
	hint.text = line
	var text := ""
	if not console_open and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not carried and not towing:
		var hit: Dictionary = player.ray(FREE_LAYER | ATTACHED_LAYER | GANTRY_LAYER,REACH + 4.0)
		if not hit.is_empty():
			var uid := assembly.uid_from(hit)
			# v19: LMB grabs within REACH + 2 (click, hall_net); RMB detaches within REACH + 4.
			var grab := player.camera.global_position.distance_to(hit.position) <= REACH + 2.0
			if uid >= 0 and assembly.index_of(uid) >= 0:
				text = "%s   (hold RMB to detach)" % Workshop.part(Workshop.layout[assembly.index_of(uid)]).title
			elif hit.collider == gantry and grab:
				text = "Mobile stair   (hold LMB to pull)"
			elif hit.collider.has_meta("id") and grab:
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
	cross.visible = not console_open and not (social and social.wheel)
	help_box.visible = not console_open and not (social and social.wheel)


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
	var help := SetDressing.label(help_box,"WASD move   Shift run   Space jump   LMB hold: grab / pull stair   R turn  T flip  Wheel: distance   RMB hold: detach   Q/E: crane or stair   E: terminals   N legs  1-6 kit  B gestures  Esc menu",20)
	help.add_theme_color_override("font_outline_color",Color.BLACK)
	help.add_theme_constant_override("outline_size",5)


# Public entry points used by the workshop, staging editor and scene checks.


func hand_point(index: int) -> Vector3:
	return grip.hand_point(index)


func start_toss(flip: bool) -> void:
	grip.start_toss(flip)


func begin_carry(body: RigidBody3D,hit := Vector3.INF) -> void:
	grip.begin_carry(body, hit)


func end_carry() -> void:
	grip.end_carry()


func begin_tow(hit := Vector3.INF) -> void:
	grip.begin_tow(hit)


func end_tow() -> void:
	grip.end_tow()


func hook_slot() -> Vector3:
	return crane.hook_slot()


func on_gantry() -> bool:
	return crane.on_gantry()


func move_crane(step: float) -> void:
	crane.move_crane(step)


func capsule() -> Dictionary:
	return assembly.capsule()


func local_of(row: Dictionary) -> Vector3:
	return assembly.local_of(row)


func tree() -> Dictionary:
	return assembly.tree()


func is_leaf(uid: int) -> bool:
	return assembly.is_leaf(uid)


func index_of(uid: int) -> int:
	return assembly.index_of(uid)


func rebuild(reset := false) -> void:
	assembly.rebuild(reset)


func spawn_part(id: String,base: Vector3) -> RigidBody3D:
	return assembly.spawn_part(id, base)


func free_count() -> int:
	return assembly.free_count()


func best_snap(body: Node3D) -> Dictionary:
	return assembly.best_snap(body)


func detach(uid: int) -> bool:
	return assembly.detach(uid)


func show_ghost(id: String,hit: Dictionary) -> void:
	assembly.show_ghost(id, hit)


func start_hold() -> void:
	assembly.start_hold()


func stop_hold() -> void:
	assembly.stop_hold()


func hold_step(delta: float) -> void:
	assembly.hold_step(delta)


func toggle_legs() -> void:
	assembly.toggle_legs()


func near_console() -> bool:
	return console_panel.near_console()


func open_console() -> void:
	console_panel.open_console()


func close_console() -> void:
	console_panel.close_console()


func refresh() -> void:
	console_panel.refresh()


func _launch() -> void:
	console_panel._launch()


func dismantle_all() -> void:
	console_panel.dismantle_all()


func save_design(path := "") -> void:
	console_panel.save_design(path)


func load_design(path := "") -> void:
	console_panel.load_design(path)


static func pull_velocity(offset: Vector3, mass_kg: float) -> Vector3:
	return preload("res://scripts/hall_grip.gd").pull_velocity(offset,mass_kg)
