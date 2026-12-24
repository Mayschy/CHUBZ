extends CanvasLayer
## Talking to a station person: who it is and how well you know each other on the left,
## what they say and the work they have on the right. The flight goes on behind it.
## Creative has no contracts or reputation: only the talk.

const Desk := preload("res://scripts/ui/desk_kit.gd")
const Person := preload("res://scripts/people/person.gd")
const Lines := preload("res://scripts/people/lines.gd")
const Deals := preload("res://scripts/people/deals.gd")
const LEFT := 400.0
const RIGHT := 980.0
const SOFT := Color("#c3cfce")
## Camera height and distance of the portrait: the tall and the wide ones need more room.
const FRAMING := {&"halfway":[1.36,3.7], &"kettle":[1.13,3.5], &"dune":[1.38,3.7], &"ridge":[1.36,3.7], &"polar":[1.10,3.6], &"volcano":[1.32,3.9]}

var people: Node
var client: StringName = &""       # &"" while closed
var line: Label
var rows: VBoxContainer
var list: VBoxContainer
var details: VBoxContainer
var bar: Control
var level_line: Label
var next_line: Label
var points_line: Label
var news: PanelContainer
var news_text: Label
var note: Label
var go: Button
var drop: Button
var more: Button
var view: SubViewport
var figure: Person
var offers: Array = []
var chosen := 0
var said := 0.0                     # letters shown so far
var _revision := -1
var _panel: Control
var _pace := 0
var _mouse := Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
	layer = 9
	visible = false
	set_meta("keep_outside",true)


func open(who: StringName) -> void:
	client = who
	chosen = 0
	offers = []
	var player := _body()
	if player:
		player.active = false
		player.velocity = Vector3.ZERO
	_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	refresh()
	visible = true
	var moment: String = people.greeting(who)
	speak(Lines.pick(who,moment),Lines.mood(moment,who))


func close() -> void:
	if client==&"": return
	people.fresh.erase(client)
	client = &""
	visible = false
	for node in get_children():
		remove_child(node)
		node.queue_free()
	view = null
	figure = null
	var player := _body()
	if player:
		player.active = true
		if Navigation.page=="": Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif Navigation.page=="": Input.mouse_mode = _mouse       # in a seat, as it was


## The local Chubz on its feet or on the cable, null in a seat.
func _body() -> CharacterBody3D:
	var b = people.flight.boarding
	return b.player if b.outside and is_instance_valid(b.player) else null


func speak(text: String, mood := "IDLE") -> void:
	if text=="" or client==&"": return
	line.text = text
	line.visible_characters = 0
	said = 0.
	figure.mood = mood
	figure.talk(Lines.length(text))
	if people.crew.has(client): people.crew[client].figure.talk(Lines.length(text))


func _process(dt: float) -> void:
	if client==&"": return
	if not people.with_us(client):
		close()
		return
	said += dt*48.
	line.visible_characters = -1 if said>=line.text.length() else int(said)
	# The portrait needs 30 pictures a second, not all of them.
	_pace += 1
	figure.animate(dt)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE if _pace%2 else SubViewport.UPDATE_DISABLED
	if _revision!=Contracts.revision: refresh()


# ---------------------------------------------------------------- layout


