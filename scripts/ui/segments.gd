extends RefCounted
## Seven-segment readouts drawn with polygons: lit segments glow over dim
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
const SLANT := .08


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
			canvas.draw_circle(Vector2(x-h*GAP*.25+r,at.y+h-r),r,on)
			x += h*.2
			continue
		if ch==":":
			var r := h*.06
			canvas.draw_circle(Vector2(x+h*.02,at.y+h*.3),r,on)
			canvas.draw_circle(Vector2(x-h*.02,at.y+h*.72),r,on)
			x += h*.2
			continue
		_digit(canvas,Vector2(x,at.y),GLYPHS.get(ch,"g"),h,on,off if ghost else Color.TRANSPARENT)
		x += h*(RATIO+GAP)
	return x-at.x


static func _digit(canvas: CanvasItem, at: Vector2, lit: String, h: float, on: Color, off: Color) -> void:
	var w := h*RATIO
	var t := h*.105
	var half := h*.5
	var spans := {
		"a": [Vector2(0,0),Vector2(w,0),true], "d": [Vector2(0,h),Vector2(w,h),true], "g": [Vector2(0,half),Vector2(w,half),true],
		"f": [Vector2(0,0),Vector2(0,half),false], "b": [Vector2(w,0),Vector2(w,half),false],
		"e": [Vector2(0,half),Vector2(0,h),false], "c": [Vector2(w,half),Vector2(w,h),false],
	}
	for key in spans:
		var lit_now := lit.contains(key)
		if not lit_now and off.a<=0: continue
		var s: Array = spans[key]
		var poly := _segment(s[0],s[1],t,s[2])
		for i in poly.size():
			var p: Vector2 = poly[i]
			poly[i] = at+Vector2(p.x+(h-p.y)*SLANT,p.y)
		if lit_now:
			var halo := PackedVector2Array()
			var mid := (poly[0]+poly[3])*.5
			for p in poly: halo.append(mid+(p-mid)*1.0+(p-mid).normalized()*t*.45)
			canvas.draw_colored_polygon(halo,Color(on,.16))
			canvas.draw_colored_polygon(poly,on)
		else:
			canvas.draw_colored_polygon(poly,off)


static func _segment(a: Vector2, b: Vector2, t: float, horizontal: bool) -> PackedVector2Array:
	var gap := t*.32
	var dir := (b-a).normalized()
	var n := Vector2(-dir.y,dir.x)
	var p := a+dir*gap
	var q := b-dir*gap
	var k := t*.5
	return PackedVector2Array([p,p+dir*k+n*k,q-dir*k+n*k,q,q-dir*k-n*k,p+dir*k-n*k])
