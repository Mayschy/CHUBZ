extends Node3D
## The house on Kryos (v0.0.47). Two boxes come with the rocket: the mast that makes power and the
## dome that makes itself. Each has a marked place (KryosBase.plots()); put down there, a pull on its
## lever starts a fuse, and whoever still stands beside it when it opens goes for a flight. The mast
## wants the wrench, the dome a cable from the mast. From then on the drills hang on the mast, there is
## light and warmth inside, no storm gets in, and the crew can begin a flight in the beds.
##
## The host decides (request "ice", job_event "ice", ["home", ...]); what stands is in Contracts.base().

const World := preload("res://scripts/flight/world.gd")
const Look := preload("res://scripts/cargo/goods_look.gd")
const Props := preload("res://scripts/props.gd")
const Storm := preload("res://scripts/flight/base_storm.gd")
const MAST := 3                       # as sources of power, after the three drills
const DOME := 4
const ALL := ["mast","dome","lights","melt","shed"]
const BOX := {"mast": "mastbox", "dome": "domebox", "lights": "lightbox", "melt": "meltbox", "shed": "shedbox"}
const NAMES := {"mast": "Mast", "dome": "Dome", "lights": "Lights", "melt": "Melter", "shed": "Shed"}
const MODEL := {"mast": "base_mast", "dome": "base_dome", "lights": "base_lights", "melt": "base_melter", "shed": "base_shed"}
const READY := {"mast": 1, "dome": 1, "melt": 1, "lights": 2, "shed": 2}       # what it is once it stands
const PLACE := 3.4                    # m from the middle of its place to a box that counts
const FUSE := 3.2                     # s from the lever to the bang
const SWELL := {"mast": 1.5, "dome": 2.6, "lights": 1.3, "melt": 1.4, "shed": 2.2}
const REACH := {"mast": 2.9, "dome": 5.6, "lights": 2.6, "melt": 3.0, "shed": 4.8}      # m in which it throws people
const HAND := 2.2
# Measures of tools/build_kryos47.py on their way through the scale of the dome.
const K := .64
const R := 4.55*K
const FLOOR := .42*K
const TALL := 3.75*K
const DOOR := 6.60*K                  # m from the middle to the hatch
const BEDS := [20.0,62.0,104.0]
const PLUG := Vector3(1.80,.54,2.48)
const BOARD := Vector3(0,.66,1.03)

var flight
var built := ""                       # what of the save stands here
var mast := {}                        # {node, body, rotor, charge, lamp, age, spin}
var dome := {}                        # {node, body, hatch, door, lights, glow, lamp, age, open}
var more := {}                        # lights, melt, shed: the same (base_yard.gd)
var plots := {}                       # id -> node of the outline
var fuses := {}                       # id -> {t, at (planet), turn, node}
var cable := {}                       # from the mast to the dome
var lead := {}                        # and to the melter
var hands := {}                       # host: peers at the wrench
var turned := 0.0                     # share of the tightening
var gripping := false                 # local
var test_grip := false
var pushing := {}                     # id -> s for which it still shoves people away
var bright := 0.0
var indoors := false                  # local camera
var kept := false                     # host: the rocket that stands here is in the save
var rest := 0.0
var clock := 0.0
var beep_in := 0.0
var in_bed := false                   # local: got up already
var bed_in := .5
var woken := false                    # host: the rocket stands on Kryos again
static var _paints := {}


func _ready() -> void:
	name = "KryosHome"
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	process_physics_priority = 53         # after ice_works.gd and base_storm.gd


func _tell(args: Array) -> void:
	flight.jobs.news("ice",["home"]+args)


# ---------------------------------------------------------------- queries


static func spot(id: String) -> Vector2:
	return KryosBase.plots()[id]


func here(id: String, up := 0.0) -> Vector3:
	return flight.world.local(KryosBase.point(spot(id),up))


## Level under the feet of a module: the snow of the middle, unless the edge is higher.
static func level(id: String) -> float:
	var q := spot(id)
	var h := Terrain.frost(KryosBase.direction(q))
	if id!="dome": return h
	var high := h
	for k in 8: high = maxf(high,Terrain.frost(KryosBase.direction(q+Vector2.from_angle(TAU*k/8.0)*R)))
	return maxf(h,high-FLOOR*.75)


func pose(id: String) -> Transform3D:
	var q := spot(id)
	var n := KryosBase.direction(q)
	var r: float = 75000.0+level(id)
	var f := KryosRegions.frame(KryosBase.site().dir)
	var turn: float = KryosBase.plots().turn
	if id!="dome": turn = atan2(-q.x,-q.y)       # the front looks at the rocket
	return Transform3D(Basis(f.x,f.y,f.z)*Basis(Vector3.UP,turn),flight.world.local(PackedFloat64Array([n.x*r,n.y*r,n.z*r])))


