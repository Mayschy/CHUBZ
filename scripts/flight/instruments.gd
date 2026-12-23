extends Control
## Cockpit instrument panel: telemetry readouts, lamps and the attitude ball,
## grouped into collapsible modules (scripts/ui/hud_module.gd).
##   F1 Flight data   F2 Engines & fuel   F3 Recovery & heat   F4 Controls
##   F5 Attitude      F6 all panels       (or click a panel header)
## The annunciator strip at the top centre always stays visible.

const ICE = Color("#84e2e0")
const AMBER = Color("#ffb650")
const INK = Color("#091c29ed")
const Telemetry = preload("res://scripts/flight/telemetry.gd")
const Module = preload("res://scripts/ui/hud_module.gd")
const Segments = preload("res://scripts/ui/segments.gd")
const Layer = preload("res://scripts/ui/draw_layer.gd")
const LCD = Color("#ffc25a")         # amber segment digits
const LCD_TEAL = Color("#6ff5dc")
const MARGIN := 22.0
const KEYS := [KEY_F1,KEY_F2,KEY_F3,KEY_F4,KEY_F5]

var telemetry: Telemetry
var ball := ColorRect.new()
var frame: Basis = Basis.IDENTITY
var surface: bool = true
var agl: bool = false
var up: Vector3 = Vector3.UP
var altitude: float = 0.0
var height: float = 0.0
var layer: String = "Troposphere"
var density: float = 1.225
var orbit: Dictionary = {}
var center: Vector2 = Vector2.ZERO
var load_g: float = 1.0
var display_speed := 0.0
var display_climb := 0.0
var display_g := 1.0
var previous_agl := false
## Vehicle state the telemetry snapshot does not carry; flight_hud fills it.
var vehicle := {"legs": false, "legs_down": false, "lights": false, "engines": 0,
	"stage": 0, "stages": 1, "guided": false, "mode": ""}

var modules: Array = []              # [flight, engines, recovery, controls, attitude]
var flight_data: Module
var engines: Module
var recovery: Module
var controls: Module
var attitude: Module
var layers: Dictionary = {}          # name -> Layer, each redrawn on its own
var warning: String = ""
var portraits: float = 368.0         # width of the bottom-right portrait row
var clock: float = 0.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	layers.strip = Layer.add(self,size,_paint_strip)
	layers.strip.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	flight_data = _module("flight","FLIGHT DATA","F1",Vector2(404,240))
	engines = _module("engines","ENGINES & FUEL","F2",Vector2(404,250))
	recovery = _module("recovery","RECOVERY & HEAT","F3",Vector2(404,212))
	controls = _module("controls","CONTROLS","F4",Vector2(404,280),false)
	attitude = _module("attitude","ATTITUDE","F5",Vector2(600,266))
	flight_data.accent = SetDressing.TEAL
	attitude.accent = SetDressing.TEAL
	_layers(flight_data,{"flight": _paint_flight, "altitude": _paint_altitude, "tape": _paint_tape,
		"speed": _paint_speed, "climb": _paint_climb, "orbit": _paint_orbit})
	_layers(engines,{"tank": _paint_tank, "battery": _paint_battery, "gauge": _paint_gauge,
		"percent": _paint_percent, "propellant": _paint_propellant, "engines": _paint_engines, "power": _paint_power})
	_layers(recovery,{"recovery": _paint_recovery})
	_layers(attitude,{"heading": _paint_readout, "pitch": _paint_readout, "throttle": _paint_readout, "load": _paint_readout,
		"dials": _paint_dials, "throttle_needle": _paint_needle, "load_needle": _paint_needle, "bezels": _paint_bezels})
	ball.mouse_filter = MOUSE_FILTER_IGNORE
	ball.size = Vector2(220,220)
	ball.material = ShaderMaterial.new()
	ball.material.shader = preload("res://scripts/flight/ball.gdshader")
	attitude.content.add_child(ball)
	_layers(attitude,{"markers": _paint_markers})      # bezel and markers above the ball
	for m in modules:
		m.resized.connect(_arrange)
	center = Vector2(300,134)
	ball.position = center-ball.size/2
	_arrange()


