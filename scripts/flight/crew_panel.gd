extends Node
## Crew portraits for online flights. The local Chubz keeps the big portrait at
## the bottom right (flight.portrait, unchanged); every other crew member gets a
## smaller live portrait to its left with a nickname and seat caption. With no
## other crew (Solo, or a list with only the local player) nothing is added and
## the original "NICK CAM" look stays exactly as before.

const PIP_CAM = preload("res://scenes/pip_cam.tscn")
const Telemetry = preload("res://scripts/flight/telemetry.gd")
const MAX := 3                  # portraits on screen, the local one included
const MAIN := 320.0             # existing frame of flight.portrait
const SIZE := 208.0             # frame of an extra portrait
const PIXELS := 256             # extra portrait render size (main is 512)
const GAP := 40.0              # two bezels (up to 19 px each)
const MARGIN := 32.0
const TAGS := {"pilot": "PILOT", "passenger": "PASSENGER", "chair": "JUMP SEAT", "outside": "OUTSIDE",
	"watching": "WATCHING", "spectator": "WATCHING"}

var flight: FlightSession
var layer: CanvasLayer          # portrait layer built by flight_hud
var main_frame: PanelContainer
var main_label: Label           # the Solo "NICK CAM" caption
var main_caption: HBoxContainer # nickname + seat above the main frame (online)
var faces: Dictionary = {}      # peer -> {view, frame, caption, name, seat, emotion}
var order: Array = []           # peers of the extra portraits, right to left
var multi: bool = false


func local_peer() -> int:
	return Session.me()


## [{peer, name, color, seat, emotion}]. Cheap to call often: portraits are only
## built or freed when the set of peers changes.
func set_crew(list: Array) -> void:
	var me := local_peer()
	var mine: Dictionary = {}
	var others: Array = []
	for entry in list:
		if not entry is Dictionary: continue
		if int(entry.get("peer",0))==me:
			mine = entry
		elif others.size()<MAX-1:
			others.append(entry)
	var keep := {}
	for entry in others: keep[int(entry.get("peer",0))] = true
	for peer in faces.keys():
		if not keep.has(peer): _drop(peer)
	order.clear()
	for i in others.size():
		var entry: Dictionary = others[i]
		var peer := int(entry.get("peer",0))
		var face: Dictionary = faces[peer] if faces.has(peer) else _make(peer)
		order.append(peer)
		_place(face,i)
		_caption(face.name,face.seat,entry)
		(face.frame.get_theme_stylebox("panel") as StyleBoxFlat).border_color = _color(entry)
		var emotion := int(entry.get("emotion",0))
		if emotion>0 and emotion!=face.emotion:
			face.view.emote(emotion)
		face.emotion = emotion
	multi = not others.is_empty()
	main_label.visible = not multi
	main_caption.visible = multi
	var border := main_frame.get_theme_stylebox("panel") as StyleBoxFlat
	border.border_color = _color(mine) if multi and not mine.is_empty() else SetDressing.FRAME_EDGE
	if multi:
		if mine.is_empty(): mine = {"name": Session.nick, "color": Color.WHITE, "seat": ""}
		_caption(main_caption.get_child(0),main_caption.get_child(1),mine)


## Emote on one crew portrait. The local peer goes to flight.portrait.
func emote(peer: int, index: int) -> bool:
	if index<1 or index>4: return false
	if peer==local_peer():
		flight.portrait.emote(index)
		return true
	if faces.has(peer):
		faces[peer].view.emote(index)
		faces[peer].emotion = index
		return true
	return false


## v22 warp: `peer` raises (or lowers) a hand on its portrait, the local peer on
## flight.portrait. True when there is a portrait for it.
func raise_hand(peer: int, up: bool) -> bool:
	var view = portrait(peer)
	if view == null or not "hand_up" in view:
		return false
	view.hand_up = up
	return true


