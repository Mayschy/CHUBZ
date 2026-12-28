extends Node3D
## Looking for ice on Kryos (v0.0.45): what is found, drilled and connected at the chosen place
## (kryos_base.gd). The scanner in somebody's hands beeps faster the nearer the next vein is; two
## seconds on the spot plant a flag. A drill put down beside a flag unfolds. Its cable comes from the
## rocket or from a drill that has power already and lies where it was carried. Then it brings up
## blocks of ice, and now and then it stops until somebody kicks it.
##
## The host decides. What stays is in Contracts.base(); the rest goes out with job_event "ice".

const Field := preload("res://scripts/flight/kryos_field.gd")
const World := preload("res://scripts/flight/world.gd")
const Look := preload("res://scripts/cargo/goods_look.gd")
const Kit := preload("res://scripts/fx/fx_kit.gd")
const NEAR := 2500.0                  # m from the landing place at which it is built
const HEAR := 210.0                   # m at which the scanner notices a vein
const SPOT := 4.0                     # m: standing on it
const HOLD := 1.8                     # s until the flag is planted
const SET := 5.0                      # m from the flag to a drill that is put down
const HAND := 2.5                     # m from the chest to what E does
const SHIP := 6.0                     # m from the rocket's axis to its cable
const LONG := 320.0                   # m of cable
const BLOCK := 50.0                   # s for one block of ice
const WAITING := 2                    # blocks beside a drill at which it waits
const JAM := Vector2(26,48)           # s of work between two stops
const NONE := -2
const ROCKET := -1
const MAST := 3                       # kryos_home.gd; 4 is the dome, which only takes
const DOME := 4
const MELT := 5                       # the melter takes a cable (base_yard.gd)
const HOSE := 6                       # .. and gives a hose
const SHIP_PORT := 7                  # .. which the rocket takes
const OPEN := 1.6                     # s to unfold

var flight
var frame := Basis()
var built := ""                       # site and seed of what stands here
var marks: Array = [null,null,null]
var drills: Array = [null,null,null]  # {node, head, turn, lamp, body, sound, dust, age}
var cables: Array = [null,null,null]  # the laid ones: {node, anchor, path}
var power: Array = [NONE,NONE,NONE]   # what feeds it: a drill, the rocket, nothing
var prog: Array = [0.0,0.0,0.0]
var jam: Array = [false,false,false]
var jam_in: Array = [30.0,30.0,30.0]
var kicked: Array = [9.0,9.0,9.0]     # s since the last kick, for the shake
var plugs := {}                       # peer -> source of the cable in his hands
var trails := {}                      # peer -> {path: [planet dir * r], node, model}
var lock := 0.0                       # share of HOLD
var sent := 0.0
var last_sent := []
var clock := 0.0
var beep_in := 0.0
var player_beep: AudioStreamPlayer3D
var strength := 0.0
var trend := 0.0
var slow_strength := 0.0
var what: Array = []                  # local: [action, number]
var layer := CanvasLayer.new()
var words := Label.new()
var gauge := Control.new()
var rng := RandomNumberGenerator.new()
static var _sounds := {}


func _ready() -> void:
	name = "IceWorks"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	process_physics_priority = 51         # after the yard has set everybody's hands
	rng.randomize()
	layer.layer = 21
	layer.set_meta("keep_outside",true)
	add_child(layer)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.add_theme_font_size_override("font_size",26)
	words.add_theme_color_override("font_color",Color("#dffcf6"))
	words.add_theme_color_override("font_outline_color",Color.BLACK)
	words.add_theme_constant_override("outline_size",6)
	words.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	words.grow_horizontal = Control.GROW_DIRECTION_BOTH
	words.offset_top = 166
	words.offset_bottom = 250
	words.offset_left = -700
	words.offset_right = 700
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(words)
	gauge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauge.draw.connect(_draw)
	layer.add_child(gauge)
	layer.hide()
	player_beep = AudioStreamPlayer3D.new()
	player_beep.stream = beep()
	player_beep.unit_size = 5.0
	player_beep.max_distance = 60.0
	add_child(player_beep)


func authority() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- queries


func done() -> bool:
	if not flight.launched or not flight.world.icy or flight.rocket.broken: return false
	if KryosBase.stormy():
		return built!="" and Contracts.base().storm==1 and not flight.storm.on() and KryosBase.whole() and [0,1,2].all(func(i): return drills[i]!=null and not jam[i] and _live(power[i]))
	if KryosBase.plan(): return built!="" and flight.home.done()
	return blocks()>=wanted()


func blocks() -> int:
	return int(flight.jobs.aboard().get("core",0))


## Three, or as many as the bays of this rocket hold.
func wanted() -> int:
	var room := 0
	for row in flight.rocket.stack.entries:
		if row.id in Cargo.CRATES: room += Cargo.slots(row)
	return clampi(room,1,KryosBase.BLOCKS)


func here(i: int, up := 0.0) -> Vector3:
	return flight.world.local(KryosBase.point(KryosBase.spots()[i],up))


func _socket(i: int) -> Vector3:
	if i>=MAST: return flight.home.socket(i,1)
	var d = drills[i]
	return d.node.to_global(Vector3(.232,.52,-.29)) if d else here(i,.5)


## Where the rocket gives its cable, towards `to`.
func _tap(to: Vector3) -> Vector3:
	var b: RocketBody = flight.rocket
	var up: Vector3 = flight.world.up(b.global_position)
	var side := (to-b.global_position).slide(up).normalized()
	return b.global_position-up*(flight.ground.agl(b.global_position)-1.9)+side*1.45