func _module(id: String, title: String, key: String, body: Vector2, default_open := true) -> Module:
	var m := Module.new(id,title,key,body,default_open)
	add_child(m)
	modules.append(m)
	return m


func _layers(module: Module, painters: Dictionary) -> void:
	for id in painters:
		layers[id] = Layer.add(module.content,module.body_size,painters[id])


## Opens or closes one panel (0..4) or all of them (index -1).
func set_panel(index: int, value: bool) -> void:
	for i in modules.size():
		if index<0 or index==i:
			modules[i].set_open(value)


func toggle_panel(index: int) -> void:
	if index<0:
		var any_open := modules.any(func(m): return m.open)
		set_panel(-1,not any_open)
	else:
		modules[index].toggle()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or not is_visible_in_tree():
		return
	var index := KEYS.find(event.physical_keycode)
	if event.physical_keycode==KEY_F6:
		index = -1
	elif index<0:
		return
	toggle_panel(index)
	get_viewport().set_input_as_handled()


## Top edge of the attitude module (the hatch badge sits above it).
func attitude_top() -> float:
	return attitude.position.y


func _arrange() -> void:
	var view: Vector2 = size if size.x>0 else Vector2(1920,1080)
	var y := MARGIN
	for m in [flight_data,controls]:
		m.position = Vector2(MARGIN,y)
		y += m.height()+12
	y = MARGIN
	for m in [engines,recovery]:
		m.position = Vector2(view.x-MARGIN-m.body_size.x,y)
		y += m.height()+12
	var x := (view.x-attitude.body_size.x)*.5
	x = minf(x,view.x-portraits-24-attitude.body_size.x)
	attitude.position = Vector2(maxf(MARGIN,x),view.y-14-attitude.height())


func update_panel(delta: float) -> void:
	var b := telemetry
	var first := clock==0.0
	clock += delta
	up = b.up
	height = b.altitude_asl
	orbit = b.orbit
	var shown: float = b.altitude_agl if agl else height
	# Filter the instruments only. Warnings must react to the raw snapshot.
	var blend := 1.0 if first else 1.0-exp(-18.0*delta)
	altitude = shown if first or previous_agl!=agl else lerpf(altitude,shown,1-exp(-25*delta))
	previous_agl = agl
	display_speed = lerpf(display_speed,b.velocity.length(),blend)
	display_climb = lerpf(display_climb,b.velocity.dot(up),blend)
	display_g = lerpf(display_g,b.load_g,blend)
	density = RocketForces.air(height)
	layer = RocketForces.layer(height)
	load_g = b.load_g
	var pose := b.pose.orthonormalized()
	var east := Vector3.FORWARD.cross(up).normalized()
	if east.is_zero_approx():
		east = Vector3.RIGHT
	var local := Basis(east,up,east.cross(up))
	frame = local.transposed()*Basis(pose.x,-pose.z,pose.y)
	ball.material.set_shader_parameter("frame",frame)
	warning = _warning()
	var fuel := b.fuel/maxf(1,b.capacity)
	flight_data.summary = "%s   %.0f m/s" % [metric(maxf(0,altitude)),display_speed]
	engines.summary = "%d%%  ·  %d/%d" % [fuel*100,mini(vehicle.stage+1,vehicle.stages),vehicle.stages]
	recovery.summary = _chute_word()+("   %.0f °C" % b.heat if b.heat>90 else "")
	controls.summary = ""
	attitude.summary = "HDG %03d°  PIT %+d°" % _heading()
	_arrange()
	_show_strip()
	if flight_data.body.visible: _show_flight()
	if engines.body.visible: _show_engines()
	if recovery.body.visible: _show_recovery()
	if attitude.body.visible: _show_attitude()


func marker_direction(axis: Vector3) -> Vector3:
	return telemetry.pose.inverse()*axis


static func metric(m: float) -> String:
	return "%.2f km"%(m*.001) if absf(m)>=10000 else "%.0f m"%m


func _heading() -> Array:
	var nose := frame.z
	var hdg := 0.0 if absf(nose.y)>.999999 else fposmod(rad_to_deg(atan2(nose.x,-nose.z)),360)
	return [int(hdg),int(round(rad_to_deg(asin(clampf(nose.y,-1,1)))))]


