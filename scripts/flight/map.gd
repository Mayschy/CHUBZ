extends Control
## Chubterra map (M in flight). A lit globe textured from the real terrain with the
## coast prediction, apsides, impact point, pad and ship on top, or a flat ground-track
## chart (Tab). Drag rotates or pans, the wheel zooms, F follows the ship.
## Public API used elsewhere: telemetry, angles, zoom, focus, path, visible.

const World = preload("res://scripts/flight/world.gd")
const Telemetry = preload("res://scripts/flight/telemetry.gd")
const GlobeBake = preload("res://scripts/fx/globe_bake.gd")
const Coast = preload("res://scripts/map/coast.gd")
const Ink = preload("res://scripts/map/map_ink.gd")
const Panels = preload("res://scripts/map/map_panel.gd")
const GLOBE_SHADER = preload("res://scripts/map/globe.gdshader")
const SPACE = Color("#040b16")
const PANEL_W := Panels.WIDTH

var telemetry: Telemetry
var crew := Callable()          # -> [[planet point, name, colour, is it me]] of everybody outside
var goal: StringName = &""      # where the running contract wants the ship now (jobs.gd)
var errand := Callable()        # -> direction of the lost drill head on Kryos, ZERO: none (base_storm.gd)
var angles: Vector2 = Vector2(0,.38)
var zoom: float = 1.0
var focus: bool = false
var walked: bool = false        # opened by a Chubz on foot the last time
var flat: bool = false
var view: Basis = Basis.IDENTITY
var center: Vector2 = Vector2.ZERO
var scale_px: float = 300.0
var age: float = 0.0
## Screen points of the predicted path (globe projection), ship first.
var path: PackedVector2Array = PackedVector2Array()
var coast := Coast.new()
var impact: Vector3:
	get: return coast.impact
var pan: Vector2 = Vector2.ZERO
var chart_zoom: float = 1.0
var chart_auto: bool = true
var globe := ColorRect.new()
var overlay := Control.new()
var shader := ShaderMaterial.new()
var sun := Vector3(0,.8,.6).normalized()
var sun_light: Node3D
var stars: Array = []
var panels := Panels.new()
var pulse: float = 0.0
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
	add_child(panels)
	panels.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in 260:
		stars.append([Vector2(rng.randf(),rng.randf()),rng.randf_range(.5,1.7),rng.randf_range(.15,.8)])
	visibility_changed.connect(_opened)
	GlobeBake.warm()


func _opened() -> void:
	# The map covers everything: the planet behind it was drawn for nobody and cost a slow
	# graphics card most of its frames.
	if is_inside_tree(): get_viewport().disable_3d = is_visible_in_tree()
	if visible:
		_find_sun()
		fit_scale = 0
		chart_auto = true
		var me := _me()
		if me!=Vector3.ZERO:
			# On foot it opens where he stands, close enough to tell him from the ship.
			var d := me.normalized()
			angles = Vector2(-atan2(d.x,d.z),clampf(atan2(d.y,Vector2(d.x,d.z).length()),-1.5,1.5))
			zoom = 7.0
			focus = true
		elif walked:
			zoom = 1.0
			focus = false
		walked = me!=Vector3.ZERO
		refresh()


func _outside() -> Array:
	return crew.call() if crew.is_valid() else []


func _me() -> Vector3:
	for row in _outside():
		if row[3]: return row[0]
	return Vector3.ZERO


func _exit_tree() -> void:
	if get_viewport(): get_viewport().disable_3d = false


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
		elif event.button_index==MOUSE_BUTTON_WHEEL_UP: zoom = minf(40,zoom*1.14)
		elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN: zoom = maxf(.08,zoom/1.14)
		if event.button_index==MOUSE_BUTTON_LEFT:
			for i in 2:
				if panels.tab_rects[i].has_point(event.position):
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


func _update() -> void:
	if telemetry==null:
		return
	var b := telemetry
	var o: Dictionary = b.orbit
	if o.is_empty():
		return
	var r := b.radial
	view = Basis(Vector3.RIGHT,angles.y)*Basis(Vector3.UP,angles.x)
	coast.predict(o,r)
	panels.show_flight(b,coast,flat)
	_frame()
	if focus and not flat:
		var me := _me()
		center += center-project(me if me!=Vector3.ZERO else r)
	path.clear()
	for p in coast.track:
		path.append(project(p))


