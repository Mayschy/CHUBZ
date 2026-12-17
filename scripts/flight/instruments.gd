extends Control

const ICE = Color("#84e2e0")
const AMBER = Color("#ffb650")
const INK = Color("#091c29ed")
var flight
var ball := ColorRect.new()
var frame := Basis.IDENTITY
var surface := true
var agl := false
var up := Vector3.UP
var altitude := 0.0
var height := 0.0
var layer := "Troposphere"
var density := 1.225
var orbit := {}
var center := Vector2.ZERO
var load_g := 1.0

func _ready():
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	ball.mouse_filter = MOUSE_FILTER_IGNORE
	ball.size = Vector2(220,220)
	ball.material = ShaderMaterial.new()
	ball.material.shader = preload("res://scripts/flight/ball.gdshader")
	add_child(ball)
	var overlay := Control.new()
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(overlay)
	overlay.draw.connect(markers.bind(overlay))

func update_panel(delta: float):
	var b: RocketBody = flight.rocket
	up = b.up()
	height = b.altitude()
	orbit = preload("res://scripts/flight/orbit.gd").solve(b.world.radial(b.position+b.basis*b.center_of_mass),b.linear_velocity)
	var shown: float = height-flight.ground.elevation_at(b.position) if agl else height
	altitude = lerpf(altitude,shown,1-exp(-25*delta))
	density = RocketForces.air(height)
	layer = RocketForces.layer(height)
	load_g = 1 if b.freeze or b.on_ground else b.proper_g
	var pose := b.get_global_transform_interpolated().basis.orthonormalized()
	var east := Vector3.FORWARD.cross(up).normalized()
	if east.is_zero_approx():
		east = Vector3.RIGHT
	var local := Basis(east,up,east.cross(up))
	frame = local.transposed()*Basis(pose.x,-pose.z,pose.y)
	center = Vector2(size.x/2,size.y-157)
	ball.position = center-ball.size/2
	ball.material.set_shader_parameter("frame",frame)
	queue_redraw()
	get_child(1).queue_redraw()

func marker_direction(axis: Vector3) -> Vector3:
	return flight.rocket.get_global_transform_interpolated().basis.inverse()*axis

func markers(c: Control):
	for i in 4:
		var p := frame.transposed()*Vector3.FORWARD.rotated(Vector3.DOWN,i*PI/2)
		if p.z>=-.03:
			c.draw_string(ThemeDB.fallback_font,center+Vector2(p.x,-p.y)*92+Vector2(-7,6),"NESW"[i],0,-1,18)
	for lat in [-60,-30,30,60]:
		var angle := deg_to_rad(lat)
		for i in 4:
			var p := frame.transposed()*Vector3(0,sin(angle),-cos(angle)).rotated(Vector3.UP,i*PI/2)
			if p.z>.42:
				c.draw_string(ThemeDB.fallback_font,center+Vector2(p.x,-p.y)*109+Vector2(-9,5),str(lat),0,-1,13)
	var b: RocketBody = flight.rocket
	var v := b.linear_velocity
	var axes := [up,v.normalized(),up.cross(v).normalized()]
	for i in 3:
		if i>0 and (v.length()<.5 or (i==2 and up.cross(v).length()<.5)):
			continue
		var d: Vector3 = marker_direction(axes[i])
		var point := center+Vector2(d.x,d.z)*105*signf(d.y if d.y!=0 else 1)
		var tint: Color = [ICE,Color.GREEN_YELLOW,Color.PLUM][i]
		c.draw_arc(point,9,0,TAU,32,tint,2,true)
		c.draw_string(ThemeDB.fallback_font,point+Vector2(-5,5),["R","P","N"][i] if d.y>=0 else ["r","×","n"][i],0,-1,14,tint)
	c.draw_polyline(PackedVector2Array([center+Vector2(-38,0),center+Vector2(-12,0),center+Vector2(0,9),center+Vector2(12,0),center+Vector2(38,0)]),AMBER,4,true)

func panel(rect: Rect2):
	var style := StyleBoxFlat.new()
	style.bg_color = INK
	style.border_color = Color("#527580")
	style.set_border_width_all(2)
	style.set_corner_radius_all(15)
	draw_style_box(style,rect)

