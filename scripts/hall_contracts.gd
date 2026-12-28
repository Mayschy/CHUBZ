extends Node3D
## Contracts terminal: a standing console that shows the running contract to the whole hall
## and opens the window where the host picks one. The state itself lives in contracts.gd.

const DESK := HallSession.BOARD
const Desk = preload("res://scripts/ui/desk_kit.gd")
const Still = preload("res://scripts/ui/still.gd")
const Screen = preload("res://scripts/ui/world_screen.gd")
const Route = preload("res://scripts/ui/route_picture.gd")
signal notice_requested(text: String, tint: Color)
signal close_requested

var hall: HallSession
var ui := CanvasLayer.new()
var screen: Screen
var slip: Node3D                  # printed sheet, out while a contract runs
var slip_lamp: StandardMaterial3D
var slip_out: float = 0.0
var status: Label
var places: Control               # the six sites, for the contract that builds the base
var board: Control
var board_title: Label
var board_goal: Label
var board_brief: Label
var board_terms: Label
var board_status: Label
var career_line: Label
var accept_button: Button
var decline_button: Button
var routes: Array[Button] = []
var states: Array[Label] = []
var still: Still
var selected_route := 0
var career: Control                # career_board.gd in Career, null in Creative
var board_revision: int = -1
var screen_revision: int = -1


func _ready() -> void:
	var console := SiteModel.new().build("contracts_terminal",Color("#5b646b"))
	console.position = DESK
	add_child(console)
	slip = console.find_child("Slip",true,false)
	var lamp: MeshInstance3D = console.find_child("SlipLamp",true,false)
	slip_lamp = lamp.get_surface_override_material(0)
	screen = Screen.new(Vector2(2.42,1.40),Vector2i(1210,700),paint_screen)
	screen.position = DESK+Vector3(0,1.98,-.06)+Vector3(0,.0,.053).rotated(Vector3.RIGHT,deg_to_rad(-9.))
	screen.rotation.x = deg_to_rad(-9.)
	add_child(screen)
	ui.layer = 9
	ui.visible = false
	add_child(ui)
	slip_out = float(Contracts.active())
	refresh_screen()


func nearby() -> bool:
	return hall.player.global_position.distance_to(DESK)<3.8


func open() -> void:
	Desk.sit(hall)
	if not board: build_window()
	ui.visible = true
	board_revision = -1
	if career: career.picked = &""
	refresh_board()


func hide_ui() -> void:
	ui.visible = false


func _process(dt: float) -> void:
	if screen_revision!=Contracts.revision: refresh_screen()
	if ui.visible and board_revision!=Contracts.revision: refresh_board()
	var goal := float(Contracts.active())
	if slip_out!=goal:
		slip_out = move_toward(slip_out,goal,dt*1.4)
		_slip()


func _slip() -> void:
	slip.visible = slip_out>0.
	slip.position.y = 1.30-.27*(1.-slip_out)
	var on := Contracts.active()
	slip_lamp.albedo_color = Color("#ffa32e") if on else Color("#4b4130")
	slip_lamp.emission_energy_multiplier = 3. if on else 0.


# ---------------------------------------------------------------- the screen in the hall


func refresh_screen() -> void:
	screen_revision = Contracts.revision
	screen.show_state([Contracts.revision,Session.career])
	_slip()


## Deliveries and repairs of the career book, "" outside Career and for guests.
static func career_text() -> String:
	if not Session.career or Session.is_client(): return ""
	var book := Contracts._own()
	var total := 0
	for id in book.done: total += int(book.done[id])
	return "%d contracts   ·   %d repairs" % [total,int(book.get("repairs",0))]


