extends Node
## What the goods suffer and what they do about it (Goods.TABLE), a child of CargoYard in flight.
## The host decides: conditions travel with the crates (cargo_net.gd), a blast is news of the
## job judge (jobs.gd). Only the heat of the hands is counted on every machine for itself.

const Look = preload("res://scripts/cargo/goods_look.gd")
const DebrisFx = preload("res://scripts/fx/debris_fx.gd")
const BLAST := 7.0            # m a blast throws crates and Chubz about
const WRECK := 2.1            # m from the skin of a hull that breaks with it
const FUSE := .22             # s between a crate of dynamite and the next one
const HOVER := 1.05           # m a balloon hangs over the ground
const HOP := [1.4,3.2]        # s between two hops of the hens
const COOL := 3.5             # s until hot hands are cold

var yard
var flight
var burn := {}                # peer -> 0..1, heat in the hands
var hot := {}                 # peer -> must wait
var last := {}                # crate id -> velocity one tick ago
var hop := {}                 # crate id -> s until the next hop
var fuses := {}               # crate id -> s
var smooth := {}              # body -> g without the jolts
var landings := 0
var clock := randf()*10.
var blasts := 0               # tests
var shown := 0                # tests: blasts seen on this machine


func _ready() -> void:
	name = "Care"
	process_physics_priority = 48


func _physics_process(dt: float) -> void:
	clock += dt
	_hands(dt)
	if not yard.authority(): return
	var short := dt<.05                    # not in time warp
	for id in yard.crates.keys():
		var crate: CargoCrate = yard.crates.get(id)
		if not is_instance_valid(crate) or not crate.is_inside_tree(): continue
		if fuses.has(id):
			fuses[id] -= dt
			if fuses[id]<=0.: crate.cond = 0.
		if not Goods.TABLE.has(crate.kind): continue
		if crate.carrier==0 and short: _loose(crate,dt)
		else: last.erase(id)
		_weather(crate,dt)
		_calm(crate,dt)
		if crate.kind=="dynamite" and crate.cond<=0.: _off(crate)
	for id in last.keys():
		if not yard.crates.has(id): last.erase(id)
	for id in fuses.keys():
		if not yard.crates.has(id): fuses.erase(id)
	_bays(dt)


func _process(_dt: float) -> void:
	for id in yard.crates:
		var crate: CargoCrate = yard.crates[id]
		if is_instance_valid(crate) and crate.model and Goods.TABLE.has(crate.kind): Look.live(crate.model,crate.kind,crate.cond,clock+id)
	for bay in yard.bays():
		var state := Cargo.conditions(bay.row)
		for i in state.size():
			if bay.shown[i] and Goods.TABLE.has(bay.shown[i][0]): Look.live(bay.shown[i][1],bay.shown[i][0],state[i],clock+i*3.)


# ---------------------------------------------------------------- hands


func _hands(dt: float) -> void:
	var holds := {}
	for id in yard.crates:
		var crate: CargoCrate = yard.crates[id]
		if is_instance_valid(crate) and crate.carrier!=0 and Goods.trait_of(crate.kind,"burns")>0.: holds[crate.carrier] = crate
	for peer in holds:
		burn[peer] = minf(1.,burn.get(peer,0.)+dt/Goods.trait_of(holds[peer].kind,"burns"))
		if burn[peer]<1.: continue
		hot[peer] = true
		if yard.authority():
			var body: Node3D = yard.body_of(peer)
			if body: yard.run(peer,"drop",[yard._pack(yard.hold_transform(body,holds[peer])),body.global_basis.y.normalized()*3.-body.global_basis.z.normalized()*1.5,true])
			yard.whisper(peer,"Hot! Hot! Somebody else, please")
	for peer in burn.keys():
		if holds.has(peer): continue
		burn[peer] -= dt/COOL
		if burn[peer]<.3: hot.erase(peer)
		if burn[peer]<=0.: burn.erase(peer)