func _build() -> void:
	var info: Dictionary = Career.CLIENTS[client]
	var career: bool = Session.career
	rows = Desk.window(self,Vector2(1500,860 if career else 640),"E",String(info.name),close)
	rows.get_node("Header").get_child(0).hide()
	_panel = rows.get_parent()
	Desk.text(rows.get_node("Header"),"%s, %s      " % [String(info.role).capitalize() if info.role.length()<12 else info.role,info.place],22,Desk.MUTED)
	rows.get_node("Header").move_child(rows.get_node("Header").get_child(-1),2)
	var board := HBoxContainer.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.add_theme_constant_override("separation",36)
	rows.add_child(board)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = LEFT
	left.add_theme_constant_override("separation",10)
	board.add_child(left)
	_portrait(left)
	if career:
		left.add_child(Desk.gap(4))
		level_line = Desk.text(left,"",26,Desk.WARM,"bold")
		bar = Control.new()
		bar.custom_minimum_size = Vector2(LEFT,16)
		bar.draw.connect(_draw_bar)
		left.add_child(bar)
		points_line = Desk.text(left,"",18,Desk.MUTED)
		next_line = Desk.text(left,"",20,Desk.AMBER,"bold")
		next_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		next_line.custom_minimum_size.x = LEFT
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = RIGHT
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation",14)
	board.add_child(right)
	var speech := PanelContainer.new()
	var skin := Desk.box(Desk.CARD,Desk.ORANGE,0,6,22)
	skin.border_width_left = 4
	skin.border_color = Desk.ORANGE
	speech.add_theme_stylebox_override("panel",skin)
	speech.custom_minimum_size.y = 104
	right.add_child(speech)
	line = Desk.text(speech,"",27,Desk.WARM)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	if career:
		news = PanelContainer.new()
		news.add_theme_stylebox_override("panel",Desk.box(Color("#12332f"),Desk.TEAL,1,6,14))
		right.add_child(news)
		news_text = Desk.text(news,"",21,Desk.TEAL,"bold")
		news_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list = VBoxContainer.new()
		list.add_theme_constant_override("separation",4)
		right.add_child(list)
		right.add_child(_rule())
		details = VBoxContainer.new()
		details.add_theme_constant_override("separation",8)
		right.add_child(details)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation",14)
	right.add_child(foot)
	note = Desk.text(foot,"",20,Desk.MUTED,"bold")
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	more = Desk.button(foot,"Small talk",21)
	more.custom_minimum_size = Vector2(170,56)
	more.pressed.connect(func(): speak(Lines.next(client,"chat")))
	if career:
		drop = Desk.button(foot,"Drop contract",21)
		drop.custom_minimum_size = Vector2(190,56)
		drop.pressed.connect(_drop)
		go = Desk.button(foot,"Accept",24,"go")
		go.custom_minimum_size = Vector2(220,56)
		go.pressed.connect(accept)


func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = Desk.LINE
	rule.custom_minimum_size.y = 1
	return rule


