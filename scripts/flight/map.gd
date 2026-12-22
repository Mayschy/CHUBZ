extends Control
## Chubterra map (M in flight). A lit globe textured from the real terrain with the
## coast prediction, apsides, impact point, pad and ship on top, or a flat ground-track
## chart (Tab). Drag rotates or pans, the wheel zooms, F follows the ship.
## Public API used elsewhere: telemetry, angles, zoom, focus, path, visible.

const World = preload("res://scripts/flight/world.gd")
const Telemetry = preload("res://scripts/flight/telemetry.gd")
const GlobeBake = preload("res://scripts/fx/globe_bake.gd")
const GLOBE_SHADER = preload("res://scripts/map/globe.gdshader")
const TEAL = Color("#74e5da")
const GOLD = Color("#ffc468")
const ORANGE = Color("#f29a2e")
const RED = Color("#ff6a4d")
const AIR = Color("#6fb6ff")
const ICE = Color("#bfe9ec")
const SPACE = Color("#040b16")
const PANEL_W := 360.0

var telemetry: Telemetry
var angles: Vector2 = Vector2(0,.38)
var zoom: float = 1.0
var focus: bool = false
var flat: bool = false
var view: Basis = Basis.IDENTITY
var center: Vector2 = Vector2.ZERO
var scale_px: float = 300.0
var age: float = 0.0
## Screen points of the predicted path (globe projection), ship first.
var path: PackedVector2Array = PackedVector2Array()
## Planet-frame points of the predicted path, ship first.
var track: PackedVector3Array = PackedVector3Array()
var impact: Vector3 = Vector3.ZERO
var impact_time: float = -1.0
var swept: float = 0.0
var nu_now: float = 0.0
var pan: Vector2 = Vector2.ZERO
var chart_zoom: float = 1.0
var chart_auto: bool = true
var globe := ColorRect.new()
var overlay := Control.new()
var shader := ShaderMaterial.new()
var sun := Vector3(0,.8,.6).normalized()
var sun_light: Node3D
var stars: Array = []
var tab_rects: Array = [Rect2(),Rect2()]
var pulse: float = 0.0
var faces := {}
var placed: Array = []
var fit_scale: float = 0.0
var fit_center: Vector2 = Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	shader.shader = GLOBE_SHADER
	globe.material = shader
	globe.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(globe)
	overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	overlay.draw.connect(_paint)
	add_child(overlay)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in 260:
		stars.append([Vector2(rng.randf(),rng.randf()),rng.randf_range(.5,1.7),rng.randf_range(.15,.8)])
	visibility_changed.connect(_opened)
	GlobeBake.warm()


func _opened() -> void:
	if visible:
		_find_sun()
		fit_scale = 0
		chart_auto = true
		refresh()


func _process(dt: float) -> void:
	if visible:
		age += dt
		pulse = fmod(pulse+dt,1.6)
		if age>.066:
			age = 0
			refresh()


## Recomputes the prediction and projection, then redraws.
func refresh() -> void:
	_update()
	queue_redraw()
	overlay.queue_redraw()


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode==KEY_TAB:
		flat = not flat and not World.icy
		refresh()
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_RIGHT|MOUSE_BUTTON_MASK_LEFT):
		if flat:
			pan -= event.relative/_chart_rect().size/chart_zoom
			focus = false
			chart_auto = false
		else:
			angles += event.relative*.005
			angles.y = clampf(angles.y,-1.5,1.5)
	if event is InputEventMouseButton and event.pressed:
		if flat and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			chart_auto = false
			chart_zoom = clampf(chart_zoom*(1.14 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.14),1,8)
		elif event.button_index==MOUSE_BUTTON_WHEEL_UP: zoom = minf(6,zoom*1.14)
		elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN: zoom = maxf(.08,zoom/1.14)
		if event.button_index==MOUSE_BUTTON_LEFT:
			for i in 2:
				if tab_rects[i].has_point(event.position):
					flat = i==1 and not World.icy
	refresh()


func _find_sun() -> void:
	if is_instance_valid(sun_light):
		return
	var scene := get_tree().current_scene if is_inside_tree() else null
	if scene:
		for light in scene.find_children("*","DirectionalLight3D",true,false):
			sun_light = light
			return


func project(p: Vector3) -> Vector2:
	var v := view*p
	return center+Vector2(v.x,-v.y)*scale_px/World.radius


## True when a planet-frame point is hidden behind the globe.
func hidden(p: Vector3) -> bool:
	var v := view*p
	return v.z<0 and Vector2(v.x,v.y).length()<World.radius


static func anomaly(o: Dictionary, dir: Vector3) -> float:
	return atan2(o.axis.dot(o.peri.cross(dir)),o.peri.dot(dir))


