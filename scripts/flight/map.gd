extends Control
## Projects the current orbit and predicted ground impact into the interactive map.

const World = preload("res://scripts/flight/world.gd")
const TEAL = Color("#74e5da")
const GOLD = Color("#ffc468")
const Telemetry = preload("res://scripts/flight/telemetry.gd")
var telemetry: Telemetry
var angles: Vector2 = Vector2.ZERO
var zoom: float = 1.0
var focus: bool = false
var view: Basis = Basis.IDENTITY
var center: Vector2 = Vector2.ZERO
var scale_px: float = 300.0
var age: float = 0.0
var path: PackedVector2Array = PackedVector2Array()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP

func _process(dt: float) -> void:
	if visible:
		age += dt
		if age>.066:
			age = 0
			queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		angles += event.relative*.005
	if event is InputEventMouseButton and event.pressed:
		if event.button_index==MOUSE_BUTTON_WHEEL_UP: zoom = minf(6,zoom*1.14)
		if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: zoom = maxf(.08,zoom/1.14)
	queue_redraw()

func project(p: Vector3) -> Vector2:
	var v := view*p
	return center+Vector2(v.x,-v.y)*scale_px/World.radius

func text_at(point: Vector2,s: String,tint:=Color.WHITE,px:=20) -> void:
	draw_string(ThemeDB.fallback_font,point,s,0,-1,px,tint)

func pin(p: Vector3,s: String,tint: Color) -> void:
	var a := project(p)
	draw_circle(a,6,tint)
	text_at(a+Vector2(12,-10),s,tint)

func _draw() -> void:
	var b := telemetry
	var o: Dictionary = b.orbit
	if o.is_empty(): return
	var r := b.radial
	view = Basis(Vector3.RIGHT,angles.y)*Basis(Vector3.UP,angles.x)
	center = size*.5
	scale_px = size.y*.29*zoom
	if focus: center += center-project(r)
	draw_rect(Rect2(Vector2.ZERO,size),Color("#050f1d"))
	for i in 12:
		draw_arc(center,scale_px*(i+1)*.5,0,TAU,180,Color("#162a3d"),1,true)
	draw_circle(center,scale_px*(1+World.top/World.radius),Color("#193e5977"))
	draw_arc(center,scale_px*(1+World.top/World.radius),0,TAU,240,Color("#558ab8"),2,true)
	for i in 55:
		var t := i/55.0
		draw_circle(center-Vector2(.23,.32)*scale_px*t,scale_px*(1-t),Color("#0c2947").lerp(Color("#287391"),sqrt(t)))
	draw_arc(center,scale_px,0,TAU,240,TEAL,2,true)
	for lat in range(0,90,30):
		var grid := PackedVector2Array()
		for lon in range(0,361,4):
			grid.append(project(Vector3.UP.rotated(Vector3.RIGHT,deg_to_rad(lat)).rotated(Vector3.BACK,deg_to_rad(lon))*World.radius))
		draw_polyline(grid,Color("#72c6cd55"),1,true)
	for lon in range(0,180,30):
		var grid := PackedVector2Array()
		for lat in range(0,361,4):
			grid.append(project(Vector3.UP.rotated(Vector3.RIGHT,deg_to_rad(lat)).rotated(Vector3.BACK,deg_to_rad(lon))*World.radius))
		draw_polyline(grid,Color("#72c6cd55"),1,true)
	path.clear()
	path.append(project(r))
	if o.momentum>1:
		for i in range(1,361):
			var dir := r.normalized().rotated(o.axis,deg_to_rad(i))
			var denom: float = 1+o.e*dir.dot(o.peri)
			if denom<=0: break
			var distance: float = o.p/denom
			if distance<World.radius or distance>World.radius*100: break
			path.append(project(dir*distance))
	elif o.has("ap"):
		path.append(project(r.normalized()*(World.radius+o.ap)))
	if path.size()>1: draw_polyline(path,TEAL,2.5,true)
	if o.has("ap"): pin(-o.peri*(World.radius+o.ap),"Ap",TEAL)
	if o.pe>0: pin(o.peri*(World.radius+o.pe),"Pe",TEAL)
	pin(Vector3.UP*World.radius,"PAD",Color.WHITE)
	pin(r,"SHIP",GOLD)
	var direction := (project(r+b.velocity*10)-project(r)).normalized()
	var tip := project(r)+direction*42
	draw_line(project(r),tip,GOLD,3,true)
	for signum in [-1,1]:
		draw_line(tip,tip-direction.rotated(.5*signum)*12,GOLD,3,true)
	text_at(Vector2(50,72),"CHUBTERRA",TEAL,34)
	var rows := [o.status,"Ap   "+o.get("Ap","N/A"),"Pe   "+o.get("Pe","N/A"),
		"Speed   %.1f m/s"%b.speed,"Circular   %.1f m/s"%o.circular,
		"e   %.5f"%o.e,"Period   "+("%.1f s"%o.period if o.has("period") else "N/A"),
		"Inclination   "+("%.2f°"%o.inc if o.has("inc") else "N/A"),"Energy   %.2f kJ/kg"%(o.energy*.001)]
	for i in rows.size(): text_at(Vector2(50,122+36*i),rows[i])
	text_at(Vector2(50,size.y-84),"Atmosphere %d km   /   Coast prediction ignores thrust and drag"%(World.top/1000),GOLD)
	text_at(Vector2(50,size.y-44),"RMB   Rotate      Wheel   Zoom      F   Focus      M   Flight",TEAL)
