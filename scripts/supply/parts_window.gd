extends CanvasLayer
## The window of the parts counter: shelves on the left, cards, and a strip that explains the
## part under the mouse. It only asks; hall_orders.gd decides.

signal order_requested(id: String)
signal close_requested

const Desk = preload("res://scripts/ui/desk_kit.gd")
const Thumb = preload("res://scripts/supply/part_thumb.gd")
const CARD := Vector2(262,196)
const COLUMNS := 5

var status: Label
var cards: Dictionary = {}         # part id -> Button
var shelves: Dictionary = {}       # shelf name ("" is all) -> Button
var grid: GridContainer
var scroll: ScrollContainer
var queue_label: Label
var picture: TextureRect
var title: Label
var about: Label
var figures: HBoxContainer
var shown := ""
var shelf := ""


func _init() -> void:
	layer = 9
	visible = false


func build() -> void:
	var rows := Desk.window(self,Vector2(1720,960),"02","Parts counter",close_requested.emit)
	queue_label = Desk.text(rows.get_node("Header"),"",20,Desk.AMBER)
	rows.get_node("Header").move_child(queue_label,2)
	var middle := HBoxContainer.new()
	middle.add_theme_constant_override("separation",26)
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(middle)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 210
	left.add_theme_constant_override("separation",6)
	middle.add_child(left)
	for name in [""]+PartsGuide.SHELVES.map(func(row): return row[0]):
		var button := Desk.button(left,"  "+("All parts" if name=="" else name),23,"list")
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.toggle_mode = true
		button.custom_minimum_size.y = 56
		button.pressed.connect(show_shelf.bind(name))
		var count := Desk.text(button,str(PartsGuide.stock(name).size()),19,Desk.MUTED)
		count.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		count.offset_left = -52
		count.offset_right = -14
		count.offset_top = -14
		count.offset_bottom = 14
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		shelves[name] = button
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_child(scroll)
	grid = GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation",14)
	grid.add_theme_constant_override("v_separation",12)
	scroll.add_child(grid)
	for id in PartsGuide.stock(): _card(id)
	_strip(rows)
	status = Desk.text(rows,"",21,Desk.AMBER)
	show_shelf("")
	explain(PartsGuide.stock()[0])


func _card(id: String) -> void:
	var part: RocketPart = Workshop.CATALOG[id]
	var card := Desk.button(grid,"")
	card.custom_minimum_size = CARD
	card.set_meta("id",id)
	card.icon = Thumb.of(id)
	card.expand_icon = true
	card.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	card.add_theme_constant_override("icon_max_width",194)
	card.pressed.connect(func(): order_requested.emit(id))
	card.mouse_entered.connect(explain.bind(id))
	for row in [[part.title,20,Desk.WARM,136],["%d kg" % roundi(part.dry_mass+part.propellant),17,Desk.MUTED,163]]:
		var line := Desk.text(card,row[0],row[1],row[2])
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.position = Vector2(6,row[3])
		line.size.x = CARD.x-12
		line.clip_text = true
	if Career.on():
		card.get_child(1).text = Career.cash(Career.price(id))
		card.get_child(1).add_theme_color_override("font_color",Desk.AMBER)
	cards[id] = card


## Career: closed parts are dimmed and name the one who opens them.
func refresh_locks() -> void:
	if not Career.on(): return
	for id in cards:
		var shut := Career.lock_text(id)
		var card: Button = cards[id]
		card.self_modulate = Color(1,1,1,.45) if shut!="" else Color.WHITE
		card.get_child(0).modulate.a = .55 if shut!="" else 1.
		card.get_child(1).text = shut.get_slice(",",0)+"  ·  "+shut.get_slice("  ·  ",1) if shut!="" else Career.cash(Career.price(id))
		card.get_child(1).add_theme_color_override("font_color",Desk.MUTED if shut!="" else Desk.AMBER)
	var now := shown
	shown = ""
	explain(now)


func _strip(rows: VBoxContainer) -> void:
	var strip := PanelContainer.new()
	strip.custom_minimum_size.y = 150
	strip.add_theme_stylebox_override("panel",Desk.box(Color("#0b151c"),Desk.LINE,1,8,14))
	rows.add_child(strip)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation",24)
	strip.add_child(line)
	picture = TextureRect.new()
	picture.custom_minimum_size = Vector2(190,118)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	line.add_child(picture)
	var words := VBoxContainer.new()
	words.custom_minimum_size.x = 620
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_child(words)
	title = Desk.text(words,"",28,Desk.WARM,"bold")
	about = Desk.text(words,"",21,Color("#c3cfce"))
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	figures = HBoxContainer.new()
	figures.add_theme_constant_override("separation",34)
	figures.alignment = BoxContainer.ALIGNMENT_END
	line.add_child(figures)
	line.add_child(Desk.gap(8))


func show_shelf(name: String) -> void:
	shelf = name
	for key in shelves: shelves[key].set_pressed_no_signal(key==name)
	var stock := PartsGuide.stock(name)
	for id in cards: cards[id].visible = id in stock
	scroll.scroll_vertical = 0
	explain(stock[0] if stock else shown)


func explain(id: String) -> void:
	if id==shown or id=="": return
	shown = id
	picture.texture = Thumb.of(id)
	title.text = Workshop.CATALOG[id].title
	about.text = PartsGuide.about(id)+("" if Career.is_open(id) else "\nOpens with "+Career.lock_text(id)+".")
	for old in figures.get_children():
		figures.remove_child(old)
		old.queue_free()
	for pair in ([["PRICE",Career.cash(Career.price(id))]] if Career.on() else [])+PartsGuide.figures(id):
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		figures.add_child(column)
		Desk.text(column,pair[0],15,Desk.MUTED,"caps")
		Desk.text(column,pair[1],25,Desk.WARM,"bold")


## `now`: part in the tube, `queue`: ids behind it.
func show_queue(now: String, queue: Array) -> void:
	if not queue_label: return
	var words := []
	if now!="": words.append("In the tube: "+Workshop.CATALOG[now].title)
	if queue: words.append("Waiting: "+", ".join(queue.map(func(id): return Workshop.CATALOG[id].title.get_slice(" ",0))))
	queue_label.text = "      ".join(words)+("      " if words else "")