func _ship_ready() -> bool:
	var b: RocketBody = flight.rocket
	return flight.world.icy and not b.broken and b.on_ground and b.delivered_thrust<=0.0


## Metres on the ground from `p` to the axis of the rocket.
func _to_ship(p: Vector3) -> float:
	var d: Vector3 = p-flight.rocket.global_position
	return d.slide(flight.world.up(p)).length()


func _live(source: int, depth := 0) -> bool:
	if source==ROCKET: return _ship_ready()
	if source==MAST: return flight.home.live()
	if source==HOSE: return flight.yard.works()
	if source>MAST: return false
	return source>=0 and depth<3 and power[source]!=NONE and _live(power[source],depth+1)


func running_drill(i: int) -> bool:
	return drills[i]!=null and Contracts.base().hurt[i]==0 and not jam[i] and _live(power[i]) and _waiting(i)<WAITING


func _waiting(i: int) -> int:
	var n := 0
	var at := here(i)
	for id in flight.cargo.crates:
		var c: CargoCrate = flight.cargo.crates[id]
		if is_instance_valid(c) and c.kind=="core" and c.carrier==0 and c.is_inside_tree() and c.global_position.distance_to(at)<9.0: n += 1
	return n


## What to do now, one short line.
func task() -> String:
	var b := Contracts.base()
	if not flight.world.icy or not flight.launched: return "Fly to %s" % KryosBase.site().title
	if flight.storm.on(): return "Hold on" if flight.storm.blowing() else "Find something to hold on to"
	for i in 3:
		if b.hurt[i]&KryosBase.LYING: return "Lift the drill that fell over"
		if b.hurt[i]&KryosBase.LOOSE: return "Tighten the drill with the wrench"
	if KryosBase.lost()!=Vector2.INF: return "Bring the drill head back to its drill" if flight.storm.carried() else "Fetch the drill head, take the Puffin"
	if KryosBase.stormy():
		for i in 3:
			if jam[i]: return "A drill has stopped. Kick it"
		return "Connect the drills again" if b.storm==1 else "Run cables from the rocket to the drills"
	if KryosBase.plan(): return flight.home.task()
	if blocks()>0 and blocks()<wanted(): return "Ice aboard: %d of %d" % [blocks(),wanted()]
	var found: int = b.found.count(1)
	var up: int = b.drills.count(1)
	for i in 3:
		if b.drills[i]==1 and jam[i]: return "A drill has stopped. Kick it"
	if up<found: return "Put a drill beside the flag"
	for i in 3:
		if b.drills[i]==1 and not _live(power[i]): return "Run a cable from the rocket to the drill"
	if found<KryosBase.HOLES: return "Find ice with the scanner: %d of 3" % found
	return "Load the ice: %d of %d" % [blocks(),wanted()]


## For the arrow on Kryos: {title, dir, metres} seen from the planet point `p`.
func target(p: Vector3) -> Dictionary:
	var b := Contracts.base()
	var out := {"title": KryosBase.site().title,"dir": KryosBase.landing()}
	if flight.boarding.outside:
		var to := NONE
		var near := INF
		for i in 3:
			if b.found[i]==0: continue
			var open: bool = b.drills[i]==0 or b.hurt[i]&3 or jam[i] or not _live(power[i]) or _waiting(i)>0
			var gap := p.normalized().angle_to(KryosBase.direction(KryosBase.spots()[i]))
			if open and gap<near:
				near = gap
				to = i
		var scanning: bool = _scanner_of(Session.me())!=null
		var errand: Vector3 = flight.storm.errand()
		if errand!=Vector3.ZERO and not scanning and not b.hurt.any(func(h): return h&3):
			out.title = "Its drill" if flight.storm.carried() else "Drill head"
			out.dir = errand
		elif KryosBase.plan() and not flight.home.target().is_empty(): out.merge(flight.home.target(),true)
		elif to>=0 and not scanning and KryosBase.plan().is_empty():
			out.title = "Drill" if b.drills[to]==1 else "Ice"
			out.dir = KryosBase.direction(KryosBase.spots()[to])
		elif flight.world.icy and flight.rocket.on_ground:
			var q: PackedFloat64Array = flight.world.planet(flight.rocket.global_position)
			out.title = "Rocket"
			out.dir = Vector3(q[0],q[1],q[2]).normalized()
	out.metres = p.normalized().angle_to(out.dir)*75000.0
	return out


func _scanner_of(peer: int) -> CargoCrate:
	var c: CargoCrate = flight.cargo.carried_by(peer)
	return c if c and c.kind=="scanner" else null


## 0..1 at the scene point `p`, looking along `way`; -1 when every vein is known.
func signal_at(p: Vector3, way: Vector3) -> float:
	var b := Contracts.base()
	var best := -1.0
	for i in 3:
		if b.found[i]==1: continue
		var to: Vector3 = here(i)-p
		var up: Vector3 = flight.world.up(p)
		var flat := to.slide(up)
		var s := pow(clampf(1.0-(flat.length()-SPOT*.6)/HEAR,0.0,1.0),1.35)
		if flat.length()>SPOT: s *= .86+.14*flat.normalized().dot(way.slide(up).normalized())
		best = maxf(best,s)
	return best


# ---------------------------------------------------------------- host