# ---------------------------------------------------------------- crates outside


func _loose(crate: CargoCrate, dt: float) -> void:
	var id := crate.net_id
	var v := crate.linear_velocity
	var down: Vector3 = flight.world.gravity(crate.global_position)
	var bump: float = (v-last[id]-down*dt).length() if last.has(id) else 0.
	var most: float = Goods.trait_of(crate.kind,"bump")
	if most>0. and bump>most: hurt(crate,(bump-most)*Goods.trait_of(crate.kind,"per_bump")+.02)
	var up := -down.normalized()
	if Goods.trait_of(crate.kind,"floats",false) and not flight.world.icy:
		var over: float = flight.ground.agl(crate.global_position)-crate.half()
		var lift := clampf((HOVER+.12*sin(clock*1.3+id)-over)*5.-v.dot(up)*2.6,-6.,9.)
		crate.apply_central_force((up*lift-down-v.slide(up)*.5)*crate.mass)
		v = Vector3.ZERO                    # a balloon bumps into nothing
	elif Goods.trait_of(crate.kind,"hops",false):
		hop[id] = hop.get(id,randf_range(HOP[0],HOP[1]))-dt
		if hop[id]<=0. and v.length()<.3:
			hop[id] = randf_range(HOP[0],HOP[1])
			if not Navigation.is_night(up):
				var side := up.cross(Vector3(randf()-.5,randf()-.5,randf()-.5)).normalized()
				v = up*randf_range(1.5,2.3)*sqrt(down.length()/9.81)+side*randf_range(.4,1.1)
				crate.sleeping = false
				crate.linear_velocity = v
				crate.angular_velocity = up*randf_range(-1.5,1.5)
	last[id] = v


## Sun on film, heat on ice: only once the goods have left their owner.
func _weather(crate: CargoCrate, dt: float) -> void:
	var dark: float = Goods.trait_of(crate.kind,"dark")
	if dark<=0. and not Goods.trait_of(crate.kind,"melts",false): return
	if not flight.launched or not flight.jobs.under_way(): return
	var up: Vector3 = flight.world.up(crate.global_position)
	if Navigation.is_night(up): return
	if dark>0.: hurt(crate,dt/dark)
	elif warm(crate.global_position): hurt(crate,dt/60.)


func warm(p: Vector3) -> bool:
	return not flight.world.icy and [&"dune",&"volcano"].any(func(id): return flight.station.goal_distance(id,p)<Stations.FLAT*3.)


func _calm(crate: CargoCrate, dt: float) -> void:
	var back: float = Goods.trait_of(crate.kind,"calm")
	if back>0. and crate.cond>0. and not fuses.has(crate.net_id): crate.cond = minf(1.,crate.cond+back*dt)


func hurt(crate: CargoCrate, amount: float) -> void:
	if crate.cond<=0. or amount<=0.: return
	crate.cond = maxf(0.,crate.cond-amount)
	if crate.cond<=0. and crate.kind!="dynamite": flight.jobs.spoiled(crate.kind)


# ---------------------------------------------------------------- in the bays


