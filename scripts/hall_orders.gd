extends Node3D
## Parts counter and pneumatic drop station. Only loose stock is dispensed.
const DESK := Vector3(-10,0,15)
const DROP := Vector3(-15,0,15)
const SHEET := preload("res://assets/order_sheet.png")
const ITEMS := ["capsule","chute","shield","lamp","adapter",
	"tank","wide","engine","heavy","ring","wide_ring","brace","ejector","fin","wing","ladder","leg","passenger","cargo","booster","fairing",
	"collar","lounge","taper","titan","quad","titan_ring","aurora"]
signal notice_requested(text: String, tint: Color)
signal close_requested

var hall: HallSession
var ui := CanvasLayer.new()
var status: Label
var beacon := StandardMaterial3D.new()
var busy: float = 0.0
var pending: String = ""
var aim_left: float = 0.0
var aim_from: Vector2 = Vector2.ZERO
var aim_to: Vector2 = Vector2.ZERO
var orderer: int = 0              # online host: peer whose order is pending (0 = local)
# v20 station: the Contracts tab (scripts/contracts.gd)
var tab: String = "parts"
var tabs: Dictionary = {}         # "parts" / "contracts" -> tab Button
var grid: GridContainer
var board: PanelContainer
var board_title: Label
var board_goal: Label
var board_brief: Label
var board_status: Label
var accept_button: Button
var decline_button: Button
var board_revision: int = -1

func _ready() -> void:
	var desk := preload("res://assets/models/dispatch.glb").instantiate()
	desk.position = DESK
	desk.scale = Vector3.ONE*.74
	add_child(desk)
	hall.legend(desk,Vector3(0,2.18,.138),"PARTS   /   02",.25)
	hall.legend(desk,Vector3(0,1.85,.138),"[ E ]    ORDER PARTS",.15,SetDressing.PROMPT)
	var base := StaticBody3D.new()
	add_child(base)
	hall.solid(base,DESK+Vector3.UP*.58,Vector3(3.57,1.16,1.43))
	hall.solid(base,DESK+Vector3(0,1.53,-.25),Vector3(3.46,1.13,.77))
	pipe()
	ui.layer = 9
	ui.visible = false
	add_child(ui)

func pipe() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("#405363")
	steel.metallic = .58
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color("#ee8b2f")
	rim.metallic = .25
	beacon.emission_enabled = true
	beacon.emission = Color("#54e2c3")
	beacon.albedo_color = beacon.emission
	cylinder(2.46,2.46,38.85,26.075,steel,false)
	for y in range(9,45,6):
		cylinder(2.55,2.55,.18,y,rim,false)
	cylinder(2.63,2.46,1.1,6.1,rim,false)
	cylinder(2.69,2.69,.2,5.55,steel,false)
	cylinder(2.665,2.665,.09,5.73,beacon,false)
	cylinder(2.73,2.73,.12,5.37,rim,false)
	var lip := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 2.44
	torus.outer_radius = 2.74
	lip.mesh = torus
	lip.position = DROP+Vector3.UP*5.36
	lip.material_override = rim
	add_child(lip)
	var throat := StandardMaterial3D.new()
	throat.albedo_color = Color("#060f19")
	throat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cylinder(2.395,2.395,5.6,8.16,throat,false)
	cylinder(2.46,2.46,.1,11,throat)
	for n in 16:
		var lock := MeshInstance3D.new()
		var bolt := BoxMesh.new()
		bolt.size = Vector3(.21,.56,.14)
		lock.mesh = bolt
		lock.rotation.y = TAU*n/16.
		lock.position = DROP+Vector3.UP*6.14+lock.basis.z*2.56
		lock.material_override = steel
		add_child(lock)
	hall.legend(self,DROP+Vector3(0,7.53,2.49),"SUPPLY   /   02",.44,Color.WHITE)
	var zone := MeshInstance3D.new()
	var stripe := TorusMesh.new()
	stripe.inner_radius = 2.64
	stripe.outer_radius = 2.8
	zone.mesh = stripe
	zone.scale.y = .12
	zone.position = DROP+Vector3.UP*.014
	zone.material_override = rim
	add_child(zone)

func cylinder(bottom: float, top: float, height: float, y: float, mat: Material, closed := true) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 64
	mesh.cap_bottom = closed
	mesh.cap_top = closed
	var section := MeshInstance3D.new()
	section.position = DROP+Vector3.UP*y
	section.mesh = mesh
	section.material_override = mat
	add_child(section)

func nearby() -> bool:
	return hall.player.global_position.distance_to(DESK)<3.8

func open() -> void:
	aim_left = 0
	if hall.carried:
		hall.end_carry()
	hall.stop_hold()
	hall.end_tow()
	hall.console_open = true
	hall.player.active = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not ui.get_child_count():
		build_catalog()
	ui.visible = true
	show_tab(tab)

