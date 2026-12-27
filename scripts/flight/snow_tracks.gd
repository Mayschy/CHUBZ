extends Node3D
## Footprints and hovercraft trails pressed into the snow of Chubterra's caps and of Kryos.
##
## Marks are kept in planet coordinates, in chunks of a MultiMesh each. They are painted from
## above into four small maps around the camera (snow_paint.gdshader), and the ground's own
## shader reads those (snow_press.gdshaderinc). So a mark has the exact shape of the ground at
## any distance, takes sun, lamp and shadow like snow, and cannot float or flicker.
## No network: every machine draws what it sees.

const World = preload("res://scripts/flight/world.gd")
const Weather = preload("res://scripts/flight/weather_fx.gd")
const Kit = preload("res://scripts/fx/fx_kit.gd")
const Fx = preload("res://scripts/flight/puffin_fx.gd")
const PAINT = preload("res://scripts/flight/snow_paint.gdshader")
const LIFE := 360.0               # s until a mark is gone in still air
const STORM_PACE := 2.0           # a blizzard ages marks this much faster again
const CHUNKS := 64                # hard cap: the oldest chunk goes first
const MARKS := 128                # per chunk
const SPREAD := 60.0              # m from a chunk's centre to its last print
const REACH := 160.0              # m the same for a trail
const PIXELS := 1024              # as in snow_press.gdshaderinc
const WIDTHS: Array[float] = [18.0,72.0,288.0,1152.0]    # m covered by each map
const CEILING := 700.0            # m above the ground: higher up nobody sees a boot
const REPLANE := 120.0            # m from the plane's origin to the camera: on Kryos its up turns fast
const SOLE := .184                # radius of a boot in the model
const STEP := 2.4                 # m of straight trail per mark, more at speed

var flight: Node
var world: World
var clock := 0.0                  # s, faster in a storm; marks age by it
var chunks: Array = []            # {center, basis, node, batch, count, last, who, ends, codes}
var open := {}                    # who -> the chunk still being filled
var walkers := {}                 # id -> {suit, up: [bool,bool], spots, last, air, fall}
var pens := {}                    # id -> the unfinished stroke of a vehicle
var plane := {}                   # {center, basis} of the maps
var maps: Array[SubViewport] = []
var middles: Array[Vector2] = []
var stale: Array[bool] = [true,true,true,true]
var painted := 0                  # map updates, for tests
var paint := ShaderMaterial.new()
var sheet := Node2D.new()
var refresh := 0.0
var shown := false
var kick: GPUParticles3D
var puff: GPUParticles3D
var icy := false
var quad := QuadMesh.new()


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 10         # after the camera and the relief have moved
	process_physics_priority = 10
	world = flight.world
	icy = world.icy
	paint.shader = PAINT
	paint.set_shader_parameter("life",LIFE)
	var canvas := World2D.new()
	for i in WIDTHS.size():
		var map := SubViewport.new()
		map.name = "Press%d" % i
		map.size = Vector2i(PIXELS,PIXELS)
		map.disable_3d = true
		map.transparent_bg = true
		map.use_hdr_2d = true
		map.gui_disable_input = true
		map.world_2d = canvas
		map.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(map)
		maps.append(map)
		middles.append(Vector2.INF)
		flight.relief.ground.set_shader_parameter("press_%d"%i,map.get_texture())
	maps[0].add_child(sheet)
	flight.relief.ground.set_shader_parameter("press_levels",0)
	kick = _powder(180,.55,.10,.05)
	puff = _powder(120,1.15,.34,.55)


