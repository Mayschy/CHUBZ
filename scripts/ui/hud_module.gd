extends Control
## One cockpit instrument module: a painted plate with an engraved header and a
## body that slides shut like a roller shutter. Click the header or press its
## hotkey; collapsed modules keep a compact tab with one key value.
## Open/closed state is remembered for the whole game session (static memory).

signal toggled(open: bool)

const HEADER := 44.0
const LIP := 7.0
const SPEED := 3.5               # openness per second
static var memory := {}          # id -> bool

var id: String
var title: String
var hotkey: String
var accent: Color = SetDressing.ORANGE
var body_size: Vector2
var open: bool = true
var openness: float = 1.0
var summary: String = ""         # shown in the tab while collapsed
var body := Control.new()        # clips the sliding content
var content := Control.new()     # instruments are drawn / placed here
var painter: Callable            # painter.call(content)
var hover: bool = false
var flash: float = 0.0


func _init(module_id: String, caption: String, key: String, size_px: Vector2, default_open := true) -> void:
	id = module_id
	title = caption
	hotkey = key
	body_size = size_px
	open = memory.get(id,default_open)
	openness = 1.0 if open else 0.0
	name = "Module_"+id


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	body.clip_contents = true
	body.mouse_filter = MOUSE_FILTER_IGNORE
	body.position = Vector2(0,HEADER)
	add_child(body)
	content.mouse_filter = MOUSE_FILTER_IGNORE
	content.size = body_size
	content.draw.connect(_paint)
	body.add_child(content)
	var header := Control.new()
	header.name = "Header"
	header.mouse_filter = MOUSE_FILTER_STOP
	header.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	header.position = Vector2.ZERO
	header.size = Vector2(body_size.x,HEADER)
	header.tooltip_text = "%s  (%s)" % [title.capitalize(),hotkey]
	header.gui_input.connect(_header_input)
	header.mouse_entered.connect(func(): hover = true; queue_redraw())
	header.mouse_exited.connect(func(): hover = false; queue_redraw())
	add_child(header)
	_layout()


func height() -> float:
	return size.y


func set_open(value: bool) -> void:
	if value==open: return
	open = value
	memory[id] = open
	flash = .35
	toggled.emit(open)


func toggle() -> void:
	set_open(not open)


func _header_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		toggle()
		accept_event()


func _process(delta: float) -> void:
	var goal := 1.0 if open else 0.0
	if openness!=goal:
		openness = move_toward(openness,goal,delta*SPEED)
		_layout()
	if flash>0:
		flash = maxf(0,flash-delta)
		queue_redraw()


func _layout() -> void:
	var eased := smoothstep(0.0,1.0,openness)       # in-out: the shutter accelerates then settles
	var h := body_size.y*eased
	body.size = Vector2(body_size.x,h)
	content.position.y = h-body_size.y      # slides up under the header
	body.visible = h>.5
	size = Vector2(body_size.x,HEADER+(body_size.y+LIP)*eased)
	queue_redraw()


func refresh() -> void:
	if body.visible:
		content.queue_redraw()
	if openness<1:
		queue_redraw()


func _paint() -> void:
	if painter.is_valid():
		painter.call(content)


func _draw() -> void:
	var full := Rect2(Vector2.ZERO,size)
	draw_style_box(SetDressing.drawn("plate"),full)
	# header strip
	var head := Rect2(6,5,size.x-12,HEADER-8)
	draw_style_box(SetDressing.drawn("header"),head)
	draw_rect(Rect2(head.position+Vector2(14,7),Vector2(5,head.size.y-14)),accent)
	var lit := hover or flash>0
	SetDressing.engrave(self,Vector2(30,29),title,17,Color.WHITE if lit else SetDressing.ENGRAVE)
	# hotkey chip
	var face := SetDressing.font("bold")
	var kw := face.get_string_size(hotkey,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+14
	var chip := Rect2(size.x-kw-40,12,kw,22)
	draw_style_box(SetDressing.drawn("recess"),chip)
	draw_string(face,chip.position+Vector2(7,16),hotkey,HORIZONTAL_ALIGNMENT_LEFT,-1,15,SetDressing.ORANGE)
	# chevron: ▾ open, ▸ closed (rotates with the shutter)
	var c := Vector2(size.x-22,HEADER*.5)
	var a := lerpf(-PI/2,0,openness)
	var pts := PackedVector2Array([Vector2(-6,-3),Vector2(6,-3),Vector2(0,5)])
	for i in pts.size(): pts[i] = c+pts[i].rotated(a)
	draw_colored_polygon(pts,Color.WHITE if lit else SetDressing.ENGRAVE)
	# collapsed tab: one key value in a small display
	if openness<.98 and summary!="":
		var alpha := clampf(1.0-openness*2.5,0,1)
		if alpha>0:
			var px := 16
			var left := 30+SetDressing.font("caps").get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x+14
			var room := chip.position.x-left-10
			while px>12 and face.get_string_size(summary,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+18>room:
				px -= 1
			var tw := minf(room,face.get_string_size(summary,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+18)
			var box := Rect2(chip.position.x-tw-10,10,tw,26)
			draw_style_box(SetDressing.drawn("recess"),box)
			draw_string(face,box.position+Vector2(9,13+px*.35),summary,HORIZONTAL_ALIGNMENT_LEFT,tw-16,px,Color(SetDressing.LAMP_AMBER,alpha))
	# shutter lip under the body
	if openness>0:
		var y := size.y-LIP-5
		draw_rect(Rect2(10,y,size.x-20,3),Color("#0a181c"))
		draw_rect(Rect2(10,y+3,size.x-20,1),Color("#7fa3a5",.35))