func hide_ui() -> void:
	ui.visible = false

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.relative.length_squared()>0:
		aim_left = 0

func _process(_dt: float) -> void:
	if ui.visible and board and board.visible and board_revision != Contracts.revision:
		refresh_board()

func _physics_process(dt: float) -> void:
	if aim_left>0 and hall.player.active:
		aim_left = maxf(0,aim_left-dt)
		var t := smoothstep(0,.42,.42-aim_left)
		hall.player.rotation.y = lerp_angle(aim_from.x,aim_to.x,t)
		hall.player.look_x = lerpf(aim_from.y,aim_to.y,t)
		hall.player.head.rotation.x = hall.player.look_x
	if busy > 0:
		busy = maxf(0,busy-dt)
		if pending!="" and busy<=1.4:
			var id := pending
			var peer := orderer
			pending = ""
			orderer = 0
			if blocked():
				notice_requested.emit("Order cancelled. Clear the orange circle.",Color.WHITE)
				if peer and hall.net:
					hall.net.tell(peer,"Order cancelled. Clear the orange circle.",Color.WHITE)
			else:
				deliver(id)
				if peer and hall.net:
					hall.net.tell(peer,Workshop.CATALOG[id].title+"   /   Delivered at bay 02",SetDressing.SIGN_TEXT)
		if busy == 0:
			beacon.emission = Color("#54e2c3")

func order(id: String) -> void:
	if not ui.visible or not id in Workshop.CATALOG:
		return
	# Online guest: the host decides and dispatches (hall_net act "order").
	if hall.net and hall.net.forward_order(id):
		status.text = "Sending the order to %s..." % Session.player_name(1)
		return
	var refusal := request(id)
	if refusal != "":
		status.text = refusal
		return
	close_requested.emit()
	aim_at_drop()

## Validates and queues a delivery; "" when accepted, otherwise the reason.
## Online the host also calls this for a guest's order (no menu, no aim).
func request(id: String) -> String:
	if not id in Workshop.CATALOG:
		return "Unknown part."
	if busy>0:
		return "Delivery in progress. Please wait."
	if blocked():
		return "Delivery blocked. Clear the orange circle first."
	busy = 1.85
	pending = id
	orderer = 0
	beacon.emission = Color("#ff8c35")
	return ""

## Client side after the host accepted: same beacon and auto-aim as Solo, no spawn.
func accepted() -> void:
	busy = 1.85
	pending = ""
	beacon.emission = Color("#ff8c35")
	close_requested.emit()
	aim_at_drop()

func aim_at_drop() -> void:
	var dir: Vector3 = DROP+Vector3.UP*3.1-hall.player.camera.global_position
	aim_from = Vector2(hall.player.rotation.y,hall.player.look_x)
	aim_to = Vector2(atan2(-dir.x,-dir.z),asin(dir.normalized().y))
	aim_left = .42

func blocked() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var zone := CylinderShape3D.new()
	zone.radius = 2.6
	zone.height = 10.3
	query.shape = zone
	query.transform.origin = DROP+Vector3.UP*5.2
	query.collision_mask = hall.ATTACHED_LAYER | hall.FREE_LAYER | hall.GANTRY_LAYER | 8
	return not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func deliver(id: String) -> void:
	Navigation.sound.release_air()
	var body: RigidBody3D = hall.spawn_part(id,DROP)
	body.position.y += minf(5.2,10.0-Workshop.CATALOG[id].height*hall.K)
	body.reset_physics_interpolation()
	body.linear_velocity = Vector3(0,-6,.62)
	body.angular_velocity = Vector3(0,.68,0)
	notice_requested.emit(Workshop.CATALOG[id].title+"   /   Delivered at bay 02",SetDressing.SIGN_TEXT)

## Tiles of assets/order_sheet.png: the catalog sorted, parts added after v0.0.17
## (v18 cargo) appended, so older icons keep their place (tools/build_order_sheet.gd).
static func sheet_order() -> Array:
	var ids: Array = Workshop.CATALOG.keys()
	ids.erase("cargo")
	ids.sort()
	ids.append("cargo")
	return ids

func surface(fill: String, edge: String) -> StyleBoxFlat:
	return SetDressing.surface(Color(fill),12,Color(edge),2)

