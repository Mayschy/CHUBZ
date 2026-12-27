extends Control
## The map's side panels: flight data on the left, the legend on the right, the
## view tabs on top and the key hints below. Each redraws when its text changes.

const Ink = preload("res://scripts/map/map_ink.gd")
const Layer = preload("res://scripts/ui/draw_layer.gd")
const GlobeBake = preload("res://scripts/fx/globe_bake.gd")
const World = preload("res://scripts/flight/world.gd")
const WIDTH := 360.0

var tab_rects: Array = [Rect2(),Rect2()]
var layers := {}
var faces := {}


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for id in ["panel","legend","tabs","hint"]:
		layers[id] = Layer.add(self,Vector2.ZERO,{"panel": _paint_panel, "legend": _paint_legend, "tabs": _paint_tabs, "hint": _paint_hint}[id])
		layers[id].set_anchors_and_offsets_preset(PRESET_FULL_RECT)


static func panel_rect() -> Rect2:
	return Rect2(28,28,WIDTH,600)


static func legend_rect(view: Vector2) -> Rect2:
	return Rect2(view.x-28-300,view.y-28-365-60,300,365)


## `b` telemetry, `coast` the prediction (coast.gd), `flat` the ground track view.
func show_flight(b: RefCounted, coast: RefCounted, flat: bool) -> void:
	var o: Dictionary = b.orbit
	var impact: Vector3 = coast.impact
	var status: String = o.status
	if not b.launched and b.altitude_agl<50: status = "ON THE PAD"
	elif b.afloat: status = "SPLASHED DOWN"
	elif b.on_ground: status = "LANDED"
	elif status=="": status = "LOW FLIGHT"
	var tint := _status_tint(o.status if status==o.status else "")
	var rows := [
		["ALTITUDE",Ink.km(b.altitude_asl),Ink.GOLD],
		["SPEED","%.0f m/s"%b.speed,Ink.GOLD],
		["APOAPSIS",(Ink.km(o.ap) if o.has("ap") and o.ap>50 else "—"),Ink.TEAL,Ink.clock(o.get("ta",-1.0))],
		["PERIAPSIS",(Ink.km(o.pe) if o.momentum>1 and o.pe>0 else "—"),Ink.TEAL,Ink.clock(o.get("tp",-1.0)) if o.pe>0 else ("below surface" if o.momentum>1 and b.launched else "")],
		["PERIOD",(Ink.clock(o.period).trim_prefix("T-") if o.has("period") and o.pe>0 else "—"),Ink.ICE],
		["INCLINATION",("%.1f°"%o.inc if o.has("inc") else "—"),Ink.ICE],
		["ORBIT SPEED","%.0f m/s"%o.circular,Ink.ICE],
		["IMPACT",(Ink.clock(coast.impact_time) if impact!=Vector3.ZERO else "—"),Ink.RED,
			("%.0f km from pad"%(World.radius*Vector3.UP.angle_to(impact)*.001) if impact!=Vector3.ZERO and not World.icy else "")],
	]
	layers.panel.show_state([World.icy,status,tint,rows])
	layers.legend.show_state([World.icy])
	layers.tabs.show_state([World.icy,flat])
	var hint := "DRAG  rotate      WHEEL  zoom      F  follow ship      TAB  globe / ground track      M  close"
	if World.icy: hint = "DRAG  rotate      WHEEL  zoom      F  follow ship      M  close"
	if flat: hint = "DRAG  pan      WHEEL  zoom      F  follow ship      TAB  globe / ground track      M  close"
	layers.hint.show_state([hint])


func _status_tint(status: String) -> Color:
	match status:
		"STABLE ORBIT": return SetDressing.LAMP_GREEN
		"SUBORBITAL FLIGHT": return SetDressing.LAMP_AMBER
		"ESCAPE": return SetDressing.LAMP_BLUE
		"UNSTABLE TRAJECTORY": return SetDressing.LAMP_RED
	return Color("#9fb3b6")