## Where the module stands: the lights go round the landing place, whatever place their box had.
func stand(id: String) -> Transform3D:
	if id!="lights": return pose(id)
	var f := KryosRegions.frame(KryosBase.site().dir)
	return Transform3D(Basis(f.x,f.y,f.z),flight.world.local(KryosBase.point(Vector2.ZERO)))


func part_of(id: String) -> Dictionary:
	return mast if id=="mast" else dome if id=="dome" else more.get(id,{})


func live() -> bool:
	return Contracts.base().mast==2


func socket(i: int, to := 0) -> Vector3:
	if i==flight.ice.MELT: return flight.yard.socket(flight.yard.PLUG)
	if i==flight.ice.HOSE: return flight.yard.socket(flight.yard.REEL)
	if i==DOME: return dome.node.to_global(PLUG) if dome else here("dome",.6)
	return mast.node.to_global(BOARD+Vector3(-.227+.151*to,0,0)) if mast else here("mast",.7)


## In the rooms or in the tunnel, metres of the scene.
func inside(p: Vector3) -> bool:
	if dome.is_empty() or dome.age<SWELL.dome: return false
	var q: Vector3 = dome.node.to_local(p)
	if q.y<.12: return false
	if Vector2(q.x,q.z).length_squared()/(R*R*.93)+pow(maxf(0.0,q.y-FLOOR)/TALL,2.0)<1.0: return true
	return absf(q.x)<.70 and q.z>0.0 and q.z<DOOR-.02 and q.y<FLOOR+1.42


func done() -> bool:
	var b := Contracts.base()
	if KryosBase.towny(): return flight.yard.done()
	return b.mast==2 and b.dome==2 and flight.cargo.everyone().any(func(pair): return inside(flight.cargo.torso(pair[1])))


func _box(id: String) -> CargoCrate:
	for c in flight.cargo.crates.values():
		if is_instance_valid(c) and c.kind==BOX[id] and c.is_inside_tree(): return c
	return null


func _in_place(id: String) -> bool:
	var c := _box(id)
	return c!=null and c.carrier==0 and c.global_position.distance_to(here(id,.3))<PLACE


func task() -> String:
	var b := Contracts.base()
	if not fuses.is_empty(): return "Run"
	for id in KryosBase.plan():
		if b[id]==0: return "Pull the lever on the box, then run" if _in_place(id) else "Carry the box with the lights to its place" if id=="lights" else "Carry the folded %s to its place" % String(NAMES[id]).to_lower()
		if id=="mast" and b.mast==1: return "Tighten the mast with the wrench"
	if KryosBase.towny(): return flight.yard.task()
	if b.dome==1: return "Run a cable from the mast to the dome"
	return "Go inside. The door knows you"


## Where the arrow points: {title, dir} or {}.
func target() -> Dictionary:
	var b := Contracts.base()
	var mine: CargoCrate = flight.cargo.carried_by(Session.me())
	for id in KryosBase.plan():
		if b[id]==2 or id=="melt" and b.melt>0: continue
		if b[id]==0 and not (mine and mine.kind==BOX[id]) and not _in_place(id) and not fuses.has(id):
			if mine: continue
			var c := _box(id)
			if c and c.carrier==0: return {"title": "Box: "+String(NAMES[id]).to_lower(),"dir": flight.world.up(c.global_position)}
			return {}                                 # it is still in the rocket
		return {"title": NAMES[id],"dir": KryosBase.direction(spot(id))}
	if KryosBase.towny(): return flight.yard.target()
	return {"title": "Home","dir": KryosBase.direction(spot("dome"))}


# ---------------------------------------------------------------- host


func run(peer: int, args: Array) -> String:
	var body: Node3D = flight.cargo.body_of(peer)
	if not body: return ""
	var slack := 1.0 if peer==Session.me() else 2.5
	var chest: Vector3 = flight.cargo.torso(body)
	match String(args[0]):
		"lever":
			var id: String = ALL[clampi(int(args[1]),0,ALL.size()-1)]
			var c := _box(id)
			if not c or Contracts.base()[id]!=0 or fuses.has(id) or not _in_place(id): return ""
			if chest.distance_to(c.global_position)>HAND+slack: return "Too far away"
			var at: PackedFloat64Array = flight.world.planet(c.global_position)
			var turn: Basis = c.global_basis.orthonormalized()
			flight.cargo.remove(c)
			_tell(["fuse",id,at,turn])
		"bolt":
			if int(args[1])==0: hands.erase(peer)
			elif Contracts.base().mast==1 and chest.distance_to(socket(MAST,1))<HAND+1.0+slack: hands[peer] = true
	return ""