func _warning() -> String:
	var b := telemetry
	var text := str(orbit.get("status",""))
	var fuel := b.fuel/maxf(1,b.capacity)
	if b.inflation>0: text = "DESCENT"
	if fuel<.1 and b.capacity>0: text = "LOW FUEL"
	if load_g>5: text = "HIGH G-FORCE"
	if b.status=="UNSAFE TO DEPLOY" and b.chute_state=="Armed": text = "UNSAFE PARACHUTE DEPLOYMENT"
	if b.heat_load>.72 or b.heat>500: text = "OVERHEATING"
	return text


func _chute_word() -> String:
	match telemetry.chute_state:
		"": return "NO CHUTE"
		"Packed": return "CHUTE READY  P ARM"
		"Armed": return "CHUTE ARMED"
		"Deploying", "Deployed": return "CHUTE OPEN"
		"Cut": return "CHUTE CUT"
		"Damaged": return "CHUTE DAMAGED"
	return telemetry.chute_state.to_upper()


func _blink(rate := 2.2) -> bool:
	return fmod(clock*rate,1.0)<.62


# --------------------------------------------------------------- drawing helpers

func _window(c: CanvasItem, rect: Rect2, caption := "", tag := "") -> void:
	c.draw_style_box(SetDressing.drawn("recess"),rect)
	if caption:
		c.draw_string(SetDressing.font("caps"),rect.position+Vector2(12,21),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color(ICE,.85))
	if tag: _tag(c,rect,tag)


## Small right-aligned value in the caption line of a window.
func _tag(c: CanvasItem, rect: Rect2, tag: String) -> void:
	c.draw_string(SetDressing.font("caps"),rect.position+Vector2(0,21),tag,HORIZONTAL_ALIGNMENT_RIGHT,rect.size.x-12,14,Color(ICE,.6))