## Fits the planet and the near part of the prediction between the side panels.
func _frame() -> void:
	var area := Rect2(PANEL_W+70,96,size.x-PANEL_W-70-330,size.y-96-84)
	var edge := World.radius+World.top
	var lo := Vector2(-edge,-edge)
	var hi := Vector2(edge,edge)
	for p in coast.track:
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
		if World.icy:
			var looks := PackedVector3Array(Contracts.scan().map(func(d): return Vector3(d[0],d[1],d[2]).normalized()))
			shader.set_shader_parameter("look_count",looks.size())
			looks.resize(40)
			shader.set_shader_parameter("looks",looks)
			shader.set_shader_parameter("mapped",Contracts.mapped())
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
	placed.append(Panels.panel_rect())
	placed.append(Panels.legend_rect(size))
	placed.append(Rect2(size.x*.5-560,size.y-64,1120,48))
	placed.append(Rect2(size.x*.5+PANEL_W*.35-180,20,350,52))
	if flat:
		_paint_chart(c)
	else:
		_paint_globe(c)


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
			var tint := Ink.ORANGE if low else Ink.TEAL
			if pass_i==0:
				if not behind:
					c.draw_line(pa,pz,Color(tint,.16),10,true)
					c.draw_line(pa,pz,Color(0.01,.04,.07,.55),5,true)
			elif behind:
				if i%2==0: c.draw_line(pa,pz,Color(tint,.38),2,true)
			else:
				c.draw_line(pa,pz,tint,2.6,true)


func _paint_globe(c: CanvasItem) -> void:
	var b := telemetry
	var o: Dictionary = b.orbit
	var r := b.radial
	var radius := scale_px
	# Atmosphere boundary: dashed ring with a caption.
	var top := radius*(1+World.top/World.radius)
	for i in 96:
		if i%2==0:
			c.draw_arc(center,top,TAU*i/96.0,TAU*(i+1)/96.0,6,Color(Ink.AIR,.55),1.6,true)
	# Prediction.
	if coast.track.size()>1:
		_segments(c,coast.track)
	_label(c,center+Vector2(-top*.707,top*.707)+Vector2(-150,26),"AIR TOP  %d km"%int(World.top/1000),Color(Ink.AIR,.9),13)
	# Ship's nadir line for depth.
	var ground := r.normalized()*World.radius
	if b.altitude_asl>1500:
		var hide_ship := hidden(r)
		var pa := project(r)
		var pg := project(ground)
		var n := int(pa.distance_to(pg)/8)
		for i in n:
			if i%2==0:
				c.draw_line(pa.lerp(pg,float(i)/n),pa.lerp(pg,float(i+1)/n),Color(Ink.GOLD,.25 if hide_ship else .6),1.5,true)
		c.draw_circle(pg,3,Color(Ink.GOLD,.3 if hidden(ground) else .8))
	# Apsides on the drawn arc.
	if o.has("ap") and o.momentum>1 and o.e>1e-4:
		if coast.reaches_apoapsis():
			_apsis(c,-o.peri*(World.radius+o.ap),"Ap  "+Ink.km(o.ap),o.get("ta",-1.0))
	if o.pe>0 and o.momentum>1 and o.e>1e-4:
		_apsis(c,o.peri*(World.radius+o.pe),"Pe  "+Ink.km(o.pe),o.get("tp",-1.0))
	# Impact.
	if impact!=Vector3.ZERO:
		var at := project(impact)
		var alpha := .45 if hidden(impact) else 1.0
		var t := pulse/1.6
		c.draw_arc(at,10+t*16,0,TAU,32,Color(Ink.RED,alpha*(1-t)),2,true)
		c.draw_circle(at,9,Color(0.1,.02,.02,.8*alpha))
		Ink.cross(c,at,7,Color(Ink.RED,alpha),3)
		_label(c,at+Vector2(16,-10),"IMPACT  "+Ink.clock(coast.impact_time),Color(Ink.RED,alpha),16)
	if World.icy:
		_kryos(c)
		_ship(c,project(r),project(r+b.velocity*10)-project(r),hidden(r))
		_people(c)
		return
	var system = preload("res://scripts/flight/celestial_system.gd")
	var satellite: Vector3 = system.position(system.KRYOS,Navigation.world_seconds)
	var arc := PackedVector2Array()
	for i in 129:
		arc.append(project(system.position(system.KRYOS,system.period(system.KRYOS)*i/128.0)))
	c.draw_polyline(arc,Color(Ink.ICE,.36),1.2,true)
	if not hidden(satellite):
		var spot_k := project(satellite)
		var radius_k := maxf(4,scale_px*.25)
		c.draw_circle(spot_k,radius_k,Ink.ICE)
		_label(c,spot_k+Vector2(radius_k+6,-4),"KRYOS  "+Ink.km(satellite.distance_to(r)),Ink.ICE,15)
	var halfway = get_tree().current_scene.get("orbital")
	if halfway:
		var ring := PackedVector2Array()
		for i in 97:
			var a := TAU*i/96.
			ring.append(project((halfway.u*cos(a)+halfway.w*sin(a))*(World.radius+halfway.ALTITUDE)))
		c.draw_polyline(ring,Color("#ffb347",.34),1.2,true)
		var there: Vector3 = halfway.radial()
		if not hidden(there):
			var spot_h := project(there)
			c.draw_rect(Rect2(spot_h-Vector2(4,4),Vector2(8,8)),Color("#ffb347"))
			_label(c,spot_h+Vector2(10,-4),"HALFWAY  "+Ink.km(there.distance_to(r)),Color("#ffb347"),15)
	# Pad.
	var pad := Vector3.UP*World.radius
	_desert(c)
	_pad(c,project(pad),hidden(pad))
	for station in Stations.LIST:   # v20 station
		var spot := Stations.direction(station)*World.radius
		_station(c,project(spot),station,hidden(spot))
	# Ship.
	_ship(c,project(r),(project(r+b.velocity*10)-project(r)),hidden(r))
	_people(c)