func run(peer: int, args: Array) -> String:
	if args.is_empty() or built=="": return ""
	var body: Node3D = flight.cargo.body_of(peer)
	if not body: return ""
	var slack := 1.0 if peer==Session.me() else 2.5
	var chest: Vector3 = flight.cargo.torso(body)
	match String(args[0]):
		"grab","friend","loose","hands": return flight.storm.run(peer,args)
		"lever","bolt": return flight.home.run(peer,args)
		"decor": return flight.yard.run(peer,args)
		"cable":
			var source := int(args[1])
			if plugs.has(peer) or flight.cargo.carried_by(peer) or source<ROCKET or source>MAST and source!=HOSE or source==HOSE and flight.yard.hose: return ""
			if not _live(source): return "No power there"
			if source==ROCKET and _to_ship(chest)>SHIP+slack or source>=0 and chest.distance_to(_socket(source))>HAND+slack: return "Too far away"
			plugs[peer] = source
			_tell(["take",peer,source])
		"drop":
			if plugs.has(peer): _tell(["let",peer])
		"plug":
			var i := int(args[1])
			if i==SHIP_PORT:
				if plugs.get(peer,NONE)!=HOSE or not _ship_ready(): return ""
				if _to_ship(chest)>SHIP+slack: return "Too far away"
				flight.yard.connect_hose(peer)
				return ""
			if i==MELT and plugs.get(peer,NONE)==MAST and Contracts.base().melt==1:
				if chest.distance_to(_socket(MELT))>HAND+slack: return "Too far away"
				var fed := Contracts.base().duplicate(true)
				fed.melt = 2
				Contracts.set_base(fed)
				_tell(["plug",peer,MELT,MAST,_trail(peer)])
				return ""
			if plugs.get(peer,NONE)==HOSE: return ""
			if i==DOME and plugs.get(peer,NONE)==MAST and Contracts.base().dome==1 and flight.home.dome:
				if chest.distance_to(_socket(DOME))>HAND+slack: return "Too far away"
				var lit := Contracts.base().duplicate(true)
				lit.dome = 2
				Contracts.set_base(lit)
				_tell(["plug",peer,DOME,MAST,_trail(peer)])
				_tell(["home","light"])
				return ""
			if not plugs.has(peer) or i<0 or i>2 or not drills[i]: return ""
			if chest.distance_to(_socket(i))>HAND+slack: return "Too far away"
			var source: int = plugs[peer]
			if source==i or power[i]!=NONE or not _live(source): return ""
			if Contracts.base().hurt[i]&KryosBase.LYING: return "Lift it first"
			jam_in[i] = rng.randf_range(JAM.x,JAM.y)
			_keep_wire(i,source)
			_tell(["plug",peer,i,source,_trail(peer)])
		"kick":
			var i := int(args[1])
			if i<0 or i>2 or not drills[i] or not jam[i]: return ""
			if chest.distance_to(_socket(i))>HAND+1.0+slack: return "Too far away"
			jam_in[i] = rng.randf_range(JAM.x,JAM.y)
			_tell(["kick",i])
	return ""


func _tell(args: Array) -> void:
	if args[0]=="off": _keep_wire(int(args[1]),NONE)
	flight.jobs.news("ice",args)


## Cables that end at the mast stay where they are when the crew flies home.
func _keep_wire(i: int, source: int) -> void:
	var root := source
	while root>=0 and root<MAST: root = power[root]
	var kept := source if root==MAST else NONE
	if not authority() or Contracts.base().wires[i]==kept: return
	var next := Contracts.base().duplicate(true)
	next.wires[i] = kept
	Contracts.set_base(next)


func _host(dt: float) -> void:
	var b := Contracts.base()
	# The scanner.
	var on := false
	for id in flight.cargo.crates:
		var c: CargoCrate = flight.cargo.crates[id]
		if not is_instance_valid(c) or c.kind!="scanner" or c.carrier==0: continue
		for i in 3:
			if b.found[i]==1 or (here(i)-c.global_position).slide(flight.world.up(c.global_position)).length()>SPOT: continue
			on = true
			lock += dt/HOLD
			if lock>=1.0:
				lock = 0.0
				var next := b.duplicate(true)
				next.found[i] = 1
				Contracts.set_base(next)
				_tell(["found",i,c.carrier])
				return
	if not on: lock = maxf(0.0,lock-dt*2.0)
	# A drill at rest beside a flag unfolds.
	for id in flight.cargo.crates.keys():
		var c: CargoCrate = flight.cargo.crates[id]
		if not is_instance_valid(c) or c.kind!="drill" or c.carrier!=0 or c.arrive>0.0 or c.linear_velocity.length()>.4: continue
		for i in 3:
			if b.found[i]==0 or b.drills[i]==1 or c.global_position.distance_to(here(i))>SET: continue
			flight.cargo.remove(c)
			var next := b.duplicate(true)
			next.drills[i] = 1
			Contracts.set_base(next)
			_tell(["set",i])
			return
	flight.storm.host(dt)
	# Cables hold as long as both ends do.
	for i in 3:
		if power[i]!=NONE and not _live(power[i]): _tell(["off",i])
	for peer in plugs.keys():
		var body: Node3D = flight.cargo.body_of(peer)
		if not body or not _live(plugs[peer]) or flight.cargo.carried_by(peer): _tell(["let",peer])
		elif body.global_position.distance_to(_from(plugs[peer],body.global_position))>LONG:
			_tell(["let",peer])
			flight.cargo.whisper(peer,"That was all the cable there is")
	# Work.
	for i in 3:
		if not running_drill(i): continue
		prog[i] += dt/BLOCK
		jam_in[i] -= dt
		if jam_in[i]<=0.0:
			_tell(["jam",i])
		elif prog[i]>=1.0:
			prog[i] = 0.0
			_pop(i)
	sent += dt/maxf(1.0,Engine.time_scale)
	if Session.is_host() and sent>.4:
		sent = 0.0
		var data := ["s",power.duplicate(),prog.map(func(v): return snappedf(v,.01)),jam.duplicate(),snappedf(lock,.05),plugs.duplicate(),flight.storm.pack(),snappedf(flight.home.turned,.02),flight.yard.pack()]
		if data!=last_sent:
			last_sent = data
			_tell(data)


