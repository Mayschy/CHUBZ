extends Node3D
## What makes the place on Kryos worth coming back to (v0.0.47.5): the melter turns blocks of ice into
## fuel and fills the rocket through a hose, the shed keeps Puffins from one flight to the next, lamps
## run round the landing place, and in the dome there is something to look at. The boxes, their levers
## and the bang are in kryos_home.gd; what stands is a part of flight.home.more.
##
## The host decides (request "ice", job_event "ice", ["yard", ...]); what stays is in Contracts.base().

const Look := preload("res://scripts/cargo/goods_look.gd")
const Props := preload("res://scripts/props.gd")
const Kit := preload("res://scripts/fx/fx_kit.gd")
const K := .64
const R := 4.55*K
const FLOOR := .42*K
const TANK := 7.0                     # blocks of ice it holds
const FULL := 3.5                     # blocks that fill a rocket to the brim
const BITE := 11.0                    # s to melt one block
const PUMP := 42.0                    # s from empty to full
const DRIP := 260.0                   # s in which a drill sends one block's worth by itself
const GRAB := 1.75                    # m round the melter from which it takes ice
const MOUTH := Vector3(.589,1.27,-.013)        # middle of the funnel, in its own axes
const REEL := Vector3(-.10,.42,.72)
const PLUG := Vector3(.52,.34,.74)
const BAYS := [Vector3(-.96,.22,.10),Vector3(.96,.22,.10)]
## Places in the dome where E changes something: angle, metres from the middle, height of the hand.
const SPOTS := [[41.0,2.35,1.05,"poster"],[83.0,2.35,1.05,"poster"],[348.0,2.30,.75,"plant"],[172.0,1.95,.90,"light"]]
const COUNT := [6,6,4,4]
const LIGHTS := [Color("#ffd2a0"),Color("#cfe6ff"),Color("#ffb3d2"),Color("#b4ffd0")]
const LIGHT_NAMES := ["warm","cold","pink","green"]

var flight
var tank := 0.0                       # blocks, melted
var queue := 0.0                      # blocks in the funnel
var saved := -1.0
var hose := false
var line := {}                        # the hose on the ground
var pumped := 0.0                     # blocks through the hose since it was connected
var flow := 0.0                       # 0..1 for the look
var full := false
var spit_in := 0.0
var count_in := 0.0
var parked := false                   # host: the Puffins of the save stand in the shed
var steam: GPUParticles3D
var sound: AudioStreamPlayer3D
var decor := {}                       # {posters, plant, shelf, state}
var clock := 0.0
var built := ""
var droop := 0.0


func _ready() -> void:
	name = "BaseYard"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	process_physics_priority = 54


func _tell(args: Array) -> void:
	flight.jobs.news("ice",["yard"]+args)


func part(id: String) -> Dictionary:
	return flight.home.more.get(id,{})


func works() -> bool:
	return Contracts.base().melt==2 and flight.home.live() and not part("melt").is_empty()


func done() -> bool:
	var b := Contracts.base()
	return b.melt==2 and b.shed==2 and b.lights==2 and b.filled==1


func socket(at: Vector3) -> Vector3:
	var m := part("melt")
	return m.node.to_global(at) if m else flight.home.here("melt",.5)


## Blocks of ice in the tank of the rocket still missing.
func room() -> float:
	var b: RocketBody = flight.rocket
	var most := b.liquid_capacity()
	return (most-b.liquid_fuel())/most*FULL if most>0.0 else 0.0


func task() -> String:
	var b := Contracts.base()
	if b.melt==1: return "Run a cable from the mast to the melter"
	if tank+queue<.4 and room()>.05 and b.filled==0: return "Put a block of ice beside the funnel"
	if not hose: return "Take the hose to the rocket"
	return "The rocket drinks: %d%%" % roundi(flight.rocket.liquid_fuel()/maxf(1.0,flight.rocket.liquid_capacity())*100.0)


