extends Control
## Speed and booster charge of the Puffin this Chubz rides, bottom right.

var vehicle: Puffin
const TEAL := Color("#58d8c8")
const ORANGE := Color("#f39a3b")


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	position += Vector2(-250,-210)
	size = Vector2(220,180)


func _process(_dt: float) -> void:
	if visible: queue_redraw()


func _draw() -> void:
	if not is_instance_valid(vehicle): return
	var c := Vector2(110,100)
	var from := PI*.75
	var span := PI*1.5
	draw_circle(c,84,Color(.03,.07,.09,.72))
	draw_arc(c,72,from,from+span,48,Color(1,1,1,.14),9,true)
	var pace := clampf(Vector2(vehicle.speed,vehicle.slip).length()/55.0,0.0,1.0)
	if pace>.005: draw_arc(c,72,from,from+span*pace,48,TEAL,9,true)
	draw_arc(c,57,from,from+span,40,Color(1,1,1,.12),7,true)
	if vehicle.charge>.01: draw_arc(c,57,from,from+span*vehicle.charge,40,ORANGE if vehicle.charge>vehicle.START or vehicle.burning else Color(ORANGE,.45),7,true)
	var font := get_theme_default_font()
	var text := str(roundi(Vector2(vehicle.speed,vehicle.slip).length()*3.6))
	draw_string(font,c+Vector2(-50,12),text,HORIZONTAL_ALIGNMENT_CENTER,100,38,Color.WHITE)
	draw_string(font,c+Vector2(-50,34),"km/h",HORIZONTAL_ALIGNMENT_CENTER,100,15,Color(1,1,1,.6))
	var word := "BOOST" if vehicle.burning else "SLIDE  %d" % roundi(vehicle.slip) if vehicle.slip>vehicle.SLIP else "AIR" if vehicle.air>.3 else ""
	if word: draw_string(font,c+Vector2(-60,70),word,HORIZONTAL_ALIGNMENT_CENTER,120,16,ORANGE)