## A block comes down the chute and hops off it.
func _pop(i: int) -> void:
	var d: Dictionary = drills[i]
	var up: Vector3 = flight.world.up(d.node.global_position)
	var way: Vector3 = d.node.global_basis.z.normalized()
	var crate: CargoCrate = flight.cargo.spawn("core",Transform3D(d.node.global_basis.orthonormalized(),d.node.to_global(Vector3(0,.72,.62))))
	crate.linear_velocity = way*rng.randf_range(1.2,1.9)+up*1.7+way.cross(up)*rng.randf_range(-.5,.5)
	crate.angular_velocity = Vector3(rng.randf_range(-1,1),rng.randf_range(-1,1),rng.randf_range(-1,1))
	var next := Contracts.base().duplicate(true)
	next.out = int(next.out)+1
	Contracts.set_base(next)
	_tell(["block",i])


# ---------------------------------------------------------------- every machine


func receive(args: Array) -> void:
	match String(args[0]):
		"s":
			if authority(): return
			power = args[1]
			prog = args[2]
			jam = args[3]
			lock = args[4]
			for peer in args[5]:
				if not plugs.has(peer): plugs[peer] = args[5][peer]
			flight.storm.unpack(args[6])
			flight.home.turned = args[7]
			flight.yard.unpack(args[8])
		"storm": flight.storm.receive(args.slice(1))
		"home": flight.home.receive(args.slice(1))
		"yard": flight.yard.receive(args.slice(1))
		"take":
			plugs[int(args[1])] = int(args[2])
			trails.erase(int(args[1]))
		"let": _let_go(int(args[1]))
		"plug":
			var i := int(args[2])
			_let_go(int(args[1]))
			if i==DOME:
				flight.home.lay(args[4])
				return
			if i==MELT:
				flight.home.feed(args[4])
				_ring(_socket(MELT),1.2)
				flight.social.note("The melter has power   •   it eats ice")
				return
			power[i] = int(args[3])
			_lay(i,args[4])
			_ring(_socket(i),1.5)
			flight.social.note("The drill has power")
		"off":
			var i := int(args[1])
			power[i] = NONE
			if cables[i]:
				cables[i].node.queue_free()
				cables[i] = null
			if flight.launched: flight.social.note("A cable came off   •   it had seen this coming")
		"found":
			_plant(int(args[1]))
			_ring(here(int(args[1]),1.0),1.0)
			var n: int = Contracts.base().found.count(1)
			flight.station.plate("ICE  %d OF 3" % maxi(n,1),["","A drill goes beside the flag.","One more to find.","That is all of it. Now the drills."][clampi(n,1,3)],false)
		"set":
			_ring(here(int(args[1]),1.0),.7)
			if Contracts.base().drills.count(1)<=1: flight.social.note("It stands   •   now it wants a cable from the rocket (E at the rocket)")
		"jam":
			jam[int(args[1])] = true
			flight.social.note("A drill has stopped   •   it wants a kick")
		"kick":
			var i := int(args[1])
			jam[i] = false
			kicked[i] = 0.0
			_ring(_socket(i),.45)
		"block": flight.social.note("A block of ice is up")


func _let_go(peer: int) -> void:
	plugs.erase(peer)
	if trails.has(peer):
		for key in ["node","model"]:
			if is_instance_valid(trails[peer].get(key)): trails[peer][key].queue_free()
		trails.erase(peer)


func _physics_process(dt: float) -> void:
	clock += dt
	_stand_or_fall()
	if built=="":
		if layer.visible: layer.hide()
		return
	_place()
	if authority(): _host(dt)
	for i in 3: kicked[i] += dt
	_carry()
	_look()


## Builds what the save says when the rocket or the Chubz is near, clears it when they leave.
func _stand_or_fall() -> void:
	var id := ""
	if flight.world.icy and (KryosBase.running() or KryosBase.begun()):
		var b = flight.boarding
		var p: Vector3 = b.player.global_position if b.outside and is_instance_valid(b.player) else flight.rocket.global_position
		if flight.world.up(p).distance_to(KryosBase.site().dir)*75000.0<NEAR and flight.world.altitude(p)<6000.0:
			id = "%s %d" % [Contracts.base().site,Contracts.base().seed]
	if id!=built:
		_clear()
		flight.storm.clear()
		built = id
		if id=="": return
		frame = KryosRegions.frame(KryosBase.site().dir)
		if authority(): power = Contracts.base().wires.duplicate()
	if built=="": return
	var now := Contracts.base()
	for i in 3:
		if power[i]==MAST and not flight.home.mast: continue
		if now.found[i]==1 and not marks[i]: _plant(i)
		if now.drills[i]==1 and not drills[i]: _raise(i)
		if power[i]!=NONE and not cables[i] and drills[i]: _lay(i,[])        # a guest who came later


