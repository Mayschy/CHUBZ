extends RefCounted
## Painter of a contract's route: the arc of Chubterra from the spaceport to a station with
## the flight above it, or the transfer to Kryos. Same scale for every station, so a short
## hop looks short.

const Desk = preload("res://scripts/ui/desk_kit.gd")
const SPACE := 70000.0
const BASE := {&"kettle": Color("#7fae57"), &"polar": Color("#dcecf4"), &"dune": Color("#e0b56a"), &"ridge": Color("#8d8791"), &"kryos": Color("#bfe0ee"), &"crater": Color("#c9774a"), &"beacon": Color("#e2603a")}


const ORBIT := 160000.0           # Halfway Station, orbital.gd
const DOCKING := [&"office_dock", &"halfway_line", &"halfway_photo"]     # flights up there


static func up_there(contract: Dictionary) -> bool:
	return contract.id in DOCKING or &"halfway" in [contract.get("station",&""),contract.get("from",&"")]


## Between the two ends of the route; 0 for a flight of the office.
static func distance(contract: Dictionary) -> float:
	if up_there(contract): return ORBIT
	if contract.has("client_id") and contract.station!=&"kryos":
		if contract.kind=="flight" and contract.station==&"": return 0.
		if CareerJobs.HALFWAY_ID in [contract.from,contract.station]: return 160000.
		return Terrain.RADIUS*_dir(contract.from).angle_to(_dir(contract.station))
	if contract.station==&"kryos": return float(load("res://data/kryos.tres").get_meta("orbit_radius"))
	return float(Stations.by_id(contract.station).range)


static func _dir(place: StringName) -> Vector3:
	return Vector3.UP if place==CareerJobs.HOME else Stations.direction(Stations.place(place))


## "Kettle Flats to Dune Sea   ·   421 km", for lists.
static func summary(contract: Dictionary) -> String:
	if contract.kind=="flight": return contract.goal
	var words := {"delivery": "Deliver to %s","return": "Bring home from %s","parcel": "%s to %s","passenger": "Passenger, %s to %s"}
	var ends := [CareerJobs.place(contract.from).trim_prefix("the ").capitalize(),CareerJobs.place(contract.station).trim_prefix("the ").capitalize()]
	var text: String = words[contract.kind] % (ends if contract.kind in ["parcel","passenger"] else ends[1] if contract.kind=="delivery" else ends[0])
	return "%s   ·   %s" % [text,distance_text(contract)]


static func distance_text(contract: Dictionary) -> String:
	var km := str(roundi(distance(contract)/1000.))
	return (km.insert(km.length()-3," ") if km.length()>3 else km)+(" km up" if up_there(contract) else " km")


static func paint(c: Control, contract: Dictionary) -> void:
	var size := c.size
	c.draw_style_box(Desk.box(Color("#0a141b"),Desk.LINE,1,8),Rect2(Vector2.ZERO,size))
	var random := RandomNumberGenerator.new()
	random.seed = 12
	for i in 46:
		c.draw_circle(Vector2(random.randf()*size.x,random.randf()*size.y*.6),random.randf_range(.6,1.5),Color(1,1,1,random.randf_range(.12,.45)))
	if up_there(contract): _halfway(c,contract)
	elif contract.get("kind","")=="flight" and contract.station==&"": _climb(c,contract)
	elif contract.station==&"kryos": _transfer(c,contract)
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
	var ends := [["SPACEPORT",Desk.WARM],[String(contract.client).to_upper(),BASE.get(contract.station,Desk.TEAL)]]
	if contract.has("client_id"):
		ends = [contract.from,contract.station].map(func(id): return ["SPACEPORT" if id==CareerJobs.HOME else CareerJobs.place(id).to_upper(),BASE.get(id,Desk.WARM if id==CareerJobs.HOME else Desk.TEAL)])
	_place(c,at.call(-half,0.),-half,ends[0][1],ends[0][0],-1)
	_place(c,at.call(half,0.),half,ends[1][1],ends[1][0],1)
	_caption(c,contract)


## Up to the wheel over the planet, down from it, or both.
static func _halfway(c: Control, contract: Dictionary) -> void:
	var size := c.size
	var scale := size.y*.50/ORBIT
	var r := Terrain.RADIUS*scale
	var core := Vector2(size.x*.5,size.y*.80+r)
	var at := func(x: float, h: float) -> Vector2: return core+Vector2(sin(x/r),-cos(x/r))*(r+h*scale)
	c.draw_arc(core,r+SPACE*scale*.5,-PI,0,220,Color("#16384a55"),SPACE*scale,true)
	c.draw_colored_polygon(_cap(core,r,size),Color("#1d4a4d"))
	c.draw_arc(core,r,-PI*.75,-PI*.25,160,Color("#3f8f86"),4,true)
	_dashes(c,core,r+ORBIT*scale,-1.15,1.15,Color("#5f8fa0"),1.5,14./r)
	c.draw_string(ThemeDB.fallback_font,at.call(-size.x*.22,ORBIT)+Vector2(-62,-6),"160 km",HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("#7fa9b7"))
	var hub: Vector2 = at.call(size.x*.13,ORBIT)
	var down: bool = contract.get("from",&"")==&"halfway"
	var far: StringName = contract.station if down else CareerJobs.HOME
	var side := 1. if down and far!=CareerJobs.HOME else -1.
	var foot: Vector2 = at.call(size.x*.10*side,0.)
	# A ship arrives from below, nose first, and leaves the same way.
	var port := hub+Vector2(0,40)
	var line := PackedVector2Array()
	for i in 61: line.append(foot.bezier_interpolate(foot+Vector2(size.x*.05*side,-size.y*.42),port+Vector2(size.x*.02*side,size.y*.34),port,i/60.))
	c.draw_polyline(line,Desk.AMBER,3.5,true)
	_ship(c,line[34],(line[33]-line[34]) if down else (line[35]-line[34]))
	if contract.id==&"halfway_line": c.draw_polyline(PackedVector2Array([line[56],hub+Vector2(-30,26),hub+Vector2(-13,9)]),Desk.ORANGE,2.,true)
	_wheel(c,hub)
	c.draw_string(SetDressing.font("bold"),hub+Vector2(64,-16),"HALFWAY",HORIZONTAL_ALIGNMENT_LEFT,300,17,Desk.WARM)
	_place(c,foot,(foot.x-core.x)/r,BASE.get(far,Desk.WARM if far==CareerJobs.HOME else Desk.TEAL),"SPACEPORT" if far==CareerJobs.HOME else CareerJobs.place(far).to_upper(),-1 if side<0. else 1)
	_caption(c,contract)