func _paint_panel(c: Control, icy: bool, status: String, tint: Color, rows: Array) -> void:
	var rect := panel_rect()
	c.draw_style_box(SetDressing.drawn("plate"),rect)
	var head := Rect2(rect.position+Vector2(6,5),Vector2(rect.size.x-12,36))
	c.draw_style_box(SetDressing.drawn("header"),head)
	c.draw_rect(Rect2(head.position+Vector2(14,7),Vector2(5,head.size.y-14)),Ink.ORANGE)
	SetDressing.engrave(c,head.position+Vector2(26,25),("KRYOS  ·  MAP" if icy else "CHUBTERRA  ·  MAP"),17,Color.WHITE)
	var box := Rect2(rect.position+Vector2(14,54),Vector2(rect.size.x-28,44))
	c.draw_style_box(SetDressing.drawn("recess"),box)
	SetDressing.draw_lamp(c,box.position+Vector2(24,22),8,tint,true)
	Ink.text(c,box.position+Vector2(44,29),status,tint,19,"caps")
	var y := box.end.y+12
	for row in rows:
		var line := Rect2(rect.position.x+14,y,rect.size.x-28,50)
		c.draw_style_box(SetDressing.drawn("recess"),line)
		Ink.text(c,line.position+Vector2(12,19),row[0],Color(Ink.ICE,.75),13,"caps")
		var value: String = row[1]
		var face := SetDressing.font("bold")
		c.draw_string(face,line.position+Vector2(12,42),value,HORIZONTAL_ALIGNMENT_LEFT,-1,21,row[2] if value!="—" else Color(Ink.ICE,.4))
		if row.size()>3 and row[3]!="" and (value!="—" or row[0]=="PERIAPSIS"):
			c.draw_string(SetDressing.font("caps"),line.position+Vector2(0,42),row[3],HORIZONTAL_ALIGNMENT_RIGHT,line.size.x-12,15,Color(Ink.ICE,.8))
		y += 56
	Ink.text(c,Vector2(rect.position.x+16,y+14),"Coast prediction: no thrust, no drag",Color(Ink.ICE,.6),13,"caps")