func target() -> Dictionary:
	var mine: CargoCrate = flight.cargo.carried_by(Session.me())
	var melt := {"title": "Melter","dir": KryosBase.direction(flight.home.spot("melt"))}
	if Contracts.base().melt==1 or mine and mine.kind=="core": return melt
	if tank+queue<.4 and room()>.05:
		var best := {}
		var near := INF
		var eye: Vector3 = flight.boarding.player.global_position if is_instance_valid(flight.boarding.player) else flight.rocket.global_position
		for c in flight.cargo.crates.values():
			if not is_instance_valid(c) or c.kind!="core" or c.carrier!=0 or not c.is_inside_tree(): continue
			var gap: float = c.global_position.distance_to(eye)
			if gap<near:
				near = gap
				best = {"title": "Ice","dir": flight.world.up(c.global_position)}
		return best
	return {} if flight.ice.plugs.get(Session.me(),-9)==flight.ice.HOSE or hose else melt


# ---------------------------------------------------------------- host


func run(peer: int, args: Array) -> String:
	var i := int(args[1])
	if i<0 or i>=SPOTS.size() or Contracts.base().dome!=2 or flight.home.dome.is_empty(): return ""
	var body: Node3D = flight.cargo.body_of(peer)
	if not body or not flight.home.inside(flight.cargo.torso(body)): return ""
	var b := Contracts.base().duplicate(true)
	b.decor[i] = (int(b.decor[i])+1)%int(COUNT[i])
	Contracts.set_base(b)
	return ""


func connect_hose(peer: int) -> void:
	_tell(["hose",peer,flight.ice._trail(peer)])


func host(dt: float) -> void:
	var b := Contracts.base()
	if saved<0.0:
		tank = b.tank
		saved = b.tank
	if b.melt>0 and part("melt"): _melt(dt)
	if b.shed==2 and part("shed"): _shed(dt)
	if absf(tank-saved)>.5: save()


func save() -> void:
	if saved<0.0 or Session.is_client() or absf(tank-saved)<.01: return
	saved = snappedf(tank,.01)
	var b := Contracts.base().duplicate(true)
	b.tank = saved
	Contracts.set_base(b)


func _melt(dt: float) -> void:
	var m: Node3D = part("melt").node
	var up: Vector3 = flight.world.up(m.global_position)
	var mouth: Vector3 = m.to_global(MOUTH)
	spit_in -= dt
	for crate in flight.cargo.loose():
		if crate.carrier!=0 or crate.arrive>0.0: continue
		var d: Vector3 = crate.global_position-mouth
		var inside: bool = d.slide(up).length()<.55 and absf(d.dot(up))<.6
		if crate.kind=="core":
			if (inside or crate.global_position.distance_to(m.to_global(Vector3(.2,.35,0)))<GRAB) and queue<3.0 and tank+queue<TANK-.5:
				flight.cargo.remove(crate)
				queue += 1.0
				_tell(["gulp"])
				return
		elif inside and spit_in<=0.0:
			spit_in = .8
			var a := randf()*TAU
			crate.sleeping = false
			crate.linear_velocity = up*4.4+(m.global_basis.x*cos(a)+m.global_basis.z*sin(a)).normalized()*3.4
			crate.angular_velocity = Vector3(randf_range(-5,5),randf_range(-5,5),randf_range(-5,5))
			_tell(["spit",Goods.title(crate.kind)])
			return
	if works():
		var bite := minf(queue,dt/BITE)
		queue -= bite
		tank = minf(TANK,tank+bite)
		for i in 3:
			if tank<TANK and flight.ice.drills[i] and Contracts.base().hurt[i]==0 and not flight.ice.jam[i] and flight.ice._live(flight.ice.power[i]): tank = minf(TANK,tank+dt/DRIP)
	if not hose: return
	if not flight.ice._ship_ready() or not works():
		_tell(["let"])
		return
	var most: float = flight.rocket.liquid_capacity()
	var want := minf(tank,dt/PUMP*FULL)
	var got: float = flight.rocket.refuel(want/FULL*most)/maxf(1.0,most)*FULL
	tank -= got
	pumped += got
	var brim := room()<.01
	if (brim or pumped>=1.0) and Contracts.base().filled==0:
		var b := Contracts.base().duplicate(true)
		b.filled = 1
		Contracts.set_base(b)
	if brim and not full: _tell(["full"])


