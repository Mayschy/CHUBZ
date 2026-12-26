extends CanvasLayer
## Crew-hatch status. Inside: a dot under the instruments says whether Chubz may
## step out right now and why not, and fills a ring while F is held. Outside:
## a reticle in the middle of the view turns into a green "F" ring at the hatch.

const OPEN := SetDressing.HATCH_OPEN
const WAIT := Color("#ffc35c")
const SHUT := Color("#93a7b0")
const INK := Color("#0b1f29")

const Telemetry = preload("res://scripts/flight/telemetry.gd")
var telemetry: Telemetry
var face := Control.new()
var pill := SetDressing.plate("plate_dark",24,0)


func _ready() -> void:
	layer = 4
	set_meta("keep_outside",true)
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.draw.connect(_draw_face)
	add_child(face)


func _process(_delta: float) -> void:
	face.queue_redraw()


func _draw_face() -> void:
	if not telemetry or telemetry.broken:
		return
	var access := telemetry
	var font := face.get_theme_default_font()
	if access.outside:
		var rides = get_parent().get("puffins") if get_parent() else null
		if not rides or rides.riding<0: _reticle(access,font)
		return
	if telemetry.map_visible:
		return
	var state: Array = access.exit_state
	if state[1]=="": return
	var tint := OPEN if state[0]=="ok" else WAIT if state[0]=="wait" else SHUT
	if access.flash>0 and state[0]!="ok":
		tint = tint.lerp(Color("#ff6f5c"),clampf(access.flash,0,1)*absf(sin(access.flash*14)))
	var text: String = state[1]
	var size := 20
	font = SetDressing.font("caps")
	var width := font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	var y := face.size.y-338.0
	var hud = get_parent().get("hud") if get_parent() else null
	if hud and hud.has_method("attitude_top"):
		y = hud.attitude_top()-36
	var center := Vector2(face.size.x*.5,y)
	if hud and hud.get("attitude"):
		center.x = hud.attitude.position.x+hud.attitude.size.x*.5
	var box := Rect2(center-Vector2((width+84)*.5,25),Vector2(width+84,50))
	face.draw_style_box(pill,box)
	var well := Rect2(box.position+Vector2(10,9),Vector2(width+64,32))
	face.draw_style_box(SetDressing.drawn("recess"),well)
	var dot := box.position+Vector2(32,25)
	SetDressing.draw_lamp(face,dot,8,tint,state[0]=="ok" or access.flash>0)
	if access.holding:
		var part: float = access.hold_fraction
		face.draw_arc(dot,13,-PI/2,-PI/2+TAU*part,32,OPEN,3.5,true)
	face.draw_string(font,box.position+Vector2(52,32),text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,tint)


func _reticle(access: Telemetry, font: Font) -> void:
	if telemetry.menu_open:
		return
	var center := face.size*.5
	if access.near_hatch:
		var pulse := 1.0+.08*sin(Time.get_ticks_msec()*.008)
		face.draw_arc(center,26*pulse,0,TAU,40,OPEN,4,true)
		face.draw_string(font,center+Vector2(-9,10),"F",HORIZONTAL_ALIGNMENT_LEFT,-1,30,OPEN)
		face.draw_string(font,center+Vector2(-42,64),"BOARD",HORIZONTAL_ALIGNMENT_LEFT,-1,24,OPEN)
	else:
		face.draw_arc(center,5,0,TAU,16,Color(1,1,1,.55),2,true)
