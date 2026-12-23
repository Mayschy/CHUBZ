extends RefCounted
## Colours, number formats and small marks shared by the map and its panels.

const TEAL = Color("#74e5da")
const GOLD = Color("#ffc468")
const ORANGE = Color("#f29a2e")
const RED = Color("#ff6a4d")
const AIR = Color("#6fb6ff")
const ICE = Color("#bfe9ec")


static func text(c: CanvasItem, at: Vector2, s: String, tint := Color.WHITE, px := 18, kind := "bold", align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var face := SetDressing.font(kind)
	c.draw_string(face,at+Vector2(1,2),s,align,width,px,Color(0,0,0,.65*tint.a))
	c.draw_string(face,at,s,align,width,px,tint)


static func diamond(c: CanvasItem, at: Vector2, radius: float, tint: Color) -> void:
	var pts := PackedVector2Array([at+Vector2(0,-radius),at+Vector2(radius,0),at+Vector2(0,radius),at+Vector2(-radius,0)])
	c.draw_colored_polygon(pts,Color(0.02,.07,.11,.9))
	pts.append(pts[0])
	c.draw_polyline(pts,tint,2.5,true)
	c.draw_circle(at,radius*.32,tint)


static func cross(c: CanvasItem, at: Vector2, arm: float, tint: Color, width: float, smooth := true) -> void:
	c.draw_line(at+Vector2(-arm,-arm),at+Vector2(arm,arm),tint,width,smooth)
	c.draw_line(at+Vector2(-arm,arm),at+Vector2(arm,-arm),tint,width,smooth)


## Station mark: a dark disc, a ring and the "H" of a helipad.
static func helipad(c: CanvasItem, at: Vector2, radius: float, arm: Vector2, tint: Color, alpha: float, width: float) -> void:
	c.draw_circle(at,radius,Color(0.02,.07,.11,.9*alpha))
	c.draw_arc(at,radius,0,TAU,32,Color(tint,alpha),2.5,true)
	var white := Color(Color.WHITE,alpha)
	c.draw_line(at+Vector2(-arm.x,-arm.y),at+Vector2(-arm.x,arm.y),white,width)
	c.draw_line(at+Vector2(arm.x,-arm.y),at+Vector2(arm.x,arm.y),white,width)
	c.draw_line(at+Vector2(-arm.x,0),at+Vector2(arm.x,0),white,width)


static func clock(t: float) -> String:
	if t<0: return ""
	var s := int(t)
	if s>=3600: return "T-%d:%02d:%02d"%[s/3600,(s/60)%60,s%60]
	return "T-%d:%02d"%[s/60,s%60]


static func km(m: float) -> String:
	if absf(m)<10000: return "%.0f m"%m
	return "%.1f km"%(m*.001)
