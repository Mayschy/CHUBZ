extends RefCounted
## Seven-segment readouts drawn with antialiased strokes: lit segments glow over dim
## "ghost" eights, like the LED windows on a real instrument panel.

#  segment order: a top, b top-right, c bottom-right, d bottom, e bottom-left, f top-left, g middle
const GLYPHS := {
	"0": "abcdef", "1": "bc", "2": "abdeg", "3": "abcdg", "4": "bcfg", "5": "acdfg",
	"6": "acdefg", "7": "abc", "8": "abcdefg", "9": "abcdfg", "-": "g", " ": "", "_": "d",
	"A": "abcefg", "b": "cdefg", "C": "adef", "c": "deg", "d": "bcdeg", "E": "adefg", "F": "aefg",
	"H": "bcefg", "h": "cefg", "L": "def", "n": "ceg", "o": "cdeg", "P": "abefg", "r": "eg",
	"S": "acdfg", "t": "defg", "U": "bcdef", "u": "cde", "y": "bcdfg", "°": "abfg",
}
const RATIO := .54          # digit width / height
const GAP := .24             # spacing / height
const SLANT := .055


static func width(text: String, h: float) -> float:
	var w := 0.0
	for ch in text:
		if ch=="." or ch==":":
			w += h*.2
		else:
			w += h*(RATIO+GAP)
	return w-h*GAP if w>0 else 0.0


## Draws `text` with its top-left corner at `at`; returns the width used.
## `cells` pads on the left with ghost digits (right aligned readout).
static func draw(canvas: CanvasItem, at: Vector2, text: String, h: float, on: Color, cells := 0, ghost := true) -> float:
	var off := Color(on.darkened(.55),.13)
	var count := 0
	for ch in text:
		if ch!="." and ch!=":": count += 1
	var x := at.x
	if cells>count:
		for i in cells-count:
			if ghost: _digit(canvas,Vector2(x,at.y),"",h,on,off)
			x += h*(RATIO+GAP)
	for ch in text:
		if ch==".":
			var r := maxf(1.6,h*.07)
			canvas.draw_circle(Vector2(x-h*GAP*.25+r,at.y+h-r),r,on,true,-1,true)
			x += h*.2
			continue
		if ch==":":
			var r := h*.06
			canvas.draw_circle(Vector2(x+h*.02,at.y+h*.3),r,on,true,-1,true)
			canvas.draw_circle(Vector2(x-h*.02,at.y+h*.72),r,on,true,-1,true)
			x += h*.2
			continue
		_digit(canvas,Vector2(x,at.y),GLYPHS.get(ch,"g"),h,on,off if ghost else Color.TRANSPARENT)
		x += h*(RATIO+GAP)
	return x-at.x


# Unit endpoints in a..g order. Keep the gaps proportional at all sizes.
const STROKES := [
	Vector4(0,0,1,0), Vector4(1,0,1,.5), Vector4(1,.5,1,1),
	Vector4(0,1,1,1), Vector4(0,.5,0,1), Vector4(0,0,0,.5), Vector4(0,.5,1,.5)
]


static func _digit(canvas: CanvasItem, at: Vector2, lit: String, h: float, on: Color, off: Color) -> void:
	var thickness := h*.11
	var transform := Transform2D(Vector2(RATIO*h,0), Vector2(-SLANT*h,h), at+Vector2(SLANT*h,0))
	for i in STROKES.size():
		var active := lit.contains("abcdefg"[i])
		if not active and off.a<=0: continue
		var line: Vector4 = STROKES[i]
		var start := transform*Vector2(line.x,line.y)
		var end := transform*Vector2(line.z,line.w)
		var inset := (end-start).normalized()*thickness*.59
		if active:
			canvas.draw_line(start,end,Color(on,.12),thickness*1.6,true)
		canvas.draw_line(start+inset,end-inset,on if active else off,thickness,true)