func host(dt: float) -> void:
	for id in fuses.keys():
		if fuses[id].t<FUSE: continue
		var b := Contracts.base().duplicate(true)
		b[id] = READY[id]
		Contracts.set_base(b)
		_tell(["open",id])
		for crate in flight.cargo.loose():
			var d: Vector3 = crate.global_position-here(id)
			if d.length()<REACH[id]:
				crate.sleeping = false
				crate.linear_velocity += d.slide(flight.world.up(crate.global_position)).normalized()*6.0+flight.world.up(crate.global_position)*3.0
		return
	var speed := 0.0
	for peer in hands.keys():
		var body: Node3D = flight.cargo.body_of(peer)
		if not body or Contracts.base().mast!=1 or flight.cargo.torso(body).distance_to(socket(MAST,1))>HAND+3.0:
			hands.erase(peer)
			continue
		speed += .30 if flight.social.held(peer)==1 else .10
	turned = maxf(0.0,turned+dt*(speed if speed>0.0 else -.1))
	if turned>=1.0:
		turned = 0.0
		hands.clear()
		var b := Contracts.base().duplicate(true)
		b.mast = 2
		Contracts.set_base(b)
		_tell(["works"])
	_watch_ship(dt)


## The rocket stands here: remember it. It leaves: forget it.
func _watch_ship(dt: float) -> void:
	var b: RocketBody = flight.rocket
	var ship: Dictionary = Contracts.base().ship
	if b.broken or flight.airborne and flight.ground.agl(b.global_position)>150.0:
		kept = false
		rest = 0.0
		if not ship.is_empty() and (b.broken or woken or flight.duration>5.0) and flight.storm.metres(b.global_position)<3000.0: _keep({})
		return
	rest = rest+dt if _parked() else 0.0
	if rest>2.0 and not kept: keep_ship()


func _parked() -> bool:
	var b: RocketBody = flight.rocket
	return is_instance_valid(b) and flight.launched and flight.world.icy and Contracts.base().dome==2 and not b.broken and b.on_ground and b.linear_velocity.length()<.4 and b.stack.cockpit()>=0 and flight.storm.metres(b.global_position)<400.0


## Also on the way out of the flight (navigation.gd): the fuel and the bays may be others by then.
func keep_ship() -> void:
	if Session.is_client() or built=="" or not _parked(): return
	kept = true
	_keep(BaseShip.pack(flight))


func _keep(ship: Dictionary) -> void:
	var b := Contracts.base().duplicate(true)
	if b.ship==ship: return
	b.ship = ship
	Contracts.set_base(b)


# ---------------------------------------------------------------- a flight that begins here


## Host: puts the rocket of the save back on its legs. Everybody: out of the bed.
func _wake(dt: float) -> void:
	if not KryosBase.waking: return
	if not woken and not Session.is_client():
		woken = true
		var ship: Dictionary = Contracts.base().ship
		var b: RocketBody = flight.rocket
		flight.launched = true
		flight.stage = int(ship.stage)
		flight.throttle_command = 0.0
		b.throttle = 0.0
		b.freeze = false
		if not b.priority:
			b.fuel = 0.0
			for row in b.stack.entries: b.fuel += row.get("remaining",0.0)
		b._update_mass()
		b.bus.charge = b.bus.capacity         # it had all night
		if flight.express==&"kryos": flight.pilot.status = "Return to Chubterra"
		flight.switch_frame(true)
		if not b.gear_down: b.toggle_legs()
		var n := KryosBase.landing()
		var r: float = 75000.0+Terrain.frost(n)-b.stack.hardware.lowest_y()+.5
		var at := PackedFloat64Array([n.x*r,n.y*r,n.z*r])
		flight.ground.reset_frame()
		var old: Vector3i = flight.world.origin
		flight.world.origin = Vector3i((Vector3(at[0],at[1],at[2])-Vector3.UP*flight.world.radius).round())
		# The launch pad and its tower stay behind; they stood over the rocket otherwise.
		for node in flight.site.get_children():
			if node is Node3D:
				node.position += Vector3(old-flight.world.origin)
				node.reset_physics_interpolation()
		b.global_transform = Transform3D(World.tangent(at),flight.world.local(at))
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		b.incoming = Vector3.ZERO
		b.reset_physics_interpolation()
		flight.airborne = true
		return
	if in_bed: return
	if flight.boarding.outside:
		in_bed = true
		return
	if dome.is_empty() or not flight.launched or not flight.world.icy or not flight.boarding.can_exit(): return
	bed_in -= dt
	if bed_in>0.0: return
	in_bed = true
	flight.boarding.disembark()
	if not is_instance_valid(flight.boarding.player): return
	var peers: Array = Session.players.keys() if Session.online() else [Session.me()]
	peers.sort()
	var a := deg_to_rad(BEDS[maxi(0,peers.find(Session.me()))%3])
	var way := Vector3(cos(a),0,-sin(a))
	flight.puffins.stand(flight.boarding.player,dome.node.to_global(way*R*.36+Vector3.UP*(FLOOR+.03)),-(dome.node.global_basis*way))
	flight.station.plate("GOOD MORNING","The rocket is where you left it.",false)


