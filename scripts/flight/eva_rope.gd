extends MeshInstance3D
## The tether: a position-based rope in the rail's frame, simulated by every
## client for itself from the wearer's pose. The rope is also the measure of the
## cable (its length around the hull) and the road home for the winch, so near
## the belt it keeps the suit's distance from the hull and further away its own.
const Hull = preload("res://scripts/flight/eva_hull.gd")
const POINTS := 36
const KNOTS := POINTS*2-1    # drawn: the points and one between each pair (tether.gdshader)
const SWEEPS := 9
const DRUM := 42.5           # m on the drum; past it the cable stretches
const SLACK := .62           # loop left while the wearer holds the rail
const SKIN := .075           # rope centre above the hull
const SPARE := .55           # m the drum overruns by once the pull ends: the floating loop
const LAG := .45             # in this many seconds
const WIDTH := .021
const BEND := .12
const NEAR := .7             # full suit clearance up to here from the belt,
const FAR := 2.6             # its own from here

static var _tube: ArrayMesh

var hull := Hull.new()
var points := PackedVector3Array()
var before := PackedVector3Array()
var knots := [PackedVector3Array(),PackedVector3Array()]   # swapped so that writing never copies
var drum := DRUM             # more of it is let out beside Halfway Station
var turn := 0
var paid := SLACK            # m off the drum
var length := 0.0            # m along the cable as it lies now
var calm := 0.0
var clock := 0.0
var paint := ShaderMaterial.new()


static func string(rail: Node3D, body: RocketBody, belt: Vector3, exit: Vector3) -> MeshInstance3D:
	var rope: MeshInstance3D = load("res://scripts/flight/eva_rope.gd").new()
	rope.name = "EVA Tether"
	rope.hull.refresh(body,rail)
	rail.add_child(rope)
	rope.lay(exit,belt)
	return rope


func _init() -> void:
	points.resize(POINTS)
	before.resize(POINTS)
	for list in knots: list.resize(KNOTS)
	if not _tube: _tube = _build()
	mesh = _tube
	paint.shader = preload("res://scripts/fx/tether.gdshader")
	paint.set_shader_parameter("width",WIDTH)
	material_override = paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	custom_aabb = AABB(Vector3.ONE*-220,Vector3.ONE*440)


## Half a tube turned to the viewer by the shader: UV = (around, along).
static func _build() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := (KNOTS-1)*3+1
	for i in rings:
		for k in 7:
			st.set_uv(Vector2(k/6.,float(i)/(rings-1)))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(k,i,0))
	for i in rings-1:
		for k in 6:
			var c := i*7+k
			for v in [c,c+7,c+1,c+1,c+7,c+8]: st.add_index(v)
	return st.commit()


## Fresh route around the ship: for a wearer first seen (or teleported) behind it.
func lay(exit: Vector3, belt: Vector3) -> void:
	var from := Vector2(exit.x,exit.z)-hull.heart
	var to := Vector2(belt.x,belt.z)-hull.heart
	var sweep := from.angle_to(to)
	var clear := true
	for i in range(1,24):
		if hull.distance(exit.lerp(belt,i/24.))<SKIN: clear = false
	for i in POINTS:
		var w := float(i)/(POINTS-1)
		var p := exit.lerp(belt,w)
		if not clear:
			var arc := from.rotated(sweep*w).normalized()
			var ring := maxf(lerpf(from.length(),to.length(),w),(from.length()+.5)*minf(1.,minf(w,1.-w)*6.))
			p = Vector3(hull.heart.x+arc.x*ring,p.y,hull.heart.y+arc.y*ring)
			if i>0 and i<POINTS-1: p = hull.push(p,SKIN)
		points[i] = p
		before[i] = p
	points[0] = exit
	points[POINTS-1] = belt
	length = measure()
	paid = maxf(SLACK,length)
	calm = 0.0


func measure() -> float:
	var total := 0.0
	for i in POINTS-1: total += points[i].distance_to(points[i+1])
	return total


## The point `metres` up the cable from the belt.
func haul(metres: float) -> Vector3:
	for i in range(POINTS-1,0,-1):
		var d := points[i].distance_to(points[i-1])
		if d>=metres: return points[i].lerp(points[i-1],metres/maxf(d,.00001))
		metres -= d
	return points[0]


