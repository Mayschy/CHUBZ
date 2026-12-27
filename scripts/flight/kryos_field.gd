extends Node3D
## The things on the lands of Kryos (kryos_lands.gd): geysers that throw whoever stands on them,
## crystals that ring and break, the names of the places. Every machine runs the same clock
## (Navigation.world_seconds) and pushes only what it simulates itself, so nothing is sent.

const Lands := preload("res://scripts/flight/kryos_lands.gd")
const World := preload("res://scripts/flight/world.gd")
const Kit := preload("res://scripts/fx/fx_kit.gd")
const Fx := preload("res://scripts/flight/puffin_fx.gd")
const NEAR := 7000.0                  # m from the flag at which it is built
const RUMBLE := 2.6                   # s of warning
const THROAT := 2.6                   # m: who stands this near is thrown
const TALL := 16.0                    # m up to which the jet carries
const SMALL := 1.7                    # m: crystals up to here break
const REGROW := 150.0
const PLACES := [
	{"id":&"valley","title":"GEYSER VALLEY","text":"They keep time. You could set a watch by them, or stand on one.","at":Lands.VALLEY,"near":420.0},
	{"id":&"lake","title":"FROZEN LAKE","text":"Nobody knows how deep. Nobody has fallen in yet.","at":Lands.LAKE,"near":Lands.LAKE_R},
	{"id":&"crystals","title":"CRYSTAL FIELDS","text":"They ring when you hit them. They do not grow back quickly.","at":Lands.CRYSTALS,"near":400.0},
	{"id":&"crack","title":"THE CRACK","text":"There is a ramp. Somebody thought about this before you.","at":Vector2(3300,Lands.LEAP),"near":230.0},
	{"id":&"hut","title":"OLD STATION","text":"Somebody was here first. They left the light on.","at":Lands.HUT,"near":75.0}]

var flight: Node3D
var world
var built := false
var found := {}
var vents: Array = []                 # {at (planet), node, jet, wisp, sound, speed, period, busy}
var beds: Array = []                  # {anchor (planet), node, kind mesh...}
var clusters: Array = []              # {at (planet), high, wide, from, to, bed, gone}
var hut: Dictionary = {}              # {at (planet), node, frame}: the old station and its rover
var clock := 0.0
var look := 0.0
var hush := 0.0
var ring_players: Array = []
var shards: GPUParticles3D
static var _prism: ArrayMesh
static var _sounds := {}


func _ready() -> void:
	name = "KryosField"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	world = flight.world


static func planet(q: Vector2, up := 0.0) -> PackedFloat64Array:
	var n := Lands.dir(q)
	var r := Lands.R+Terrain.frost(n)+up
	return PackedFloat64Array([n.x*r,n.y*r,n.z*r])


func here() -> Vector2:
	var b = flight.boarding
	var p: Vector3 = b.player.global_position if b.outside and is_instance_valid(b.player) else flight.rocket.global_position
	return where(p)


func where(p: Vector3) -> Vector2:
	var n: Vector3 = world.up(p)
	return Lands.spot(n) if n.dot(Lands.UP)>.5 else Vector2.INF


# ---------------------------------------------------------------- building


func _build() -> void:
	built = true
	for row in Lands.VENTS: vents.append(_vent(row,vents.size()))
	_crystals()
	_hut()
	shards = _shards()


func _clear() -> void:
	built = false
	var p = flight.puffins.player()
	if p: p.slick = 1.0
	for c in get_children(): c.queue_free()
	vents.clear()
	beds.clear()
	hut = {}
	clusters.clear()
	ring_players.clear()