# ---------------------------------------------------------------- every machine


func receive(args: Array) -> void:
	match String(args[0]):
		"fuse":
			var id := String(args[1])
			var node := Look.build(BOX[id])
			add_child(node)
			node.global_basis = args[3]
			fuses[id] = {"t": 0.0,"at": args[2],"turn": args[3],"node": node}
			beep_in = 0.0
			flight.social.note("Run")
		"open":
			var id := String(args[1])
			if fuses.has(id):
				fuses[id].node.queue_free()
				fuses.erase(id)
			_raise(id,true)
			pushing[id] = 1.1
			_hiss(here(id,1.0),1.4 if id in ["dome","shed"] else 1.9)
			_throw(id)
			flight.social.note({"mast": "There it stands   •   it wants the wrench","dome": "It has made itself at home   •   now a cable from the mast","lights": "They know where they belong","melt": "It is hungry   •   first a cable from the mast","shed": "Room for two Puffins   •   what you park here stays here"}[id])
		"works":
			turned = 0.0
			flight.ice._ring(socket(MAST),1.3)
			flight.social.note("The mast has power   •   drills and dome can hang on it now")
		"light":
			flight.ice._ring(socket(DOME),1.5)
			flight.station.plate("THERE IS LIGHT","The door opens by itself.\nThe kettle does not.",false)


## Whoever stands too close learns why the box said run.
func _throw(id: String) -> void:
	var p: CharacterBody3D = flight.puffins.player()
	if not p or flight.puffins.riding>=0: return
	var d: Vector3 = p.global_position-here(id)
	if d.length()>REACH[id]: return
	p.toss = 4.6
	p.tumble = maxf(p.tumble,1.5)


func _shove(dt: float) -> void:
	for id in pushing.keys():
		pushing[id] -= dt
		var p: CharacterBody3D = flight.puffins.player()
		if p and flight.puffins.riding<0:
			var up: Vector3 = flight.world.up(p.global_position)
			var d: Vector3 = (p.global_position-here(id)).slide(up)
			if d.length()<REACH[id]:
				var way := d.normalized() if d.length()>.1 else p.global_basis.z
				p.shove += p.level_basis().transposed()*way*9.0*(1.0-exp(-6.0*p.slick*dt))
		if pushing[id]<=0.0: pushing.erase(id)


func clear() -> void:
	for part in [mast,dome]+more.values():
		for key in ["node","body","hatch_body"]:
			if is_instance_valid(part.get(key)): part[key].queue_free()
	for id in fuses: fuses[id].node.queue_free()
	for id in plots: plots[id].queue_free()
	if cable: cable.node.queue_free()
	if lead: lead.node.queue_free()
	lead = {}
	mast = {}
	dome = {}
	more = {}
	fuses = {}
	plots = {}
	cable = {}
	hands = {}
	pushing = {}
	built = ""
	indoors = false


func _physics_process(dt: float) -> void:
	clock += dt
	_wake(dt)
	if flight.ice.built!=built:
		clear()
		built = flight.ice.built
	if built=="": return
	var b := Contracts.base()
	if b.mast>0 and mast.is_empty(): _raise("mast",false)
	if b.dome>0 and dome.is_empty(): _raise("dome",false)
	for id in ["lights","melt","shed"]:
		if b[id]>0 and not more.has(id): _raise(id,false)
	if b.melt==2 and lead.is_empty() and mast and more.has("melt") and more.melt.age>SWELL.melt: feed([])
	if b.dome==2 and cable.is_empty() and mast and dome and dome.age>SWELL.dome: lay([])
	var plan := KryosBase.plan()
	for id in ALL:
		var want: bool = b[id]==0 and id in plan and not fuses.has(id)
		if want and not plots.has(id): _outline(id)
		elif not want and plots.has(id):
			plots[id].queue_free()
			plots.erase(id)
	for id in fuses: fuses[id].t += dt
	_place()
	_shove(dt)
	if not Session.is_client(): host(dt)
	if gripping and not _still_gripping():
		gripping = false
		flight.cargo.request("ice",["bolt",0])