func _clear() -> void:
	for list in [marks,drills,cables]:
		for i in 3:
			if list[i]: (list[i].node as Node).queue_free()
			list[i] = null
	for peer in plugs.keys(): _let_go(peer)
	power = [NONE,NONE,NONE]
	prog = [0.0,0.0,0.0]
	jam = [false,false,false]


func _turned(i: int) -> Basis:
	var at := KryosBase.point(KryosBase.spots()[i])
	return World.tangent(at)*Basis(Vector3.UP,hash([built,i])%628*.01)


func _plant(i: int) -> void:
	if marks[i] or built=="": return
	var node := Look.ice_thing("ice_mark")
	add_child(node)
	node.global_basis = _turned(i)
	marks[i] = {"node": node, "lamp": node.find_child("Lamp",true,false), "age": 0.0}
	_place()


func _raise(i: int) -> void:
	var node := Look.ice_thing("ice_drill")
	add_child(node)
	node.global_basis = _turned(i)
	var body := StaticBody3D.new()
	node.add_child(body)
	for row in [[Vector3(0,.18,0),Vector3(.62,.36,.62)],[Vector3(0,1.4,-.12),Vector3(.42,2.1,.20)],[Vector3(0,.55,-.30),Vector3(.44,.36,.24)]]:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = row[1]
		shape.position = row[0]
		body.add_child(shape)
	var sound := AudioStreamPlayer3D.new()
	sound.stream = grind()
	sound.unit_size = 4.0
	sound.max_distance = 90.0
	sound.volume_linear = 0.0
	node.add_child(sound)
	var p := ParticleProcessMaterial.new()
	p.direction = Vector3.UP
	p.spread = 58.0
	p.initial_velocity_min = .7
	p.initial_velocity_max = 1.7
	p.gravity = Vector3.ZERO
	p.damping_min = .6
	p.damping_max = 1.2
	p.scale_min = .4
	p.scale_max = 1.2
	p.color_ramp = Kit.ramp(PackedColorArray([Color(.9,.96,1,0),Color(.9,.96,1,.42),Color(.9,.96,1,0)]),PackedFloat32Array([0,.2,1]))
	var dust := Kit.emitter(16,1.1,p,Kit.sprite(Kit.smoke(),false,true),Vector2.ONE*.34)
	dust.position.y = .08
	dust.local_coords = true
	dust.emitting = false
	dust.visibility_range_end = 120
	node.add_child(dust)
	drills[i] = {"node": node, "head": node.find_child("Head",true,false), "turn": node.find_child("Turn",true,false), "lamp": node.find_child("Lamp",true,false),
		"sound": sound, "dust": dust, "age": 0.0, "speed": 0.0, "home": (node.find_child("Head",true,false) as Node3D).position}
	if marks[i]: marks[i].node.hide()
	_place()


## A drill the storm threw over lies downwind; four hands bring it back up.
func _lean(i: int, d: Dictionary, dt: float) -> void:
	var down: bool = Contracts.base().hurt[i]&KryosBase.LYING
	var share: float = flight.storm.work[i] if down else 0.0
	var goal := 1.0-.9*share if down else 0.0
	var now: float = d.get("lean",goal if d.age<.1 else 0.0)
	d.lean = move_toward(now,goal,dt*(1.6 if goal>now else 2.4))
	d.node.global_basis = _turned(i)*Basis(Vector3.RIGHT,-1.36*d.lean*d.lean)
	d.lift = .26*d.lean


## The world moves under the rocket: everything here is put where it belongs again.
func _place() -> void:
	for i in 3:
		if marks[i]: marks[i].node.global_position = here(i)
		if drills[i]: drills[i].node.global_position = here(i,-.02+drills[i].get("lift",0.0))
		if cables[i]: cables[i].node.global_position = flight.world.local(cables[i].anchor)
	for peer in trails:
		if is_instance_valid(trails[peer].get("node")): trails[peer].node.global_position = flight.world.local(trails[peer].anchor)


func _process(dt: float) -> void:
	if built=="": return
	_place()
	for i in 3:
		if marks[i]:
			marks[i].age += dt
			marks[i].node.scale = Vector3.ONE*maxf(.01,1.0-pow(1.0-minf(1.0,marks[i].age*2.2),3.0))
			marks[i].lamp.visible = fmod(clock,1.2)<.18
			marks[i].node.visible = drills[i]==null
		var d = drills[i]
		if not d: continue
		d.age += dt
		_lean(i,d,dt)
		var up := minf(1.0,d.age/OPEN)
		var tall := 1.0-exp(-5.5*up)*cos(up*11.0)*(1.0-up)
		d.node.scale = Vector3(lerpf(.55,1.0,minf(1.0,up*2.0)),maxf(.2,tall),lerpf(.55,1.0,minf(1.0,up*2.0)))
		var hurt: int = Contracts.base().hurt[i]
		d.head.visible = not hurt&KryosBase.HEADLESS
		var on := running_drill(i)
		d.speed = lerpf(d.speed,1.0 if on else 0.0,1.0-exp(-3.0*dt))
		d.turn.rotation.y -= d.speed*7.5*dt
		var deep: float = lerpf(d.get("deep",0.0),prog[i],1.0-exp(-2.5*dt))
		d.deep = deep
		var shake: float = d.speed*.004+(.020 if jam[i] and fmod(clock,.9)<.22 else 0.0)
		d.head.position = d.home+Vector3(sin(clock*61.0)*shake,-1.02*deep+sin(clock*47.0)*shake,cos(clock*53.0)*shake)
		if kicked[i]<.7: d.head.position.x += sin(kicked[i]*42.0)*.05*(1.0-kicked[i]/.7)
		d.lamp.visible = fmod(clock,.5)<.25 if jam[i] else on or fmod(clock,2.4)<.12
		d.dust.emitting = on
		var loud: float = d.speed*.5*Navigation.sound.effects*.01 if Navigation.sound and not Navigation.sound.muted_driver else 0.0
		d.sound.volume_linear = loud
		d.sound.pitch_scale = .55+.5*d.speed+.06*sin(clock*2.1+i)
		if loud>.01 and not d.sound.playing: d.sound.play()
		elif loud<=.01 and d.sound.playing: d.sound.stop()
	_scan(dt)


