extends RefCounted
## Painter of a contract's route: the arc of Chubterra from the spaceport to a station with
## the flight above it, or the transfer to Kryos. Same scale for every station, so a short
## hop looks short.

const Desk = preload("res://scripts/ui/desk_kit.gd")
const SPACE := 70000.0
const BASE := {&"kettle": Color("#7fae57"), &"polar": Color("#dcecf4"), &"dune": Color("#e0b56a"), &"ridge": Color("#8d8791"), &"kryos": Color("#bfe0ee")}


static func distance(contract: Dictionary) -> float:
	if contract.station==&"kryos": return float(load("res://data/kryos.tres").get_meta("orbit_radius"))
	return float(Stations.by_id(contract.station).range)


static func distance_text(contract: Dictionary) -> String:
	var km := str(roundi(distance(contract)/1000.))
	return (km.insert(km.length()-3," ") if km.length()>3 else km)+" km"


static func paint(c: Control, contract: Dictionary) -> void:
	var size := c.size
	c.draw_style_box(Desk.box(Color("#0a141b"),Desk.LINE,1,8),Rect2(Vector2.ZERO,size))
	var random := RandomNumberGenerator.new()
	random.seed = 12
	for i in 46:
		c.draw_circle(Vector2(random.randf()*size.x,random.randf()*size.y*.6),random.randf_range(.6,1.5),Color(1,1,1,random.randf_range(.12,.45)))
	if contract.station==&"kryos": _transfer(c,contract)
	else: _hop(c,contract)


static func _hop(c: Control, contract: Dictionary) -> void:
	var size := c.size
	var scale := size.x*.74/470000.
	var r := Terrain.RADIUS*scale
	var core := Vector2(size.x*.5,size.y*.70+r)
	var half := distance(contract)/Terrain.RADIUS*.5
	c.draw_circle(core,r+SPACE*scale,Color("#16384a55"),true,-1,true)
	_dashes(c,core,r+SPACE*scale,-1.2,1.2,Color("#5f8fa0"),1.5,.018)
	c.draw_circle(core,r,Color("#1d4a4d"),true,-1,true)
	c.draw_arc(core,r,-PI,0,220,Color("#3f8f86"),4,true)
	c.draw_string(ThemeDB.fallback_font,core+Vector2(sin(-.62),-cos(.62))*(r+SPACE*scale)+Vector2(-66,-6),"70 km",HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("#7fa9b7"))
	var at := func(a: float, h: float) -> Vector2: return core+Vector2(sin(a),-cos(a))*(r+h*scale)
	var top := clampf(distance(contract)*.42,75000.,120000.)
	var line := PackedVector2Array()
	for i in 61:
		var u := i/60.
		line.append(at.call(lerpf(-half,half,u),top*pow(sin(PI*u),.62)))
	c.draw_polyline(line,Desk.AMBER,3.5,true)
	_ship(c,line[38],line[39]-line[38])
	_place(c,at.call(-half,0.),-half,Desk.WARM,"SPACEPORT",-1)
	_place(c,at.call(half,0.),half,BASE.get(contract.station,Desk.TEAL),String(contract.client).to_upper(),1)
	_caption(c,contract)


static func _transfer(c: Control, contract: Dictionary) -> void:
	var size := c.size
	var home := Vector2(size.x*.17,size.y*.52)
	var moon := Vector2(size.x*.82,size.y*.36)
	c.draw_circle(home,76,Color("#16384a88"),true,-1,true)
	c.draw_circle(home,62,Color("#1d4a4d"),true,-1,true)
	c.draw_arc(home,62,0,TAU,90,Color("#3f8f86"),3,true)
	_dashes(c,home,home.distance_to(moon),-.55,2.4,Color("#3b5865"),1.5,.022)
	c.draw_circle(moon,46,Color("#9fc6d822"),true,-1,true)
	c.draw_circle(moon,31,Color("#8fb3c4"),true,-1,true)
	c.draw_circle(moon+Vector2(-6,-6),23,Color("#c3dde8"),true,-1,true)
	# Once round the planet, then the long half ellipse, then round the moon.
	c.draw_arc(home,94,-PI*.5,PI,80,Desk.AMBER,3.5,true)
	var from := home+Vector2(-94,0)
	var to := moon+Vector2(-8,-60)
	var line := PackedVector2Array()
	for i in 61: line.append(from.bezier_interpolate(from+Vector2(0,-160),to+Vector2(-300,-26),to,i/60.))
	c.draw_polyline(line,Desk.AMBER,3.5,true)
	c.draw_arc(moon,60.5,-PI*.54,PI*.28,40,Desk.AMBER,3.5,true)
	_ship(c,line[40],line[41]-line[40])
	c.draw_line(moon+Vector2(20,24),moon+Vector2(27,4),Desk.WARM,3,true)
	c.draw_colored_polygon(PackedVector2Array([moon+Vector2(27,3),moon+Vector2(46,11),moon+Vector2(24,16)]),Desk.ORANGE)
	var bold := SetDressing.font("bold")
	c.draw_string(bold,home+Vector2(-100,126),"CHUBTERRA",HORIZONTAL_ALIGNMENT_CENTER,200,17,Desk.MUTED)
	c.draw_string(bold,moon+Vector2(-100,92),"KRYOS",HORIZONTAL_ALIGNMENT_CENTER,200,17,Desk.WARM)
	_caption(c,contract)


static func _caption(c: Control, contract: Dictionary) -> void:
	c.draw_string(SetDressing.font("bold"),Vector2(0,44),distance_text(contract),HORIZONTAL_ALIGNMENT_RIGHT,c.size.x-24,28,Desk.WARM)


static func _dashes(c: Control, core: Vector2, r: float, from: float, to: float, tint: Color, width: float, step: float) -> void:
	var a := from
	while a<to:
		c.draw_line(core+Vector2(sin(a),-cos(a))*r,core+Vector2(sin(a+step*.5),-cos(a+step*.5))*r,tint,width,true)
		a += step


static func _ship(c: Control, at: Vector2, along: Vector2) -> void:
	var f := along.normalized()
	var s := f.orthogonal()
	c.draw_colored_polygon(PackedVector2Array([at+f*15,at+f*4+s*6,at-f*10+s*6,at-f*10-s*6,at+f*4-s*6]),Desk.WARM)
	c.draw_colored_polygon(PackedVector2Array([at-f*11+s*4,at-f*18,at-f*11-s*4]),Desk.ORANGE)


static func _place(c: Control, at: Vector2, lean: float, tint: Color, name: String, side: int) -> void:
	var up := Vector2(sin(lean),-cos(lean))
	c.draw_circle(at,11,Color("#0a141b"),true,-1,true)
	c.draw_circle(at,8,tint,true,-1,true)
	c.draw_string(SetDressing.font("bold"),at-up*36+Vector2(-290 if side<0 else -10,6),name,HORIZONTAL_ALIGNMENT_RIGHT if side<0 else HORIZONTAL_ALIGNMENT_LEFT,300,17,Desk.WARM)