func lay(path: Array) -> void:
	if cable: cable.node.queue_free()
	cable = flight.ice._wire(MAST,path,socket(DOME),DOME)


func feed(path: Array) -> void:
	if lead: lead.node.queue_free()
	lead = flight.ice._wire(MAST,path,socket(flight.ice.MELT),flight.ice.MELT)


func _place() -> void:
	for id in ALL:
		var part := part_of(id)
		if part.is_empty(): continue
		var t := stand(id)
		part.body.global_transform = t
		if part.has("hatch_body"): part.hatch_body.global_transform = t
		var up := clampf(part.age/SWELL[id],0.0,1.0)
		var tall := 1.0
		var wide := 1.0
		if up<1.0:
			tall = maxf(.06,1.0-exp(-5.0*up)*cos(up*13.0)*(1.0-up))
			wide = maxf(.22,1.0-exp(-6.5*up)*cos(up*8.0)*(1.0-up)) if id in ["dome","shed","lights"] else lerpf(.5,1.0,minf(1.0,up*2.5))
		part.node.global_transform = Transform3D(t.basis*Basis.from_scale(Vector3(wide,tall,wide)),t.origin)
	for id in plots: plots[id].global_position = here(id)
	for id in fuses:
		var f: Dictionary = fuses[id]
		var fear: float = f.t/FUSE
		f.node.global_position = flight.world.local(f.at)+Vector3(sin(clock*71.0),sin(clock*83.0),cos(clock*67.0))*.03*fear*fear
		f.node.global_basis = (f.turn as Basis)*Basis.from_scale(Vector3.ONE*(1.0+.10*fear*absf(sin(clock*(5.0+20.0*fear)))))
	if cable: cable.node.global_position = flight.world.local(cable.anchor)
	if lead: lead.node.global_position = flight.world.local(lead.anchor)


# ---------------------------------------------------------------- what is built


func _raise(id: String, now: bool) -> void:
	var node: Node3D = load("res://assets/models/sites/%s.glb" % MODEL[id]).instantiate()
	add_child(node)
	_dress(node)
	var body := _solid(id)
	add_child(body)
	body.process_mode = Node.PROCESS_MODE_DISABLED if now else Node.PROCESS_MODE_INHERIT
	var part := {"node": node,"body": body,"age": 0.0 if now else 99.0}
	if id=="mast":
		part.merge({"rotor": node.find_child("Rotor",true,false),"charge": node.find_child("Charge",true,false),"lamp": node.find_child("Beacon",true,false),"spin": 0.0})
		mast = part
	elif id!="dome":
		more[id] = part
		for at in {"shed": [Vector3(0,1.55,-.6),Vector3(0,1.55,.9)],"lights": [Vector3(5.6,2.4,5.6),Vector3(-5.6,2.4,5.6),Vector3(5.6,2.4,-5.6),Vector3(-5.6,2.4,-5.6)]}.get(id,[]):
			var light := OmniLight3D.new()
			light.light_color = Color("#ffd9ae")
			light.omni_range = 4.2 if id=="shed" else 7.5
			light.light_energy = .9 if id=="shed" else 1.1
			light.position = at
			light.distance_fade_enabled = true
			light.distance_fade_begin = 120.0
			node.add_child(light)
	else:
		part.merge({"hatch": node.find_child("Hatch",true,false),"lamp": node.find_child("Beacon",true,false),"glow": node.find_child("Glow",true,false),"open": 0.0,"lights": []})
		for row in [[Vector3(0,FLOOR+1.75,0),R*2.3,1.5,true],[Vector3(0,FLOOR+1.15,(R+DOOR)*.5),1.9,.5,false],[Vector3(0,FLOOR+1.75,DOOR+.35),3.4,.7,false]]:
			var light := OmniLight3D.new()
			light.light_color = Color("#ffd2a0")
			light.omni_range = row[1]
			light.set_meta("full",row[2])
			light.light_energy = 0.0
			light.position = row[0]
			light.shadow_enabled = row[3]
			light.shadow_bias = .06
			light.distance_fade_enabled = true
			light.distance_fade_begin = 90.0
			node.add_child(light)
			part.lights.append(light)
		var door := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = Vector3(1.24,1.42,.14)
		shape.position = Vector3(0,FLOOR+.70,DOOR-.06)
		door.add_child(shape)
		add_child(door)
		part.hatch_body = door
		part.shut = shape
		for name in ["Rooms","Glow"]:
			(node.find_child(name,true,false) as GeometryInstance3D).visibility_range_end = 160.0
		dome = part
		bright = 1.0 if Contracts.base().dome==2 and not now else 0.0
	_place()


