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
	var count := 0
	for ch in text:
		if ch!="." and ch!=":": count += 1
	var glow := PackedVector2Array()
	var lit := PackedVector2Array()
	var dim := PackedVector2Array()
	var x := at.x
	if cells>count:
		var blank: Array = _strokes("")
		for i in cells-count:
			dim.append_array(Transform2D(0,Vector2(h,h),0,Vector2(x,at.y))*blank[2])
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
		var strokes: Array = _strokes(GLYPHS.get(ch,"g"))
		var place := Transform2D(0,Vector2(h,h),0,Vector2(x,at.y))
		glow.append_array(place*strokes[0])
		lit.append_array(place*strokes[1])
		dim.append_array(place*strokes[2])
		x += h*(RATIO+GAP)
	# One call per colour: a readout is up to 84 strokes.
	if not glow.is_empty(): canvas.draw_multiline(glow,Color(on,.12),h*THICKNESS*1.6,true)
	if ghost and not dim.is_empty(): canvas.draw_multiline(dim,Color(on.darkened(.55),.13),h*THICKNESS,true)
	if not lit.is_empty(): canvas.draw_multiline(lit,on,h*THICKNESS,true)
	return x-at.x


# Unit endpoints in a..g order. Keep the gaps proportional at all sizes.
const STROKES := [
	Vector4(0,0,1,0), Vector4(1,0,1,.5), Vector4(1,.5,1,1),
	Vector4(0,1,1,1), Vector4(0,.5,0,1), Vector4(0,0,0,.5), Vector4(0,.5,1,.5)
]
const THICKNESS := .11
static var _glyphs := {}      # lit segments -> [glow, lit, dim] line ends, digit height 1


static func _strokes(on: String) -> Array:
	if not _glyphs.has(on):
		var shear := Transform2D(Vector2(RATIO,0), Vector2(-SLANT,1), Vector2(SLANT,0))
		var sets := [PackedVector2Array(),PackedVector2Array(),PackedVector2Array()]
		for i in STROKES.size():
			var line: Vector4 = STROKES[i]
			var start := shear*Vector2(line.x,line.y)
			var end := shear*Vector2(line.z,line.w)
			var inset := (end-start).normalized()*THICKNESS*.59
			var active := on.contains("abcdefg"[i])
			if active: sets[0].append_array([start,end])
			sets[1 if active else 2].append_array([start+inset,end-inset])
		_glyphs[on] = sets
	return _glyphs[on]