## What stands in the shed stays there; what is driven out is on its way again.
func _shed(dt: float) -> void:
	var s: Node3D = part("shed").node
	var here := []
	for v: Puffin in flight.puffins.list.values():
		if v.rental or not v.empty() or v.tow!=0: continue
		var q := s.to_local(v.global_position)
		if absf(q.x)<2.0 and absf(q.z)<1.75 and absf(q.y)<1.4: here.append(v)
	for v in here:
		if v.mine: v.charge = move_toward(v.charge,1.0,dt*.06)
	var b := Contracts.base()
	if not parked:
		parked = true
		for i in range(here.size(),int(b.sleds)):
			var t := Transform3D(s.global_basis.orthonormalized()*Basis(Vector3.UP,PI),s.to_global(BAYS[i%2]))
			flight.puffins.spawn(t)
		if int(b.sleds)>here.size(): flight.puffins._share()
		count_in = 2.0
		return
	count_in -= dt
	if count_in>0.0: return
	count_in = 1.0
	var n := mini(here.size(),2)
	if n==int(b.sleds): return
	var next := b.duplicate(true)
	# A borrowed one that is left here belongs to the house from now on.
	if n>int(b.sleds) and Career.on() and Career.puffins()-(int(b.sleds)-int(b.gift))<=0: next.gift = int(b.gift)+1
	next.sleds = n
	next.gift = mini(int(next.gift),n)
	Contracts.set_base(next)
	if n>int(b.sleds): _tell(["parked"])


## For whoever joins later, with the state of ice_works.gd.
func pack() -> Array:
	return [snappedf(tank,.02),snappedf(queue,.05),hose,full]


func unpack(s: Array) -> void:
	tank = s[0]
	queue = s[1]
	full = s[3]
	if s[2] and not hose: _join([])
	elif not s[2] and hose: _part()


# ---------------------------------------------------------------- every machine


func receive(args: Array) -> void:
	match String(args[0]):
		"gulp":
			flight.ice._ring(socket(MOUTH),.35)
			if not works(): flight.social.note("It swallowed the ice   •   now it wants power")
		"spit":
			flight.ice._ring(socket(MOUTH),.25)
			flight.social.note("%s: not ice   •   it has standards" % args[1])
		"hose":
			flight.ice._let_go(int(args[1]))
			_join(args[2])
			flight.ice._ring(flight.rocket.global_position,.9)
			flight.social.note("The rocket drinks" if tank>.05 else "Connected   •   now it wants ice")
		"let":
			_part()
			if flight.launched: flight.social.note("The hose let go")
		"full":
			full = true
			flight.social.note("Full to the brim")
		"parked": flight.social.note("Parked   •   it will be here next time")


func _join(path: Array) -> void:
	_part()
	hose = true
	pumped = 0.0
	full = false
	line = flight.ice._wire(flight.ice.HOSE,path,flight.ice._tap(socket(REEL)),flight.ice.SHIP_PORT)


func _part() -> void:
	hose = false
	full = false
	if line: line.node.queue_free()
	line = {}


func clear() -> void:
	save()
	_part()
	tank = 0.0
	queue = 0.0
	saved = -1.0
	parked = false
	steam = null
	sound = null
	decor = {}


func _physics_process(dt: float) -> void:
	clock += dt
	if flight.home.built!=built:
		clear()
		built = flight.home.built
	if built=="": return
	if not Session.is_client(): host(dt)
	if line: line.node.global_position = flight.world.local(line.anchor)
	# Nobody is ice either.
	var p: CharacterBody3D = flight.puffins.player()
	if p and part("melt") and flight.puffins.riding<0 and p.tumble<=0.0:
		var up: Vector3 = flight.world.up(p.global_position)
		var d: Vector3 = p.global_position-socket(MOUTH)
		if d.slide(up).length()<.42 and d.dot(up)<.45 and d.dot(up)>-.7:
			p.toss = 6.5
			p.tumble = 1.5
			p.shove += p.level_basis().transposed()*Vector3(part("melt").node.global_basis.z)*7.0
			flight.social.note("%s: not ice   •   it has standards" % Session.nick)


func _process(dt: float) -> void:
	if built=="": return
	var m := part("melt")
	if m: _show_melter(m,dt)
	var l := part("lights")
	if l: _show_lights(l,dt)
	if flight.home.dome and flight.home.dome.age>flight.home.SWELL.dome: _show_decor()