## Unit pull at the belt.
func tug() -> Vector3:
	return (points[POINTS-3]-points[POINTS-1]).normalized()


func step(belt: Vector3, dt: float, winding := false, held := false) -> void:
	var tail := POINTS-1
	if points[tail].distance_squared_to(belt)>4.0:
		lay(points[0],belt)
		return
	clock += dt
	var sway := .16*dt*dt
	for i in range(1,tail):
		var p := points[i]
		var v := (p-before[i])*.984
		before[i] = p
		points[i] = p+v+Vector3(sin(clock*.61+i*.43),sin(clock*.47+i*.31+2.),sin(clock*.53+i*.37+4.))*sway
	before[0] = points[0]
	before[tail] = points[tail]
	points[tail] = belt
	_reel(dt,winding,held)
	var rest := paid/(POINTS-1)
	for sweep in SWEEPS:
		for k in POINTS-1:
			var i := k if sweep%2==0 else tail-1-k
			var a := points[i]
			var b := points[i+1]
			var span := b-a
			var d := span.length()
			if d<.00001: continue
			var pull := (d-rest)/d
			if pull<0: pull = maxf(pull,-4.)*.12     # it resists being pushed together only a little
			if i==0: points[1] = b-span*pull
			elif i==tail-1: points[i] = a+span*pull
			else:
				points[i] = a+span*(pull*.5)
				points[i+1] = b-span*(pull*.5)
		if sweep==SWEEPS/2: _collide(rest,false)
	for i in range(1,tail):
		points[i] += (points[i-1]+points[i+1]-points[i]*2.)*BEND
	_collide(rest,true)
	length = measure()


## The drum pays out under load, waits, then takes up the slack without a jerk.
func _reel(dt: float, winding: bool, held: bool) -> void:
	length = measure()
	if winding:
		paid = maxf(SLACK*.5,length*.97)
		return
	if held:
		paid = move_toward(paid,SLACK,dt*2.5)
		return
	var over := length-paid
	if over>.02:
		paid = minf(drum,paid+minf(over*.2+.7*dt,6.*dt))
		calm = 1.6
	else:
		calm -= dt
		if calm>1.6-LAG: paid = minf(drum,paid+SPARE/LAG*dt)
		elif calm<0: paid = maxf(SLACK,paid-dt*.45)


func _collide(rest: float, fine: bool) -> void:
	var tail := POINTS-1
	for i in range(1,tail):
		var near := 1.-smoothstep(NEAR,FAR,(tail-i)*rest)
		var p := points[i]
		var out := hull.push(p,lerpf(SKIN,Hull.GIRTH,near),Hull.STATURE*near)
		if out!=p:
			points[i] = out
			if fine: before[i] = before[i].lerp(out,.35)
	for i in tail:
		if hull.straddle(points[i],points[i+1],SKIN):
			if i>0: points[i] = hull.a_out
			if i<tail-1: points[i+1] = hull.b_out
	if not fine: return
	# A span may still cut a rim: check the drawn midpoint too.
	for i in range(1,tail-1):
		var mid := _middle(points,i)
		var out := hull.push(mid,SKIN)
		if out!=mid:
			points[i] += out-mid
			points[i+1] += out-mid


## Catmull-Rom midpoint of span i, as the shader draws it.
static func _middle(p: PackedVector3Array, i: int) -> Vector3:
	return (p[i]+p[i+1])*.5625-(p[maxi(i-1,0)]+p[mini(i+2,POINTS-1)])*.0625


## Between two ticks. `belt` replaces the end for wearers drawn from the network.
func paint_at(w: float, belt := Vector3.INF) -> void:
	turn = 1-turn
	var line: PackedVector3Array = knots[turn]
	knots[turn] = PackedVector3Array()
	for i in POINTS: line[i*2] = before[i].lerp(points[i],w)
	if belt!=Vector3.INF: line[KNOTS-1] = belt
	for i in POINTS-1:
		var c := i*2
		var mid := (line[c]+line[c+2])*.5625-(line[maxi(c-2,0)]+line[mini(c+4,KNOTS-1)])*.0625
		line[c+1] = hull.push(mid,SKIN)
	knots[turn] = line
	paint.set_shader_parameter("knots",line)
	paint.set_shader_parameter("metres",paid)


func _process(_dt: float) -> void:
	paint_at(Engine.get_physics_interpolation_fraction())