func build_catalog() -> void:
	var shade := ColorRect.new()
	shade.color = Color("#030f19ba")
	ui.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var skin := surface("#0c202b","#496570")
	skin.content_margin_left = 36
	skin.content_margin_right = 36
	skin.content_margin_top = 26
	skin.content_margin_bottom = 30
	panel.add_theme_stylebox_override("panel",skin)
	center.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation",19)
	panel.add_child(rows)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation",24)
	rows.add_child(header)
	SetDressing.label(header,"02   /   SUPPLY",25).modulate = Color("#ffb75a")
	SetDressing.label(header,"Parts counter",40).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	SetDressing.button(header,"   Close   [ Esc ]   ",close_requested.emit)
	build_tabs(rows)
	grid = GridContainer.new()
	grid.columns = 5 if ITEMS.size() <= 20 else 6
	grid.add_theme_constant_override("h_separation",15)
	grid.add_theme_constant_override("v_separation",8)
	rows.add_child(grid)
	var ids := sheet_order()
	for id in ITEMS:
		var part: RocketPart = Workshop.CATALOG[id]
		var card := Button.new()
		card.custom_minimum_size = Vector2(260,146)
		card.add_theme_stylebox_override("normal",surface("#173543","#2c4b57"))
		card.add_theme_stylebox_override("hover",surface("#235260","#78e6d6"))
		card.add_theme_stylebox_override("pressed",surface("#127e79","#a7ffeb"))
		card.pressed.connect(order.bind(id))
		grid.add_child(card)
		var tile := AtlasTexture.new()
		tile.atlas = SHEET
		var n := ids.find(id)
		tile.region = Rect2(n%6*320,floori(n/6.)*200,320,200)
		card.icon = tile
		card.expand_icon = true
		card.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		card.add_theme_constant_override("icon_max_width",132)
		var caption := Label.new()
		caption.text = part.title
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.add_theme_font_size_override("font_size",22)
		caption.position = Vector2(0,88)
		caption.size.x = 260
		card.add_child(caption)
		var mass := Label.new()
		mass.text = "%.0f kg   /   %.2f m" % [part.dry_mass+part.propellant,part.height]
		mass.add_theme_font_size_override("font_size",18)
		mass.modulate = Color("#97d4d7")
		mass.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mass.position = Vector2(0,116)
		mass.size.x = 260
		card.add_child(mass)
	build_board(rows)
	status = Label.new()
	rows.add_child(status)
	status.add_theme_font_size_override("font_size",23)
	status.modulate = SetDressing.PROMPT


# ---------------------------------------------------------------- v20 station: contracts

## Parts | Contracts switch under the header (tools/check_orders.gd tells the
## part cards from these buttons by their icons).
func build_tabs(rows: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation",10)
	rows.add_child(bar)
	for pair in [["parts","   Parts   "],["contracts","   Contracts   "]]:
		var button := Button.new()
		button.text = pair[1]
		button.toggle_mode = true
		button.add_theme_font_size_override("font_size",22)
		button.add_theme_stylebox_override("normal",surface("#10293a","#2c4b57"))
		button.add_theme_stylebox_override("hover",surface("#1b4050","#78e6d6"))
		button.add_theme_stylebox_override("pressed",surface("#127e79","#a7ffeb"))
		button.pressed.connect(show_tab.bind(pair[0]))
		bar.add_child(button)
		tabs[pair[0]] = button
	var hint := Label.new()
	hint.add_theme_font_size_override("font_size",18)
	hint.modulate = Color("#97d4d7")
	hint.text = "     New: delivery contracts"
	bar.add_child(hint)

func show_tab(name: String) -> void:
	tab = name if name in ["parts","contracts"] else "parts"
	if not grid:
		return
	grid.visible = tab=="parts"
	board.visible = tab=="contracts"
	for key in tabs:
		tabs[key].set_pressed_no_signal(key==tab)
	if tab=="parts":
		status.text = "Select a part to deliver it through the chute."
	else:
		refresh_board()

func build_board(rows: VBoxContainer) -> void:
	board = PanelContainer.new()
	var skin := surface("#173543","#2c4b57")
	skin.content_margin_left = 34
	skin.content_margin_right = 34
	skin.content_margin_top = 24
	skin.content_margin_bottom = 26
	board.add_theme_stylebox_override("panel",skin)
	board.custom_minimum_size = Vector2(1100,560)
	board.visible = false
	rows.add_child(board)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation",14)
	board.add_child(lines)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 14)
	lines.add_child(choices)
	var small := Label.new()
	small.text = "ROUTES"
	small.add_theme_font_size_override("font_size",18)
	small.modulate = Color("#ffb75a")
	choices.add_child(small)
	for i in Contracts.LIST.size():
		var route := Button.new()
		route.text = Contracts.LIST[i].client.trim_suffix(" Station")
		route.toggle_mode = true
		route.custom_minimum_size = Vector2(192, 40)
		route.add_theme_font_size_override("font_size", 20)
		route.add_theme_stylebox_override("pressed", surface("#127e79", "#a7ffeb"))
		route.pressed.connect(select_route.bind(i))
		routes.append(route)
		choices.add_child(route)
	board_title = Label.new()
	board_title.add_theme_font_size_override("font_size",44)
	lines.add_child(board_title)
	board_goal = Label.new()
	board_goal.add_theme_font_size_override("font_size",25)
	board_goal.modulate = SetDressing.PROMPT
	lines.add_child(board_goal)
	board_brief = Label.new()
	board_brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	board_brief.custom_minimum_size = Vector2(1030,0)
	board_brief.add_theme_font_size_override("font_size",22)
	board_brief.modulate = Color("#cfe6e4")
	lines.add_child(board_brief)
	var terms := Label.new()
	terms.text = "Crates: wait on the launch pad once you take the contract. Load them into a G-01 Cargo Bay.\nSet both crates on the ground within 120 m of the pad centre. Fuel at each station is free.\nSaved Rockets: choose Hopper XL for long routes or Polar Express for Polar Cap."
	terms.add_theme_font_size_override("font_size",19)
	terms.modulate = Color("#97d4d7")
	lines.add_child(terms)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lines.add_child(spacer)
	board_status = Label.new()
	board_status.add_theme_font_size_override("font_size",24)
	lines.add_child(board_status)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation",16)
	lines.add_child(buttons)
	accept_button = Button.new()
	accept_button.custom_minimum_size = Vector2(260,52)
	accept_button.add_theme_font_size_override("font_size",24)
	accept_button.add_theme_stylebox_override("normal",surface("#127e79","#a7ffeb"))
	accept_button.add_theme_stylebox_override("hover",surface("#19a39c","#d9fff6"))
	accept_button.add_theme_stylebox_override("disabled",surface("#1b3440","#2c4b57"))
	accept_button.pressed.connect(accept_contract)
	buttons.add_child(accept_button)
	decline_button = Button.new()
	decline_button.custom_minimum_size = Vector2(260,52)
	decline_button.add_theme_font_size_override("font_size",24)
	decline_button.add_theme_stylebox_override("normal",surface("#3a2320","#a0573c"))
	decline_button.add_theme_stylebox_override("hover",surface("#57302a","#ffb08a"))
	decline_button.add_theme_stylebox_override("disabled",surface("#1b3440","#2c4b57"))
	decline_button.pressed.connect(decline_contract)
	buttons.add_child(decline_button)