## Nobody knows who built it. The door is open and faces the flag, the rover under the roof stands
## on blocks: scenery, nobody drives it.
func _hut() -> void:
	var at := planet(Lands.HUT)
	var up := Lands.dir(Lands.HUT)
	var node := Node3D.new()
	add_child(node)
	var place := SiteModel.new().build("kryos_hut",Color("#c9dbe6"))
	node.add_child(place)
	place.light(0.0,1.0)
	var bulb: OmniLight3D = place.lamps[0][0]
	bulb.shadow_enabled = true
	bulb.distance_fade_shadow = 60.0
	var rover: Node3D = load("res://assets/models/kryos_rover.glb").instantiate()
	node.add_child(rover)
	rover.find_child("WheelRR",true,false).visible = false
	rover.transform = Transform3D(Basis(Vector3.UP,deg_to_rad(172.0)),Vector3(3.75,0,.05))
	for box in [[Vector3(0,.42,0),Vector3(1.30,.72,2.40)],[Vector3(0,1.02,.22),Vector3(1.06,.62,.24)]]:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = box[1]
		shape.transform = rover.transform*Transform3D(Basis(),box[0])
		place.solid.add_child(shape)
	var way := (Lands.UP-up*Lands.UP.dot(up)).normalized()
	hut = {"at":at,"node":node,"frame":Basis.looking_at(-way,up)}