func _show_melter(m: Dictionary, dt: float) -> void:
	var on := works()
	var busy := on and queue>.01
	if not m.has("level"):
		for n in ["Level","Fire","Reel","Roll0","Roll1"]: m[n.to_lower()] = m.node.find_child(n,true,false)
		steam = Look._steam()
		steam.position = Vector3(.985,2.0,-.565)
		steam.amount = 14
		steam.scale = Vector3.ONE*2.6
		steam.visibility_range_end = 160
		m.node.add_child(steam)
		sound = AudioStreamPlayer3D.new()
		sound.stream = flight.ice.grind()
		sound.unit_size = 4.0
		sound.max_distance = 80.0
		sound.pitch_scale = .62
		m.node.add_child(sound)
	m.level.scale = Vector3(1,maxf(.01,tank/TANK),1)
	m.fire.visible = on and (not busy or fmod(clock,.23)<.19)
	steam.emitting = on and (busy or tank<TANK)
	flow = lerpf(flow,1.0 if hose and tank>.02 and not full else 0.0,1.0-exp(-3.0*dt))
	if m.has("reel"): m.reel.rotation.x += flow*dt*.8
	if busy:
		m.roll0.rotation.x += dt*6.0
		m.roll1.rotation.x -= dt*6.0
		m.node.position += m.node.global_basis.x*sin(clock*63.0)*.006
	var loud: float = (.5 if busy else .16*flow)*Navigation.sound.effects*.01 if Navigation.sound and not Navigation.sound.muted_driver else 0.0
	sound.volume_linear = loud
	if loud>.01 and not sound.playing: sound.play()
	elif loud<=.01 and sound.playing: sound.stop()


func _show_lights(l: Dictionary, dt: float) -> void:
	if not l.has("sock"):
		l.lamps = [0,1,2].map(func(i): return l.node.find_child("Lamps%d" % i,true,false))
		l.sock = l.node.find_child("Sock",true,false)
	# They run while somebody is on the way down, and breathe when the rocket stands.
	var landing: bool = flight.airborne and flight.world.icy
	var step := int(clock*(6.0 if landing else 1.5))%3
	for i in 3: l.lamps[i].visible = i==step or not landing and i!=(step+1)%3
	var up: Vector3 = flight.world.up(l.node.global_position)
	var way: Vector3 = flight.storm.way(up)
	droop = lerpf(droop,clampf(flight.storm.wind*1.3+.18+.06*sin(clock*1.3),0.0,1.0),1.0-exp(-2.0*dt))
	way = way.rotated(up,.25*sin(clock*(1.1+3.0*droop))*(1.2-droop))
	var along := (way*droop-up*(1.0-droop)+up*.05*sin(clock*9.0)*droop).normalized()
	var side := along.cross(up).normalized()
	l.sock.global_basis = Basis(along,side.cross(along),side)


# ---------------------------------------------------------------- the dome


## Inner side of the wall at `deg`, `high` metres above the deck: a frame whose Z looks into the room.
static func wall(deg: float, high: float) -> Transform3D:
	var t := asin(pow(clampf(high/(3.75*K),0.0,1.0),1.0/.94))/(PI*.5)
	var hull := func(s: float) -> Vector2: return Vector2((R-.19)*pow(maxf(0.0,cos(s*PI*.5)),.82),3.75*K*pow(sin(s*PI*.5),.94))
	var a := deg_to_rad(deg)
	var out := Vector3(cos(a),0,-sin(a))
	var p: Vector2 = hull.call(t)
	var rise: Vector2 = (hull.call(minf(1.0,t+.01))-hull.call(maxf(0.0,t-.01))).normalized()
	var y := (out*rise.x+Vector3.UP*rise.y).normalized()
	var x := Vector3.UP.cross(-out).normalized()
	return Transform3D(Basis(x,y,x.cross(y)),out*p.x+Vector3.UP*(FLOOR+p.y))


static func hand(i: int) -> Vector3:
	var s: Array = SPOTS[i]
	var a := deg_to_rad(s[0])
	return Vector3(cos(a),0,-sin(a))*s[1]+Vector3.UP*(FLOOR+s[2]-.35)


func offer(chest: Vector3) -> Array:
	if flight.home.dome.is_empty() or Contracts.base().dome!=2 or not flight.home.inside(chest): return []
	var near := .92
	var out := []
	for i in SPOTS.size():
		var gap: float = chest.distance_to(flight.home.dome.node.to_global(hand(i)))
		if gap<near:
			near = gap
			var b := Contracts.base()
			out = [["decor",i],{"poster": "E   Another picture","plant": "E   Another plant","light": "E   Light: %s" % LIGHT_NAMES[int(b.decor[3])]}[SPOTS[i][3]]]
	return out