func paint_screen(c: Control) -> void:
	var plain := ThemeDB.fallback_font
	var bold := SetDressing.font("bold")
	var heavy := SetDressing.font("heavy")
	var now := Contracts.current()
	c.draw_rect(Rect2(Vector2.ZERO,c.size),Color("#0c1a22"))
	c.draw_rect(Rect2(0,0,1210,86),Color("#13303c"))
	if now.is_empty():
		c.draw_circle(Vector2(56,43),14,Color("#48616b"))
		c.draw_string(heavy,Vector2(90,60),"NO CONTRACT",HORIZONTAL_ALIGNMENT_LEFT,-1,44,Desk.WARM)
		var y := 150.
		if Session.career: _paint_clients(c)
		for row in Contracts.LIST if not Session.career else []:
			c.draw_string(bold,Vector2(42,y+30),row.client,HORIZONTAL_ALIGNMENT_LEFT,620,36,Desk.WARM)
			c.draw_string(plain,Vector2(700,y+30),Route.distance_text(row),HORIZONTAL_ALIGNMENT_RIGHT,210,34,Desk.MUTED)
			var done := Contracts.times_done(row.id)
			c.draw_string(plain,Vector2(930,y+30),"done %d×" % done if done else "open",HORIZONTAL_ALIGNMENT_RIGHT,240,34,Desk.TEAL if done else Desk.MUTED)
			c.draw_rect(Rect2(42,y+48,1128,1.5),Color("#1f3b47"))
			y += 74.
	else:
		var done := Contracts.status()==Contracts.COMPLETE
		var tint := Desk.TEAL if done else Desk.AMBER
		c.draw_circle(Vector2(56,43),14,tint)
		c.draw_string(heavy,Vector2(90,60),("DELIVERED" if now.get("kind","delivery")=="delivery" else "DONE") if done else "IN PROGRESS",HORIZONTAL_ALIGNMENT_LEFT,-1,44,tint)
		c.draw_string(heavy,Vector2(42,190),now.title,HORIZONTAL_ALIGNMENT_LEFT,1126,84,Desk.WARM)
		c.draw_string(bold,Vector2(44,260),now.client,HORIZONTAL_ALIGNMENT_LEFT,700,42,tint)
		c.draw_string(bold,Vector2(770,260),Route.distance_text(now),HORIZONTAL_ALIGNMENT_RIGHT,398,42,Desk.MUTED)
		c.draw_multiline_string(plain,Vector2(44,336),now.goal,HORIZONTAL_ALIGNMENT_LEFT,1120,38,2,Color("#c3cfce"))
		c.draw_rect(Rect2(44,412,1122,12),Color("#1c3642"))
		c.draw_rect(Rect2(44,412,1122. if done else 36.,12),tint)
		c.draw_string(plain,Vector2(44,472),_foot(now,done),HORIZONTAL_ALIGNMENT_LEFT,1120,34,Desk.MUTED)
	c.draw_rect(Rect2(0,562,1210,138),Color("#13303c"))
	c.draw_string(heavy,Vector2(42,622),"[ E ]   CONTRACTS",HORIZONTAL_ALIGNMENT_LEFT,-1,42,Desk.AMBER)
	var book := career_text()
	# The printed slip stands in front of the lower corner while a contract runs.
	if Session.career: c.draw_string(heavy,Vector2(560,622 if now.is_empty() else 58),"BALANCE   "+Career.cash(Career.money()),HORIZONTAL_ALIGNMENT_RIGHT,610,36,Desk.WARM)
	if book!="" and now.is_empty(): c.draw_string(bold,Vector2(560,668),book,HORIZONTAL_ALIGNMENT_RIGHT,610,30,Desk.WARM)


## Career, nothing accepted: who has work, how well they know us.
func _paint_clients(c: Control) -> void:
	var plain := ThemeDB.fallback_font
	var bold := SetDressing.font("bold")
	var y := 146.
	var step := 396./Career.CLIENTS.size()
	for client in Career.CLIENTS:
		var who: Dictionary = Career.CLIENTS[client]
		var ready: Array = Contracts.offers(client).filter(func(row): return Contracts.lock(row)=="")
		var on := not ready.is_empty()
		c.draw_string(bold,Vector2(42,y+30),who.name,HORIZONTAL_ALIGNMENT_LEFT,280,36,Desk.WARM if on else Color("#48616b"))
		c.draw_string(plain,Vector2(330,y+30),who.place,HORIZONTAL_ALIGNMENT_LEFT,380,32,Desk.MUTED if on else Color("#48616b"))
		c.draw_string(plain,Vector2(690,y+30),"level %d" % Career.level(client),HORIZONTAL_ALIGNMENT_RIGHT,200,32,Desk.MUTED if on else Color("#48616b"))
		c.draw_string(bold,Vector2(900,y+30),"%d open" % ready.size() if on else "no work yet",HORIZONTAL_ALIGNMENT_RIGHT,270,32,Desk.TEAL if on else Color("#48616b"))
		c.draw_rect(Rect2(42,y+step-13.,1128,1.5),Color("#1f3b47"))
		y += step


static func _foot(now: Dictionary, done: bool) -> String:
	if not now.has("pay"): return "Crates are home. Take it again?" if done else "Two crates wait on the launch pad."
	if done: return "Paid. The next one is on the list."
	var where := {"flight": "Nothing to load. Just fly.", "delivery": "%s crates wait on the launch pad." % ("Six" if CareerJobs.crates(now)>2 else "Two"),
		"passenger": "One passenger waits at %s." % CareerJobs.place(now.from)}
	if Session.online() and Session.players.size()>1: return "Pays %s.   Each friend aboard at the landing: 10%% more pay, 25%% more reputation." % Career.cash(now.pay)
	return "Pays %s.   %s" % [Career.cash(now.pay),where.get(now.kind,("Two crates wait at %s." if CareerJobs.crates(now)>1 else "One crate waits at %s.") % CareerJobs.place(now.from))]


# ---------------------------------------------------------------- the window


