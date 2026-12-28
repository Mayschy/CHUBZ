extends HBoxContainer
## The career side of the contracts terminal: clients with their reputation and offers on the
## left, the chosen job on the right. hall_contracts.gd owns the window and the screen.

const Desk = preload("res://scripts/ui/desk_kit.gd")
const Still = preload("res://scripts/ui/still.gd")
const Route = preload("res://scripts/ui/route_picture.gd")
const LEFT := 590.
const FACE := 860.
const DIM := Color("#5f747c")

signal accepted(goal: String)

var list := VBoxContainer.new()
var folded := {}                 # client -> true when the player closed the group
var opened := {}
var encore := false              # the old flights of the office are listed
var rows := {}                   # contract id -> its button
var picked: StringName = &""
var still: Still
var title: Label
var goal: Label
var brief: Label
var chips := HFlowContainer.new()
var perk: Label
var places: Control               # the six sites, for the contract that builds the base
var state: Label
var accept_button: Button
var decline_button: Button
var balance: Label               # in the header of the window
var hint: Label                  # under everything


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation",34)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = LEFT
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	list.custom_minimum_size.x = LEFT-16
	list.add_theme_constant_override("separation",4)
	scroll.add_child(list)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation",12)
	add_child(right)
	var frame := Control.new()
	frame.custom_minimum_size = Vector2(FACE,270)
	right.add_child(frame)
	still = Still.new(Control.new())
	frame.add_child(still)
	right.add_child(Desk.gap(2))
	title = Desk.text(right,"",36,Desk.WARM,"bold")
	goal = Desk.text(right,"",23,Desk.AMBER)
	chips.add_theme_constant_override("h_separation",10)
	chips.add_theme_constant_override("v_separation",8)
	right.add_child(chips)
	brief = Desk.text(right,"",21,Color("#c3cfce"))
	brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief.custom_minimum_size = Vector2(FACE,118)
	perk = Desk.text(right,"",19,Desk.MUTED)
	perk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	perk.custom_minimum_size.x = FACE
	places = preload("res://scripts/ui/site_picker.gd").new(FACE)
	places.said.connect(func(text): hint.text = text)
	right.add_child(places)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation",16)
	right.add_child(foot)
	state = Desk.text(foot,"",22,Desk.WARM,"bold")
	state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	decline_button = Desk.button(foot,"Drop contract",22)
	decline_button.custom_minimum_size = Vector2(210,58)
	decline_button.pressed.connect(drop)
	accept_button = Desk.button(foot,"Accept",24,"go")
	accept_button.custom_minimum_size = Vector2(230,58)
	accept_button.pressed.connect(take)


func offers(client: StringName) -> Array:
	return Contracts.offers(client)


func reachable(client: StringName) -> bool:
	return offers(client).any(func(c): return Contracts.lock(c)=="")


func pick(id: StringName) -> void:
	picked = id
	refresh()


func fold(client: StringName) -> void:
	if _shown(client):
		opened.erase(client)
		folded[client] = true
	else:
		folded.erase(client)
		opened[client] = true
	refresh()


func _shown(client: StringName) -> bool:
	return opened.has(client) or not folded.has(client) and reachable(client)


## A job worth showing first: the running one, the last pick, then the newest open offer.
func _choose() -> void:
	var now := Contracts.current()
	if Contracts.active(): picked = now.id if picked==&"" else picked
	if picked!=&"" and not Contracts.by_id(picked).is_empty(): return
	for client in Career.CLIENTS:
		for c in offers(client):
			if Contracts.lock(c)=="":
				picked = c.id
				return


func refresh() -> void:
	_choose()
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	rows.clear()
	for client in Career.CLIENTS:
		_group(client)
		if not _shown(client): continue
		var old := 0
		for c in offers(client):
			if client==&"office" and Contracts.times_done(c.id)>0 and not encore and c.id!=picked and c.id!=Contracts.current().get("id",&""): old += 1
			else: _row(c)
		if old>0:
			var more := Desk.button(list,"      Fly an old one again for a third of the pay   (%d)" % old,17,"list")
			more.alignment = HORIZONTAL_ALIGNMENT_LEFT
			more.add_theme_color_override("font_color",Desk.MUTED)
			more.pressed.connect(func():
				encore = true
				refresh())
		list.add_child(Desk.gap(6))
	if balance: balance.text = "BALANCE   %s      " % Career.cash(Career.money())
	_details()