# --- who leaves marks --------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world.icy!=icy:
		clear()
		icy = world.icy
	var eye := _eye()
	if eye==null: return
	clock += delta*(1.0+STORM_PACE*_storm(eye.global_position))
	var here := {}
	var own: CharacterBody3D = flight.boarding.player if flight.boarding.outside and not flight.boarding.eva.active else null
	if own and is_instance_valid(own) and own.is_inside_tree():
		here[0] = own
	if flight.net:
		for peer in flight.net.avatars.avatars:
			var a: Dictionary = flight.net.avatars.avatars[peer]
			if a.frame.visible and not a.has("rail"): here[peer] = a.body
	for id in here:
		var body: CharacterBody3D = here[id]
		if body.equipped==7:                  # two thin lines instead of prints
			_skis(id,body)
			continue
		var w := _walker(id)
		w.suit = body.suit
		var gap := _height(body.global_position)
		var grounded: bool = gap<.22 and body.is_on_floor() if id==0 else gap<.10
		feet(id,body.global_transform,grounded and not body.swimming and not body.climbing)
	for id in walkers.keys():
		if walkers[id].suit!=null and not here.has(id): walkers.erase(id)


func _skis(id: int, body: CharacterBody3D) -> void:
	walkers.erase(id)
	var at := body.global_transform.orthonormalized()
	var down: bool = _height(at.origin)<.2 and not body.swimming
	for i in 2:
		var pose := at.translated_local(Vector3((i*2-1)*.10,0,0))
		if down: trail(-10-id*2-i,pose,.075,true)
		else: pens.erase(-10-id*2-i)
	var pace: float = body.velocity.length()
	ski_dust -= get_physics_process_delta_time()
	if down and pace>6.0 and ski_dust<=0.0 and snowy(world.planet(at.origin)):
		ski_dust = .035
		for i in 2: _kick(body.global_transform,world.up(at.origin),i,pace*.35)


var ski_dust := 0.0


func _walker(id: int) -> Dictionary:
	if not walkers.has(id):
		walkers[id] = {"suit":null,"up":[false,false],"spots":[null,null],"last":null,"air":0.0,"fall":0.0,"side":0,"gone":0.0,"speed":0.0,"rest":0.0}
	return walkers[id]


## One Chubz, every physics tick: `at` is its pose with the soles at the origin, facing -Z.
func feet(id: int, at: Transform3D, on_ground: bool) -> void:
	var w := _walker(id)
	var p := world.planet(at.origin)
	var dt := get_physics_process_delta_time()
	var way := _between(w.last,p) if w.last!=null else Vector3.ZERO
	w.last = p
	if way.length()>4.0:                  # placed somewhere else, not walked
		way = Vector3.ZERO
		w.spots = [null,null]
	var up := world.up(at.origin)
	w.speed = lerpf(w.speed,way.slide(up).length()/maxf(dt,.001),.2)
	if not on_ground:
		w.air += dt
		w.fall = maxf(w.fall*.98,-way.dot(up)/maxf(dt,.001))
		w.up = [true,true]
		return
	var size := at.basis.x.length()
	var landed: bool = w.air>.14 and w.fall>.6
	var hard := clampf(w.fall/3.0,.45,2.0)
	w.air = 0.0
	w.fall = 0.0
	if landed:
		if snowy(p):
			for i in 2:
				_print(id,w,i,at,size,1.15,1.0+.45*hard)
			_burst(at.origin,up,hard)
		w.up = [false,false]
		return
	if w.suit!=null:
		# In step with the walk: a boot marks the snow at the moment it comes down.
		var stride: float = w.suit.stride
		for i in 2:
			var lifted: bool = (i*2-1)*cos(w.suit.phase)>0 and stride>.22
			if w.up[i] and not lifted and snowy(p):
				_print(id,w,i,at,size,1.0,1.0)
				if w.speed>2.2: _kick(at,up,i,w.speed)
			w.up[i] = lifted
		w.rest = w.rest+dt if stride<.22 else 0.0
	else:
		w.gone += way.slide(up).length()
		if w.gone>.46:
			w.gone = 0.0
			w.side = 1-w.side
			if snowy(p): _print(id,w,w.side,at,size,1.0,1.0)
		w.rest = w.rest+dt if w.speed<.05 else 0.0
	if w.rest>.12 and w.rest-dt<=.12 and snowy(p):
		for i in 2: _print(id,w,i,at,size,1.0,.9)