func _paint_legend(c: Control, icy: bool) -> void:
	var items := [
		["line",Ink.TEAL,"Trajectory in space"],["line",Ink.ORANGE,"Inside the atmosphere"],
		["dash",Ink.AIR,"Atmosphere top"],["diamond",Ink.TEAL,"Apoapsis / periapsis"],
		["ship",Ink.GOLD,"Your ship"],["crew",Color.WHITE,"Chubz outside"],["pad",Ink.ORANGE,"Launch pad"],["station",Ink.TEAL,"Station"],["impact",Ink.RED,"Predicted impact"],
		["dust",Ink.ORANGE,"Sandstorm"]]
	var rect := legend_rect(c.size)
	c.draw_style_box(SetDressing.drawn("plate"),rect)
	var head := Rect2(rect.position+Vector2(6,5),Vector2(rect.size.x-12,34))
	c.draw_style_box(SetDressing.drawn("header"),head)
	c.draw_rect(Rect2(head.position+Vector2(14,7),Vector2(5,head.size.y-14)),Ink.ORANGE)
	SetDressing.engrave(c,head.position+Vector2(26,24),"LEGEND",15,Color.WHITE)
	var y := rect.position.y+62
	for it in items:
		if icy and it[0] in ["pad","station","dust"]: continue
		var at := Vector2(rect.position.x+36,y)
		match it[0]:
			"line": c.draw_line(at-Vector2(14,0),at+Vector2(14,0),it[1],3,true)
			"dash":
				c.draw_line(at-Vector2(14,0),at-Vector2(4,0),it[1],2)
				c.draw_line(at+Vector2(4,0),at+Vector2(14,0),it[1],2)
			"diamond": Ink.diamond(c,at,7,it[1])
			"ship": c.draw_colored_polygon(PackedVector2Array([at+Vector2(10,0),at+Vector2(-7,-8),at+Vector2(-3,0),at+Vector2(-7,8)]),it[1])
			"crew":
				c.draw_circle(at,8,Color(.02,.07,.11))
				c.draw_circle(at,5.5,it[1])
			"pad": c.draw_rect(Rect2(at-Vector2(6,6),Vector2(12,12)),it[1],false,2.5)
			"station":
				Ink.helipad(c,at,7,Vector2(3,4),it[1],1,1.6)
			"dust":
				c.draw_circle(at,8,Color(.57,.20,.045))
				c.draw_arc(at,8,0,TAU,24,it[1],1.5,true)
			"impact":
				Ink.cross(c,at,6,it[1],3,false)
		Ink.text(c,at+Vector2(26,6),it[2],SetDressing.TEXT,15)
		y += 23
	if icy:
		Ink.text(c,Vector2(rect.position.x+20,y+18),"KRYOS   /   75 km radius",Ink.ICE,15)
		Ink.text(c,Vector2(rect.position.x+20,y+47),"Gravity    1.65 m/s²",Ink.ICE,15)
		Ink.text(c,Vector2(rect.position.x+20,y+76),"Thin air   8.5 km",Ink.ICE,15)
		return
	# Elevation ramp, sampled from the bake palette.
	Ink.text(c,Vector2(rect.position.x+20,y+8),"ELEVATION",Color(Ink.ICE,.75),12,"caps")
	var bar := Rect2(rect.position.x+20,y+16,rect.size.x-40,12)
	var steps := 72
	var lake := .14
	for i in steps:
		var f := float(i)/(steps-1)
		var e := lerpf(-40,Terrain.SEA,f/lake) if f<lake else lerpf(0,Terrain.TOP,(f-lake)/(1-lake))
		c.draw_rect(Rect2(bar.position.x+bar.size.x*i/steps,bar.position.y,bar.size.x/steps+1,bar.size.y),GlobeBake.paint(e))
	c.draw_rect(bar,Color(0,0,0,.5),false,1)
	var face := SetDressing.font("caps")
	var marks := [["SEA",lake*.5],["0",lake],["2 km",lake+(1-lake)*.5],["4 km",1.0]]
	for m in marks:
		var x: float = bar.position.x+bar.size.x*m[1]
		c.draw_line(Vector2(x,bar.end.y),Vector2(x,bar.end.y+4),Ink.ICE,1)
		var w := face.get_string_size(m[0],HORIZONTAL_ALIGNMENT_LEFT,-1,11).x
		var left := clampf(x-w*.5,bar.position.x-4,bar.end.x-w+4)
		if m[0]=="0": continue
		c.draw_string(face,Vector2(left,bar.end.y+18),m[0],HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color(Ink.ICE,.8))


func _paint_tabs(c: Control, icy: bool, flat: bool) -> void:
	var names := ["GLOBE","GROUND TRACK"]
	var x := c.size.x*.5+WIDTH*.35-170
	for i in 2:
		if icy and i==1: continue
		var on := flat==(i==1)
		var rect := Rect2(x+i*172,26,164,40)
		tab_rects[i] = rect
		if on:
			c.draw_texture_rect(SetDressing.texture("glow"),rect.grow_individual(18,20,18,20),false,Color(Ink.TEAL,.35))
		var kind := "primary" if on else "secondary"
		if not faces.has(kind): faces[kind] = SetDressing.button_face(kind,"normal")
		c.draw_style_box(faces[kind],rect)
		var face := SetDressing.font("caps")
		c.draw_string(face,rect.position+Vector2(0,26),names[i],HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,15,SetDressing.DARK_TEXT if on else Ink.ICE)


func _paint_hint(c: Control, hint: String) -> void:
	var w := SetDressing.font("caps").get_string_size(hint,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+48
	var bar := Rect2(c.size.x*.5-w*.5,c.size.y-58,w,36)
	c.draw_style_box(SetDressing.drawn("recess"),bar)
	Ink.text(c,bar.position+Vector2(24,24),hint,Ink.ICE,15,"caps")