func _group(client: StringName) -> void:
	var who: Dictionary = Career.CLIENTS[client]
	var on := reachable(client)
	var head := Desk.button(list,"",20)
	head.custom_minimum_size.y = 62
	head.pressed.connect(fold.bind(client))
	var name := Desk.text(head,who.name,24,Desk.WARM if on else DIM,"bold")
	name.position = Vector2(18,5)
	var role := Desk.text(head,"%s   ·   %s" % [who.role,who.place],16,Desk.MUTED if on else DIM)
	role.position = Vector2(18,36)
	if not on:
		# The first job says what is missing.
		var list_of := offers(client)
		var why := Desk.text(head,Contracts.lock(list_of[0]) if list_of else "No work yet",17,DIM)
		why.position = Vector2(LEFT-16-318,20)
		why.size.x = 300
		why.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		return
	var level := Desk.text(head,"LEVEL %d" % Career.level(client),18,Desk.AMBER,"bold")
	level.position = Vector2(LEFT-16-218,7)
	level.size.x = 200
	level.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var step := Career.progress(client)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.max_value = maxi(1,step[1])
	bar.value = step[0] if step[1]>0 else 1
	bar.add_theme_stylebox_override("background",Desk.box(Color("#0c161d"),Color.TRANSPARENT,0,3))
	bar.add_theme_stylebox_override("fill",Desk.box(Desk.TEAL,Color.TRANSPARENT,0,3))
	bar.position = Vector2(LEFT-16-168,42)
	bar.size = Vector2(150,7)
	head.add_child(bar)
	if step[1]>0:
		var count := Desk.text(head,"%d / %d" % step,15,Desk.MUTED)
		count.position = Vector2(LEFT-16-260,33)
		count.size.x = 80
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _row(c: Dictionary) -> void:
	var why := Contracts.lock(c)
	var live: bool = Contracts.active() and Contracts.current().id==c.id
	var button := Desk.button(list,"",20,"list")
	button.toggle_mode = true
	button.custom_minimum_size.y = 60
	button.set_pressed_no_signal(c.id==picked)
	button.pressed.connect(pick.bind(c.id))
	rows[c.id] = button
	var name := Desk.text(button,c.title,21,Desk.WARM if why=="" else DIM,"bold")
	name.position = Vector2(30,6)
	var what := Desk.text(button,Route.summary(c),16,Desk.MUTED if why=="" else DIM)
	what.position = Vector2(30,33)
	var right := [["%s" % Career.cash(c.pay),21,Desk.AMBER if why=="" else DIM,"bold",6],
		["RUNNING" if live else why if why!="" else "rep +%d" % c.rep,16,Desk.AMBER if live else DIM if why!="" else Desk.TEAL,"",33]]
	for line in right:
		var label := Desk.text(button,line[0],line[1],line[2],line[3])
		label.position = Vector2(LEFT-16-298,line[4])
		label.size.x = 280
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _chip(text: String, tint: Color) -> void:
	var panel := PanelContainer.new()
	var skin := Desk.box(Desk.CARD,Color(tint,.55),1,5)
	skin.content_margin_left = 12
	skin.content_margin_right = 12
	skin.content_margin_top = 4
	skin.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel",skin)
	chips.add_child(panel)
	Desk.text(panel,text,18,tint,"bold")


func _details() -> void:
	var c := Contracts.by_id(picked)
	for child in chips.get_children():
		chips.remove_child(child)
		child.queue_free()
	if c.is_empty(): return
	var client: StringName = c.client_id
	title.text = "%s   ·   %s" % [c.title,Career.CLIENTS[client].name]
	goal.text = c.goal
	brief.text = c.brief
	_chip("PAY  %s" % Career.cash(c.pay),Desk.AMBER)
	_chip("REP  +%d" % c.rep,Desk.TEAL)
	for tag in CareerJobs.tags(c): _chip(tag,Desk.WARM)
	still.put(Rect2(0,0,FACE,270),c.id,func(): Route.paint(still.canvas,c))
	perk.text = next_level(client)
	places.visible = c.get("base",false) and Contracts.lock(c)==""
	perk.visible = not places.visible
	if places.visible: places.refresh()
	var why := Contracts.lock(c)
	var mine: bool = Contracts.current().get("id",&"")==c.id
	var live := mine and Contracts.active()
	var guest := Session.is_client()
	state.text = "ACCEPTED" if live else "DONE. %s says thanks." % Career.CLIENTS[client].name if mine and Contracts.status()==Contracts.COMPLETE else why.to_upper() if why!="" else "Drop %s first" % Contracts.current().title if Contracts.active() else "OPEN"
	state.add_theme_color_override("font_color",Desk.AMBER if live else Desk.TEAL if why=="" and mine else Desk.MUTED)
	accept_button.text = "Accepted" if live else "Accept"
	accept_button.disabled = guest or Contracts.active() or why!=""
	decline_button.disabled = guest or not live
	hint.text = "The host picks the contract. You see it here and in flight." if guest else "New clients are met at their stations. After that their jobs are listed here too."


## "Level 2 with Crumb opens T-96 Titan", or what is left to say at the top.
static func next_level(client: StringName) -> String:
	var who: String = Career.CLIENTS[client].name
	var opens: Array = Career.CLIENTS[client].opens
	for n in range(Career.level(client)+1,opens.size()):
		if opens[n].is_empty(): continue
		return "Level %d with %s opens  %s" % [n,who,",  ".join(opens[n].map(func(id): return Workshop.CATALOG[id].title))]
	if opens.all(func(row): return row.is_empty()): return "Parts from %s: later. For now it is only the money." % who
	return "%s has nothing left to open for you. The money is still good." % who


func take() -> void:
	var why := Contracts.accept(picked)
	if why!="": hint.text = why
	else:
		refresh()
		accepted.emit(Contracts.current().goal)


func drop() -> void:
	var why := Contracts.decline()
	if why!="": hint.text = why
	else:
		refresh()
		hint.text = "Contract dropped. The crew will survive. Probably."