## Everybody sits in (or watches) the same rocket, so all faces read the same
## telemetry. Shared flags come from the local portrait.
func react(t: Telemetry, delta: float) -> void:
	var main = flight.portrait
	var turn := Engine.get_process_frames()
	for peer in faces:
		var view = faces[peer].view
		# The small portraits take turns: each is drawn every second frame.
		turn += 1
		view.render_target_update_mode = SubViewport.UPDATE_ONCE if turn%2 and faces[peer].frame.is_visible_in_tree() else SubViewport.UPDATE_DISABLED
		view.stable = main.stable
		view.landed = main.landed
		view.separation = main.separation
		view.react(t,delta)


## Left edge (px from the right screen edge) of the portrait row with its bezels.
func row_width() -> float:
	return MARGIN+MAIN+order.size()*(GAP+SIZE)+16


func portrait(peer: int) -> SubViewport:
	if peer==local_peer(): return flight.portrait
	return faces[peer].view if faces.has(peer) else null


func build_main_caption() -> void:
	main_caption = _caption_box(22)
	_anchor(main_caption,-MARGIN-MAIN,-MARGIN,-MARGIN-MAIN-56,-MARGIN-MAIN-20)
	main_caption.hide()


func _make(peer: int) -> Dictionary:
	var view: SubViewport = PIP_CAM.instantiate()
	view.name = "Crew_%d" % peer
	view.size = Vector2i(PIXELS,PIXELS)
	view.msaa_3d = Viewport.MSAA_2X
	view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(view)
	view.suit.clock = randf()*7.0          # blink and bob out of step with the others
	var frame := PanelContainer.new()
	frame.name = "CrewFrame_%d" % peer
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var border := StyleBoxFlat.new()
	border.border_color = SetDressing.FRAME_EDGE
	border.bg_color = Color("#0b1a1f")
	border.set_border_width_all(3)
	border.set_content_margin_all(3)
	frame.add_theme_stylebox_override("panel",border)
	layer.add_child(frame)
	var picture := TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.texture = view.get_texture()
	frame.add_child(picture)
	frame.add_child(preload("res://scripts/flight/flight_hud.gd").monitor_frame())
	var caption := _caption_box(19)
	var face := {"view": view, "frame": frame, "caption": caption,
		"name": caption.get_child(0), "seat": caption.get_child(1), "emotion": 0}
	faces[peer] = face
	return face


func _drop(peer: int) -> void:
	var face: Dictionary = faces[peer]
	for node in [face.view,face.frame,face.caption]:
		node.get_parent().remove_child(node)
		node.queue_free()
	faces.erase(peer)


func _place(face: Dictionary, index: int) -> void:
	var right := -MARGIN-MAIN-GAP-index*(SIZE+GAP)
	_anchor(face.frame,right-SIZE,right,-MARGIN-SIZE,-MARGIN)
	_anchor(face.caption,right-SIZE,right,-MARGIN-SIZE-52,-MARGIN-SIZE-20)


func _anchor(node: Control, left: float, right: float, top: float, bottom: float) -> void:
	node.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	node.offset_left = left
	node.offset_right = right
	node.offset_top = top
	node.offset_bottom = bottom


func _caption_box(font: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation",10)
	layer.add_child(box)
	var nick := Label.new()
	nick.clip_text = true
	nick.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nick.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	nick.add_theme_font_size_override("font_size",font)
	nick.add_theme_font_override("font",SetDressing.font("caps"))
	var seat := Label.new()
	seat.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	seat.add_theme_font_size_override("font_size",font-5)
	seat.add_theme_color_override("font_color",Color("#cfe3e8"))
	for label in [nick,seat]:
		label.add_theme_constant_override("outline_size",6)
		label.add_theme_color_override("font_outline_color",Color("#102530"))
		box.add_child(label)
	return box


func _caption(nick: Label, seat: Label, entry: Dictionary) -> void:
	nick.text = String(entry.get("name","?")).to_upper()
	nick.add_theme_color_override("font_color",_color(entry))
	var kind := String(entry.get("seat","")).to_lower()
	seat.text = TAGS.get(kind,kind.to_upper())


func _color(entry: Dictionary) -> Color:
	var tint = entry.get("color",Color.WHITE)
	return tint if tint is Color else Color(str(tint))