func label(x: float,y: float,s: String,px:=20,color:=Color.WHITE):
	draw_string(ThemeDB.fallback_font,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

static func metric(m: float) -> String:
	return "%.2f km"%(m*.001) if absf(m)>=10000 else "%.0f m"%m

func _draw():
	if not flight: return
	var b: RocketBody = flight.rocket
	var v := b.linear_velocity
	var x := center.x
	var y := center.y
	panel(Rect2(x-230,18,460,104))
	label(x-210,49,("AGL" if agl else "ASL")+"   /   "+layer.to_upper(),18,ICE)
	label(x-210,102,metric(maxf(0,altitude)),44)
	label(x+72,93,"%+.1f m/s"%v.dot(up),22,AMBER)
	for i in 9:
		var h := 34+i*9+fposmod(altitude,10)*.9
		draw_line(Vector2(x+42,h),Vector2(x+55,h),ICE,2)
	panel(Rect2(24,30,340,159))
	label(46,62,("SURFACE" if surface else "ORBIT")+"    /    V",17,ICE)
	label(46,103,"%.1f m/s"%v.length(),34)
	var fuel := b.fuel/maxf(1,b.stack.fuel_capacity)
	label(46,139,"FUEL   %d%%    %.1f kg"%[fuel*100,b.fuel])
	draw_rect(Rect2(46,154,294,9),Color.DARK_SLATE_GRAY)
	draw_rect(Rect2(46,154,294*fuel,9),ICE)
	var right := size.x-363
	panel(Rect2(right,30,339,276))
	label(right+20,63,"CHUBTERRA    /    TRACK",18,ICE)
	for i in 2:
		var key: String = ["Ap","Pe"][i]
		label(right+20,104+36*i,key+"    "+orbit.get(key,"N/A"))
	label(right+20,175,"AIR    %.4f kg/m³"%density,18)
	var warning := str(orbit.get("status",""))
	if b.recovery.inflation>0: warning = "DESCENT"
	if fuel<.1 and b.stack.fuel_capacity>0: warning = "LOW FUEL"
	if load_g>5: warning = "HIGH G-FORCE"
	if b.recovery.status=="UNSAFE TO DEPLOY" and b.recovery.chute_state=="Armed": warning = "UNSAFE PARACHUTE DEPLOYMENT"
	if b.recovery.heat_load>.72 or b.recovery.heat>500: warning = "OVERHEATING"
	label(right+20,213,warning,16,AMBER)
	var isp := 0.0
	for i in b.engines:
		var row: Dictionary = b.stack.entries[i]
		if row.get("active",false) or not flight.launched:
			isp = maxf(isp,b.stack.parts[i].specific_impulse)
	var dv := isp*RocketForces.STANDARD_GRAVITY*log(1+b.fuel/b.stack.dry_mass)
	label(right+20,248,"Δv  ~%.0f m/s    SAS  %s"%[dv,"ON" if b.stabilization else "OFF"],17,ICE)
	label(right+20,283,"H  Altitude     V  Speed     M  Map",16,ICE)
	panel(Rect2(x-225,y-128,450,277))
	draw_circle(center,118,Color("#4f6873"))
	for i in 2:
		var a := x-183+346*i
		var value: float = flight.throttle_command if i==0 else load_g/8
		draw_rect(Rect2(a,y-72,18,144),Color.DARK_SLATE_GRAY)
		var length := clampf(value,0,1)*144
		draw_rect(Rect2(a,y+72-length,18,length),ICE if i==0 else AMBER)
		label(a-11,y-88,"THR" if i==0 else "G",17,ICE)
		label(a-14,y+102,"%d%%"%(value*100) if i==0 else "%.1f"%load_g,17)
	var nose := frame.z
	var hdg := 0.0 if absf(nose.y)>.999999 else fposmod(rad_to_deg(atan2(nose.x,-nose.z)),360)
	label(x-103,y+141,"HDG  %03d°    PIT  %+03d°"%[hdg,rad_to_deg(asin(clampf(nose.y,-1,1)))],17,ICE)
