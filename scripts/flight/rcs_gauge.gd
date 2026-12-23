extends Control
## Nitrogen bar beside the attitude panel. Only rockets with R-4 blocks have it.
const Layer = preload("res://scripts/ui/draw_layer.gd")
const AREA := Vector2(330,40)
const CELLS := 16
var layer: Control
var clock := 0.0


func _ready() -> void:
	size = AREA
	mouse_filter = MOUSE_FILTER_IGNORE
	layer = Layer.add(self,AREA,_paint)


func refresh(supply: float, sliding: bool, delta: float) -> void:
	clock += delta
	var low := supply<.2 and fmod(clock,.7)<.35
	layer.show_state([ceili(supply*CELLS),sliding,low])


func _paint(c: Control, lit: int, sliding: bool, low: bool) -> void:
	c.draw_style_box(SetDressing.surface(Color("#12262eea"),9,Color("#50636b"),2),Rect2(Vector2.ZERO,AREA))
	var face := SetDressing.font("caps")
	c.draw_string(face,Vector2(13,26),"RCS",HORIZONTAL_ALIGNMENT_LEFT,-1,17,SetDressing.TEXT)
	var tint := Color("#ff6a4d") if lit*5<=CELLS else Color("#e4eef0")
	for i in CELLS:
		var cell := Rect2(60+i*8.6,11,6.4,18)
		c.draw_rect(cell,tint if i<lit and not (low and lit*5<=CELLS) else Color("#2b414a"))
	var plate := Rect2(208,7,113,26)
	c.draw_style_box(SetDressing.surface(Color("#ffb03a") if sliding else Color("#1d343d"),6),plate)
	var word := "PUSH" if sliding else "ALT   PUSH"
	c.draw_string(face,plate.position+Vector2(0,19),word,HORIZONTAL_ALIGNMENT_CENTER,plate.size.x,15,Color("#1b2a30") if sliding else Color("#9fb4bb"))
