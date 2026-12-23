extends CanvasLayer
## Career in the hangar: the balance in the corner, and the receipt of the last flight.

const Desk = preload("res://scripts/ui/desk_kit.gd")
var hall: HallSession
var balance: Label
var price: Label
var tag: PanelContainer
var slip: PanelContainer
var slip_left := 0.0
var revision := -1
var parts := -1


func _ready() -> void:
	name = "Till"
	layer = 8
	visible = Career.on()
	if not Career.on(): return
	var aboard := not Session.is_client()
	if aboard: Career.settle()              # the game was closed in the middle of a flight
	tag = _panel(Vector2(1896,24))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation",0)
	tag.add_child(rows)
	Desk.text(rows,"BALANCE",15,Desk.MUTED,"caps").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	balance = Desk.text(rows,"",36,Desk.WARM,"heavy")
	price = Desk.text(rows,"",19,Desk.MUTED)
	for line in [balance,price]: line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	refresh()
	if not aboard: return
	var book := Contracts._own()
	var receipt: Dictionary = book.get("receipt",{})
	var gift := Career.top_up()
	if receipt.get("flown",false): _receipt(receipt,gift)
	elif gift: hall.show_notice("The office lends a hand: + %s, enough for the simplest rocket" % Career.cash(gift),Desk.AMBER)
	book.receipt = {}
	Contracts.save()
	if Career.note!="":
		hall.show_notice(Career.note,SetDressing.WARNING)
		hall.message_time = 6.
		Career.note = ""


func _panel(corner: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",Desk.box(Color("#0e1a22e6"),Desk.LINE,1,8,16))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.position = corner
	add_child(panel)
	return panel


func _process(dt: float) -> void:
	if not Career.on(): return
	tag.visible = not hall.console_open
	if revision!=Contracts.revision or parts!=hash(Workshop.layout): refresh()
	if slip:
		slip_left -= dt
		slip.modulate.a = clampf(slip_left,0,1)
		slip.visible = not hall.console_open
		if slip_left<=0:
			slip.queue_free()
			slip = null


func refresh() -> void:
	revision = Contracts.revision
	parts = hash(Workshop.layout)
	var need := Career.cost(Workshop.layout)
	var have := Career.money()
	balance.text = Career.cash(have)
	price.text = "Rocket  %s%s" % [Career.cash(need),"" if need<=have else "   ·   short by "+Career.cash(need-have)]
	price.add_theme_color_override("font_color",Desk.MUTED if need<=have else Desk.AMBER)


func _receipt(r: Dictionary, gift: int) -> void:
	slip = _panel(Vector2(1896,168))
	slip_left = 14.
	var rows := VBoxContainer.new()
	rows.custom_minimum_size.x = 360
	slip.add_child(rows)
	Desk.text(rows,"LAST FLIGHT",15,Desk.MUTED,"caps")
	var lines := [["Rocket",-int(r.total)],["Parts and insurance",int(r.back)]]
	if int(r.get("pay",0)): lines.append(["Contracts",int(r.pay)])
	if gift: lines.append(["Office loan, no questions",gift])
	var sum := 0
	for line in lines: sum += line[1]
	lines.append(["Result",sum])
	for i in lines.size():
		var row := HBoxContainer.new()
		rows.add_child(row)
		var last := i==lines.size()-1
		if last:
			var rule := ColorRect.new()
			rule.color = Desk.LINE
			rule.custom_minimum_size.y = 2
			rows.add_child(rule)
			rows.move_child(rule,row.get_index())
		var size := 24 if last else 20
		Desk.text(row,lines[i][0],size,Desk.WARM if last else Desk.MUTED,"bold" if last else "").size_flags_horizontal = Control.SIZE_EXPAND_FILL
		Desk.text(row,("+ " if lines[i][1]>=0 else "- ")+Career.cash(absi(lines[i][1])),size,Desk.TEAL if lines[i][1]>=0 else Desk.AMBER if last else Desk.WARM,"bold")