func _vent(row: Array, i: int) -> Dictionary:
	var node := Node3D.new()
	add_child(node)
	var speed: float = row[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = 71+i
	# A broken lip of sinter round the hole.
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("#c9b48e")
	stone.roughness = .95
	var hole := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 1.25
	disc.bottom_radius = 1.25
	disc.height = .05
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("#06131a")
	dark.emission_enabled = true
	dark.emission = Color("#0d5a6a")
	dark.emission_energy_multiplier = .35
	hole.mesh = disc
	hole.material_override = dark
	hole.position.y = .22
	node.add_child(hole)
	for k in 11:
		var a := TAU*k/11.0+rng.randf_range(-.12,.12)
		var lump := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radial_segments = 9
		ball.rings = 5
		lump.mesh = ball
		lump.material_override = stone
		var s := rng.randf_range(.7,1.25)
		lump.transform = Transform3D(Basis(Vector3.UP,-a).rotated(Vector3.UP,rng.randf_range(-.3,.3)).scaled_local(Vector3(.62,.55*s,1.0)),Vector3(cos(a)*1.45,.12,sin(a)*1.45))
		node.add_child(lump)
	var jet := _column(int(150+speed*9.0),clampf(speed/2.1*.72,3.5,9.0),speed)
	node.add_child(jet)
	var wisp := _column(10,3.4,1.6)
	wisp.one_shot = false
	node.add_child(wisp)
	wisp.emitting = true
	var sound := AudioStreamPlayer3D.new()
	sound.stream = roar()
	sound.unit_size = 9.0+speed*.5
	sound.max_distance = 700.0
	sound.volume_linear = 0.0
	node.add_child(sound)
	return {"at":planet(row[0]),"q":row[0],"node":node,"jet":jet,"wisp":wisp,"sound":sound,"speed":speed,"period":row[2],"shift":i*7.31,"busy":0}


func _column(amount: int, life: float, speed: float) -> GPUParticles3D:
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = 3.5 if speed>4.0 else 14.0
	m.initial_velocity_min = speed*.72
	m.initial_velocity_max = speed*1.12
	m.gravity = Vector3(0,-2.1 if speed>4.0 else -.1,0)
	m.damping_min = .1
	m.damping_max = .5
	m.angle_min = -180
	m.angle_max = 180
	m.scale_min = .7
	m.scale_max = 1.3
	m.scale_curve = Kit.curve([[0,.16],[.25,.5],[1,1.0]])
	m.color_ramp = Kit.ramp(PackedColorArray([Color(1,1,1,.95),Color(1,1,1,.7),Color(1,1,1,0)]),PackedFloat32Array([0,.45,1]))
	m.color = Color(.86,.94,1.0,.8 if speed>4.0 else .35)
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = .5
	var e := Kit.emitter(amount,life,m,Kit.sprite(Fx.powder(),false,false,false,.5),Vector2.ONE*(2.6+speed*.36))
	e.local_coords = true
	e.position.y = .3
	e.visibility_aabb = AABB(Vector3(-40,-5,-40),Vector3(80,260,80))
	return e


## A six-sided crystal, one metre tall, tapering to a point.
static func prism() -> ArrayMesh:
	if _prism: return _prism
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ringed := [[0.0,.40],[.72,.5],[1.0,.0]]
	for i in 6:
		var a := TAU*i/6.0
		var b := TAU*(i+1)/6.0
		for k in 2:
			var low: Array = ringed[k]
			var high: Array = ringed[k+1]
			var p := [Vector3(cos(a)*low[1],low[0],sin(a)*low[1]),Vector3(cos(b)*low[1],low[0],sin(b)*low[1]),
				Vector3(cos(b)*high[1],high[0],sin(b)*high[1]),Vector3(cos(a)*high[1],high[0],sin(a)*high[1])]
			var n: Vector3 = -((p[1]-p[0]).cross(p[3]-p[0] if k==0 else p[2]-p[0])).normalized()
			if n.dot(Vector3(cos((a+b)*.5),0,sin((a+b)*.5)))<0: n = -n
			st.set_normal(n)
			for v in ([p[0],p[2],p[1],p[0],p[3],p[2]] if k==0 else [p[0],p[2],p[1]]):
				st.set_uv(Vector2(float(i%2),v.y))
				st.add_vertex(v)
	_prism = st.commit()
	return _prism


func _crystals() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4407
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://scripts/flight/kryos_crystal.gdshader")
	# One bed per quarter: positions stay small and far ones are culled.
	for part in 4:
		var middle: Vector2 = Lands.CRYSTALS+Vector2(1 if part%2 else -1,1 if part>1 else -1)*Lands.CRYSTALS_R*.45
		var anchor := planet(middle)
		var frame := World.tangent(anchor)
		var node := Node3D.new()
		add_child(node)
		var bed := {"anchor":anchor,"node":node,"frame":frame}
		var poses: Array[Transform3D] = []
		var tints: Array[Color] = []
		var groves: Array[Vector2] = []
		for g in 4: groves.append(middle+Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*Lands.CRYSTALS_R*.46)
		for c in 84:
			# Giants stand in groves with lanes between them, the small ones lie everywhere.
			var big := c<30
			var q := middle+Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*Lands.CRYSTALS_R*.5
			if big: q = groves[c%4]+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(4.0,46.0)
			var size := .55+1.1*rng.randf() if not big else 24.0-rng.randf()*7.0 if c<4 else lerpf(3.0,15.0,pow(rng.randf(),1.6))
			var at := planet(q)
			var base := frame.transposed()*Vector3(at[0]-anchor[0],at[1]-anchor[1],at[2]-anchor[2])
			var tint: Color = [Color("#7fe3ff"),Color("#a98cff"),Color("#ff9be0"),Color("#8dffd9")][mini(3,int(pow(rng.randf(),1.4)*4.0))]
			var from := poses.size()
			var count := rng.randi_range(5,9)
			for k in count:
				var tall: float = size*(1.0 if k==0 else rng.randf_range(.3,.75))
				var lean := rng.randf_range(.0,.12) if k==0 else rng.randf_range(.25,.75)
				var turn := rng.randf()*TAU
				var out := Vector3(cos(turn),0,sin(turn))
				var b := Basis(out.cross(Vector3.UP).normalized(),-lean)*Basis(Vector3.UP,rng.randf()*TAU)
				var thick: float = tall*rng.randf_range(.17,.27)
				poses.append(Transform3D(b.scaled_local(Vector3(thick,tall,thick)),base+out*size*.10*float(k>0)-Vector3.UP*size*.06))
				tints.append(Color(tint.lerp(Color.WHITE,rng.randf()*.25),rng.randf()))
			clusters.append({"at":at,"high":size,"wide":size*.26+.25,"from":from,"to":poses.size(),"bed":part,"gone":0.0,"rung":0.0})
			if size>SMALL:
				var body := StaticBody3D.new()
				body.collision_layer = 1
				body.collision_mask = 0
				var shape := CollisionShape3D.new()
				shape.shape = CylinderShape3D.new()
				shape.shape.radius = size*.17
				shape.shape.height = size
				body.position = base+Vector3.UP*size*.45
				body.add_child(shape)
				node.add_child(body)
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = prism()
		batch.instance_count = poses.size()
		for i in poses.size():
			batch.set_instance_transform(i,poses[i])
			batch.set_instance_color(i,tints[i])
		var look_ := MultiMeshInstance3D.new()
		look_.multimesh = batch
		look_.material_override = paint
		node.add_child(look_)
		bed.batch = batch
		bed.poses = poses
		beds.append(bed)
	for i in 5:
		var p := AudioStreamPlayer3D.new()
		p.stream = chime()
		p.unit_size = 7.0
		p.max_distance = 260.0
		add_child(p)
		ring_players.append(p)


func _shards() -> GPUParticles3D:
	var m := ParticleProcessMaterial.new()
	m.angle_min = -180
	m.angle_max = 180
	m.angular_velocity_min = -300
	m.angular_velocity_max = 300
	m.scale_min = .5
	m.scale_max = 1.6
	m.color = Color(.75,.95,1.0)
	m.gravity = Vector3.ZERO
	m.damping_min = 1.0
	m.damping_max = 2.0
	m.scale_curve = Kit.curve([[0,1.0],[.7,.8],[1,0.0]])
	var e := Kit.emitter(240,1.5,m,Kit.sprite(Kit.streak(),true,false,false,0.0),Vector2(.10,.24))
	e.local_coords = true
	e.visibility_aabb = AABB(Vector3.ONE*-2000,Vector3.ONE*4000)
	add_child(e)
	return e


# ---------------------------------------------------------------- the clock of the geysers


## [erupting, strength 0..1, warning 0..1] of vent `v` at game second `t`.
static func phase(v: Dictionary, t: float) -> Array:
	var u := fposmod(t+float(v.shift),float(v.period))
	var last: float = 2.2+float(v.speed)*.09
	if u<last: return [true,1.0-smoothstep(last-.7,last,u),0.0]
	return [false,0.0,smoothstep(float(v.period)-RUMBLE,float(v.period),u)]


func _physics_process(dt: float) -> void:
	look -= dt
	if look<=0.0:
		look = .5
		var near: bool = world.icy and here().length()<NEAR
		if near and not built: _build()
		elif built and not near: _clear()
		if near: _names()
	if not built: return
	_place()
	var p: CharacterBody3D = flight.puffins.player()
	if p: p.slick = .11 if flight.ground.clearance(p.global_position)<.3 and Lands.on_lake(world.up(p.global_position)) else 1.0
	var t: float = Navigation.world_seconds
	for v in vents:
		var now := phase(v,t)
		if now[0]: _throw(v,now[1])
	_touch(dt)


func _place() -> void:
	global_transform = Transform3D()      # launch.gd moves its children with the origin, these find their own way
	for v in vents:
		v.node.transform = Transform3D(World.tangent(v.at),world.local(v.at))
	for b in beds: b.node.transform = Transform3D(b.frame,world.local(b.anchor))
	if hut: hut.node.transform = Transform3D(hut.frame,world.local(hut.at))


func _process(dt: float) -> void:
	if not built: return
	_place()
	clock += dt
	var t: float = Navigation.world_seconds
	for v in vents:
		var now := phase(v,t)
		if now[0] and v.busy!=2: v.jet.restart()
		v.busy = 2 if now[0] else 1 if now[2]>0.0 else 0
		v.jet.emitting = now[0] and now[1]>.3
		v.wisp.amount_ratio = 1.0 if now[2]>.1 else .4
		var loud: float = now[1] if now[0] else now[2]*.25
		v.sound.pitch_scale = (.75 if now[0] else .42)+.25*(1.0-minf(1.0,v.speed/27.0))
		var volume: float = loud*Navigation.sound.effects*.01 if Navigation.sound and not Navigation.sound.muted_driver else 0.0
		v.sound.volume_linear = lerpf(v.sound.volume_linear,volume,1.0-exp(-6.0*dt))
		if volume>.01 and not v.sound.playing: v.sound.play()
		elif volume<=.01 and v.sound.volume_linear<.01 and v.sound.playing: v.sound.stop()


## Up with everything over the hole that this machine moves.
func _throw(v: Dictionary, strength: float) -> void:
	if strength<.15: return
	var at: Vector3 = world.local(v.at)
	var up: Vector3 = world.up(at)
	var speed: float = v.speed*(.6+.4*strength)
	var p: CharacterBody3D = flight.puffins.player()
	if p and flight.puffins.riding<0 and _over(p.global_position,at,up) and p.velocity.dot(up)<speed*.9:
		p.toss = speed
		p.shove += Vector3(sin(clock*3.0),0,cos(clock*2.3))*.05
	for sled in flight.puffins.list.values():
		if sled.mine and _over(sled.global_position,at,up) and sled.linear_velocity.dot(up)<speed*.7:
			sled.freeze = false
			sled.still = 0.0
			sled.linear_velocity += up*(speed*.72-sled.linear_velocity.dot(up))
	if not Session.is_client():
		for crate in flight.cargo.loose():
			if _over(crate.global_position,at,up) and crate.linear_velocity.dot(up)<speed*.8:
				crate.sleeping = false
				crate.linear_velocity += up*(speed*.85-crate.linear_velocity.dot(up))


func _over(p: Vector3, at: Vector3, up: Vector3) -> bool:
	var d := p-at
	var high := d.dot(up)
	return high>-1.5 and high<TALL and d.slide(up).length()<THROAT


# ---------------------------------------------------------------- crystals


func _touch(dt: float) -> void:
	hush -= dt
	var movers := []                       # [point, speed, radius]
	for sled in flight.puffins.list.values(): movers.append([sled.global_position,maxf(absf(sled.speed),sled.linear_velocity.length() if sled.mine else 0.0),1.1])
	for pair in flight.cargo.everyone():
		if is_instance_valid(pair[1]): movers.append([pair[1].global_position,pair[1].velocity.length(),.35])
	for ball in flight.social.snow.flying: movers.append([world.local(ball.at),20.0,.3])
	if movers.is_empty(): return
	var spots := movers.map(func(m): return where(m[0]))
	for c in clusters:
		if c.gone>0.0:
			c.gone -= dt
			if c.gone<=0.0: _show(c,1.0)
			elif c.gone<4.0: _show(c,smoothstep(4.0,0.0,c.gone))
			continue
		c.rung = maxf(0.0,c.rung-dt)
		var at: Vector3 = world.local(c.at)
		for i in movers.size():
			if spots[i].distance_squared_to(Lands.CRYSTALS)>1.0e6: continue
			var m: Array = movers[i]
			var d: Vector3 = m[0]-at
			if d.length_squared()>pow(c.wide+m[2]+c.high,2.0): continue
			var up: Vector3 = world.up(at)
			var high := d.dot(up)
			if high<-1.0 or high>c.high or d.slide(up).length()>c.wide+m[2]: continue
			if m[1]<2.5 or c.rung>0.0: continue
			if c.high<=SMALL: _break(c,at,up)
			else: _ring(at,c.high)
			c.rung = .5
			break


func _show(c: Dictionary, s: float) -> void:
	var bed: Dictionary = beds[c.bed]
	for i in range(c.from,c.to):
		var pose: Transform3D = bed.poses[i]
		bed.batch.set_instance_transform(i,Transform3D(pose.basis.scaled_local(Vector3.ONE*maxf(s,.001)),pose.origin))


func _break(c: Dictionary, at: Vector3, up: Vector3) -> void:
	c.gone = REGROW
	_show(c,0.0)
	_ring(at,c.high)
	shards.global_position = at
	for i in 34:
		var way := (up*randf_range(.4,1.4)+Vector3(randf()-.5,randf()-.5,randf()-.5)*1.6)*randf_range(1.5,5.0)
		shards.emit_particle(Transform3D(Basis(),up*randf()*c.high),way,Color.WHITE,Color.WHITE,GPUParticles3D.EMIT_FLAG_POSITION|GPUParticles3D.EMIT_FLAG_VELOCITY)


## Five notes that never clash: the bigger the crystal, the lower it rings.
func _ring(at: Vector3, high: float) -> void:
	if not Navigation.sound or Navigation.sound.muted_driver: return
	var p: AudioStreamPlayer3D = ring_players.pop_front()
	ring_players.append(p)
	var step := clampi(int(remap(log(high),log(.5),log(20.0),9.0,0.0)),0,9)
	p.pitch_scale = [.5,.5625,.625,.75,.84375,1.0,1.125,1.25,1.5,1.6875][step]
	p.global_position = at
	p.volume_linear = .8*Navigation.sound.effects*.01
	p.play()


# ---------------------------------------------------------------- names


func _names() -> void:
	if not flight.launched or not flight.boarding.outside: return
	var q := here()
	for row in PLACES:
		if found.has(row.id) or q.distance_to(row.at)>row.near: continue
		found[row.id] = true
		flight.station.plate(row.title,row.text,false)
		return


## The nearest place nobody on this machine has seen, {} when all are known.
func target() -> Dictionary:
	if not built or not flight.boarding.outside: return {}
	var q := here()
	var best := {}
	var gap := INF
	for row in PLACES:
		if found.has(row.id): continue
		var far := q.distance_to(row.at)
		if far<gap:
			gap = far
			best = {"id":row.id,"title":"Something out there","dir":Lands.dir(row.at),"metres":far}
	return best


# ---------------------------------------------------------------- sounds, made once


static func _wave(data: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size()*2)
	for i in data.size(): bytes.encode_s16(i*2,int(clampf(data[i],-1.0,1.0)*32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = data.size()
	return w


static func chime() -> AudioStreamWAV:
	if _sounds.has("chime"): return _sounds.chime
	var n := 22050*2
	var data := PackedFloat32Array()
	data.resize(n)
	for i in n:
		var t := i/22050.0
		var s := 0.0
		for row in [[880.0,.42,2.2],[880.0*2.76,.20,3.6],[880.0*5.40,.10,6.0],[883.0,.22,2.0]]: s += sin(TAU*row[0]*t)*row[1]*exp(-row[2]*t)
		data[i] = s*minf(1.0,t*900.0)*.8
	_sounds.chime = _wave(data,false)
	return _sounds.chime


## Two seconds of steam under pressure; the ends are blended so that it loops.
static func roar() -> AudioStreamWAV:
	if _sounds.has("roar"): return _sounds.roar
	var n := 22050*2
	var fade := 4000
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var raw := PackedFloat32Array()
	raw.resize(n+fade)
	var low := 0.0
	var mid := 0.0
	for i in n+fade:
		var white := rng.randf()*2.0-1.0
		low += (white-low)*.035
		mid += (white-mid)*.28
		raw[i] = low*2.6+mid*.42
	var data := PackedFloat32Array()
	data.resize(n)
	for i in n: data[i] = raw[i] if i>=fade else lerpf(raw[n+i],raw[i],float(i)/fade)
	_sounds.roar = _wave(data,true)
	return _sounds.roar