func _bays(dt: float) -> void:
	var touch := -1.
	if flight.landings!=landings:
		landings = flight.landings
		touch = flight.rocket.touchdown
	for body in flight.jobs._bodies():
		if body.broken: continue
		var flying: bool = flight.launched and not body.on_ground and not body.puppet
		var g: float = lerpf(smooth.get(body,1.),body.proper_g,1.-exp(-dt/flight.jobs.G_SMOOTH)) if flying else 1.
		smooth[body] = g
		for row in body.stack.entries:
			var cells := Cargo.contents(row)
			for i in cells.size():
				if not Goods.TABLE.has(cells[i]): continue
				var was: float = Cargo.conditions(row)[i]
				if was<=0.: continue
				var now := was
				var most: float = Goods.trait_of(cells[i],"g",INF)
				if g>most: now -= (g-most)*Goods.trait_of(cells[i],"per_g")*dt*(2. if row.get("door",false) else 1.)
				elif now<1.: now = minf(1.,now+Goods.trait_of(cells[i],"calm")*dt)
				if touch>Goods.trait_of(cells[i],"touch",INF) and body==flight.rocket:
					now -= (touch-Goods.trait_of(cells[i],"touch"))*Goods.trait_of(cells[i],"per_touch")*(2. if row.get("door",false) else 1.)+.05
				if now==was: continue
				Cargo.set_condition(row,i,maxf(0.,now))
				if now>0.: continue
				if cells[i]=="dynamite":
					Cargo.set_slot(row,i,"")
					var at: int = body.stack.entries.find(row)
					blast(body.to_global(body.stack.positions[at]))
					return
				flight.jobs.spoiled(cells[i])
	for body in smooth.keys():
		if not is_instance_valid(body): smooth.erase(body)


## The clock of soup and ice: jobs.gd counts, the goods aboard and outside follow.
func age(left: float) -> void:
	for body in flight.jobs._bodies():
		for row in body.stack.entries:
			var cells := Cargo.contents(row)
			for i in cells.size():
				if Goods.trait_of(cells[i],"clock",false) and Cargo.conditions(row)[i]>left: Cargo.set_condition(row,i,left)
	for id in yard.crates:
		if Goods.trait_of(yard.crates[id].kind,"clock",false): yard.crates[id].cond = minf(yard.crates[id].cond,left)


# ---------------------------------------------------------------- bang


func _off(crate: CargoCrate) -> void:
	var at := crate.global_position
	fuses.erase(crate.net_id)
	yard.remove(crate)
	blast(at)


## Host and Solo: everything near `at` flies, breaks or goes off as well.
func blast(at: Vector3) -> void:
	blasts += 1
	Career.flown()                 # no refund for a rocket somebody blew up on the pad
	flight.jobs.news("blast",[flight.world.planet(at)])
	var up: Vector3 = flight.world.up(at)
	for id in yard.crates:
		var crate: CargoCrate = yard.crates[id]
		var away: Vector3 = crate.global_position-at
		if away.length()>BLAST: continue
		var near := 1.-away.length()/BLAST
		if crate.kind=="dynamite":
			if not fuses.has(id): fuses[id] = FUSE*randf_range(.7,1.4)
		elif Goods.trait_of(crate.kind,"bump")>0.: hurt(crate,1.2*near)
		if crate.carrier==0:
			crate.sleeping = false
			crate.linear_velocity += (away.normalized()+up*.9)*9.*near*minf(1.,80./crate.mass)
			last.erase(id)
	for body in flight.jobs._bodies():
		if body.broken: continue
		var gap := INF
		for i in body.stack.parts.size():
			var part: RocketPart = body.stack.parts[i]
			var local: Vector3 = body.to_local(at)-body.stack.positions[i]
			gap = minf(gap,part.clearance(body.stack.entries[i] if i<body.stack.entries.size() else {},local))
		if gap<WRECK:
			body.impact_speed = maxf(body.impact_speed,16.)
			body._break_up(at)
	flight.jobs.spoiled("dynamite")


## Every machine: fire, noise, and the local Chubz takes off.
func show_blast(at: Vector3) -> void:
	shown += 1
	var up: Vector3 = flight.world.up(at)
	DebrisFx.impact(flight,at,up,.75,18.,false)
	if Navigation.sound: Navigation.sound.boom(at.distance_to(flight.get_viewport().get_camera_3d().global_position) if flight.get_viewport().get_camera_3d() else 0.)
	var body = yard.local_player()
	if not body: return
	var away: Vector3 = yard.torso(body)-at
	if away.length()>BLAST: return
	var near := 1.-away.length()/BLAST
	body.shove += body.level_basis().transposed()*away.slide(up).normalized()*11.*near
	body.toss = 3.+6.*near