func _show_decor() -> void:
	var root: Node3D = flight.home.dome.node
	var b := Contracts.base()
	var mine := [b.decor.duplicate(),b.storms>0,Contracts.mapped(),b.sleds>0,b.melt==2]
	if decor.get("state")==mine: return
	if decor.is_empty():
		decor = {"set": Node3D.new()}
		root.add_child(decor.set)
	for node in decor.set.get_children(): node.queue_free()
	decor.state = mine
	for i in 2:
		var frame := _piece("Frame")
		decor.set.add_child(frame)
		frame.transform = wall(SPOTS[i][0],.86)
		frame.transform.origin += frame.transform.basis.z*.03
		var picture := MeshInstance3D.new()
		picture.mesh = QuadMesh.new()
		picture.mesh.size = Vector2(.336,.462)
		picture.material_override = _picture(int(b.decor[i]))
		picture.position = Vector3(0,0,.004)
		frame.add_child(picture)
	if int(b.decor[2])>0:
		var plant := _piece("Plant%d" % (int(b.decor[2])-1))
		decor.set.add_child(plant)
		var a := deg_to_rad(348.0)
		plant.position = Vector3(cos(a),0,-sin(a))*(3.72*K)+Vector3.UP*FLOOR
	# The shelf fills by itself with what the crew has lived through.
	var shelf := _piece("Shelf")
	decor.set.add_child(shelf)
	var t := wall(239.0,1.16)
	var flat := t.basis.z.slide(Vector3.UP).normalized()
	shelf.transform = Transform3D(Basis(Vector3.UP.cross(flat),Vector3.UP,flat),Vector3(t.origin.x,FLOOR+.62,t.origin.z)+flat*.02)
	var things := [["core",.30]]
	if mine[1]: things.append(["drillhead",.17])
	if mine[2]: things.append(["probe",.42])
	if mine[3]: things.append(["puffin",.085])
	if mine[4]: things.append(["soup",.36])
	for i in things.size():
		var node: Node3D
		match things[i][0]:
			"probe": node = load("res://assets/models/kryos_probe.glb").instantiate()
			"puffin": node = load("res://assets/models/puffin.glb").instantiate()
			_: node = Look.build(things[i][0])
		shelf.add_child(node)
		node.scale = Vector3.ONE*things[i][1]
		var box := AABB()
		for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
			var q: Transform3D = shelf.global_transform.affine_inverse()*mesh.global_transform
			box = q*mesh.get_aabb() if box.size==Vector3.ZERO else box.merge(q*mesh.get_aabb())
		node.position += Vector3(-.32+.16*i-box.get_center().x,.018-box.position.y,.075-box.get_center().z)
	var tint: Color = LIGHTS[int(b.decor[3])]
	for light in flight.home.dome.lights: light.light_color = tint
	var glow: MeshInstance3D = flight.home.dome.glow
	for i in glow.mesh.get_surface_count():
		var paint: StandardMaterial3D = Props.lit(Props.paint(tint.lerp(Color.WHITE,.5),.4),tint,2.2)
		paint.cull_mode = BaseMaterial3D.CULL_DISABLED
		glow.set_surface_override_material(i,paint)


static var _box: PackedScene
static func _piece(id: String) -> Node3D:
	if not _box: _box = load("res://assets/models/base_decor.glb")
	var all: Node3D = _box.instantiate()
	var one := all.find_child(id,true,false) as Node3D
	one.owner = null
	for child in one.find_children("*","",true,false): child.owner = null
	one.get_parent().remove_child(one)
	all.free()
	for mesh: MeshInstance3D in [one] if one is MeshInstance3D else one.find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			if String(mesh.mesh.surface_get_material(i).resource_name)=="LED ice":
				mesh.set_surface_override_material(i,Props.lit(Props.paint(Color("#a98cff"),.15),Color("#6a4be0"),.7))
	return one


static var _pictures := {}
static func _picture(i: int) -> StandardMaterial3D:
	if not _pictures.has(i):
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://assets/textures/parts/base_posters.webp")
		m.uv1_scale = Vector3(1.0/6.0,1,1)
		m.uv1_offset = Vector3(i/6.0,0,0)
		m.roughness = .7
		_pictures[i] = m
	return _pictures[i]