## Everybody who is not in the ship, with his name and how far the ship is.
func _people(c: CanvasItem, rect := Rect2()) -> void:
	var flat_map := rect.has_area()
	for row in _outside():
		var p: Vector3 = row[0]
		var at := _chart_point(rect,_uv(p)) if flat_map else project(p)
		if flat_map and not rect.has_point(at): continue
		var tint := Color(row[2],.45 if not flat_map and hidden(p) else 1.0)
		c.draw_circle(at,8.0,Color(.02,.07,.11,.9*tint.a))
		c.draw_circle(at,5.5,tint)
		c.draw_arc(at,8.0,0,TAU,24,Color(1,1,1,.85*tint.a),1.5,true)
		if row[3]: c.draw_arc(at,11+pulse/1.6*16,0,TAU,36,Color(tint,(1-pulse/1.6)*tint.a),2,true)
		var gap := p.distance_to(telemetry.radial)
		_label(c,at+Vector2(15,-8),"%s   %s" % [String(row[1]).to_upper(),"%.0f m to the ship" % gap if gap<1000.0 else Ink.km(gap)+" to the ship"],tint,15)


## Kryos: the flag, and once enough is mapped the six places for a base with what they are good for.
func _kryos(c: CanvasItem) -> void:
	var flag := Stations.direction(Stations.FLAG)*World.radius
	var at := project(flag)
	var tint := Color(Ink.ORANGE,.45 if hidden(flag) else 1.0)
	c.draw_line(at,at+Vector2(0,-15),tint,2.0,true)
	c.draw_colored_polygon(PackedVector2Array([at+Vector2(0,-15),at+Vector2(11,-11),at+Vector2(0,-7)]),tint)
	_label(c,at+Vector2(14,-14),"FLAG"+("   ·   GOAL" if goal==&"kryos" and not Contracts.current().get("map",false) and not KryosBase.running() else ""),tint,14)
	if KryosBase.chosen():
		var here: Vector3 = KryosBase.site().dir*World.radius
		var ring := project(here)
		var pale := .4 if hidden(here) else 1.0
		c.draw_arc(ring,15+pulse/1.6*16,0,TAU,40,Color(Ink.ORANGE,pale*(1-pulse/1.6)),2.5,true)
		if not Contracts.mapped():
			c.draw_circle(ring,6.0,Color(Ink.ORANGE,pale))
			_label(c,ring+Vector2(15,-8),"%s   ·   YOUR BASE" % String(KryosBase.site().title).to_upper(),Color(Ink.ICE,pale),15)
	var gone: Vector3 = errand.call()*World.radius if errand.is_valid() else Vector3.ZERO
	if gone!=Vector3.ZERO:
		var x := project(gone)
		var pale := .4 if hidden(gone) else 1.0
		c.draw_circle(x,5.0,Color(Ink.ORANGE,pale))
		_label(c,x+Vector2(12,26),"DRILL HEAD",Color(Ink.ORANGE,pale),14)
	if not Contracts.mapped():
		var n := Contracts.scan().size()
		if n>0 or Contracts.current().get("map",false): Ink.text(c,Vector2(center.x-150,center.y+scale_px*1.13+40),"MAPPED   %d%%   ·   %d%% are enough" % [roundi(Contracts.coverage()*100.0),roundi(Contracts.ENOUGH*100.0)],Ink.ICE,17,"caps")
		return
	for row in KryosRegions.LIST:
		var p: Vector3 = row.dir*World.radius
		var behind := hidden(p)
		var spot := project(p)
		var colour := Color(Ink.TEAL,.4 if behind else 1.0)
		c.draw_circle(spot,9.0,Color(.02,.07,.11,.85*colour.a))
		c.draw_arc(spot,9.0,0,TAU,28,colour,2.0,true)
		c.draw_circle(spot,3.0,colour)
		_label(c,spot+Vector2(15,-8),String(row.title).to_upper()+("   ·   YOUR BASE" if KryosBase.chosen() and row.id==KryosBase.site().id else ""),Color(Ink.ICE,colour.a),15)
		if behind: continue
		_label(c,spot+Vector2(15,14),"+  "+row.good,Color("#7fe3b0"),13)
		_label(c,spot+Vector2(15,36),"−  "+row.bad,Color("#ffb08a"),13)