func build_window() -> void:
	var rows := Desk.window(ui,Vector2(1560,900),"03","Contracts",close_requested.emit)
	career_line = Desk.text(rows.get_node("Header"),"",20,Desk.MUTED)
	rows.get_node("Header").move_child(career_line,2)
	if Session.career:
		career = preload("res://scripts/career_board.gd").new()
		rows.add_child(career)
		board = career
		status = Desk.text(rows,"",20,Desk.MUTED)
		career.hint = status
		career.balance = career_line
		career_line.add_theme_font_size_override("font_size",26)
		career_line.add_theme_color_override("font_color",Desk.AMBER)
		career.accepted.connect(func(goal): notice_requested.emit("Contract accepted   /   %s" % goal,SetDressing.SIGN_TEXT))
		accept_button = career.accept_button
		decline_button = career.decline_button
		board_title = career.title
		board_goal = career.goal
		board_status = career.state
		return
	board = HBoxContainer.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.add_theme_constant_override("separation",34)
	rows.add_child(board)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 470
	left.add_theme_constant_override("separation",8)
	board.add_child(left)
	for i in Contracts.LIST.size(): _row(left,i)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation",12)
	board.add_child(right)
	var frame := Control.new()
	frame.custom_minimum_size = Vector2(988,300)
	right.add_child(frame)
	still = Still.new(Control.new())
	frame.add_child(still)
	right.add_child(Desk.gap(2))
	board_title = Desk.text(right,"",38,Desk.WARM,"bold")
	board_goal = Desk.text(right,"",24,Desk.AMBER)
	board_brief = Desk.text(right,"",21,Color("#c3cfce"))
	board_brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	board_brief.custom_minimum_size = Vector2(980,88)
	board_terms = Desk.text(right,"Crates wait on the launch pad once you take the contract. Load them into a G-01 Cargo Bay.\nSet both down within 800 m of the pad centre or the flag. Fuel at the stations is free.\nSaved Rockets: Hopper XL for long routes, Polar Express for Polar Cap, Kryos Express for Kryos.",18,Desk.MUTED)
	board_terms.add_theme_constant_override("line_spacing",4)
	places = preload("res://scripts/ui/site_picker.gd").new(988.0)
	places.said.connect(func(text): status.text = text)
	right.add_child(places)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation",16)
	right.add_child(foot)
	board_status = Desk.text(foot,"",22,Desk.WARM,"bold")
	board_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	decline_button = Desk.button(foot,"Drop contract",22)
	decline_button.custom_minimum_size = Vector2(210,58)
	decline_button.pressed.connect(decline_contract)
	accept_button = Desk.button(foot,"Accept",24,"go")
	accept_button.custom_minimum_size = Vector2(230,58)
	accept_button.pressed.connect(accept_contract)
	status = Desk.text(rows,"",20,Desk.MUTED)


func _row(parent: Node, i: int) -> void:
	var c: Dictionary = Contracts.LIST[i]
	var button := Desk.button(parent,"",22,"list")
	button.toggle_mode = true
	button.custom_minimum_size.y = 104
	button.pressed.connect(select_route.bind(i))
	routes.append(button)
	var crates := []
	for kind in c.need: crates.append(Goods.list({kind:c.need[kind]}))
	for row in [[c.client,25,Desk.WARM,"bold",18],["%s   ·   %s" % [Route.distance_text(c)," + ".join(crates) if crates else "nothing to carry"],19,Desk.MUTED,"",58]]:
		var line := Desk.text(button,row[0],row[1],row[2],row[3])
		line.position = Vector2(24,row[4])
	var state := Desk.text(button,"",18,Desk.MUTED,"bold")
	state.position = Vector2(250,60)
	state.size.x = 200
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	states.append(state)


func select_route(index: int) -> void:
	selected_route = index
	refresh_board()


func offered() -> Dictionary:
	return Contracts.LIST[selected_route]


func refresh_board() -> void:
	if career:
		board_revision = Contracts.revision
		career.refresh()
		return
	if Contracts.revision!=board_revision and not Contracts.current().is_empty():
		selected_route = Contracts.LIST.find(Contracts.current())
	board_revision = Contracts.revision
	var running := String(Contracts.current().get("id",""))
	for i in routes.size():
		routes[i].set_pressed_no_signal(i==selected_route)
		var row: Dictionary = Contracts.LIST[i]
		var times := Contracts.times_done(row.id)
		var live := running==String(row.id) and Contracts.active()
		states[i].text = "ACCEPTED" if live else "done %d×" % times if times else "open"
		states[i].add_theme_color_override("font_color",Desk.AMBER if live else Desk.TEAL if times else Desk.MUTED)
	var c := offered()
	var state := Contracts.status() if running==String(c.id) else Contracts.IDLE
	board_title.text = "%s   ·   %s" % [c.title,c.client]
	board_goal.text = c.goal
	board_brief.text = c.brief
	places.visible = c.get("base",false)
	if places.visible: places.refresh()
	board_terms.visible = not places.visible
	still.put(Rect2(0,0,988,300),c.id,func(): Route.paint(still.canvas,c))
	match state:
		Contracts.ACTIVE:
			board_status.text = "ACCEPTED"
			board_status.add_theme_color_override("font_color",Desk.AMBER)
		Contracts.COMPLETE:
			board_status.text = "DELIVERED. The station says thanks."
			board_status.add_theme_color_override("font_color",Desk.TEAL)
		_:
			board_status.text = "Drop %s first" % Contracts.current().title if Contracts.active() else "OPEN"
			board_status.add_theme_color_override("font_color",Desk.MUTED)
	var book := career_text()
	career_line.text = "CAREER   "+book+"      " if book!="" else ""
	var guest := Session.is_client()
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