# ---------------------------------------------------------------- the scanner


func _scan(dt: float) -> void:
	var best := -1.0
	for id in flight.cargo.crates:
		var c: CargoCrate = flight.cargo.crates[id]
		if not is_instance_valid(c) or c.kind!="scanner" or not c.is_inside_tree(): continue
		var s := signal_at(c.global_position,-c.global_basis.z) if c.carrier!=0 else -1.0
		var lit := clampi(roundi(s*9.0),0,9)
		for k in 9:
			var bar := c.model.find_child("Bar%d" % k,true,false) as Node3D
			if bar: bar.visible = k<lit
		if s<0.0 or c.carrier==0: continue
		if flight.storm.on(): s = clampf(s+(randf()*1.6-.8)*minf(1.0,.35+flight.storm.thick),0.0,1.0)      # it has seen the sky
		best = maxf(best,s)
		if c.carrier==Session.me() or best==s: player_beep.global_position = c.global_position
	if best<0.0:
		strength = 0.0
		return
	strength = lerpf(strength,best,1.0-exp(-10.0*dt))
	var before := slow_strength
	slow_strength = lerpf(slow_strength,best,1.0-exp(-1.6*dt))
	trend = lerpf(trend,(slow_strength-before)/maxf(dt,.001),1.0-exp(-3.0*dt))
	beep_in -= dt
	if beep_in<=0.0 and best>.02:
		beep_in = lerpf(1.25,.085,pow(best,.8))
		player_beep.pitch_scale = lerpf(.72,1.7,best)
		player_beep.volume_linear = .6*Navigation.sound.effects*.01 if Navigation.sound and not Navigation.sound.muted_driver else 0.0
		player_beep.play()


# ---------------------------------------------------------------- cables


func _from(source: int, to: Vector3, hole := 1) -> Vector3:
	if source==MAST: return flight.home.socket(MAST,hole)
	if source==HOSE: return flight.home.socket(HOSE)
	return _tap(to) if source==ROCKET else _socket(source)


## The end of the cable in the hands, the rest where he walked.
func _carry() -> void:
	for peer in plugs:
		var body: Node3D = flight.cargo.body_of(peer)
		if not body: continue
		var k := 1.0/body.global_basis.get_scale().x
		if not trails.has(peer): trails[peer] = {"path": [], "drawn": -1.0}
		var t: Dictionary = trails[peer]
		if not is_instance_valid(t.get("model")):
			t.model = Look.ice_thing("ice_plug")
			body.add_child(t.model)
			t.model.scale = Vector3.ONE*k
			t.model.position = Vector3(0,.92,-.62)
		var grip: Vector3 = body.global_basis.x.normalized()*.10
		var at: Vector3 = t.model.global_position
		body.set("cargo_hands",[at-grip,at+grip])
		body.set("grips",[])
		body.set("carry_slow",.9)
		var p: PackedFloat64Array = flight.world.planet(body.global_position)
		var v := Vector3(p[0],p[1],p[2])
		if t.path.is_empty() or v.distance_to(t.path[-1])>2.5: t.path.append(v)
		if clock-t.drawn>.1:
			t.drawn = clock
			if is_instance_valid(t.get("node")): t.node.queue_free()
			var made := _wire(plugs[peer],t.path,at-body.global_basis.z.normalized()*-.12)
			t.node = made.node
			t.anchor = made.anchor


func _trail(peer: int) -> Array:
	return trails[peer].path.duplicate() if trails.has(peer) else []


func _lay(i: int, path: Array) -> void:
	if cables[i]:
		cables[i].node.queue_free()
		cables[i] = null
	if not drills[i]: return
	cables[i] = _wire(power[i],path,_socket(i),i)