static func _cap(core: Vector2, r: float, size: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array([Vector2(size.x-3,size.y-3),Vector2(3,size.y-3)])
	for i in 41:
		var x := lerpf(3.,size.x-3.,i/40.)-core.x
		out.append(Vector2(core.x+x,minf(size.y-3.,core.y-sqrt(maxf(0.,r*r-x*x)))))
	return out


## The station from its front: wheel, cross, four long pairs of panels.
static func _wheel(c: Control, at: Vector2) -> void:
	for q in [-1.,1.]:
		for x in [31.,36.,43.,48.]:
			for v in [-1.,1.]: c.draw_rect(Rect2(at+Vector2(q*x-1.8,v*21.-(16. if v>0. else 16.)),Vector2(3.6,32)),Color("#3c5aa0"))
		c.draw_line(at,at+Vector2(q*56,0),Desk.WARM,3.,true)
		c.draw_line(at,at+Vector2(0,q*44),Desk.WARM,3.,true)
	c.draw_arc(at,33.,0,TAU,72,Color("#0a141b"),8.,true)
	c.draw_arc(at,33.,0,TAU,72,Desk.WARM,4.5,true)
	for i in 24: c.draw_circle(at+Vector2.from_angle(i*TAU/24.)*33.,1.,Desk.AMBER)
	c.draw_circle(at,11.,Desk.WARM,true,-1,true)
	c.draw_circle(at,6.,Color("#0a141b"),true,-1,true)
	c.draw_arc(at,8.,0,TAU,32,Desk.AMBER,1.6,true)


## Straight up and down again, or once round: the flights of the office.
static func _climb(c: Control, contract: Dictionary) -> void:
	var size := c.size
	var ground := size.y*.84
	if contract.id==&"office_orbit":
		var core := Vector2(size.x*.5,size.y*.5)
		c.draw_circle(core,92,Color("#1d4a4d"),true,-1,true)
		c.draw_arc(core,92,0,TAU,90,Color("#3f8f86"),3,true)
		c.draw_arc(core,116,-PI*.5,PI*1.36,120,Desk.AMBER,3.5,true)
		_ship(c,core+Vector2.from_angle(PI*1.36)*116,Vector2.from_angle(PI*1.86))
		c.draw_circle(core+Vector2(0,-92),7,Desk.WARM,true,-1,true)
		return
	# Height on a square-root scale: 1 km and 80 km both have to be readable.
	var tops := {&"office_ground":1000.,&"office_ten":10000.,&"office_crew":10000.,&"office_soft":3000.,&"office_engine":5000.,&"office_stage":2000.,&"office_space":70000.,&"office_wave":80000.}
	var y := func(h: float) -> float: return ground-sqrt(h/90000.)*size.y*.72
	c.draw_rect(Rect2(2,ground,size.x-4,size.y-ground-3),Color("#1d4a4d"))
	c.draw_line(Vector2(2,ground),Vector2(size.x-2,ground),Color("#3f8f86"),4,true)
	for mark in [1000.,10000.,70000.]:
		var h: float = y.call(mark)
		for x in range(20,int(size.x)-90,18): c.draw_line(Vector2(x,h),Vector2(x+8,h),Color("#33515e"),1.5,true)
		c.draw_string(ThemeDB.fallback_font,Vector2(size.x-80,h+6),"%d km" % int(mark/1000.),HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("#7fa9b7"))
	var peak: float = y.call(float(tops.get(contract.id,1000.)))
	var line := PackedVector2Array()
	for i in 61:
		var u := i/60.
		line.append(Vector2(size.x*lerpf(.36,.62,u),lerpf(ground,peak,sin(PI*u))))
	c.draw_polyline(line,Desk.AMBER,3.5,true)
	_ship(c,line[17],line[18]-line[17])
	c.draw_circle(line[0],8,Desk.WARM,true,-1,true)
	c.draw_circle(line[60],8,Desk.TEAL,true,-1,true)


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
	c.draw_string(SetDressing.font("bold"),Vector2(at.x-up.x*4+(20 if side<0 else -320),minf(at.y-up.y*4+5,c.size.y-8)),name,HORIZONTAL_ALIGNMENT_LEFT if side<0 else HORIZONTAL_ALIGNMENT_RIGHT,300,17,Desk.WARM)
