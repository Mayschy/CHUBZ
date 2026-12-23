extends VBoxContainer
## Main-menu panel for online play: host a game (code, players, Start) or join one.

const HINT := "Your friend must be on the same network: LAN, Radmin VPN or Tailscale, or forward UDP 7777 on the router."

var kind: String = "host"          # "host" or "join"
var status: Label
var hint: Label
var code_label: Label
var address: OptionButton
var copy: Button
var start: Button
var open: Button
var close: Button
var code_field: LineEdit
var join_button: Button
var list: Label
var codes: Array = []


func _init(mode: String) -> void:
	kind = mode


func _ready() -> void:
	add_theme_constant_override("separation", 11)
	if kind == "host":
		open = Navigation.button(self, "Open Online Game", _open, true)
		code_label = SetDressing.label(self, "", 44)
		code_label.add_theme_color_override("font_color", Color("#ffc25a"))
		code_label.add_theme_font_override("font", SetDressing.font("heavy"))
		code_label.add_theme_stylebox_override("normal", SetDressing.recess(14))
		code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		address = OptionButton.new()
		address.focus_mode = Control.FOCUS_NONE
		address.add_theme_font_size_override("font_size", 20)
		address.item_selected.connect(_show_code)
		add_child(address)
		copy = Navigation.button(self, "Copy code", _copy)
	else:
		code_field = LineEdit.new()
		code_field.placeholder_text = "Code from the host (ABCDE-12345) or IP"
		code_field.custom_minimum_size.y = 56
		code_field.add_theme_font_size_override("font_size", 24)
		code_field.text_submitted.connect(func(_t): _join())
		add_child(code_field)
		join_button = Navigation.button(self, "Join", _join, true)
	hint = SetDressing.label(self, HINT, 18)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.modulate = Color("#98e2d6")
	list = SetDressing.label(self, "", 22)
	list.add_theme_font_override("font", SetDressing.font("bold"))
	status = SetDressing.label(self, "", 20)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.modulate = Color("#ffd397")
	if kind == "host":
		start = Navigation.button(self, "Start", Session.start, true)
	close = Navigation.button(self, "Close game" if kind == "host" else "Leave", _close)
	Session.roster_changed.connect(_refresh)
	Session.status_changed.connect(_status)
	_refresh()


func _open() -> void:
	if Session.host() == OK:
		codes = Session.codes()
		address.clear()
		for item in codes:
			address.add_item("%s   %s" % [item[0], item[1]])
		_show_code(0)
	_refresh()


func _show_code(index: int) -> void:
	if index >= 0 and index < codes.size():
		code_label.text = codes[index][2]


func _copy() -> void:
	DisplayServer.clipboard_set(code_label.text)
	status.text = "Code copied. Send it to your friend."


func _join() -> void:
	Session.join(code_field.text)
	_refresh()


func _close() -> void:
	Session.leave("", false)
	_refresh()


func _status(text: String) -> void:
	if status:
		status.text = text


func _refresh() -> void:
	if not is_inside_tree():
		return
	var mine := Session.is_host() if kind == "host" else Session.is_client()
	var names := []
	for peer in Session.players:
		names.append("•  %s%s" % [Session.players[peer].name, "   (host)" if peer == 1 else ""])
	list.text = ("Players %d / %d\n" % [Session.players.size(), Session.MAX_PLAYERS] + "\n".join(names) + ("\nMode:  %s" % ("Career" if Session.career else "Creative") if kind == "join" else "")) if mine and not names.is_empty() else ""
	if kind == "host":
		open.visible = not mine
		for node in [code_label, address, copy, start]:
			node.visible = mine
	else:
		code_field.editable = not mine
		join_button.visible = not mine
	close.visible = mine
	hint.visible = not mine      # room for the code, the crew and the rules
	status.text = Session.status