func _print(id: int, w: Dictionary, i: int, at: Transform3D, size: float, wide: float, strength: float) -> void:
	var local := Vector3((i*2-1)*.225,0,0)
	if w.suit!=null:
		# The suit is turned about: its feet are measured facing +Z.
		var foot: Vector3 = w.suit.feet[i].position
		local = Vector3(-foot.x,0,-foot.z-.02)
	var p := world.planet(at*local)
	if w.spots[i]!=null and _between(w.spots[i],p).length()<SOLE*size*1.1: return
	w.spots[i] = p
	var ahead := -at.basis.z.normalized()*SOLE*size*wide
	var c := _chunk("feet%d"%id,p)
	_mark(c,c.count,_shift(p,-ahead),_shift(p,ahead),ahead,ahead,SOLE*size*wide*2.0,SOLE*size*wide*2.0,1,strength,clock)
	c.count += 1
	_grown(c,p,1.0)


## A hovercraft, every physics tick: `at` is its pose with the skirt's hem at the origin,
## facing -Z, `width` the skirt's. `pressed`: riding low and heavy; otherwise a shallow, swept
## path. Lift off and it stops by itself. Drifting sideways leaves a wider path.
func trail(id: int, at: Transform3D, width: float, pressed: bool) -> void:
	var p := world.planet(at.origin)
	var pen: Dictionary = pens.get(id,{})
	var gap := _height(at.origin)
	if gap>.55 or gap<-1.5 or not snowy(p):
		pens.erase(id)
		return
	if not pen.is_empty() and _between(pen.now,p).length()>6.0: pen = {}
	var up := world.up(at.origin)
	var flat := -at.basis.z.slide(up).normalized()
	var strength := 1.0 if pressed else .5
	if pen.is_empty():
		pens[id] = _stroke(id,p,flat,width,strength)
		return
	var moved := _between(pen.now,p).slide(up)
	if moved.length()<.004: return
	pen.now = p
	pen.way = (pen.way*.6+moved.normalized()*.4).slide(up).normalized() if pen.way.dot(moved)>0 else moved.normalized()
	var whole := _between(pen.from,p)
	if whole.length()>.3 and pen.way.dot(whole.normalized())<.15:
		# Backing out of its own path: a new stroke over the old one.
		pens[id] = _stroke(id,p,pen.way,width,strength)
		return
	var drift := absf(pen.way.dot(flat))
	var swept := minf(1.95,width*(drift+1.7*sqrt(maxf(0.0,1.0-drift*drift))))
	pen.wide = lerpf(pen.wide,swept,.12)
	_draw_stroke(pen,p,true)
	var turned: float = pen.start.angle_to(pen.way)
	var pace := moved.length()/get_physics_process_delta_time()
	if whole.length()>clampf(pace*.2,STEP,7.0) or (turned>.14 and whole.length()>.3) or absf(strength-pen.strength)>.1:
		_draw_stroke(pen,p,false)
		pen.from = p
		pen.start = pen.way
		pen.from_wide = pen.wide
		pen.strength = strength
		pen.first = false
		pen.chunk = _chunk("trail%d"%id,p,REACH)
		pen.index = pen.chunk.count
		pen.chunk.count += 1
		_draw_stroke(pen,p,true)


func _stroke(id: int, p: PackedFloat64Array, way: Vector3, width: float, strength: float) -> Dictionary:
	var c := _chunk("trail%d"%id,p,REACH)
	var pen := {"from":p,"now":p,"start":way,"way":way,"wide":width,"from_wide":width,"strength":strength,"first":true,"chunk":c,"index":c.count}
	c.count += 1
	_draw_stroke(pen,p,true)
	return pen