## A cable from `source` over the points of `path` (planet metres) to the scene point `to`.
func _wire(source: int, path: Array, to: Vector3, target := 1) -> Dictionary:
	var w = flight.world
	var from := _from(source,to if path.is_empty() else w.local(PackedFloat64Array([path[0].x,path[0].y,path[0].z])),0 if target in [DOME,MELT] else target+1)
	var line: Array = [from]
	# It hangs from the plug to the ground, lies there, and comes up at the other end.
	var between: Array = path.map(func(v): return w.local(PackedFloat64Array([v.x,v.y,v.z])))
	# Near both ends it is on the ground already; long gaps get points of their own.
	var first: Vector3 = to if between.is_empty() else between[0]
	var last: Vector3 = from if between.is_empty() else between[-1]
	between = between.filter(func(p): return p.distance_to(from)>2.6 and p.distance_to(to)>2.6)
	between.push_front(from+(first-from).normalized()*minf(1.7,from.distance_to(first)*.4))
	between.append(to+(last-to).normalized()*minf(1.5,to.distance_to(last)*.4))
	var dense: Array = [between[0]]
	for k in range(1,between.size()):
		var a: Vector3 = between[k-1]
		var n := maxi(1,int(a.distance_to(between[k])/3.0))
		for s in range(1,n+1): dense.append(a.lerp(between[k],float(s)/n))
	between = dense
	for k in between.size():
		var p: Vector3 = between[k]
		var up: Vector3 = w.up(p)
		var side := (to-from).slide(up).normalized().cross(up)
		if k>0 and k<between.size()-1: p += side*(sin(k*1.3)*.22+sin(k*.5+1.0)*.35)
		line.append(p-up*(flight.ground.agl(p)-.035))
	line.append(to)
	var round_: Array = []
	for k in line.size()-1:
		var a: Vector3 = line[maxi(0,k-1)]
		var b: Vector3 = line[k]
		var c: Vector3 = line[k+1]
		var d: Vector3 = line[mini(line.size()-1,k+2)]
		var steps := 5 if k==0 or k==line.size()-2 else 3
		for s in steps: round_.append(b.cubic_interpolate(c,a,d,float(s)/steps))
	round_.append(to)
	var node := MeshInstance3D.new()
	node.mesh = _tube(round_,from,.042 if source==HOSE else .022)
	node.material_override = _rubber()
	node.visibility_range_end = 700.0
	add_child(node)
	node.global_transform = Transform3D(Basis(),from)
	return {"node": node, "anchor": w.planet(from), "line": round_.map(func(p): return p-from)}


static func _tube(points: Array, zero: Vector3, thick := .022) -> ArrayMesh:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var f := PackedInt32Array()
	var side := Vector3.ZERO
	for i in points.size():
		var d: Vector3 = (points[mini(i+1,points.size()-1)]-points[maxi(i-1,0)]).normalized()
		if d.length()<.5: d = Vector3.FORWARD
		if side==Vector3.ZERO: side = d.cross(Vector3.UP if absf(d.y)<.9 else Vector3.RIGHT)
		side = side.slide(d).normalized()
		var up := d.cross(side)
		for k in 5:
			var o := side*cos(TAU*k/5.0)+up*sin(TAU*k/5.0)
			v.append(points[i]-zero+o*thick)
			n.append(o)
		if i>0:
			for k in 5:
				var a := (i-1)*5+k
				var b := (i-1)*5+(k+1)%5
				f.append_array([a,a+5,b,b,a+5,b+5])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_INDEX] = f
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh


static var _skin: StandardMaterial3D
static func _rubber() -> StandardMaterial3D:
	if not _skin:
		_skin = StandardMaterial3D.new()
		_skin.albedo_color = Color("#e2581f")
		_skin.roughness = .62
		_skin.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _skin


# ---------------------------------------------------------------- the local Chubz


func _look() -> void:
	what = []
	var text := ""
	var yard = flight.cargo
	var me := Session.me()
	var p: CharacterBody3D = yard.local_player()
	if not p or flight.mission.open or flight.chart.visible or flight.puffins.riding>=0:
		layer.hide()
		return
	var chest: Vector3 = yard.torso(p)
	var scanning := _scanner_of(me)!=null
	var weather: Array = flight.storm.offer(p,chest)
	if weather.is_empty() or weather[0].is_empty() and weather[1].begins_with("Storm in"):
		var house: Array = flight.home.offer(chest)
		if house.is_empty() and not yard.carried_by(me) and not plugs.has(me): house = flight.yard.offer(chest)
		if house: weather = house
	if weather:
		what = weather[0]
		text = weather[1]
	elif scanning:
		if 0 in Contracts.base().found:
			text = "Hold still" if lock>.02 else "Nothing yet. Walk about" if strength<.03 else "Closer" if trend>.004 else "Colder" if trend<-.004 else ""
		else: text = "All three are found"
	elif not yard.carried_by(me):
		var hot := -1
		var near := HAND+.4
		for i in 3:
			if drills[i] and chest.distance_to(_socket(i))<near:
				near = chest.distance_to(_socket(i))
				hot = i
		if flight.home.mast and chest.distance_to(_socket(MAST))<near and not plugs.has(me):
			near = chest.distance_to(_socket(MAST))
			hot = MAST
		if flight.yard.part("melt"):
			for port in [MELT,HOSE]:
				if (port==MELT)==(Contracts.base().melt==1) and not (port==HOSE and plugs.has(me)) and chest.distance_to(_socket(port))<near:
					near = chest.distance_to(_socket(port))
					hot = port
		if flight.home.dome and Contracts.base().dome==1 and chest.distance_to(_socket(DOME))<near: hot = DOME
		if plugs.has(me):
			var far: float = p.global_position.distance_to(_from(plugs[me],p.global_position))
			if plugs[me]==HOSE:
				var near_ship := _to_ship(chest)<SHIP and _ship_ready()
				what = ["plug",SHIP_PORT] if near_ship else ["drop"]
				text = "E   Connect the hose" if near_ship else "Hose   %d m of %d      E   let go" % [far,LONG]
			elif hot in [DOME,MELT] and plugs[me]!=MAST: text = "It wants a cable from the mast"
			elif hot==MELT:
				what = ["plug",MELT]
				text = "E   Plug it in"
			elif hot==DOME and plugs[me]!=MAST: text = "The dome wants a cable from the mast"
			elif hot==DOME or hot>=0 and hot<MAST and power[hot]==NONE and plugs[me]!=hot:
				what = ["plug",hot]
				text = "E   Plug it in"
			else:
				what = ["drop"]
				text = "Cable   %d m of %d      E   let go" % [far,LONG]
		elif hot==MELT: text = "No power   •   bring a cable from the mast"
		elif hot==HOSE:
			var words_ := "Tank %d%%" % roundi(flight.yard.tank/flight.yard.TANK*100.0)+("   •   %d in the funnel" % ceili(flight.yard.queue) if flight.yard.queue>.05 else "")
			if not flight.yard.works(): text = "The mast gives no power"
			elif flight.yard.hose: text = words_+"   •   the rocket drinks" if not flight.yard.full else words_+"   •   the rocket is full"
			else:
				what = ["cable",HOSE]
				text = "E   Take the hose      "+words_
		elif hot==DOME: text = "No light   •   bring a cable from the mast"
		elif hot==MAST:
			if _live(MAST) and (_wants_cable() or Contracts.base().dome==1 or Contracts.base().melt==1):
				what = ["cable",MAST]
				text = "E   Take a cable from the mast"
			else: text = "Power   100%" if _live(MAST) else ""
		elif hot>=0 and jam[hot]:
			what = ["kick",hot]
			text = "E   Kick it"
		elif hot>=0 and _wants_cable() and _live(power[hot]):
			what = ["cable",hot]
			text = "E   Take the cable on to the next drill"
		elif hot>=0:
			text = "No power   •   bring a cable from the %s" % ("mast" if _live(MAST) else "rocket") if not _live(power[hot]) else "Ice   %d%%" % roundi(prog[hot]*100.0) if _waiting(hot)<WAITING else "Take the blocks away, it has no room"
		elif _wants_cable() and _ship_ready() and _to_ship(chest)<SHIP and flight.puffins.focus.is_empty() and yard.focus.is_empty():
			what = ["cable",ROCKET]
			text = "E   Take a cable from the rocket"
	words.text = text
	layer.visible = text!="" or scanning
	gauge.visible = scanning
	if scanning: gauge.queue_redraw()