## Seconds from the current position to true anomaly `nu` on an ellipse.
static func time_to(o: Dictionary, from: float, nu: float) -> float:
	var e: float = o.e
	if not o.has("period") or e>=1:
		return -1
	var k := sqrt((1-e)/(1+e))
	var m := func(a: float) -> float:
		var ecc := 2*atan(k*tan(a*.5))
		return ecc-e*sin(ecc)
	return fposmod(m.call(nu)-m.call(from),TAU)/TAU*o.period


func _update() -> void:
	if telemetry==null:
		return
	var b := telemetry
	var o: Dictionary = b.orbit
	if o.is_empty():
		return
	var r := b.radial
	view = Basis(Vector3.RIGHT,angles.y)*Basis(Vector3.UP,angles.x)
	_predict(o,r)
	_frame()
	if focus and not flat:
		center += center-project(r)
	path.clear()
	for p in track:
		path.append(project(p))


## Fits the planet and the near part of the prediction between the side panels.
func _frame() -> void:
	var area := Rect2(PANEL_W+70,96,size.x-PANEL_W-70-330,size.y-96-84)
	var edge := World.radius+World.top
	var lo := Vector2(-edge,-edge)
	var hi := Vector2(edge,edge)
	for p in track:
		if p.length()<World.radius*30:
			var v := view*p
			lo = lo.min(Vector2(v.x,-v.y))
			hi = hi.max(Vector2(v.x,-v.y))
	var box := (hi-lo)*1.08
	var target := clampf(minf(area.size.x/box.x,area.size.y/box.y),36.0/World.radius,size.y*.29/World.radius)
	var middle := area.get_center()-(lo+hi)*.5*target
	if fit_scale<=0 or absf(target/fit_scale-1)>.6:
		fit_scale = target
		fit_center = middle
	else:
		fit_scale = lerpf(fit_scale,target,.2)
		fit_center = fit_center.lerp(middle,.2)
	scale_px = fit_scale*World.radius*zoom
	center = area.get_center()+(fit_center-area.get_center())*zoom


func _predict(o: Dictionary, r: Vector3) -> void:
	track.clear()
	path.clear()
	impact = Vector3.ZERO
	impact_time = -1
	swept = 0
	track.append(r)
	if o.momentum>1:
		nu_now = anomaly(o,r.normalized())
		for i in range(1,361):
			var dir := r.normalized().rotated(o.axis,deg_to_rad(i))
			var distance := _distance(o,dir)
			if distance<0 or distance>World.radius*100: break
			if distance<World.radius:
				var lo := float(i-1)
				var hi := float(i)
				for k in 18:
					var mid := (lo+hi)*.5
					var d := _distance(o,r.normalized().rotated(o.axis,deg_to_rad(mid)))
					if d>=0 and d>World.radius: lo = mid
					else: hi = mid
				impact = r.normalized().rotated(o.axis,deg_to_rad(lo))*World.radius
				impact_time = time_to(o,nu_now,anomaly(o,impact.normalized()))
				swept = deg_to_rad(lo)
				track.append(impact)
				break
			track.append(dir*distance)
			swept = deg_to_rad(i)
	elif o.has("ap"):
		track.append(r.normalized()*(World.radius+o.ap))


static func _distance(o: Dictionary, dir: Vector3) -> float:
	var denom: float = 1+o.e*dir.dot(o.peri)
	return -1.0 if denom<=0 else o.p/denom


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var b := telemetry
	if b==null or b.orbit.is_empty():
		globe.hide()
		return
	# Deep space backdrop with a soft vignette and fixed stars.
	draw_rect(Rect2(Vector2.ZERO,size),SPACE)
	var glow := center if not flat else size*.5
	for i in 8:
		var t := i/8.0
		draw_circle(glow,size.y*(1.15-t*.9),Color(0.05,.13,.22,.09))
	for s in stars:
		var at: Vector2 = s[0]*size
		draw_circle(at,s[1],Color(.8,.9,1,s[2]))
	var tex := GlobeBake.poll()
	globe.visible = not flat
	if not flat:
		var extent := 1.0+World.top/World.radius+.03
		var half := scale_px*extent
		globe.position = center-Vector2(half,half)
		globe.size = Vector2(half,half)*2
		shader.set_shader_parameter("icy",World.icy)
		shader.set_shader_parameter("extent",extent)
		shader.set_shader_parameter("air_top",World.top/World.radius)
		shader.set_shader_parameter("inv_view",Basis(view.inverse()))
		shader.set_shader_parameter("has_albedo",tex!=null)
		if tex:
			shader.set_shader_parameter("albedo",tex)
			shader.set_shader_parameter("poles",GlobeBake.poles)
			shader.set_shader_parameter("cap",GlobeBake.CAP)
			var sheets := GlobeBake.extras()
			if sheets.size()>2 and sheets[2]:
				shader.set_shader_parameter("cloud_map",sheets[2])
				shader.set_shader_parameter("has_clouds",true)
				shader.set_shader_parameter("kryos_map",sheets[4])
				shader.set_shader_parameter("has_kryos",sheets[4]!=null)
		if is_instance_valid(sun_light):
			sun = sun_light.global_basis.z.normalized()
		shader.set_shader_parameter("sun",sun)
		shader.set_shader_parameter("cloud_amount",.85*(1-smoothstep(1.4,3.5,scale_px/(size.y*.29))))