func _apsis(c: CanvasItem, p: Vector3, text: String, t: float) -> void:
	var at := project(p)
	var alpha := .45 if hidden(p) else 1.0
	Ink.diamond(c,at,9,Color(Ink.TEAL,alpha))
	var s := text
	if t>=0: s += "   "+Ink.clock(t)
	_label(c,at+Vector2(16,-8),s,Color(Ink.ICE,alpha),16)


func _pad(c: CanvasItem, at: Vector2, behind: bool) -> void:
	var alpha := .45 if behind else 1.0
	c.draw_rect(Rect2(at-Vector2(7,7),Vector2(14,14)),Color(0.02,.07,.11,.9*alpha))
	c.draw_rect(Rect2(at-Vector2(7,7),Vector2(14,14)),Color(Ink.ORANGE,alpha),false,2.5)
	c.draw_line(at+Vector2(0,-4),at+Vector2(0,4),Color(Color.WHITE,alpha),2)
	if goal==CareerJobs.HOME: c.draw_arc(at,11+pulse/1.6*18,0,TAU,40,Color(Ink.TEAL,alpha*(1-pulse/1.6)),2,true)
	_label(c,at+Vector2(-62 if goal!=CareerJobs.HOME else -132,-10),"PAD" if goal!=CareerJobs.HOME else "GOAL   ·   PAD",Color(Color.WHITE,alpha),15)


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
		c.draw_arc(spot,maxf(radius,15.0),0,TAU,32,Color(Ink.ORANGE,opacity),1.5,true)
	var p := Terrain.CRATER_DIR*World.radius
	var at := _chart_point(rect,_uv(p)) if flat else project(p)
	if flat and not rect.has_point(at):
		return
	var tint := Color(Ink.ORANGE,.5 if not flat and hidden(p) else 1.0)
	c.draw_circle(at,7,SPACE)
	Ink.cross(c,at,4,tint,2)
	_label(c,at+Vector2(11,24),"WRECK"+("   ·   GOAL" if goal==&"crater" else ""),tint,14)
	if goal==&"crater": _ring(c,at)
	if goal!=&"beacon": return
	p = Stations.place(goal).dir*World.radius
	at = _chart_point(rect,_uv(p)) if flat else project(p)
	if flat and not rect.has_point(at): return
	c.draw_circle(at,5,Color(Ink.ORANGE,.5 if not flat and hidden(p) else 1.))
	_ring(c,at)
	_label(c,at+Vector2(14,24),"BEACON   ·   GOAL",Color(Ink.ORANGE,.5 if not flat and hidden(p) else 1.),14)


func _ring(c: CanvasItem, at: Vector2) -> void:
	c.draw_arc(at,11+pulse/1.6*18,0,TAU,40,Color(Ink.TEAL,1-pulse/1.6),2,true)


func _station(c: CanvasItem, at: Vector2, station: Dictionary, behind: bool) -> void:
	var alpha := .45 if behind else 1.0
	var ours: bool = goal==station.id
	if ours:
		var t := pulse/1.6
		c.draw_arc(at,11+t*18,0,TAU,40,Color(Ink.TEAL,alpha*(1-t)),2,true)
	Ink.helipad(c,at,9,Vector2(3.5,5),Ink.TEAL,alpha,2)
	var name := String(station.title).to_upper()
	_label(c,at+Vector2(16,-10),name+("   ·   GOAL" if ours else ""),Color(Ink.TEAL if ours else Ink.ICE,alpha),15)