## Lamps and glass keep their own material in the baked models.
func _dress(node: Node3D) -> void:
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			var name := String(mesh.mesh.surface_get_material(i).resource_name)
			var key := name+(" pane" if mesh.name in ["Window","Tube"] else "")
			if not _paints.has(key):
				var m: StandardMaterial3D = null
				match name:
					"Bay lamp":
						m = Props.lit(Props.paint(Color("#fff0d8"),.4),Color("#ffd9a4"),2.2)
						m.cull_mode = BaseMaterial3D.CULL_DISABLED      # the big one is seen from below
					"Base screen": m = Props.lit(Props.paint(Color("#0d5a50"),.3),Color("#2fd8bd"),.9)
					"LED ice": m = Props.lit(Props.paint(Color("#6fd6ff"),.2),Color("#38b8ff"),1.1)
					"LED green": m = Props.lit(Props.paint(Color("#38ff7a"),.4),Color("#38ff7a"),2.0)
					"LED amber": m = Props.lit(Props.paint(Color("#ffb02a"),.4),Color("#ff9a1a"),2.4)
					"Deep teal glazing":
						if mesh.name in ["Window","Tube"]:
							m = Props.paint(Color(.80,.94,.98,.10),.05)
							m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
							m.cull_mode = BaseMaterial3D.CULL_DISABLED
				_paints[key] = m
			if _paints[key]: mesh.set_surface_override_material(i,_paints[key])
		if mesh.name=="Window": mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _add(body: StaticBody3D, size: Vector3, t: Transform3D) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	shape.transform = t
	body.add_child(shape)