func _portrait(parent: Node) -> void:
	view = SubViewport.new()
	view.size = Vector2i(int(LEFT*1.5),int(LEFT*1.5*1.08))
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_2X
	view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(view)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#22343f")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#b9c8d6")
	env.environment.ambient_light_energy = .45
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	view.add_child(env)
	for row in [[-32,-38,1.25,"ffeeda"],[-10,62,.35,"9fc4ff"],[-24,160,1.0,"ffd0a0"]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(row[0],row[1],0)
		light.light_energy = row[2]
		light.light_color = Color(String(row[3]))
		view.add_child(light)
	figure = Person.new()
	figure.build(client)
	figure.rotation.y = -.22
	view.add_child(figure)
	var camera := Camera3D.new()
	var pose: Array = FRAMING[client]
	camera.fov = 30
	view.add_child(camera)
	camera.position = Vector3(0,pose[0]+.08,pose[1])
	camera.look_at_from_position(camera.position,Vector3(0,pose[0],0))
	var frame := TextureRect.new()
	frame.texture = view.get_texture()
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	frame.custom_minimum_size = Vector2(LEFT,LEFT*1.08)
	parent.add_child(frame)


# ---------------------------------------------------------------- content


func refresh() -> void:
	_revision = Contracts.revision
	if not Session.career:
		offers = []
		note.text = "Creative. No contracts, no reputation, just company."
		return
	var level := Career.level(client)
	var span := Career.progress(client)
	level_line.text = "Reputation   %d / %d" % [level,Career.LEVELS.size()-1]
	points_line.text = "%d of %d points to level %d" % [span[0],span[1],level+1] if span[1] else "There is no level above this."
	var next := Deals.upcoming(client)
	next_line.text = "Next: %s at level %d" % [Deals.titles(next.parts),next.level] if next else "Everything on this list is open to you." if Deals.gives(client) else "Parts: later."
	bar.queue_redraw()
	var won: Dictionary = people.fresh.get(client,{})
	news.visible = not won.is_empty()
	if won:
		var parts := ["DONE   %s" % won.title]
		if won.pay: parts.append("+%s" % Career.cash(won.pay))
		if won.rep: parts.append("+%d reputation" % won.rep)
		news_text.text = "   ·   ".join(parts)+("\nOPENED   "+Deals.titles(won.opened) if won.opened else "")
	offers = Deals.shortlist(client)
	var running := Contracts.current() if Contracts.active() else {}
	if running and Deals.client_of(running)==client and not offers.any(func(c): return c.id==running.id):
		offers.push_front(running)
	for i in offers.size():
		if running and offers[i].id==running.id and not visible: chosen = i
	chosen = clampi(chosen,0,maxi(0,offers.size()-1))
	for node in list.get_children(): node.free()
	for i in offers.size(): _row(i,running)
	if offers.is_empty(): Desk.text(list,Lines.pick(client,"nothing"),22,Desk.MUTED)
	_show()


func _row(i: int, running: Dictionary) -> void:
	var c: Dictionary = offers[i]
	var gate := Deals.gate(c)
	var live: bool = not running.is_empty() and running.id==c.id
	var button := Desk.button(list,"",22,"list")
	button.toggle_mode = true
	button.custom_minimum_size.y = 62
	button.set_pressed_no_signal(i==chosen)
	button.pressed.connect(choose.bind(i))
	var shut: bool = gate!="" and not live
	var title := Desk.text(button,c.title,23,Desk.MUTED if shut else Desk.WARM,"bold")
	title.position = Vector2(22,16)
	var state := "IN PROGRESS" if live else gate if shut else _pay(c)
	var right := Desk.text(button,state,20,Desk.AMBER if live else Desk.MUTED if shut else Desk.TEAL,"bold")
	right.position = Vector2(RIGHT-540,18)
	right.size.x = 516
	right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


static func _pay(c: Dictionary) -> String:
	var out := []
	if int(c.get("pay",0)): out.append(Career.cash(c.pay))
	if int(c.get("rep",0)): out.append("+%d rep" % c.rep)
	return "   ".join(out)


func choose(i: int) -> void:
	chosen = i
	for k in list.get_child_count():
		if list.get_child(k) is Button: list.get_child(k).set_pressed_no_signal(k==i)
	_show()


func _show() -> void:
	for node in details.get_children(): node.free()
	var guest: bool = Session.is_client()
	var c: Dictionary = offers[chosen] if offers else {}
	var live: bool = not c.is_empty() and Contracts.active() and Contracts.current().get("id")==c.id
	drop.visible = live and not guest
	go.visible = not live and not c.is_empty()
	if c.is_empty():
		note.text = ""
		return
	Desk.text(details,String(c.get("goal","")),23,Desk.AMBER)
	var brief := Desk.text(details,String(c.get("brief","")),20,SOFT)
	for label in details.get_children():
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = RIGHT
	brief.max_lines_visible = 4
	var terms := Deals.terms(c)
	if _pay(c)!="": terms.push_front("Pays "+_pay(c).replace("   "," and "))
	Desk.text(details,"   ·   ".join(terms),20,Desk.MUTED,"bold")
	var gate := Deals.gate(c)
	go.disabled = guest or gate!=""
	note.text = "The host picks the contract." if guest and not live else "In progress." if live else gate


func accept() -> void:
	if offers.is_empty(): return
	var refusal := Contracts.accept(offers[chosen].id)
	if refusal!="":
		note.text = refusal
		return
	refresh()
	speak(Lines.pick(client,"accept"),Lines.mood("accept",client))


func _drop() -> void:
	var refusal := Contracts.decline()
	if refusal!="":
		note.text = refusal
		return
	refresh()


## Five steps, the current one partly filled.
func _draw_bar() -> void:
	var n := Career.LEVELS.size()-1
	var level := Career.level(client)
	var span := Career.progress(client)
	var w := (LEFT-6.*(n-1))/n
	for i in n:
		var box := Rect2(i*(w+6.),0,w,14)
		bar.draw_rect(box,Color("#0b161d"))
		var part: float = 1. if i<level else float(span[0])/span[1] if i==level and span[1] else 0.
		if part>0.: bar.draw_rect(Rect2(box.position,Vector2(w*part,14)),Desk.ORANGE)
		bar.draw_rect(box,Desk.LINE,false,1.)