func _draw_stroke(pen: Dictionary, to: PackedFloat64Array, live: bool) -> void:
	var c: Dictionary = pen.chunk
	if not is_instance_valid(c.node): return
	var end: PackedFloat64Array = to if _between(pen.from,to).length()>.01 else _shift(to,pen.way*.01)
	_mark(c,pen.index,pen.from,end,pen.start,pen.way,pen.from_wide,pen.wide,(2 if pen.first else 0)+(4 if live else 0),pen.strength,clock)
	_grown(c,to,2.5)


# --- marks and chunks ---------------------------------------------------------------

static func _between(a: PackedFloat64Array, b: PackedFloat64Array) -> Vector3:
	return Vector3(b[0]-a[0],b[1]-a[1],b[2]-a[2])


static func _shift(p: PackedFloat64Array, by: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([p[0]+by.x,p[1]+by.y,p[2]+by.z])


## Is there snow or ice to press at a planet point?
func snowy(p: PackedFloat64Array) -> bool:
	if world.icy: return not KryosRegions.slippery(Vector3(p[0],p[1],p[2]).normalized())
	var t := Terrain.main()
	return t.biome_weights(p[0],p[1],p[2]).x>.3 and t.elevation(p[0],p[1],p[2])>Terrain.SEA


func _height(at: Vector3) -> float:
	return flight.ground.agl(at)


func _storm(at: Vector3) -> float:
	if world.icy: return 0.0
	var polar := Stations.direction(Stations.by_id(&"polar"))
	var s := Weather.strength(world.up(at),world.altitude(at),polar)
	return maxf(s.y,s.x*.5)


func _eye() -> Camera3D:
	return get_viewport().get_camera_3d()


func _chunk(who: String, p: PackedFloat64Array, reach := SPREAD) -> Dictionary:
	var c: Dictionary = open.get(who,{})
	if not c.is_empty() and is_instance_valid(c.node) and c.count<MARKS and _between(c.center,p).length()<reach:
		return c
	while chunks.size()>=CHUNKS: _drop(0)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = quad
	batch.custom_aabb = AABB(Vector3(-reach-9,-reach-9,-1),Vector3(reach*2+18,reach*2+18,2))
	batch.instance_count = MARKS
	batch.visible_instance_count = 0
	var node := MultiMeshInstance2D.new()
	node.multimesh = batch
	node.material = paint
	sheet.add_child(node)
	c = {"center":p,"basis":World.tangent(p),"node":node,"batch":batch,"count":0,"last":clock,"who":who,"ends":PackedVector4Array(),"codes":PackedVector2Array()}
	c.ends.resize(MARKS)
	c.codes.resize(MARKS)
	chunks.append(c)
	open[who] = c
	_lay(c)
	return c


func _drop(i: int) -> void:
	var c: Dictionary = chunks[i]
	if open.get(c.who,{}).get("node")==c.node: open.erase(c.who)
	c.node.queue_free()
	chunks.remove_at(i)
	stale.fill(true)


func clear() -> void:
	while not chunks.is_empty(): _drop(0)
	pens.clear()
	walkers.clear()
	plane = {}


## Puts a chunk where it belongs on the plane of the maps.
func _lay(c: Dictionary) -> void:
	if plane.is_empty(): return
	var b: Basis = plane.basis
	var d := _between(plane.center,c.center)
	c.node.transform = Transform2D(Vector2(c.basis.x.dot(b.x),c.basis.x.dot(b.z)),Vector2(c.basis.z.dot(b.x),c.basis.z.dot(b.z)),Vector2(d.dot(b.x),d.dot(b.z)))


## See snow_paint.gdshader for the packing. Angles are rounded first, so that two pieces of a
## trail share their edge exactly.
func _mark(c: Dictionary, i: int, a: PackedFloat64Array, b: PackedFloat64Array, from: Vector3, to: Vector3, w0: float, w1: float, code: int, strength: float, born: float) -> void:
	var f: Basis = c.basis
	var da := _between(c.center,a)
	var db := _between(c.center,b)
	var p := Vector2(da.dot(f.x),da.dot(f.z))
	var q := Vector2(db.dot(f.x),db.dot(f.z))
	var half := (q-p)*.5
	var pack := code+16*clampi(roundi(strength*8.0),1,31)
	# Half widths in 1/64 m.
	var wide := clampi(roundi(w0*32.0),1,63)+64*clampi(roundi(w1*32.0),1,63)
	c.batch.set_instance_transform_2d(i,Transform2D(0.0,(p+q)*.5))
	var codes := Vector2(_angle(from,f)+8.0*pack,_angle(to,f)+8.0*wide)
	c.batch.set_instance_custom_data(i,Color(half.x,half.y,codes.x,codes.y))
	c.batch.set_instance_color(i,Color(1,1,1,born))
	c.ends[i] = Vector4(p.x,p.y,q.x,q.y)      # for tests: a headless server keeps no MultiMesh
	c.codes[i] = codes


static func _angle(way: Vector3, f: Basis) -> float:
	var x := way.dot(f.x)
	var y := way.dot(f.z)
	return float(posmod(roundi(atan2(x,-y)*256.0),1608))/256.0


func _grown(c: Dictionary, p: PackedFloat64Array, size: float) -> void:
	c.batch.visible_instance_count = c.count
	c.last = clock
	if plane.is_empty(): return
	var at := _on_plane(p)
	for i in maps.size():
		var off := (at-middles[i]).abs()
		if maxf(off.x,off.y)<WIDTHS[i]*.5+size: stale[i] = true


func _on_plane(p: PackedFloat64Array) -> Vector2:
	var d := _between(plane.center,p)
	return Vector2(d.dot(plane.basis.x),d.dot(plane.basis.z))


func count() -> int:
	return chunks.reduce(func(sum,c): return sum+c.count,0)


# --- the maps ------------------------------------------------------------------------

func _process(delta: float) -> void:
	while not chunks.is_empty() and clock-chunks[0].last>LIFE: _drop(0)
	var camera := _eye()
	if not camera: return
	var ground: ShaderMaterial = flight.relief.ground
	var eye := camera.global_position
	var on: bool = not chunks.is_empty() and flight.relief.visible and _height(eye)<CEILING
	if on!=shown:
		shown = on
		ground.set_shader_parameter("press_levels",maps.size() if on else 0)
		stale.fill(true)
	if not on and plane.is_empty(): return
	var p := world.planet(eye)
	if plane.is_empty() or _between(plane.center,p).length()>REPLANE+CEILING or _on_plane(p).length()>REPLANE:
		plane = {"center":p,"basis":World.tangent(p)}
		for c in chunks: _lay(c)
		for i in maps.size(): middles[i] = Vector2.INF
		for e in [kick,puff]: e.process_material.gravity = -plane.basis.y*(1.0 if world.icy else 2.6)
	global_transform = Transform3D(Basis.IDENTITY,world.local(plane.center))
	if not on: return
	ground.set_shader_parameter("press_at",_between(flight.relief.anchor,plane.center))
	ground.set_shader_parameter("press_east",plane.basis.x)
	ground.set_shader_parameter("press_south",plane.basis.z)
	# The maps lie mostly ahead of the camera.
	var ahead := -camera.global_basis.z
	var look := Vector2(ahead.dot(plane.basis.x),ahead.dot(plane.basis.z))
	var at := _on_plane(p)
	refresh -= delta
	var worn := refresh<=0.0
	if worn:
		refresh = 1.5
		for e in [kick,puff]: e.process_material.color = Fx.shine(self,world,Color(.95,.98,1.0,.8))
	var moved := false
	for i in maps.size():
		var want := at+look*WIDTHS[i]*.30
		if middles[i]==Vector2.INF or middles[i].distance_to(want)>WIDTHS[i]*.05:
			var texel := WIDTHS[i]/PIXELS
			middles[i] = (want/texel).round()*texel
			stale[i] = true
			moved = true
		# Under a moving vehicle the wide maps may lag: a new metre there is a few pixels.
		if worn: stale[i] = true
		if not stale[i]: continue
		stale[i] = false
		var scale_ := PIXELS/WIDTHS[i]
		maps[i].canvas_transform = Transform2D(Vector2(scale_,0),Vector2(0,scale_),Vector2.ONE*PIXELS*.5-middles[i]*scale_)
		maps[i].render_target_update_mode = SubViewport.UPDATE_ONCE
		painted += 1
	paint.set_shader_parameter("now",clock)
	if moved:
		var views := []
		for i in maps.size(): views.append(Vector4(middles[i].x,middles[i].y,WIDTHS[i],1))
		ground.set_shader_parameter("press_view",views)


# --- powder --------------------------------------------------------------------------

func _powder(amount: int, seconds: float, size: float, alpha: float) -> GPUParticles3D:
	var motion := ParticleProcessMaterial.new()
	motion.damping_min = 1.0
	motion.damping_max = 2.2
	motion.angle_min = -180
	motion.angle_max = 180
	motion.scale_min = .6
	motion.scale_max = 1.3
	motion.scale_curve = Kit.curve([[0,.35],[.3,.8],[1,1.0]])
	motion.color_ramp = Kit.ramp(PackedColorArray([Color(1,1,1,.9),Color(1,1,1,.6),Color(1,1,1,0)]),PackedFloat32Array([0,.45,1]))
	motion.color = Color(.92,.96,1,.55+alpha*.3)
	var e := Kit.emitter(int(amount*[.4,.7,1.0,1.0][Kit.quality()]),seconds,motion,Kit.sprite(Fx.powder(),false,false,false,.10),Vector2.ONE*size)
	e.local_coords = true
	e.fixed_fps = 0
	e.visibility_aabb = AABB(Vector3.ONE*-1500,Vector3.ONE*3000)
	add_child(e)
	return e


func _throw(e: GPUParticles3D, at: Vector3, speed: Vector3) -> void:
	e.emit_particle(Transform3D(Basis.IDENTITY,at-global_position),speed,Color.WHITE,Color.WHITE,
		GPUParticles3D.EMIT_FLAG_POSITION|GPUParticles3D.EMIT_FLAG_VELOCITY)


func _near(at: Vector3, reach: float) -> bool:
	var eye := _eye()
	return eye!=null and eye.global_position.distance_to(at)<reach and not plane.is_empty()


## A little snow off the boot of somebody running.
func _kick(at: Transform3D, up: Vector3, i: int, speed: float) -> void:
	if not _near(at.origin,70.0): return
	var size := at.basis.x.length()
	var back := at.basis.z.normalized()
	var side := at.basis.x.normalized()*(i*2-1)
	for k in 3+int(speed>4.0)*2:
		var from := at.origin+side*.225*size+back*.05+up*.02
		_throw(kick,from,(back*randf_range(.2,.6)+up*randf_range(.5,1.0)+side*randf_range(-.3,.5))*clampf(speed*.32,.6,1.5))


## A ring of powder under somebody who came down from a jump.
func _burst(at: Vector3, up: Vector3, hard: float) -> void:
	if not _near(at,120.0): return
	var f := World.tangent(world.planet(at))
	for k in int(7+9*hard):
		var out := f.x.rotated(up,randf()*TAU)
		_throw(puff,at+out*.12+up*.03,out*randf_range(.6,1.5)*(.6+.5*hard)+up*randf_range(.15,.7))
	for k in int(5+4*hard):
		var out := f.x.rotated(up,randf()*TAU)
		_throw(kick,at+out*.1,out*randf_range(.5,1.2)+up*randf_range(.8,1.7)*hard)