## Right-aligned segment number with a unit in small type.
func _readout(c: CanvasItem, right: Vector2, text: String, h: float, unit := "", tint := LCD, cells := 0, left := 0.0) -> void:
	var x := right.x
	if unit:
		var face := SetDressing.font("bold")
		var uw := face.get_string_size(unit,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x
		c.draw_string(face,Vector2(x-uw,right.y+h),unit,HORIZONTAL_ALIGNMENT_LEFT,-1,18,Color(tint,.8))
		x -= uw+8
	var w := Segments.width(text,h)
	if cells>0:
		var count := 0
		for ch in text: if ch!="." and ch!=":": count += 1
		w += maxf(0,cells-count)*h*(Segments.RATIO+Segments.GAP)
	var scale_factor := minf(1.0,(x-left-5)/maxf(1,w))
	Segments.draw(c,Vector2(x-w*scale_factor,right.y+h*(1-scale_factor)*.5),text,h*scale_factor,tint,cells)


func _text(c: CanvasItem, at: Vector2, s: String, px := 17, tint := SetDressing.TEXT, face := "bold") -> void:
	c.draw_string(SetDressing.font(face),at+Vector2(0,1.5),s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,Color(0,0,0,.5))
	c.draw_string(SetDressing.font(face),at,s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,tint)


func _lamp(c: CanvasItem, at: Vector2, caption: String, tint: Color, on: bool, radius := 11.0) -> void:
	SetDressing.draw_lamp(c,at,radius,tint,on)
	if caption:
		SetDressing.engrave(c,at+Vector2(-40,radius+19),caption,14,Color.WHITE if on else SetDressing.ENGRAVE,HORIZONTAL_ALIGNMENT_CENTER,80)


## Analog dial: 270° sweep, ticks and a red zone.
func _dial(c: CanvasItem, at: Vector2, radius: float, top: float, major: int, red_from := -1.0) -> void:
	c.draw_texture_rect(SetDressing.texture("face"),Rect2(at-Vector2.ONE*radius,Vector2.ONE*radius*2),false)
	var start := PI*.75
	var sweep := PI*1.5
	if red_from>=0:
		c.draw_arc(at,radius*.80,start+sweep*red_from/top,start+sweep,24,Color(SetDressing.LAMP_RED,.85),radius*.09)
	var steps := major*5
	for i in steps+1:
		var dir := Vector2.from_angle(start+sweep*i/steps)
		var big := i%5==0
		c.draw_line(at+dir*radius*(.70 if big else .78),at+dir*radius*.86,Color(SetDressing.TEXT,.95 if big else .5),2.2 if big else 1.2,true)
		if big:
			c.draw_string(SetDressing.font("bold"),at+dir*radius*.52+Vector2(-12,6),str(roundi(top*i/steps)),HORIZONTAL_ALIGNMENT_CENTER,24,13,Color(SetDressing.TEXT,.85))


## Needle and hub of the dial centred at `x`; `value` 0..1 of the sweep.
func _paint_needle(c: Control, x: float, value: float) -> void:
	var at := Vector2(x,134)
	var dir := Vector2.from_angle(PI*.75+PI*1.5*clampf(value,0,1.04))
	var side := dir.orthogonal()*DIAL*.05
	var tip := at+dir*DIAL*.84
	var tail := at-dir*DIAL*.18
	c.draw_colored_polygon(PackedVector2Array([tail+side+Vector2(2,3),tip+Vector2(2,3),tail-side+Vector2(2,3)]),Color(0,0,0,.35))
	c.draw_colored_polygon(PackedVector2Array([tail+side,tip,tail-side]),SetDressing.ORANGE)
	c.draw_circle(at,DIAL*.1,Color("#d9dfe0"))
	c.draw_circle(at,DIAL*.05,Color("#55666b"))


# --------------------------------------------------------------- annunciator

func _show_strip() -> void:
	var hot := warning in ["LOW FUEL","HIGH G-FORCE","OVERHEATING","UNSAFE PARACHUTE DEPLOYMENT"]
	var tint := SetDressing.LAMP_RED if hot else LCD
	if hot and not _blink(): tint = tint.darkened(.45)
	layers.strip.show_state([_annunciators(telemetry),warning,tint])


func _paint_strip(c: Control, tiles: Array, notice: String, tint: Color) -> void:
	var view := c.size
	var tw := 94.0
	var gap := 6.0
	var width := tiles.size()*(tw+gap)-gap+36
	var plate := Rect2((view.x-width)*.5,12,width,64)
	c.draw_style_box(SetDressing.drawn("plate_dark"),plate)
	var x := plate.position.x+18
	for t in tiles:
		var rect := Rect2(x,plate.position.y+14,tw,36)
		var on: bool = t[2]
		var lamp: Color = t[1]
		if on:
			c.draw_texture_rect(SetDressing.texture("glow"),rect.grow_individual(22,26,22,26),false,Color(lamp,.45))
		c.draw_style_box(_tile_box(),rect)
		var fill := lamp if on else Color("#2a383d")
		c.draw_texture_rect(SetDressing.texture("tile"),rect,false,fill if on else Color("#3a4a50"))
		c.draw_string(SetDressing.font("bold" if t[0].length()>7 else "caps"),rect.position+Vector2(0,23),t[0],HORIZONTAL_ALIGNMENT_CENTER,tw,14,Color("#1b1206") if on else Color("#8ea3a7"))
		x += tw+gap
	if notice:
		var face := SetDressing.font("caps")
		var w := face.get_string_size(notice,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+48
		var strip := Rect2((view.x-w)*.5,plate.end.y+4,w,32)
		c.draw_style_box(SetDressing.drawn("recess"),strip)
		c.draw_string(face,strip.position+Vector2(0,23),notice,HORIZONTAL_ALIGNMENT_CENTER,w,18,tint)


var _tile_style: StyleBoxFlat
func _tile_box() -> StyleBoxFlat:
	if not _tile_style:
		_tile_style = SetDressing.surface(Color("#05101399"),6,Color("#05101399"),2)
		_tile_style.expand_margin_left = 2
		_tile_style.expand_margin_right = 2
		_tile_style.expand_margin_top = 2
		_tile_style.expand_margin_bottom = 2
	return _tile_style


func _annunciators(b: Telemetry) -> Array:
	var fuel := b.fuel/maxf(1,b.capacity)
	var burning := b.active_engines>0 and b.thrust>0
	var chute := [ "CHUTE", SetDressing.LAMP_AMBER, false ]
	match b.chute_state:
		"Drogue": chute = ["DROGUE", SetDressing.LAMP_GREEN, true]
		"Armed": chute = ["CHUTE ARM", SetDressing.LAMP_AMBER, true]
		"Deploying": chute = ["CHUTE", SetDressing.LAMP_GREEN, _blink(4)]
		"Deployed": chute = ["CHUTE", SetDressing.LAMP_GREEN, true]
		"Cut": chute = ["CHUTE CUT", SetDressing.LAMP_RED, true]
		"Damaged": chute = ["CHUTE", SetDressing.LAMP_RED, _blink()]
	var fuel_tile := ["FUEL", SetDressing.LAMP_AMBER, false]
	if b.capacity>0 and fuel<.1: fuel_tile = ["FUEL LOW", SetDressing.LAMP_RED, _blink()]
	elif b.capacity>0 and fuel<.25: fuel_tile = ["FUEL LOW", SetDressing.LAMP_AMBER, true]
	var g := ["G-LOAD", SetDressing.LAMP_AMBER, load_g>3]
	if load_g>5: g = ["HIGH G", SetDressing.LAMP_RED, _blink()]
	var heat := ["HEAT", SetDressing.LAMP_AMBER, b.heat_load>.45 or b.heat>300]
	if b.heat_load>.72 or b.heat>500: heat = ["OVERHEAT", SetDressing.LAMP_RED, _blink()]
	return [
		["ENGINE", SetDressing.LAMP_GREEN, burning],
		["SAS", SetDressing.LAMP_GREEN, b.stabilization],
		["LEGS", SetDressing.LAMP_GREEN, vehicle.legs_down],
		["LIGHTS", SetDressing.LAMP_BLUE, vehicle.lights],
		chute, fuel_tile, g, heat,
	]


# --------------------------------------------------------------- F1 flight data

func _show_flight() -> void:
	var km := absf(altitude)>=10000
	var shown := maxf(0,altitude)
	layers.flight.show_state([("AGL" if agl else "ASL")+"  ALTITUDE",layer.to_upper(),"SRF" if surface else "ORB"])
	layers.altitude.show_state(["%.2f"%(shown*.001) if km else "%.0f"%shown,"km" if km else "m"])
	layers.tape.show_state([snappedf(fposmod(altitude,10)*.7,.02)])
	layers.speed.show_state(["%.1f"%display_speed])
	layers.climb.show_state(["%.1f"%absf(display_climb),1 if display_climb>.5 else -1 if display_climb<-.5 else 0])
	layers.orbit.show_state([str(orbit.get("Ap","N/A")),str(orbit.get("Pe","N/A")),"%.4f kg/m³"%density])


func _paint_flight(c: Control, caption: String, air: String, reference: String) -> void:
	_window(c,Rect2(16,6,c.size.x-32,92),caption,air)
	var half := (c.size.x-40)*.5
	_window(c,Rect2(16,106,half,78),"SPEED",reference)
	_window(c,Rect2(24+half,106,half,78),"VERT SPEED")
	_text(c,Vector2(22,209),"Ap",15,ICE,"caps")
	_text(c,Vector2(216,209),"Pe",15,ICE,"caps")
	_text(c,Vector2(22,230),"AIR",14,Color(ICE,.7),"caps")


func _paint_altitude(c: Control, text: String, unit: String) -> void:
	_readout(c,Vector2(c.size.x-30,38),text,46,unit,LCD,6,50)


func _paint_tape(c: Control, shift: float) -> void:
	for i in 7:
		var h := 38+i*7+shift
		c.draw_line(Vector2(30,h),Vector2(44 if i%2==0 else 38,h),Color(ICE,.7),2)


func _paint_speed(c: Control, text: String) -> void:
	_readout(c,Vector2(4+(c.size.x-40)*.5,138),text,32,"m/s",LCD_TEAL,0,24)


func _paint_climb(c: Control, text: String, trend: int) -> void:
	var half := (c.size.x-40)*.5
	_readout(c,Vector2(12+half*2,138),text,32,"m/s",LCD_TEAL,0,58+half)
	var arrow := Vector2(46+half,156)
	var tint := SetDressing.LAMP_GREEN if trend>0 else SetDressing.LAMP_AMBER if trend<0 else Color("#4c5f63")
	var tri := PackedVector2Array([Vector2(-8,6),Vector2(8,6),Vector2(0,-8)]) if trend>=0 else PackedVector2Array([Vector2(-8,-6),Vector2(8,-6),Vector2(0,8)])
	for i in tri.size(): tri[i] += arrow
	c.draw_colored_polygon(tri,tint)


func _paint_orbit(c: Control, apoapsis: String, periapsis: String, air: String) -> void:
	var face := SetDressing.font("bold")
	for row in [[52,apoapsis],[246,periapsis]]:
		var value: String = row[1].replace("    ","  ")
		var px := 16
		while px>12 and face.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>147: px -= 1
		c.draw_string(face,Vector2(row[0],209),value,HORIZONTAL_ALIGNMENT_LEFT,147,px,LCD)
	_text(c,Vector2(62,230),air,15,Color(SetDressing.TEXT,.8))


# --------------------------------------------------------------- F2 engines & fuel

const CELLS := 16                    # of the tank and battery columns
const CELL := 11.25


func _show_engines() -> void:
	var b := telemetry
	var fuel := clampf(b.fuel/maxf(1,b.capacity),0,1)
	var power = b.electric
	var powered: bool = power!=null and (power.capacity>0 or power.plasma or not power.panels.is_empty())
	var tint := SetDressing.LAMP_GREEN if fuel>=.25 else SetDressing.LAMP_AMBER if fuel>=.1 else SetDressing.LAMP_RED
	layers.tank.show_state([clampi(floori((fuel+.0001)*CELLS+.5),0,CELLS),tint,powered])
	layers.battery.visible = powered
	layers.power.visible = powered
	layers.gauge.show_state([true])
	layers.percent.show_state(["%d"%roundi(fuel*100)])
	layers.propellant.show_state(["%.1f kg"%b.fuel,"Δv ~%.0f m/s"%b.delta_v])
	var burning := b.active_engines if b.thrust>0 else 0
	layers.engines.show_state([maxi(1,vehicle.engines),burning,b.stabilization,powered])
	if not powered: return
	var charge: float = power.charge/maxf(1,power.capacity)
	layers.battery.show_state([ceili(charge*CELLS),charge>.15])
	var mode := "NO ARRAY" if power.panels.is_empty() else "OPEN" if power.extension>=1 else "FOLDED" if power.extension<=0 else "MOVING"
	layers.power.show_state(["BATTERY REQUIRED" if power.capacity<=0 else
		"BAT %.0f%%   %+.0f kW    O  %s"%[100*charge,power.generation-power.draw,mode]])


func _paint_tank(c: Control, lit: int, tint: Color, slim: bool) -> void:
	var tank := Rect2(12,6,34 if slim else 62,200)
	c.draw_style_box(SetDressing.drawn("recess"),tank)
	for i in CELLS:
		var r := Rect2(18,198-(i+1)*CELL,tank.size.x-12,CELL-3)
		c.draw_rect(r,Color(tint,1) if i<lit else Color(tint.darkened(.6),.25))
	SetDressing.engrave(c,Vector2(12,230),"FUEL",12 if slim else 14,ICE,HORIZONTAL_ALIGNMENT_CENTER,tank.size.x)


func _paint_battery(c: Control, lit: int, enough: bool) -> void:
	c.draw_style_box(SetDressing.drawn("recess"),Rect2(49,6,34,200))
	for i in CELLS:
		c.draw_rect(Rect2(55,198-(i+1)*CELL,22,CELL-3),(Color("#62e2ef") if enough else Color("#ff794a")) if i<lit else Color("#153446"))
	SetDressing.engrave(c,Vector2(49,230),"BAT",12,ICE,HORIZONTAL_ALIGNMENT_CENTER,34)


func _paint_gauge(c: Control, _on: bool) -> void:
	_window(c,Rect2(92,6,c.size.x-108,80),"PROPELLANT")


func _paint_percent(c: Control, text: String) -> void:
	_readout(c,Vector2(c.size.x-28,36),text,40,"%",LCD,3)


func _paint_propellant(c: Control, mass: String, budget: String) -> void:
	_tag(c,Rect2(92,6,c.size.x-108,80),mass)
	_text(c,Vector2(104,74),budget,16,Color(SetDressing.TEXT,.8))


## One lamp per engine, lit while it burns.
func _paint_engines(c: Control, count: int, burning: int, stable: bool, powered: bool) -> void:
	SetDressing.engrave(c,Vector2(92,110),"ENGINES",14,ICE)
	var shown := mini(count,5 if count<=5 else 4)
	for i in shown:
		SetDressing.draw_lamp(c,Vector2(178+i*18,105),7,SetDressing.LAMP_GREEN,burning>i)
	if count>shown:
		_text(c,Vector2(172+shown*18,111),"+%d"%(count-shown),14,ICE)
	SetDressing.draw_lamp(c,Vector2(c.size.x-30,105),8,SetDressing.LAMP_GREEN,stable)
	SetDressing.engrave(c,Vector2(c.size.x-112,110),"SAS  T",14,ICE,HORIZONTAL_ALIGNMENT_RIGHT,66)
	if not powered:
		c.draw_line(Vector2(92,124),Vector2(c.size.x-16,124),Color(0,0,0,.35),1)
		c.draw_line(Vector2(92,125),Vector2(c.size.x-16,125),Color(1,1,1,.06),1)


func _paint_power(c: Control, readout: String) -> void:
	_text(c,Vector2(92,127),readout,13,Color("#82e9fb"))


# --------------------------------------------------------------- F3 recovery & heat

const HEAT_CELLS := 18


func _show_recovery() -> void:
	var b := telemetry
	var s := b.chute_state
	var on := [s=="Packed",s=="Armed",s in ["Drogue","Deployed"] or (s=="Deploying" and _blink(4)),s=="Cut" or (s=="Damaged" and _blink())]
	layers.recovery.show_state([on if s!="" else [],"ABLATOR %d%%"%(b.shield_left*100) if b.has_shield else "",
		"%d"%roundi(b.heat),clampi(floori(clampf(b.heat_load,0,1)*HEAT_CELLS+.5),0,HEAT_CELLS)])


## `on`: the four chute lamps, empty without a chute.
func _paint_recovery(c: Control, on: Array, ablator: String, heat: String, load_cells: int) -> void:
	SetDressing.engrave(c,Vector2(18,28),"PARACHUTE",15,ICE)
	var names := ["READY","ARMED","OPEN","CUT"]
	var tints := [SetDressing.LAMP_BLUE,SetDressing.LAMP_AMBER,SetDressing.LAMP_GREEN,SetDressing.LAMP_RED]
	for i in on.size():
		_lamp(c,Vector2(160+i*66,22),names[i],tints[i],on[i])
	if on.is_empty():
		c.draw_string(SetDressing.font("caps"),Vector2(132,28),"NOT FITTED",HORIZONTAL_ALIGNMENT_RIGHT,250,15,SetDressing.LAMP_AMBER)
	var box := Rect2(16,68,c.size.x-32,66)
	_window(c,box,"HULL TEMP",ablator)
	_readout(c,Vector2(box.end.x-12,94),heat,30,"°C",LCD,4)
	var bar := Rect2(30,112,box.size.x*.45,10)
	c.draw_rect(bar,Color("#0d2025"))
	for i in HEAT_CELLS:
		var f := (i+.5)/HEAT_CELLS
		var col := SetDressing.LAMP_GREEN.lerp(SetDressing.LAMP_AMBER,clampf(f*2,0,1)).lerp(SetDressing.LAMP_RED,clampf(f*2-1,0,1))
		var cell := Rect2(bar.position.x+i*bar.size.x/HEAT_CELLS+1,bar.position.y+1,bar.size.x/HEAT_CELLS-2,bar.size.y-2)
		c.draw_rect(cell,col if i<load_cells else Color(col.darkened(.6),.3))


# --------------------------------------------------------------- F5 attitude

const DIAL := 56.0


func _show_attitude() -> void:
	var hp := _heading()
	var right := attitude.body_size.x-156
	var throttle := telemetry.throttle*100
	layers.heading.show_state([18.0,4.0,"HDG","%03d"%hp[0],"°",LCD])
	layers.pitch.show_state([right,4.0,"PIT",("-" if hp[1]<0 else "")+"%02d"%absi(hp[1]),"°",LCD])
	layers.throttle.show_state([18.0,214.0,"THR","%d"%roundi(throttle),"%",LCD_TEAL])
	layers.load.show_state([right,214.0,"G","%.1f"%display_g,"",LCD_TEAL])
	layers.dials.show_state([true])
	layers.bezels.show_state([true])
	layers.throttle_needle.show_state([87.0,snappedf(throttle/100,.0002)])
	layers.load_needle.show_state([attitude.body_size.x-87,snappedf(display_g/8,.0002)])
	var v := telemetry.velocity
	layers.markers.show_state([frame,telemetry.pose,up,v if v.length()>=.5 else Vector3.ZERO])


func _paint_readout(c: Control, x: float, y: float, caption: String, text: String, unit: String, tint: Color) -> void:
	_window(c,Rect2(x,y,138,48),caption)
	_readout(c,Vector2(x+128,y+12),text,26,unit,tint,0,x+54)


## Throttle on the left, load on the right with a red zone from 5 g.
func _paint_dials(c: Control, _on: bool) -> void:
	_dial(c,Vector2(87,134),DIAL,100,2)
	_dial(c,Vector2(c.size.x-87,134),DIAL,8,4,5)


func _paint_bezels(c: Control, _on: bool) -> void:
	var ring := DIAL*1.2
	for x in [87.0,c.size.x-87]:
		c.draw_texture_rect(SetDressing.texture("bezel_small"),Rect2(x-ring,134-ring,ring*2,ring*2),false)


func _place_mark(point: Vector2, occupied: Array[Vector2]) -> bool:
	for other in occupied:
		if point.distance_squared_to(other)<22*22: return false
	occupied.append(point)
	return true


func _paint_markers(c: Control, ship: Basis, pose: Basis, zenith: Vector3, v: Vector3) -> void:
	var bezel := 133.0
	c.draw_texture_rect(SetDressing.texture("bezel"),Rect2(center-Vector2.ONE*bezel,Vector2.ONE*bezel*2),false)
	var axes := [zenith,v.normalized(),zenith.cross(v).normalized()]
	var level := ship.transposed()
	var inward := pose.inverse()
	# Keep guidance symbols ahead of cardinal letters and latitude marks.
	var occupied: Array[Vector2] = []
	for i in [1,0,2]:
		if i>0 and (v.length()<.5 or (i==2 and zenith.cross(v).length()<.5)):
			continue
		var d: Vector3 = inward*axes[i]
		var point := center+Vector2(d.x,d.z)*100*signf(d.y if d.y!=0 else 1)
		if not _place_mark(point,occupied): continue
		var tint: Color = [ICE,Color.GREEN_YELLOW,Color.PLUM][i]
		c.draw_arc(point,9,0,TAU,32,tint,2,true)
		if point.distance_to(center)<14: continue
		c.draw_string(ThemeDB.fallback_font,point+Vector2(-5,5),["R","P","N"][i] if d.y>=0 else ["r","×","n"][i],0,-1,14,tint)
	for i in 4:
		var p := level*Vector3.FORWARD.rotated(Vector3.DOWN,i*PI/2)
		var pos := center+Vector2(p.x,-p.y)*92
		if p.z>=-.03 and _place_mark(pos,occupied):
			c.draw_string(SetDressing.font("bold"),pos+Vector2(-7,6),"NESW"[i],0,-1,18)
	for lat in [-60,-30,30,60]:
		var angle := deg_to_rad(lat)
		for i in 4:
			var p := level*Vector3(0,sin(angle),-cos(angle)).rotated(Vector3.UP,i*PI/2)
			var pos := center+Vector2(p.x,-p.y)*99
			if p.z>.42 and p.z<.98 and _place_mark(pos,occupied):
				c.draw_string(ThemeDB.fallback_font,pos+Vector2(-9,5),str(lat),0,-1,13)
	var wing := PackedVector2Array([center+Vector2(-40,0),center+Vector2(-13,0),center+Vector2(0,10),center+Vector2(13,0),center+Vector2(40,0)])
	var shade := PackedVector2Array()
	for p in wing: shade.append(p+Vector2(0,2))
	c.draw_polyline(shade,Color(0,0,0,.45),6,true)
	c.draw_polyline(wing,SetDressing.ORANGE,4,true)
	c.draw_circle(center,3,SetDressing.ORANGE)