static func _round(body: StaticBody3D, r: float, h: float, at: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = CylinderShape3D.new()
	shape.shape.radius = r
	shape.shape.height = h
	shape.position = at
	body.add_child(shape)


## The curve of the shell: metres from the axis and above the deck, `t` from the sill to the top.
static func _curve(t: float) -> Vector2:
	var a := t*PI*.5
	return Vector2((R-.06)*pow(maxf(0.0,cos(a)),.82),.06+TALL*pow(sin(a),.94)+FLOOR)


## Boxes that follow the model: simple, and nobody falls through a seam.
static func _solid(id: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	if id=="mast":
		_round(body,.66,.96,Vector3(0,.48,0))
		_round(body,.26,4.4,Vector3(0,2.6,0))
		_add(body,Vector3(.72,.86,.30),Transform3D(Basis(),Vector3(0,.55,.92)))
		return body
	if id=="lights":
		for k in 4:
			var a := TAU*(k+.5)/4.0
			_round(body,.07,2.5,Vector3(cos(a)*8.6,1.25,sin(a)*8.6))
		return body
	if id=="melt":
		_add(body,Vector3(1.30,.95,.84),Transform3D(Basis(),Vector3(-.46,.62,-.05)))
		_add(body,Vector3(.76,.90,.72),Transform3D(Basis(),Vector3(.589,.46,-.013)))
		_add(body,Vector3(.48,.50,.46),Transform3D(Basis(),Vector3(-.27,.30,.56)))
		for k in 10:
			var turn := Basis(Vector3.UP,TAU*k/10.0)
			_add(body,Vector3(.36,.44,.05),Transform3D(turn*Basis(Vector3.RIGHT,.62),Vector3(.589,1.24,-.013)+turn*Vector3(0,0,.42)))
		return body
	if id=="shed":
		_add(body,Vector3(4.0,.10,3.3),Transform3D(Basis(),Vector3(0,.0,0)))
		_add(body,Vector3(4.1,2.0,.12),Transform3D(Basis(),Vector3(0,1.0,-1.66)))
		var last := Vector2.ZERO
		for k in 13:
			var a := PI*k/12.0
			var p := Vector2(signf(cos(a))*pow(absf(cos(a)),.62)*2.06,pow(maxf(0.0,sin(a)),.8)*1.94)
			if k>0:
				var d := p-last
				_add(body,Vector3(d.length()+.06,.12,3.3),Transform3D(Basis(Vector3.BACK,atan2(d.y,d.x)),Vector3((p.x+last.x)*.5,(p.y+last.y)*.5,0)))
			last = p
		return body
	_round(body,R+.06,.30,Vector3(0,FLOOR-.15,0))
	var bands := [0.0,.2,.4,.6,.8,.97]
	for j in 5:
		var a := _curve(bands[j])
		var b := _curve(bands[j+1])
		var mid := (a+b)*.5
		var way := (b-a).normalized()
		for i in 36:
			var turn := Basis(Vector3.UP,TAU*i/36.0)
			var at := turn*Vector3(0,mid.y,mid.x)
			if at.z>0.0 and absf(at.x)<.84 and mid.y<FLOOR+1.36: continue
			_add(body,Vector3(TAU*maxf(a.x,b.x)/36.0+.08,(b-a).length()+.10,.20),Transform3D(turn*Basis(Vector3.RIGHT,atan2(way.x,way.y)),at))
	_round(body,.9,.16,Vector3(0,FLOOR+TALL+.05,0))
	# The tunnel, the landing, the steps as a slope.
	var long := DOOR-R+.62
	var z := DOOR-long*.5
	_add(body,Vector3(1.4,.24,long+.2),Transform3D(Basis(),Vector3(0,FLOOR-.12,z)))
	_add(body,Vector3(1.9,.22,long),Transform3D(Basis(),Vector3(0,FLOOR+1.55,z)))
	for s in [-1.0,1.0]: _add(body,Vector3(.24,1.7,long),Transform3D(Basis(),Vector3(s*.80,FLOOR+.75,z)))
	_add(body,Vector3(1.16,.12,.68),Transform3D(Basis(),Vector3(0,FLOOR-.06,DOOR+.32)))
	_add(body,Vector3(1.10,.12,.80),Transform3D(Basis(Vector3.RIGHT,atan2(FLOOR+.10,.72)),Vector3(0,FLOOR*.5-.09,DOOR+.98)))
	# What stands about.
	var c := Vector3(cos(deg_to_rad(215.0)),0,-sin(deg_to_rad(215.0)))*1.15*K
	_round(body,.47,.50,c+Vector3.UP*(FLOOR+.25))
	for row in [[2.86,20.0,Vector3(1.26,.62,2.16)],[2.86,62.0,Vector3(1.26,.62,2.16)],[2.86,104.0,Vector3(1.26,.62,2.16)],[3.42,142.0,Vector3(.92,1.0,.66)],[3.52,172.0,Vector3(1.72,.86,.66)],[3.48,311.0,Vector3(2.04,1.92,.56)]]:
		var a := deg_to_rad(row[1])
		var size: Vector3 = row[2]*K
		_add(body,size,Transform3D(Basis(Vector3.UP,a-PI*.5),Vector3(cos(a),0,-sin(a))*row[0]*K+Vector3.UP*(FLOOR+size.y*.5)))
	return body


## The place a box wants: a ring of lamps on the snow and a flag in the middle.
func _outline(id: String) -> void:
	var node := Node3D.new()
	add_child(node)
	var mid := here(id)
	node.global_position = mid
	var r: float = {"dome": 3.3,"shed": 2.6}.get(id,1.8)
	var up: Vector3 = flight.world.up(mid)
	var t := pose(id).basis
	var paint := Props.lit(Props.paint(Color("#ff8a2a"),.4),Color("#ff7a1a"),1.8)
	for k in 24:
		var p: Vector3 = mid+t*Vector3(cos(TAU*k/24.0),0,sin(TAU*k/24.0))*r
		p -= up*(flight.ground.agl(p)-.03)
		var bar := MeshInstance3D.new()
		bar.mesh = BoxMesh.new()
		bar.mesh.size = Vector3(.10,.05,TAU*r/24.0*.55)
		bar.material_override = paint
		node.add_child(bar)
		bar.global_transform = Transform3D(t*Basis(Vector3.UP,-TAU*k/24.0),p)
	var flag := Look.ice_thing("ice_mark")
	node.add_child(flag)
	flag.global_transform = Transform3D(t,mid-up*(flight.ground.agl(mid)))
	plots[id] = node


func _process(dt: float) -> void:
	if built=="": return
	for id in ALL:
		var part := part_of(id)
		if part.is_empty(): continue
		var before: float = part.age
		part.age += dt
		var full: float = SWELL[id]
		if before<full and part.age>=full: part.body.process_mode = Node.PROCESS_MODE_INHERIT
	_place()
	var b := Contracts.base()
	if mast:
		var wind := .9+12.0*maxf(flight.storm.wind,.4*flight.storm.howl)
		mast.spin = lerpf(mast.spin,wind if b.mast==2 else .12,1.0-exp(-.7*dt))
		mast.rotor.rotate_y(mast.spin*dt)
		mast.charge.visible = b.mast==2
		mast.lamp.visible = b.mast==2 and fmod(clock,1.6)<.25
	if dome:
		# The tubes think about it for a moment, then they stay on.
		bright = move_toward(bright,1.0 if b.dome==2 else 0.0,dt*.6)
		var on := bright if bright>=1.0 else bright*float(sin(clock*37.0)+sin(clock*23.0)>-.4)
		if flight.storm.blowing() and hash(int(clock*9.0))%23==0: on *= .35
		for light in dome.lights: light.light_energy = light.get_meta("full")*on
		dome.glow.visible = on>.3
		dome.lamp.visible = b.dome==2 and fmod(clock+.8,1.6)<.25
		var door: Vector3 = dome.node.to_global(Vector3(0,.8,DOOR))
		var near: bool = dome.age>SWELL.dome and flight.cargo.everyone().any(func(pair): return pair[1].global_position.distance_to(door)<1.9)
		dome.open = move_toward(dome.open,1.0 if near else 0.0,dt*2.2)
		var a: float = smoothstep(0.0,1.0,dome.open)*1.95
		var hinge := Vector3(.60,0,DOOR+.02)
		dome.hatch.transform = Transform3D(Basis(),hinge)*Transform3D(Basis(Vector3.UP,a),Vector3.ZERO)*Transform3D(Basis(),-hinge)
		dome.shut.disabled = dome.open>.25 or dome.age<SWELL.dome
	var cam := get_viewport().get_camera_3d()
	indoors = cam!=null and inside(cam.global_position)
	if not fuses.is_empty():
		beep_in -= dt
		if beep_in<=0.0:
			var f: Dictionary = fuses.values()[0]
			beep_in = lerpf(.55,.09,clampf(f.t/FUSE,0.0,1.0))
			flight.ice._ring(flight.world.local(f.at),1.4+f.t*.4)


func _hiss(at: Vector3, pitch: float) -> void:
	if not Navigation.sound or Navigation.sound.muted_driver: return
	var p := AudioStreamPlayer3D.new()
	p.stream = Storm.hiss()
	p.pitch_scale = pitch
	p.unit_size = 9.0
	p.volume_linear = .9*Navigation.sound.effects*.01
	add_child(p)
	p.global_position = at
	p.play()
	var fade := create_tween()
	fade.tween_interval(1.0)
	fade.tween_property(p,"volume_linear",0.0,1.6)
	fade.tween_callback(p.queue_free)


# ---------------------------------------------------------------- the local Chubz


func _still_gripping() -> bool:
	var p: CharacterBody3D = flight.cargo.local_player()
	if not p or Contracts.base().mast!=1 or flight.cargo.torso(p).distance_to(socket(MAST,1))>HAND+1.4: return false
	return test_grip or Input.is_physical_key_pressed(KEY_E) or flight.social.using() and flight.social.held(Session.me())==1


func grip() -> void:
	gripping = true
	flight.cargo.request("ice",["bolt",1])


## For ice_works.gd: [what E does, words], [] for nothing of the house.
func offer(chest: Vector3) -> Array:
	var b := Contracts.base()
	var mine: CargoCrate = flight.cargo.carried_by(Session.me())
	var plan := KryosBase.plan()
	for id in ALL:
		if fuses.has(id):
			if chest.distance_to(here(id))<REACH[id]+3.0: return [[],"Run"]
			continue
		if b[id]!=0 or not id in plan: continue
		if mine and mine.kind==BOX[id]:
			var far := chest.distance_to(here(id,.6))
			return [[],"Put it down here" if far<PLACE-.8 else "Its place   %d m" % roundi(far)]
		var c := _box(id)
		if c and c.carrier==0 and chest.distance_to(c.global_position)<HAND and _in_place(id) and not mine: return [["lever",ALL.find(id)],"E   Pull the lever   •   then run"]
	if mine or flight.ice.plugs.has(Session.me()): return []
	if b.mast==1 and mast and chest.distance_to(socket(MAST,1))<HAND:
		if flight.social.using() and flight.social.held(Session.me())==1 and not gripping: grip()
		return [["bolt",1],"Hold E   Tighten it%s%s" % ["   %d%%" % roundi(turned*100.0) if turned>.01 else "","" if flight.social.held(Session.me())==1 else "   •   faster with the wrench in hand"]]
	return []