func _wants_cable() -> bool:
	for i in 3:
		if drills[i] and power[i]==NONE: return true
	return false


func _input(event: InputEvent) -> void:
	if what.is_empty() or not event is InputEventKey or not event.pressed or event.echo: return
	if event.physical_keycode!=KEY_E and event.keycode!=KEY_E: return
	if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED: return
	act()
	get_viewport().set_input_as_handled()


func act() -> void:
	if what.is_empty(): return
	if what[0]=="hands": flight.storm.grip(what[1])
	elif what[0]=="bolt": flight.home.grip()
	else: flight.cargo.request("ice",what.duplicate())


## Twelve bars under the sight, and the ring that closes while he stands on a vein.
func _draw() -> void:
	var mid := Vector2(gauge.size.x*.5,gauge.size.y*.5+154.0)
	var lit := strength*12.0
	for k in 12:
		var h := 7.0+k*1.9
		var r := Rect2(mid+Vector2((k-6)*15.0,-h),Vector2(11,h))
		gauge.draw_rect(r.grow(1.5),Color(0,0,0,.45))
		var on := clampf(lit-k,0.0,1.0)
		var tint := Color("#38d9c5").lerp(Color("#ffb347"),smoothstep(5.0,11.0,float(k)))
		gauge.draw_rect(r,Color("#2b4450",.8).lerp(tint,on))
	if lock>.02:
		gauge.draw_arc(gauge.size*.5,26.0,0,TAU,48,Color(0,0,0,.45),8.0,true)
		gauge.draw_arc(gauge.size*.5,26.0,-PI*.5,-PI*.5+TAU*minf(1.0,lock),48,Color("#ffb347"),5.0,true)


# ---------------------------------------------------------------- sounds


func _ring(at: Vector3, pitch: float) -> void:
	if not Navigation.sound or Navigation.sound.muted_driver: return
	var p := AudioStreamPlayer3D.new()
	p.stream = Field.chime()
	p.pitch_scale = pitch
	p.unit_size = 6.0
	p.volume_linear = .5*Navigation.sound.effects*.01
	add_child(p)
	p.global_position = at
	p.play()
	p.finished.connect(p.queue_free)


static func beep() -> AudioStreamWAV:
	if _sounds.has("beep"): return _sounds.beep
	var data := PackedFloat32Array()
	data.resize(1500)
	for i in data.size():
		var t := i/22050.0
		data[i] = (sin(TAU*940.0*t)*.6+sin(TAU*1880.0*t)*.18)*minf(1.0,t*700.0)*exp(-t*46.0)
	_sounds.beep = Field._wave(data,false)
	return _sounds.beep


## Two seconds of a motor that grinds, looped.
static func grind() -> AudioStreamWAV:
	if _sounds.has("grind"): return _sounds.grind
	var n := 22050*2
	var data := PackedFloat32Array()
	data.resize(n)
	var dice := RandomNumberGenerator.new()
	dice.seed = 4
	var low := 0.0
	var last := 0.0
	for i in n:
		var t := i/22050.0
		var white := dice.randf()*2.0-1.0
		low += (white-low)*.18
		var teeth := pow(absf(sin(TAU*9.0*t)),3.0)
		last = sin(TAU*86.0*t)*.26+signf(sin(TAU*43.0*t))*.07+sin(TAU*258.0*t)*.07+low*(.35+.75*teeth)
		data[i] = last*.62
	_sounds.grind = Field._wave(data,true)
	return _sounds.grind