var routes: Array[Button] = []
var selected_route := 0

func select_route(index: int) -> void:
	selected_route = index
	refresh_board()


func offered() -> Dictionary:
	return Contracts.LIST[selected_route]

func refresh_board() -> void:
	if Contracts.revision != board_revision and not Contracts.current().is_empty():
		selected_route = Contracts.LIST.find(Contracts.current())
	board_revision = Contracts.revision
	for i in routes.size():
		routes[i].set_pressed_no_signal(i == selected_route)
	var c := offered()
	var mine: bool = Contracts.current().get("id",&"")==c.id
	var state := Contracts.status() if mine else Contracts.IDLE
	var done := Contracts.times_done(c.id)
	board_title.text = "%s   ·   %s" % [c.title,c.client]
	board_goal.text = c.goal
	board_brief.text = c.brief
	var guest := Session.is_client()
	match state:
		Contracts.ACTIVE:
			board_status.text = "ACCEPTED  ·  set both crates down within 120 m of the pad centre"
			board_status.modulate = SetDressing.READY
		Contracts.COMPLETE:
			board_status.text = "DELIVERED  ·  the station says thanks. Take it again?"
			board_status.modulate = SetDressing.HATCH_OPEN
		_:
			board_status.text = "OPEN  ·  drop %s first" % Contracts.current().title if Contracts.active() else "OPEN"
			board_status.modulate = Color("#cfe6e4")
	if done>0:
		board_status.text += "     (done %d×)" % done
	accept_button.text = "Accepted" if state==Contracts.ACTIVE else ("Accept again" if state==Contracts.COMPLETE else "Accept")
	decline_button.text = "Drop contract" if state!=Contracts.IDLE else "Decline"
	accept_button.disabled = guest or Contracts.active()
	decline_button.disabled = guest or state==Contracts.IDLE
	status.text = "The host picks the contract. You see it here and in flight." if guest else "Accept a contract, then fly it. The goal shows at the top of the flight screen."

func accept_contract() -> void:
	var refusal := Contracts.accept(offered().id)
	if refusal!="":
		status.text = refusal
		return
	refresh_board()
	notice_requested.emit("Contract accepted   /   %s" % offered().goal,SetDressing.SIGN_TEXT)

func decline_contract() -> void:
	var refusal := Contracts.decline()
	if refusal!="":
		status.text = refusal
		return
	refresh_board()
	status.text = "Contract dropped. The crew will survive. Probably."