func _paint() -> void:
	var b := telemetry
	if b==null or b.orbit.is_empty():
		return
	var c := overlay
	placed.clear()
	placed.append(_panel_rect())
	placed.append(_legend_rect())
	placed.append(Rect2(size.x*.5-560,size.y-64,1120,48))
	placed.append(Rect2(size.x*.5+PANEL_W*.35-180,20,350,52))
	if flat:
		_paint_chart(c)
	else:
		_paint_globe(c)
	_paint_panel(c)
	_paint_legend(c)
	_paint_tabs(c)
	var hint := "DRAG  rotate      WHEEL  zoom      F  follow ship      TAB  globe / ground track      M  close"
	if World.icy: hint = "DRAG  rotate      WHEEL  zoom      F  follow ship      M  close"
	if flat: hint = "DRAG  pan      WHEEL  zoom      F  follow ship      TAB  globe / ground track      M  close"
	var face := SetDressing.font("caps")
	var w := face.get_string_size(hint,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+48
	var bar := Rect2(size.x*.5-w*.5,size.y-58,w,36)
	c.draw_style_box(SetDressing.drawn("recess"),bar)
	_text(c,bar.position+Vector2(24,24),hint,ICE,15,"caps")


func _text(c: CanvasItem, at: Vector2, s: String, tint := Color.WHITE, px := 18, kind := "bold", align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var face := SetDressing.font(kind)
	c.draw_string(face,at+Vector2(1,2),s,align,width,px,Color(0,0,0,.65*tint.a))
	c.draw_string(face,at,s,align,width,px,tint)


## Tag with a dark plate. Moves aside from earlier tags and panels and stays on screen.
func _label(c: CanvasItem, at: Vector2, s: String, tint: Color, px := 17) -> void:
	var face := SetDressing.font("bold")
	var w := face.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
	var box := Rect2(at+Vector2(0,-px-4),Vector2(w+16,px+12))
	if box.end.x>size.x-12:
		box.position.x = at.x-box.size.x-28
	box.position.y = clampf(box.position.y,8,size.y-box.size.y-8)
	for attempt in 8:
		var hit := false
		for other in placed:
			if other.grow(3).intersects(box):
				hit = true
				break
		if not hit: break
		box.position.y += (box.size.y+4)*(1 if attempt%2==0 else -1)*(attempt+1)
	placed.append(box)
	c.draw_rect(box,Color(0.02,.07,.11,.78*tint.a))
	c.draw_rect(Rect2(box.position,Vector2(3,box.size.y)),tint)
	c.draw_string(face,box.position+Vector2(9,px+2),s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,tint)


static func clock(t: float) -> String:
	if t<0: return ""
	var s := int(t)
	if s>=3600: return "T-%d:%02d:%02d"%[s/3600,(s/60)%60,s%60]
	return "T-%d:%02d"%[s/60,s%60]


static func km(m: float) -> String:
	if absf(m)<10000: return "%.0f m"%m
	return "%.1f km"%(m*.001)


func _segments(c: CanvasItem, points: PackedVector3Array) -> void:
	# Glow pass, then crisp pass; hidden parts dim and dashed; air in amber.
	for pass_i in 2:
		for i in points.size()-1:
			var a := points[i]
			var z := points[i+1]
			var pa := project(a)
			var pz := project(z)
			var behind := hidden(a.lerp(z,.5))
			var low := (a+z).length()*.5<World.radius+World.top
			var tint := ORANGE if low else TEAL
			if pass_i==0:
				if not behind:
					c.draw_line(pa,pz,Color(tint,.16),10,true)
					c.draw_line(pa,pz,Color(0.01,.04,.07,.55),5,true)
			elif behind:
				if i%2==0: c.draw_line(pa,pz,Color(tint,.38),2,true)
			else:
				c.draw_line(pa,pz,tint,2.6,true)


func _diamond(c: CanvasItem, at: Vector2, radius: float, tint: Color) -> void:
	var pts := PackedVector2Array([at+Vector2(0,-radius),at+Vector2(radius,0),at+Vector2(0,radius),at+Vector2(-radius,0)])
	c.draw_colored_polygon(pts,Color(0.02,.07,.11,.9))
	pts.append(pts[0])
	c.draw_polyline(pts,tint,2.5,true)
	c.draw_circle(at,radius*.32,tint)


func _paint_globe(c: CanvasItem) -> void:
	var b := telemetry
	var o: Dictionary = b.orbit
	var r := b.radial
	var radius := scale_px
	# Atmosphere boundary: dashed ring with a caption.
	var top := radius*(1+World.top/World.radius)
	for i in 96:
		if i%2==0:
			c.draw_arc(center,top,TAU*i/96.0,TAU*(i+1)/96.0,6,Color(AIR,.55),1.6,true)
	# Prediction.
	if track.size()>1:
		_segments(c,track)
	_label(c,center+Vector2(-top*.707,top*.707)+Vector2(-150,26),"AIR TOP  %d km"%int(World.top/1000),Color(AIR,.9),13)
	# Ship's nadir line for depth.
	var ground := r.normalized()*World.radius
	if b.altitude_asl>1500:
		var hide_ship := hidden(r)
		var pa := project(r)
		var pg := project(ground)
		var n := int(pa.distance_to(pg)/8)
		for i in n:
			if i%2==0:
				c.draw_line(pa.lerp(pg,float(i)/n),pa.lerp(pg,float(i+1)/n),Color(GOLD,.25 if hide_ship else .6),1.5,true)
		c.draw_circle(pg,3,Color(GOLD,.3 if hidden(ground) else .8))
	# Apsides on the drawn arc.
	if o.has("ap") and o.momentum>1 and o.e>1e-4:
		var to_ap := fposmod(PI-nu_now,TAU)
		if to_ap<=swept+.01 or impact==Vector3.ZERO:
			_apsis(c,-o.peri*(World.radius+o.ap),"Ap  "+km(o.ap),o.get("ta",-1.0))
	if o.pe>0 and o.momentum>1 and o.e>1e-4:
		_apsis(c,o.peri*(World.radius+o.pe),"Pe  "+km(o.pe),o.get("tp",-1.0))
	# Impact.
	if impact!=Vector3.ZERO:
		var at := project(impact)
		var alpha := .45 if hidden(impact) else 1.0
		var t := pulse/1.6
		c.draw_arc(at,10+t*16,0,TAU,32,Color(RED,alpha*(1-t)),2,true)
		c.draw_circle(at,9,Color(0.1,.02,.02,.8*alpha))
		c.draw_line(at+Vector2(-7,-7),at+Vector2(7,7),Color(RED,alpha),3,true)
		c.draw_line(at+Vector2(-7,7),at+Vector2(7,-7),Color(RED,alpha),3,true)
		_label(c,at+Vector2(16,-10),"IMPACT  "+clock(impact_time),Color(RED,alpha),16)
	if World.icy:
		_ship(c,project(r),project(r+b.velocity*10)-project(r),hidden(r))
		return
	var system = preload("res://scripts/flight/celestial_system.gd")
	var satellite: Vector3 = system.position(system.KRYOS,Navigation.world_seconds)
	var arc := PackedVector2Array()
	for i in 129:
		arc.append(project(system.position(system.KRYOS,system.period(system.KRYOS)*i/128.0)))
	c.draw_polyline(arc,Color(ICE,.36),1.2,true)
	if not hidden(satellite):
		var spot_k := project(satellite)
		var radius_k := maxf(4,scale_px*.25)
		c.draw_circle(spot_k,radius_k,ICE)
		_label(c,spot_k+Vector2(radius_k+6,-4),"KRYOS  "+km(satellite.distance_to(r)),ICE,15)
	# Pad.
	var pad := Vector3.UP*World.radius
	_desert(c)
	_pad(c,project(pad),hidden(pad))
	for station in Stations.LIST:   # v20 station
		var spot := Stations.direction(station)*World.radius
		_station(c,project(spot),station,hidden(spot))
	# Ship.
	_ship(c,project(r),(project(r+b.velocity*10)-project(r)),hidden(r))


func _apsis(c: CanvasItem, p: Vector3, text: String, t: float) -> void:
	var at := project(p)
	var alpha := .45 if hidden(p) else 1.0
	_diamond(c,at,9,Color(TEAL,alpha))
	var s := text
	if t>=0: s += "   "+clock(t)
	_label(c,at+Vector2(16,-8),s,Color(ICE,alpha),16)


func _pad(c: CanvasItem, at: Vector2, behind: bool) -> void:
	var alpha := .45 if behind else 1.0
	c.draw_rect(Rect2(at-Vector2(7,7),Vector2(14,14)),Color(0.02,.07,.11,.9*alpha))
	c.draw_rect(Rect2(at-Vector2(7,7),Vector2(14,14)),Color(ORANGE,alpha),false,2.5)
	c.draw_line(at+Vector2(0,-4),at+Vector2(0,4),Color(Color.WHITE,alpha),2)
	_label(c,at+Vector2(-62,-10),"PAD",Color(Color.WHITE,alpha),15)


func _desert(c: CanvasItem, rect := Rect2()) -> void:
	var flat := rect.has_area()
	for f: Vector4 in get_node("/root/Navigation").sand.fronts:
		var d := Vector3(f.x,f.y,f.z)
		var spot := _chart_point(rect,_uv(d)) if flat else project(d*World.radius)
		if flat and not rect.has_point(spot):
			continue
		var radius := f.w/World.radius*(rect.size.x*chart_zoom/TAU if flat else scale_px)
		var opacity := smoothstep(0,3000,f.w)*(.36 if not flat and hidden(d*World.radius) else 1.0)
		for ring in 4:
			c.draw_circle(spot,maxf(radius,15.0)*(1.0-.17*ring),Color(.57,.20,.045,.42*opacity))
		c.draw_arc(spot,maxf(radius,15.0),0,TAU,32,Color(ORANGE,opacity),1.5,true)
	var p := Terrain.CRATER_DIR*World.radius
	var at := _chart_point(rect,_uv(p)) if flat else project(p)
	if flat and not rect.has_point(at):
		return
	var tint := Color(ORANGE,.5 if not flat and hidden(p) else 1.0)
	c.draw_circle(at,7,SPACE)
	for sign_x in [-1,1]:
		var v := Vector2(sign_x,1)*4
		c.draw_line(at-v,at+v,tint,2,true)
	_label(c,at+Vector2(11,24),"WRECK",tint,14)


func _station(c: CanvasItem, at: Vector2, station: Dictionary, behind: bool) -> void:
	var alpha := .45 if behind else 1.0
	var goal: bool = Contracts.current().get("station",&"")==station.id and Contracts.active()
	if goal:
		var t := pulse/1.6
		c.draw_arc(at,11+t*18,0,TAU,40,Color(TEAL,alpha*(1-t)),2,true)
	c.draw_circle(at,9,Color(0.02,.07,.11,.9*alpha))
	c.draw_arc(at,9,0,TAU,32,Color(TEAL,alpha),2.5,true)
	var white := Color(Color.WHITE,alpha)
	c.draw_line(at+Vector2(-3.5,-5),at+Vector2(-3.5,5),white,2)
	c.draw_line(at+Vector2(3.5,-5),at+Vector2(3.5,5),white,2)
	c.draw_line(at+Vector2(-3.5,0),at+Vector2(3.5,0),white,2)
	var name := String(station.title).to_upper()
	_label(c,at+Vector2(16,-10),name+("   ·   GOAL" if goal else ""),Color(TEAL if goal else ICE,alpha),15)


func _ship(c: CanvasItem, at: Vector2, heading: Vector2, behind: bool) -> void:
	var alpha := .5 if behind else 1.0
	var t := pulse/1.6
	c.draw_arc(at,12+t*22,0,TAU,40,Color(GOLD,alpha*(1-t)*.8),2,true)
	var d := heading.normalized() if heading.length()>1 else Vector2.UP
	var side := d.orthogonal()
	var tip := at+d*16
	var tri := PackedVector2Array([tip,at-d*9+side*10,at-d*4,at-d*9-side*10])
	var shadow := PackedVector2Array()
	for p in tri: shadow.append(p+Vector2(2,3))
	c.draw_colored_polygon(shadow,Color(0,0,0,.45*alpha))
	c.draw_colored_polygon(tri,Color(GOLD,alpha))
	tri.append(tri[0])
	c.draw_polyline(tri,Color(1,1,1,.8*alpha),1.5,true)
	if heading.length()>1:
		c.draw_line(tip,tip+d*30,Color(GOLD,.7*alpha),2,true)
	_label(c,at+Vector2(18,22),"SHIP",Color(GOLD,alpha),15)


# Flat equirectangular chart: pad in the middle, north up.
func _chart_rect() -> Rect2:
	var area := Rect2(PANEL_W+70,120,size.x-PANEL_W-110,size.y-120-_legend_rect().size.y-90)
	var w := minf(area.size.x,area.size.y*2)
	return Rect2(area.position+Vector2((area.size.x-w)*.5,(area.size.y-w*.5)*.5),Vector2(w,w*.5))


func _uv(p: Vector3) -> Vector2:
	var d := p.normalized()
	return Vector2(atan2(d.x,d.y)/TAU+.5,.5-asin(clampf(d.z,-1,1))/PI)


func _chart_point(rect: Rect2, uv: Vector2) -> Vector2:
	var z := chart_zoom
	var view_uv := (uv-pan-Vector2(.5,.5))*z
	view_uv.x = fposmod(view_uv.x+.5,1.0)-.5 if z<=1.001 else view_uv.x
	return rect.position+rect.size*(view_uv+Vector2(.5,.5))


func _paint_chart(c: CanvasItem) -> void:
	var b := telemetry
	var o: Dictionary = b.orbit
	var rect := _chart_rect()
	var ship_uv := _uv(b.radial)
	if focus:
		pan = ship_uv-Vector2(.5,.5)
	elif chart_auto:
		# Frame the track and the pad; a full orbit shows the whole planet.
		var lo := Vector2(.5,.5)
		var hi := Vector2(.5,.5)
		for p in track:
			var uv := _uv(p)
			uv.x = ship_uv.x+fposmod(uv.x-ship_uv.x+.5,1.0)-.5
			lo = lo.min(uv)
			hi = hi.max(uv)
		var goal := Contracts.current()   # v20 station: keep the contract's station in view
		if not goal.is_empty():
			var uv := _uv(Stations.direction(Stations.by_id(goal.station)))
			uv.x = ship_uv.x+fposmod(uv.x-ship_uv.x+.5,1.0)-.5
			lo = lo.min(uv)
			hi = hi.max(uv)
		var span := hi-lo
		chart_zoom = clampf(.75/maxf(maxf(span.x,span.y),.02),1,8)
		pan = (lo+hi)*.5-Vector2(.5,.5)
	pan.y = clampf(pan.y,-.5+.5/chart_zoom,.5-.5/chart_zoom)
	pan.x = fposmod(pan.x+.5,1.0)-.5
	c.draw_style_box(SetDressing.drawn("plate_dark"),rect.grow(14))
	var tex := GlobeBake.poll()
	# Texture window: wraps east-west.
	var src_size := Vector2.ONE/chart_zoom
	var src_pos := pan+Vector2(.5,.5)-src_size*.5
	if tex:
		var tw := float(tex.get_width())
		var th := float(tex.get_height())
		var x0 := fposmod(src_pos.x,1.0)
		var first := minf(src_size.x,1.0-x0)
		var part := first/src_size.x
		var dim := Color(.9,.92,.92)
		c.draw_texture_rect_region(tex,Rect2(rect.position,Vector2(rect.size.x*part,rect.size.y)),Rect2(x0*tw,src_pos.y*th,first*tw,src_size.y*th),dim)
		if part<1:
			c.draw_texture_rect_region(tex,Rect2(rect.position+Vector2(rect.size.x*part,0),Vector2(rect.size.x*(1-part),rect.size.y)),Rect2(0,src_pos.y*th,(src_size.x-first)*tw,src_size.y*th),dim)
	else:
		c.draw_rect(rect,Color("#4f7d43"))
	c.draw_rect(rect,Color(0.02,.06,.1,.18))
	# Grid with labels.
	var step := 30 if chart_zoom<2.5 else 10
	for lat in range(-90+step,90,step):
		var y := _chart_point(rect,Vector2(0,.5-lat/180.0)).y
		if y>rect.position.y and y<rect.end.y:
			c.draw_line(Vector2(rect.position.x,y),Vector2(rect.end.x,y),Color(TEAL,.55 if lat==0 else .25),2.0 if lat==0 else 1.0)
			_text(c,Vector2(rect.position.x+6,y-5),"%d°"%lat,Color(ICE,.8),13,"caps")
	for lon in range(-180,180,step):
		var x := _chart_point(rect,Vector2(lon/360.0+.5,0)).x
		if x>rect.position.x and x<rect.end.x:
			c.draw_line(Vector2(x,rect.position.y),Vector2(x,rect.end.y),Color(TEAL,.25),1)
			_text(c,Vector2(x+4,rect.end.y-6),"%d°"%lon,Color(ICE,.8),13,"caps")
	# Ground track, split where it wraps or leaves the window.
	var points: Array = []
	for p in track:
		points.append(_chart_point(rect,_uv(p)))
	for pass_i in 2:
		for i in points.size()-1:
			var a: Vector2 = points[i]
			var z: Vector2 = points[i+1]
			if a.distance_to(z)>rect.size.x*.4: continue
			if not rect.has_point(a) or not rect.has_point(z): continue
			var low := (track[i]+track[i+1]).length()*.5<World.radius+World.top
			var tint := ORANGE if low else TEAL
			if pass_i==0:
				c.draw_line(a,z,Color(tint,.2),10,true)
				c.draw_line(a,z,Color(0.01,.04,.07,.6),5,true)
			else: c.draw_line(a,z,tint,2.4,true)
	var marks: Array = []
	if o.has("ap") and o.momentum>1 and o.e>1e-4 and (fposmod(PI-nu_now,TAU)<=swept+.01 or impact==Vector3.ZERO):
		marks.append(["ap",-o.peri*(World.radius+o.ap),"Ap  "+km(o.ap)+"   "+clock(o.get("ta",-1.0))])
	if o.pe>0 and o.momentum>1 and o.e>1e-4:
		marks.append(["pe",o.peri*(World.radius+o.pe),"Pe  "+km(o.pe)+"   "+clock(o.get("tp",-1.0))])
	for m in marks:
		var at := _chart_point(rect,_uv(m[1]))
		if rect.has_point(at):
			_diamond(c,at,8,TEAL)
			_label(c,at+Vector2(14,-8),m[2],ICE,15)
	if impact!=Vector3.ZERO:
		var at := _chart_point(rect,_uv(impact))
		if rect.has_point(at):
			c.draw_line(at+Vector2(-7,-7),at+Vector2(7,7),RED,3,true)
			c.draw_line(at+Vector2(-7,7),at+Vector2(7,-7),RED,3,true)
			_label(c,at+Vector2(14,-8),"IMPACT  "+clock(impact_time),RED,15)
	_desert(c,rect)
	var pad := _chart_point(rect,Vector2(.5,.5))
	if rect.has_point(pad): _pad(c,pad,false)
	for station in Stations.LIST:   # v20 station
		var spot := _chart_point(rect,_uv(Stations.direction(station)))
		if rect.has_point(spot): _station(c,spot,station,false)
	var ship := _chart_point(rect,_uv(b.radial))
	if rect.has_point(ship):
		var ahead := _chart_point(rect,_uv(b.radial+b.velocity*20))
		_ship(c,ship,ahead-ship if ahead.distance_to(ship)<rect.size.x*.3 else Vector2.ZERO,false)
	_text(c,rect.position+Vector2(0,-14),"GROUND TRACK  ·  north up  ·  pad at 0°, 0°",ICE,15,"caps")


func _status_tint(status: String) -> Color:
	match status:
		"STABLE ORBIT": return SetDressing.LAMP_GREEN
		"SUBORBITAL FLIGHT": return SetDressing.LAMP_AMBER
		"ESCAPE": return SetDressing.LAMP_BLUE
		"UNSTABLE TRAJECTORY": return SetDressing.LAMP_RED
	return Color("#9fb3b6")


func _paint_panel(c: CanvasItem) -> void:
	var b := telemetry
	var o: Dictionary = b.orbit
	var rect := _panel_rect()
	c.draw_style_box(SetDressing.drawn("plate"),rect)
	var head := Rect2(rect.position+Vector2(6,5),Vector2(rect.size.x-12,36))
	c.draw_style_box(SetDressing.drawn("header"),head)
	c.draw_rect(Rect2(head.position+Vector2(14,7),Vector2(5,head.size.y-14)),ORANGE)
	SetDressing.engrave(c,head.position+Vector2(26,25),("KRYOS  ·  MAP" if World.icy else "CHUBTERRA  ·  MAP"),17,Color.WHITE)
	var status: String = o.status
	if not b.launched and b.altitude_agl<50: status = "ON THE PAD"
	elif b.afloat: status = "SPLASHED DOWN"
	elif b.on_ground: status = "LANDED"
	elif status=="": status = "LOW FLIGHT"
	var tint := _status_tint(o.status if status==o.status else "")
	var box := Rect2(rect.position+Vector2(14,54),Vector2(rect.size.x-28,44))
	c.draw_style_box(SetDressing.drawn("recess"),box)
	SetDressing.draw_lamp(c,box.position+Vector2(24,22),8,tint,true)
	_text(c,box.position+Vector2(44,29),status,tint,19,"caps")
	var rows := [
		["ALTITUDE",km(b.altitude_asl),GOLD],
		["SPEED","%.0f m/s"%b.speed,GOLD],
		["APOAPSIS",(km(o.ap) if o.has("ap") and o.ap>50 else "—"),TEAL,clock(o.get("ta",-1.0))],
		["PERIAPSIS",(km(o.pe) if o.momentum>1 and o.pe>0 else "—"),TEAL,clock(o.get("tp",-1.0)) if o.pe>0 else ("below surface" if o.momentum>1 and b.launched else "")],
		["PERIOD",(clock(o.period).trim_prefix("T-") if o.has("period") and o.pe>0 else "—"),ICE],
		["INCLINATION",("%.1f°"%o.inc if o.has("inc") else "—"),ICE],
		["ORBIT SPEED","%.0f m/s"%o.circular,ICE],
		["IMPACT",(clock(impact_time) if impact!=Vector3.ZERO else "—"),RED,
			("%.0f km from pad"%(World.radius*Vector3.UP.angle_to(impact)*.001) if impact!=Vector3.ZERO and not World.icy else "")],
	]
	var y := box.end.y+12
	for row in rows:
		var line := Rect2(rect.position.x+14,y,rect.size.x-28,50)
		c.draw_style_box(SetDressing.drawn("recess"),line)
		_text(c,line.position+Vector2(12,19),row[0],Color(ICE,.75),13,"caps")
		var value: String = row[1]
		var face := SetDressing.font("bold")
		c.draw_string(face,line.position+Vector2(12,42),value,HORIZONTAL_ALIGNMENT_LEFT,-1,21,row[2] if value!="—" else Color(ICE,.4))
		if row.size()>3 and row[3]!="" and (value!="—" or row[0]=="PERIAPSIS"):
			c.draw_string(SetDressing.font("caps"),line.position+Vector2(0,42),row[3],HORIZONTAL_ALIGNMENT_RIGHT,line.size.x-12,15,Color(ICE,.8))
		y += 56
	_text(c,Vector2(rect.position.x+16,y+14),"Coast prediction: no thrust, no drag",Color(ICE,.6),13,"caps")


func _panel_rect() -> Rect2:
	return Rect2(28,28,PANEL_W,600)


func _legend_rect() -> Rect2:
	return Rect2(size.x-28-300,size.y-28-342-60,300,342)


func _paint_legend(c: CanvasItem) -> void:
	var items := [
		["line",TEAL,"Trajectory in space"],["line",ORANGE,"Inside the atmosphere"],
		["dash",AIR,"Atmosphere top"],["diamond",TEAL,"Apoapsis / periapsis"],
		["ship",GOLD,"Your ship"],["pad",ORANGE,"Launch pad"],["station",TEAL,"Station"],["impact",RED,"Predicted impact"],
		["dust",ORANGE,"Sandstorm"]]
	var rect := _legend_rect()
	c.draw_style_box(SetDressing.drawn("plate"),rect)
	var head := Rect2(rect.position+Vector2(6,5),Vector2(rect.size.x-12,34))
	c.draw_style_box(SetDressing.drawn("header"),head)
	c.draw_rect(Rect2(head.position+Vector2(14,7),Vector2(5,head.size.y-14)),ORANGE)
	SetDressing.engrave(c,head.position+Vector2(26,24),"LEGEND",15,Color.WHITE)
	var y := rect.position.y+62
	for it in items:
		if World.icy and it[0] in ["pad","station","dust"]: continue
		var at := Vector2(rect.position.x+36,y)
		match it[0]:
			"line": c.draw_line(at-Vector2(14,0),at+Vector2(14,0),it[1],3,true)
			"dash":
				c.draw_line(at-Vector2(14,0),at-Vector2(4,0),it[1],2)
				c.draw_line(at+Vector2(4,0),at+Vector2(14,0),it[1],2)
			"diamond": _diamond(c,at,7,it[1])
			"ship": c.draw_colored_polygon(PackedVector2Array([at+Vector2(10,0),at+Vector2(-7,-8),at+Vector2(-3,0),at+Vector2(-7,8)]),it[1])
			"pad": c.draw_rect(Rect2(at-Vector2(6,6),Vector2(12,12)),it[1],false,2.5)
			"station":
				c.draw_circle(at,7,Color(0.02,.07,.11,.9))
				c.draw_arc(at,7,0,TAU,24,it[1],2.5,true)
				c.draw_line(at+Vector2(-3,-4),at+Vector2(-3,4),Color.WHITE,1.6)
				c.draw_line(at+Vector2(3,-4),at+Vector2(3,4),Color.WHITE,1.6)
				c.draw_line(at+Vector2(-3,0),at+Vector2(3,0),Color.WHITE,1.6)
			"dust":
				c.draw_circle(at,8,Color(.57,.20,.045))
				c.draw_arc(at,8,0,TAU,24,it[1],1.5,true)
			"impact":
				c.draw_line(at+Vector2(-6,-6),at+Vector2(6,6),it[1],3)
				c.draw_line(at+Vector2(-6,6),at+Vector2(6,-6),it[1],3)
		_text(c,at+Vector2(26,6),it[2],SetDressing.TEXT,15)
		y += 23
	if World.icy:
		_text(c,Vector2(rect.position.x+20,y+18),"KRYOS   /   75 km radius",ICE,15)
		_text(c,Vector2(rect.position.x+20,y+47),"Gravity    1.65 m/s²",ICE,15)
		_text(c,Vector2(rect.position.x+20,y+76),"Thin air   8.5 km",ICE,15)
		return
	# Elevation ramp, sampled from the bake palette.
	_text(c,Vector2(rect.position.x+20,y+8),"ELEVATION",Color(ICE,.75),12,"caps")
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
		c.draw_line(Vector2(x,bar.end.y),Vector2(x,bar.end.y+4),ICE,1)
		var w := face.get_string_size(m[0],HORIZONTAL_ALIGNMENT_LEFT,-1,11).x
		var left := clampf(x-w*.5,bar.position.x-4,bar.end.x-w+4)
		if m[0]=="0": continue
		c.draw_string(face,Vector2(left,bar.end.y+18),m[0],HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color(ICE,.8))


func _paint_tabs(c: CanvasItem) -> void:
	var names := ["GLOBE","GROUND TRACK"]
	var x := size.x*.5+PANEL_W*.35-170
	for i in 2:
		if World.icy and i==1: continue
		var on := flat==(i==1)
		var rect := Rect2(x+i*172,26,164,40)
		tab_rects[i] = rect
		if on:
			c.draw_texture_rect(SetDressing.texture("glow"),rect.grow_individual(18,20,18,20),false,Color(TEAL,.35))
		var kind := "primary" if on else "secondary"
		if not faces.has(kind): faces[kind] = SetDressing.button_face(kind,"normal")
		c.draw_style_box(faces[kind],rect)
		var face := SetDressing.font("caps")
		c.draw_string(face,rect.position+Vector2(0,26),names[i],HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,15,SetDressing.DARK_TEXT if on else ICE)