func _ship(c: CanvasItem, at: Vector2, heading: Vector2, behind: bool) -> void:
	var alpha := .5 if behind else 1.0
	var t := pulse/1.6
	c.draw_arc(at,12+t*22,0,TAU,40,Color(Ink.GOLD,alpha*(1-t)*.8),2,true)
	var d := heading.normalized() if heading.length()>1 else Vector2.UP
	var side := d.orthogonal()
	var tip := at+d*16
	var tri := PackedVector2Array([tip,at-d*9+side*10,at-d*4,at-d*9-side*10])
	var shadow := PackedVector2Array()
	for p in tri: shadow.append(p+Vector2(2,3))
	c.draw_colored_polygon(shadow,Color(0,0,0,.45*alpha))
	c.draw_colored_polygon(tri,Color(Ink.GOLD,alpha))
	tri.append(tri[0])
	c.draw_polyline(tri,Color(1,1,1,.8*alpha),1.5,true)
	if heading.length()>1:
		c.draw_line(tip,tip+d*30,Color(Ink.GOLD,.7*alpha),2,true)
	_label(c,at+Vector2(18,22),"SHIP",Color(Ink.GOLD,alpha),15)


# Flat equirectangular chart: pad in the middle, north up.
func _chart_rect() -> Rect2:
	var area := Rect2(PANEL_W+70,120,size.x-PANEL_W-110,size.y-120-Panels.legend_rect(size).size.y-90)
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
		for p in coast.track:
			var uv := _uv(p)
			uv.x = ship_uv.x+fposmod(uv.x-ship_uv.x+.5,1.0)-.5
			lo = lo.min(uv)
			hi = hi.max(uv)
		var station := Stations.place(goal)   # v20 station: keep the contract's station in view
		if not station.is_empty():
			var uv := _uv(Stations.direction(station))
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
			c.draw_line(Vector2(rect.position.x,y),Vector2(rect.end.x,y),Color(Ink.TEAL,.55 if lat==0 else .25),2.0 if lat==0 else 1.0)
			Ink.text(c,Vector2(rect.position.x+6,y-5),"%d°"%lat,Color(Ink.ICE,.8),13,"caps")
	for lon in range(-180,180,step):
		var x := _chart_point(rect,Vector2(lon/360.0+.5,0)).x
		if x>rect.position.x and x<rect.end.x:
			c.draw_line(Vector2(x,rect.position.y),Vector2(x,rect.end.y),Color(Ink.TEAL,.25),1)
			Ink.text(c,Vector2(x+4,rect.end.y-6),"%d°"%lon,Color(Ink.ICE,.8),13,"caps")
	# Ground track, split where it wraps or leaves the window.
	var points: Array = []
	for p in coast.track:
		points.append(_chart_point(rect,_uv(p)))
	for pass_i in 2:
		for i in points.size()-1:
			var a: Vector2 = points[i]
			var z: Vector2 = points[i+1]
			if a.distance_to(z)>rect.size.x*.4: continue
			if not rect.has_point(a) or not rect.has_point(z): continue
			var low := (coast.track[i]+coast.track[i+1]).length()*.5<World.radius+World.top
			var tint := Ink.ORANGE if low else Ink.TEAL
			if pass_i==0:
				c.draw_line(a,z,Color(tint,.2),10,true)
				c.draw_line(a,z,Color(0.01,.04,.07,.6),5,true)
			else: c.draw_line(a,z,tint,2.4,true)
	var marks: Array = []
	if o.has("ap") and o.momentum>1 and o.e>1e-4 and coast.reaches_apoapsis():
		marks.append(["ap",-o.peri*(World.radius+o.ap),"Ap  "+Ink.km(o.ap)+"   "+Ink.clock(o.get("ta",-1.0))])
	if o.pe>0 and o.momentum>1 and o.e>1e-4:
		marks.append(["pe",o.peri*(World.radius+o.pe),"Pe  "+Ink.km(o.pe)+"   "+Ink.clock(o.get("tp",-1.0))])
	for m in marks:
		var at := _chart_point(rect,_uv(m[1]))
		if rect.has_point(at):
			Ink.diamond(c,at,8,Ink.TEAL)
			_label(c,at+Vector2(14,-8),m[2],Ink.ICE,15)
	if impact!=Vector3.ZERO:
		var at := _chart_point(rect,_uv(impact))
		if rect.has_point(at):
			Ink.cross(c,at,7,Ink.RED,3)
			_label(c,at+Vector2(14,-8),"IMPACT  "+Ink.clock(coast.impact_time),Ink.RED,15)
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
	_people(c,rect)
	Ink.text(c,rect.position+Vector2(0,-14),"GROUND TRACK  ·  north up  ·  pad at 0°, 0°",Ink.ICE,15,"caps")


