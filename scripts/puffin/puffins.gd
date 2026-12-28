extends Node3D
## Every Puffin of a flight: who sits where, the bays that carry them, the camera behind one and
## the words on the screen. Node name "Puffins".
##
## Online the host keeps the list (who sits, what stands where, bays) and sends it when it changes.
## A moving Puffin belongs to the machine of its driver: that one simulates it and streams the
## pose, the host passes it on. Without a driver the host simulates it.

const Snapshots := preload("res://scripts/net/snapshots.gd")
const World := preload("res://scripts/flight/world.gd")
const POSE_HZ := 20.0
const NEAR := 1.75                    # m from the hull to climb on
const DECK_NEAR := 3.4
const CATCH := 2.3                    # m from the middle of the deck: the winch does the rest
const RENT := 2500.0                  # m around the Polar Cap station
const POST := Vector2(62,10)         # m from the middle of its pad, clear of pipes and lamps
const HARD := 5.0                     # m/s a landing forgives the goods
const BUMP := 7.0                     # m/s that knock a Chubz over

var flight: FlightSession
var list := {}                        # id -> Puffin
var next_id := 1
var bays := {}                        # uid -> {want: bool}
var ready_peers := {}
var me := 1
var riding := -1                      # id of the Puffin this Chubz sits on
var seat := -1
var focus := {}                       # {act, id | uid, text}
var camera := Camera3D.new()
var eyes := false                     # C: through his own eyes
var orbit := Vector2.ZERO
var idle_look := 9.0
var neck := 0.0                       # rad the head is turned in the seat
var heading := Vector3.FORWARD
var hud := CanvasLayer.new()
var prompt := Label.new()
var gauge := preload("res://scripts/puffin/puffin_gauge.gd").new()
var notice := ""
var notice_time := 0.0
var timer := 0.0
var slow := 0.0
var post: Node3D
var keys := true                      # tests switch the keyboard off
var last_sent := ""
var jumps: Array = []                 # host: [seconds, riders] of every landing, for the contracts
var stray := {}
var field := preload("res://scripts/puffin/puffin_field.gd").new()
var tow := preload("res://scripts/puffin/tow.gd").new()


func _ready() -> void:
	name = "Puffins"
	me = Session.me()
	process_physics_priority = 60
	camera.far = 220000
	camera.near = .05
	camera.top_level = true
	camera.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	hud.layer = 22
	hud.set_meta("keep_outside",true)
	add_child(hud)
	field.flight = flight
	field.puffins = self
	add_child(field)
	tow.puffins = self
	tow.flight = flight
	add_child(tow)
	hud.add_child(gauge)
	hud.add_child(prompt)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.add_theme_font_size_override("font_size",26)
	prompt.add_theme_color_override("font_color",Color("#dffcf6"))
	prompt.add_theme_color_override("font_outline_color",Color.BLACK)
	prompt.add_theme_constant_override("outline_size",6)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.offset_top = 120
	prompt.offset_left = -600
	prompt.offset_right = 600
	Session.roster_changed.connect(_roster)
	if Session.is_client(): Session.to_host(self,"puffin_hello",[],8)
	else: _at_home.call_deferred()


## News of the round: a gate was passed.
func gate(n: int) -> void:
	var total: int = field.GATES.size()
	notice = "GO" if n==1 else "FINISH" if n>=total else "%d / %d" % [n,total]
	notice_time = 1.1


## What rides in the cradles, by kind, spoiled goods left out.
func goods() -> Dictionary:
	var out := {}
	for v: Puffin in list.values():
		if v.kind!="" and v.cond>0.0: out[v.kind] = int(out.get(v.kind,0))+1
	return out


## A Puffin stands near enough to come back with it.
func within(p: Vector3) -> bool:
	for v: Puffin in list.values():
		if v.global_position.distance_to(p)<400.0: return true
	return false


## On a seat or on the rope: his hands are taken.
func sits(peer: int) -> bool:
	for v: Puffin in list.values():
		if peer and (peer in v.crew or v.tow==peer): return true
	return false


func host() -> bool:
	return not Session.is_client()


## Own Puffins wait beside the launch pad unless they are in the rocket.
func _at_home() -> void:
	if flight.launched or KryosBase.waking: return
	var aboard := garages().filter(func(g): return g.loaded()).size()
	var way := Basis(Vector3.UP,-.9)
	for i in Career.at_hand()-aboard:
		var p: Vector3 = flight.rocket.global_position+Vector3(-14,0,9)-way.x*2.4*i
		p -= flight.world.up(p)*flight.ground.clearance(p)
		spawn(Transform3D(way,p+Vector3.UP*.2))


func spawn(at: Transform3D, id := -1) -> Puffin:
	var v := Puffin.new()
	v.id = id if id>0 else next_id
	next_id = maxi(next_id,v.id+1)
	v.flight = flight
	list[v.id] = v
	v.transform = at
	flight.add_child(v)
	v.reset_physics_interpolation()
	return v


func remove(v: Puffin) -> void:
	if riding==v.id: _sit(-1,-1)
	list.erase(v.id)
	v.get_parent().remove_child(v)
	v.queue_free()


## Bodies the ground has to follow (launch.gd).
func loose() -> Array:
	return list.values()


func garages() -> Array:
	var out := []
	for g: Garage in get_tree().get_nodes_in_group("chubz_garage"):
		if g.is_inside_tree() and g.is_visible_in_tree() and flight.is_ancestor_of(g): out.append(g)
	return out


func garage(uid: int) -> Garage:
	for g: Garage in garages():
		if g.uid()==uid: return g
	return null


func body_of(peer: int) -> Node3D:
	return flight.cargo.body_of(peer)


func _roster() -> void:
	if not host(): return
	for peer in ready_peers.keys():
		if not Session.players.has(peer): ready_peers.erase(peer)
	for v: Puffin in list.values():
		for i in 3:
			if v.crew[i] and v.crew[i]!=me and not Session.players.has(v.crew[i]): v.crew[i] = 0
		if v.tow and v.tow!=me and not Session.players.has(v.tow): v.tow = 0
	_share()


# ---------------------------------------------------------------- the host decides


func request(kind: String, args := []) -> void:
	if host(): _say(me,run(me,kind,args))
	else: Session.to_host(self,"puffin_ask",[kind,args],32)


@rpc("any_peer","reliable")
func puffin_hello() -> void:
	var peer := Session.caller(self)
	if not Session.players.has(peer): return
	ready_peers[peer] = true
	last_sent = ""
	_share()


@rpc("any_peer","reliable")
func puffin_ask(kind: String, args: Array) -> void:
	var peer := Session.caller(self)
	if not Session.players.has(peer) or args.size()>2 or not args.all(func(a): return a is int or a is float): return
	_say(peer,run(peer,kind,args))


func _say(peer: int, text: String) -> void:
	if text=="": return
	if peer==me:
		notice = text
		notice_time = 2.4
	else: Session.send(rpc_id.bind(peer,"puffin_word",text),40)


@rpc("authority","reliable")
func puffin_word(text: String) -> void:
	notice = text
	notice_time = 2.4


## One wish of one Chubz. Returns "" or the refusal.
func run(peer: int, kind: String, args: Array) -> String:
	var out := ""
	match kind:
		"board": out = _board(peer,int(args[0]),int(args[1]) if args.size()>1 else -1)
		"leave":
			for v: Puffin in list.values():
				var i := v.seat_of(peer)
				if i>=0: v.crew[i] = 0
		"deck": out = _deck(peer,int(args[0]))
		"tow": out = _tow(peer,int(args[0]))
		"untow": _untow(peer)
		"stow": out = _stow(peer,int(args[0]))
		"take": out = _take(peer,int(args[0]))
		"right":
			if list.has(int(args[0])): pass
	_share()
	return out


func _board(peer: int, id: int, wish: int) -> String:
	var v: Puffin = list.get(id)
	if not v: return "It is gone"
	var body := body_of(peer)
	var here := v.seat_of(peer)
	if here<0:
		if not body or body.global_position.distance_to(v.global_position)>(NEAR+1.2)*(2.0 if peer!=me else 1.0): return "Too far away"
		if flight.cargo.carried_by(peer): return "Put the crate into the cradle first"
	var i := wish if wish>=0 else v.crew.find(0)
	if i<0 or i>2 or v.crew[i]!=0: return "All seats are taken" if wish<0 else "Somebody sits there"
	if here>=0: v.crew[here] = 0
	v.crew[i] = peer
	_untow(peer)
	return ""


func _tow(peer: int, id: int) -> String:
	var v: Puffin = list.get(id)
	var body := body_of(peer)
	if not v or not body or sits(peer): return ""
	if v.tow: return "Somebody holds the rope already"
	if flight.social.held(peer)!=tow.ID: return "Put on skis first"
	if flight.cargo.carried_by(peer): return "Your hands are full"
	if body.global_position.distance_to(v.global_position)>4.5*(2.0 if peer!=me else 1.0): return "Too far away"
	v.tow = peer
	return ""


func _untow(peer: int) -> void:
	for v: Puffin in list.values():
		if v.tow==peer: v.tow = 0
	tow.heard.erase(peer)
	tow.shown.erase(peer)


func _stow(peer: int, id: int) -> String:
	var v: Puffin = list.get(id)
	var crate: CargoCrate = flight.cargo.carried_by(peer)
	if not v or not crate: return ""
	if v.kind!="": return "One crate at a time"
	v.kind = crate.kind
	v.cond = crate.cond
	flight.cargo.remove(crate)
	return ""


func _take(peer: int, id: int) -> String:
	var v: Puffin = list.get(id)
	if not v or v.kind=="": return "Nothing there"
	if flight.cargo.carried_by(peer): return "Your hands are full"
	var crate: CargoCrate = flight.cargo.spawn(v.kind,v.global_transform*v.spot("Slot"))
	crate.cond = v.cond
	crate.hold(peer)
	v.kind = ""
	return ""


## The deck of a bay: down when it is up, up with whatever stands on it.
func _deck(_peer: int, uid: int) -> String:
	var g := garage(uid)
	if not g: return "The bay is gone"
	if not calm(g): return "Not while the rocket moves"
	if g.t>0.0 and g.t<1.0:
		g.want = not g.want
		return ""
	if g.want:
		var v := on_deck(g)
		if v and v.rental: return "The rental stays at the Polar Cap"
		if v:
			for i in 3: v.crew[i] = 0
			g.row.towed = [v.kind,v.cond]
			g.winch(v.global_transform)
			Cargo.set_slot(g.row,0,"puffin")
			_weigh(g)
			remove(v)
		g.want = false
		return ""
	var deep := _depth(g)
	if deep>24.0: return "Too high above the ground"
	g.depth = deep
	g.want = true
	return ""


func on_deck(g: Garage) -> Puffin:
	if not g or not g.down(): return null
	for v: Puffin in list.values():
		var p := g.to_local(v.global_position)-g.deck().origin
		if Vector2(p.x,p.z).length()<CATCH and absf(p.y)<1.2 and absf(v.speed)<4.5: return v
	return null


## Height of the slid-out deck over the ground.
func _depth(g: Garage) -> float:
	var p := g.to_global(Vector3(0,Garage.REST,Garage.REACH))
	var up: Vector3 = flight.world.up(p)
	var h: float = flight.ground.clearance(p)
	var ray := PhysicsRayQueryParameters3D.create(p,p-up*40.0,1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit: h = minf(h,(p-hit.position).dot(up))
	return maxf(0.0,h/maxf(.5,g.global_basis.y.normalized().dot(up))-.06)


func _weigh(g: Garage) -> void:
	var body := flight.cargo.vehicle_of(g) as RocketBody
	if body:
		body.stack.refresh_cargo()
		body._update_mass()


## The rocket under this bay stands still.
func calm(g: Garage) -> bool:
	var body := flight.cargo.vehicle_of(g) as RocketBody
	if not body or body.broken: return false
	return not flight.launched or body.on_ground and body.delivered_thrust<=0.0 and body.linear_velocity.length()<1.0


func _bays(dt: float) -> void:
	for g: Garage in garages():
		if g.want and not calm(g): g.want = false      # it leaves without waiting
		if g.t<=0.0 and not g.want:
			if g.solid: g.solid.collision_layer = 0
			g.up_to(0.0)
			continue
		g.harden()
		g.up_to(dt*(1.0 if calm(g) else 5.0))
		g.solid.collision_layer = 16 if g.t>Garage.OUT*.8 and calm(g) else 0
		if host() and g.want and g.down() and g.loaded():
			var towed: Array = g.row.get("towed",["",1.0])
			Cargo.set_slot(g.row,0,"")
			g.row.erase("towed")
			_weigh(g)
			var at := g.global_transform*g.deck()
			var v := spawn(at.orthonormalized()*Transform3D(Basis(Vector3.UP,PI),Vector3(0,.12,0)))
			v.kind = towed[0]
			v.cond = towed[1]
			g.up_to(0.0)
			_share()


# ---------------------------------------------------------------- polar rental


func _rental() -> void:
	if flight.world.icy: return
	var place := Stations.by_id(&"polar")
	var gap := INF
	for pair in flight.cargo.everyone(): gap = minf(gap,flight.station.goal_distance(&"polar",pair[1].global_position))
	gap = minf(gap,flight.station.goal_distance(&"polar",flight.rocket.global_position))
	if gap>RENT:
		if post:
			post.queue_free()
			post = null
		return
	var at := _post_place(place)
	if not post and ResourceLoader.exists("res://assets/models/sites/puffin_post.glb"):
		post = SiteModel.new().build(&"puffin_post",Color("#dfe8ee"))
		flight.add_child(post)
	if post: post.global_transform = at
	if not host(): return
	# One and only one, whatever the crew brought along. Left far away it comes back by itself.
	for old: Puffin in list.values():
		if not old.rental: continue
		if not old.empty() or old.kind!="" or flight.station.goal_distance(&"polar",old.global_position)<RENT: return
		for pair in flight.cargo.everyone():
			if pair[1].global_position.distance_to(old.global_position)<400.0: return
		remove(old)
	var v := spawn(at*Transform3D(Basis(Vector3.UP,.4),Vector3(1.9,.2,0)))
	v.rental = true
	_share()


func _post_place(_place: Dictionary) -> Transform3D:
	var p: Vector3 = field.point(POST.x,POST.y)
	return Transform3D(flight.world.tangent(flight.world.planet(p)),p)


# ---------------------------------------------------------------- state on the wire


## [[id, d, l, r, code of the crate | cond, flags], ...], poses, [[uid, want, t, depth], ...]
func _share() -> void:
	if not host(): return
	_settle()
	if ready_peers.is_empty(): return
	var rows := []
	var poses := []
	for v: Puffin in list.values():
		rows.append([v.id,v.crew[0],v.crew[1],v.crew[2],Cargo.code(v.kind),v.cond,v.rental,v.tow])
		poses.append(v.pack(Snapshots.now()))
	var decks := []
	for g: Garage in garages():
		if g.want or g.t>0.0: decks.append([g.uid(),g.want,g.t,g.depth])
	var text := var_to_str([rows,decks.map(func(d): return [d[0],d[1]])])
	if text==last_sent: return
	last_sent = text
	Session.to_peers(self,ready_peers,"puffin_state",[rows,poses,decks],64+90*rows.size())


@rpc("authority","reliable")
func puffin_state(rows: Array, poses: Array, decks: Array) -> void:
	if not Session.is_client() or not is_inside_tree(): return
	var there := {}
	for i in rows.size():
		var row: Array = rows[i]
		there[row[0]] = true
		var v: Puffin = list.get(row[0])
		if not v:
			v = spawn(Transform3D(Basis(poses[i][2]),flight.world.local(poses[i][1])),row[0])
			v.hear(poses[i])
		if v.crew[0]!=row[1]:
			v.history.clear()
			v.offset = INF
		v.crew = [row[1],row[2],row[3]]
		v.kind = Cargo.KINDS[clampi(row[4],0,Cargo.KINDS.size()-1)]
		v.cond = row[5]
		v.rental = row[6]
		if v.tow!=row[7]:
			tow.heard.erase(v.tow)
			tow.shown.erase(v.tow)
		v.tow = row[7]
	for id in list.keys():
		if not there.has(id): remove(list[id])
	for g: Garage in garages():
		var want := false
		for d in decks:
			if d[0]==g.uid():
				want = d[1]
				g.depth = d[3]
				if absf(g.t-d[2])>.3: g.t = d[2]
		g.want = want
	_settle()


## Host -> everybody, driver -> host: the pose of a moving Puffin.
@rpc("any_peer","unreliable_ordered")
func puffin_drive(id: int, sample: Array) -> void:
	var peer := Session.caller(self)
	var v: Puffin = list.get(id)
	if not v or v.crew[0]!=peer or not _sound(sample): return
	v.hear(sample)
	Session.to_peers(self,ready_peers,"puffin_moves",[id,sample],72,peer)


@rpc("authority","unreliable_ordered")
func puffin_moves(id: int, sample: Array) -> void:
	var v: Puffin = list.get(id)
	if v and not v.mine and v.crew[0]!=me: v.hear(sample)


## Where a skier is, seen from the Puffin that pulls him.
@rpc("any_peer","unreliable_ordered")
func puffin_hold(line: Array) -> void:
	var peer := Session.caller(self)
	if not list.values().any(func(v): return v.tow==peer) or line.size()!=2 or not line[0] is Vector3 or not line[0].is_finite() or not line[1] is bool: return
	tow.heard[peer] = line
	Session.to_peers(self,ready_peers,"puffin_line",[peer,line],40,peer)


@rpc("authority","unreliable_ordered")
func puffin_line(peer: int, line: Array) -> void:
	if peer!=me: tow.heard[peer] = line


static func _sound(s: Array) -> bool:
	return s.size()==7 and s[0] is float and s[1] is PackedFloat64Array and s[1].size()==3 and s[2] is Quaternion and s[2].is_finite() \
		and s[3] is float and s[4] is float and s[5] is int and s[6] is float


func _stream(dt: float) -> void:
	timer += dt
	if not Session.online() or timer<1.0/POSE_HZ: return
	timer = 0.0
	for v: Puffin in list.values():
		if not v.mine or v.freeze: continue
		var sample := v.pack(Snapshots.now())
		if host(): Session.to_peers(self,ready_peers,"puffin_moves",[v.id,sample],72)
		else: Session.to_host(self,"puffin_drive",[v.id,sample],72,false)


## Seats and owners after a change of the list.
func _settle() -> void:
	var mine := -1
	var place := -1
	var rope := -1
	for v: Puffin in list.values():
		if v.tow==me: rope = v.id
		var i := v.seat_of(me)
		if i>=0:
			mine = v.id
			place = i
		var own: bool = v.crew[0]==me or v.crew[0]==0 and host()
		if own!=v.mine: v.drive(own,v.shown_velocity())
	if mine!=riding or place!=seat: _sit(mine,place)
	tow.take(rope)


# ---------------------------------------------------------------- this Chubz


func player() -> CharacterBody3D:
	var b := flight.boarding
	return b.player if b.outside and not b.eva.active and is_instance_valid(b.player) else null


func _sit(id: int, place: int) -> void:
	var was := riding
	var p := player()
	var old: Puffin = list.get(was)
	riding = id
	seat = place
	gauge.vehicle = list.get(id)
	if not p: return
	if id>=0:
		p.puppet = true
		p.collision_layer = 0
		p.suit.seated = true
		p.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
		p.velocity = Vector3.ZERO
		if was<0:
			var v: Puffin = list[id]
			heading = -v.global_basis.z
			orbit = Vector2.ZERO
			camera.global_transform = p.camera.global_transform
		_look()
	elif was>=0: _off(p,old)


## Back on the feet, beside the hull.
func _off(p: CharacterBody3D, v: Puffin) -> void:
	p.puppet = false
	p.collision_layer = 8
	p.suit.seated = false
	p.cargo_hands = []
	p.grips = []
	p.head.rotation.y = 0.0
	neck = 0.0
	p.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_INHERIT
	var at := p.global_position
	var push := Vector3.ZERO
	if v:
		var side := -1.0 if place_left(v) else 1.0
		at = v.global_position+v.global_basis.x*side*1.05
		push = v.linear_velocity if v.mine else v.shown_velocity()
	var up: Vector3 = flight.world.up(at)
	at += up*(maxf(0.0,-flight.ground.clearance(at))+.12)
	stand(p,at,-v.global_basis.z if v else p.global_basis.z*-1.0)
	p.velocity = push*.55+up*(2.0 if push.length()>6.0 else 0.0)
	p.camera.cull_mask = 0xFFFFF & ~p.BODY_LAYER
	p.camera.make_current()


func place_left(v: Puffin) -> bool:
	return v.crew[2]!=0 or seat==1


## Puts the walking Chubz down at a point of the planet, far or near.
func stand(p: CharacterBody3D, at: Vector3, face: Vector3) -> void:
	var b := flight.boarding
	var up: Vector3 = flight.world.up(at)
	if not b.remote and at.distance_to(flight.rocket.global_position)>300.0: b._left_behind()
	if b.remote and is_instance_valid(b.frame):
		b.frame.global_transform = Transform3D(flight.world.tangent(flight.world.planet(at)),at)
		p.position = Vector3.ZERO
	else: p.global_position = at
	var level: Basis = b.frame.global_basis if b.remote and is_instance_valid(b.frame) else Basis()
	var dir := level.transposed()*face.slide(up).normalized()
	p.rotation = Vector3(0,atan2(-dir.x,-dir.z),0)
	p.look_x = 0.0
	p.head.rotation.x = 0.0
	p.reset_physics_interpolation()


func _look() -> void:
	var p := player()
	if not p or riding<0: return
	if eyes: p.camera.make_current()
	else: camera.make_current()


func _input(event: InputEvent) -> void:
	if not keys or flight.mission.open or flight.chart.visible: return
	if (riding>=0 or tow.towing>=0) and event is InputEventMouseMotion and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		if eyes: neck = clampf(neck-event.relative.x*.003,-2.4,2.4)      # the seat turns the body, the head is free
		else:
			orbit.x = clampf(orbit.x-event.relative.x*.003,-2.6,2.6)
			orbit.y = clampf(orbit.y-event.relative.y*.003,-.5,.9)
			idle_look = 0.0
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or event.echo or not event.pressed: return
	var code: int = event.physical_keycode if event.physical_keycode else event.keycode
	if riding>=0:
		match code:
			KEY_F: request("leave")
			KEY_C:
				eyes = not eyes
				_look()
			KEY_Q:
				var v: Puffin = list.get(riding)
				for i in 3:
					var next := (seat+1+i)%3
					if v and v.crew[next]==0:
						request("board",[riding,next])
						break
			KEY_E:
				if focus.get("act","")!="deck": return
				request("deck",[focus.uid])
			KEY_SPACE, KEY_R: pass
			_: return
		get_viewport().set_input_as_handled()
	elif tow.towing>=0:
		if code==KEY_R: request("untow")
		elif code==KEY_C: eyes = not eyes
		else: return
		get_viewport().set_input_as_handled()
	elif code==KEY_R and focus.has("tow"):
		request("tow",[focus.tow])
		get_viewport().set_input_as_handled()
	elif code==KEY_F and focus.has("board") or code==KEY_E and focus.get("act","") in ["deck","stow","take"]:
		if code==KEY_F: request("board",[focus.board])
		elif focus.act=="deck": request("deck",[focus.uid])
		else: request(focus.act,[focus.id])
		get_viewport().set_input_as_handled()


## What the walking (or driving) Chubz could do here: `act` on E, `board` on F. A Puffin on the
## deck offers both.
func _find() -> Dictionary:
	var out := _near()
	var p := player()
	if not tow.worn(p) or riding>=0 or tow.towing>=0 or flight.cargo.carried_by(me): return out
	for v: Puffin in list.values():
		if v.tow or p.global_position.distance_to(v.global_position)>3.4: continue
		out.tow = v.id
		out.text = out.get("text","")+("     " if out.get("text","") else "")+"R   Grab the tow rope"
		break
	return out


func _near() -> Dictionary:
	var p := player()
	if not p or tow.towing>=0: return {}
	var at := p.global_position
	var rider: Puffin = list.get(riding)
	if rider: at = rider.global_position
	var bay := {}
	for g: Garage in garages():
		if not calm(g): continue
		var spot := g.to_global(Vector3(0,Garage.REST,Garage.REACH))
		var up: Vector3 = flight.world.up(at)
		var off := spot-at
		var above := off.dot(up)
		if off.slide(up).length()>DECK_NEAR or above>24.0 or above< -2.0: continue
		if rider and on_deck(g)!=rider: continue
		var text := "E   Lower the deck"
		if g.t>0.0 and g.t<1.0: text = "E   Stop" if false else ""
		elif g.want:
			var there := on_deck(g)
			text = "E   Raise the deck" if not there else "The rental stays here" if there.rental else "E   Take the Puffin aboard"
		elif g.loaded(): text = "E   Lower the Puffin"
		if text=="" : continue
		if not rider and flight.boarding.near_hatch(): continue
		bay = {"act":"deck" if text.begins_with("E") else "","uid":g.uid(),"text":text}
		break
	if rider: return bay
	var best := {}
	var gap := NEAR
	var held: CargoCrate = flight.cargo.carried_by(me)
	for v: Puffin in list.values():
		var q := v.to_local(at)
		var d := Vector2(maxf(0.0,absf(q.x)-.6),maxf(0.0,absf(q.z)-1.15)).length()
		if d>=gap or absf(q.y)>1.6: continue
		gap = d
		if held:
			best = {"act":"stow","id":v.id,"text":"E   Put it into the cradle"} if v.kind=="" else {}
		elif v.kind!="" and q.z>.35: best = {"act":"take","id":v.id,"text":"E   Take the %s" % Cargo.TITLE[v.kind].to_lower()}
		else: best = {"act":"board" if v.crew.has(0) else "","id":v.id,"text":""}
		if not held:
			if v.crew.has(0):
				best.board = v.id
				var sit := "F   %s" % ("Drive the Puffin" if v.crew[0]==0 else "Climb on")
				best.text = sit if best.text=="" else sit+"     "+best.text
			elif best.text=="": best.text = "The Puffin is full"
	if bay.is_empty() or best.get("act","")=="stow": return best
	if best.has("board"):
		bay.board = best.board
		bay.text = "F   %s     %s" % ["Drive the Puffin" if list[best.board].crew[0]==0 else "Climb on",bay.text]
	return bay


func _physics_process(dt: float) -> void:
	notice_time = maxf(0.0,notice_time-dt)
	_bays(dt)
	var icy: bool = flight.world.icy
	if stray.get("icy",icy)!=icy and host():
		for v in list.values(): remove(v)     # another world: whatever stood outside stays there
		_share()
	stray.icy = icy
	for v: Puffin in list.values():
		if v.mine:
			if v.crew[0]==me and riding==v.id: _keys(v)
			elif v.crew[0]==0:
				v.gas = 0.0
				v.steer = 0.0
				v.boost = false
				v.wide = false
			if v.still>1.0 and not v.freeze: v.freeze = true
			elif v.freeze and not v.empty(): v.freeze = false
		else: v.follow(dt)
		if v.air>0.0: v.flew = v.air
		elif v.flew>0.0:
			if v.flew>.3: _landed(v,v.flew)
			v.flew = 0.0
		var tracks = flight.get("tracks")
		if tracks: tracks.trail(v.id,v.global_transform,1.1,v.air<.1)
		_bump(v)
	_stream(dt)
	slow -= dt
	if slow<=0.0:
		slow = 1.0
		_rental()
	focus = _find()


func _keys(v: Puffin) -> void:
	if not keys: return
	var free: bool = not flight.chart.visible and not flight.mission.open and not (flight.people and flight.people.talking())
	v.gas = flight._axis(KEY_W,KEY_S) if free else 0.0
	v.steer = flight._axis(KEY_D,KEY_A) if free else 0.0
	v.wide = free and Input.is_physical_key_pressed(KEY_SPACE)
	v.boost = free and Input.is_physical_key_pressed(KEY_SHIFT)


func _landed(v: Puffin, seconds: float) -> void:
	if not host(): return
	jumps.append([seconds,v.riders()])
	var g := 11.0 if not flight.world.icy else 2.1
	var hit := minf(seconds,6.0)*g*.5
	if v.kind!="" and hit>HARD:
		v.cond = maxf(0.0,v.cond-(hit-HARD)*Goods.trait_of(v.kind,"per_bump")*.35)
		if v.cond<=0.0: flight.jobs.spoiled(v.kind)
		if v.kind=="dynamite" and v.cond<=0.0:
			v.kind = ""
			flight.cargo.care.blast(v.global_position)
		last_sent = ""
		_share()


## Every machine looks after its own Chubz: a fast hull sends him flying.
func _bump(v: Puffin) -> void:
	var p := player()
	if not p or riding>=0 or tow.towing==v.id or absf(v.speed)+v.slip<BUMP: return
	var q := v.to_local(p.global_position)
	if absf(q.x)>.85 or absf(q.z)>1.4 or q.y< -.8 or q.y>1.1: return
	if p.toss>0.0 or p.velocity.length()>25.0: return
	var way := (v.linear_velocity if v.mine else v.shown_velocity()).limit_length(30.0)
	var level: Basis = p.level_basis()
	p.toss = 5.5
	p.shove = level.transposed()*(way*.55+v.global_basis.x*signf(q.x)*4.0)


func _process(dt: float) -> void:
	for v: Puffin in list.values():
		_crate(v)
		for i in 3:
			if v.crew[i] and v.crew[i]!=me: _seat(body_of(v.crew[i]),v,i)
	_walkers()
	var v: Puffin = list.get(riding)
	var p := player()
	gauge.visible = v!=null and p!=null
	if v and p:
		_seat(p,v,seat)
		p.head.rotation.y = neck if eyes else 0.0
		flight.boarding.label.text = ""
		if not eyes: _chase(v,dt)
	var text: String = focus.get("text","")
	if v:
		var line := "W / S   Go, back     A / D   Turn     Space   Slide     Shift   Boost" if seat==0 else "Q   Change seats"
		if idle_hint>0.0:
			idle_hint -= dt
			text = (text+"\n" if text else "")+line+"\nF   Get off     C   Camera"
	else: idle_hint = 7.0
	if tow.towing>=0 and p:
		flight.boarding.label.text = ""
		if tow.hint>0.0: text = "A / D   Swing     Space   Jump     R   Let go     C   Camera"
	if notice_time>0.0: text = notice+("\n"+text if text else "")
	if not _may(): text = ""
	prompt.text = text
	prompt.visible = text!=""


var idle_hint := 7.0


func _may() -> bool:
	return player()!=null and not flight.mission.open and not flight.chart.visible and not (flight.people and flight.people.talking())


## A Chubz on his seat, on every screen alike.
func _seat(body: Node3D, v: Puffin, i: int) -> void:
	if not body: return
	var hull := v.get_global_transform_interpolated()
	var spot := hull*v.model.transform*v.spot("Seat%d" % i)
	var s := .5
	body.global_transform = Transform3D(spot.basis.orthonormalized().scaled_local(Vector3.ONE*s),spot.origin-spot.basis.y.normalized()*SIT)
	body.suit.seated = true
	body.set("velocity",Vector3.ZERO)
	if body.has_method("equip"): body.swimming = false
	if i==0 and v.part("Bars"):
		var bars := hull*v.model.transform*v.spot("Bars")
		hold(body,bars*Vector3(.2,.17,.05),bars*Vector3(-.2,.17,.05),body.global_transform)
	elif i>0:
		# A passenger holds on only while he has nothing better to do with his hands.
		if flight.social.chosen(v.crew[i])!=0 or body.action!=0:
			body.cargo_hands = []
			body.grips = []
			return
		var grip := spot*Vector3(0,.12,-.3)
		hold(body,grip+spot.basis.x*.17,grip-spot.basis.x*.17,body.global_transform)


## m/s of whoever sits on a Puffin: what he throws takes it along.
func pace_of(peer: int) -> Vector3:
	for v: Puffin in list.values():
		if v.seat_of(peer)>=0: return v.linear_velocity if v.mine else v.shown_velocity()
	return Vector3.ZERO


func passenger(peer: int) -> bool:
	for v: Puffin in list.values():
		if v.seat_of(peer)>0: return true
	return false


func mates(a: int, b: int) -> bool:
	for v: Puffin in list.values():
		if v.seat_of(a)>=0 and v.seat_of(b)>=0: return true
	return false


## Both hands on something that moves with the body. Kept in the body's own frame: a point of the
## world is a tick old when the arms reach for it, and at 30 m/s they shook half a metre.
func hold(body: Node3D, right: Vector3, left: Vector3, pose: Transform3D) -> void:
	var back := pose.affine_inverse()
	body.cargo_hands = [right,left]
	body.grips = [back*right,back*left]


const SIT := .30                      # m from the seat down to the soles' height


## Avatars that got off stand up again.
func _walkers() -> void:
	var seated := {}
	for v: Puffin in list.values():
		for peer in v.crew: seated[peer] = true
	for peer in stray.get("seated",{}):
		if not seated.has(peer) and peer!=me and peer!=0:
			var body := body_of(peer)
			if body:
				body.suit.seated = false
				body.cargo_hands = []
				body.grips = []
				body.transform = Transform3D(Basis.from_scale(Vector3.ONE*.5),Vector3.ZERO)      # his own frame carries him again
	stray.seated = seated


func _crate(v: Puffin) -> void:
	var box: Node3D = v.get_node_or_null("Crate")
	if box and box.get_meta("kind")!=v.kind:
		v.remove_child(box)
		box.queue_free()
		box = null
	if v.kind!="" and not box:
		box = Cargo.crate_model(v.kind)
		box.name = "Crate"
		box.set_meta("kind",v.kind)
		v.add_child(box)
	if box: box.transform = v.model.transform*v.spot("Slot")


## Behind it, a little late: the nose swings first, the view follows the motion.
func _chase(v: Puffin, dt: float) -> void:
	var hull := v.get_global_transform_interpolated()
	chase(hull.origin,-hull.basis.z,v.linear_velocity if v.mine else v.shown_velocity(),absf(v.speed),v.burning,4.3,dt)


## The same view for a skier on the rope (tow.gd).
func chase(origin: Vector3, ahead: Vector3, way: Vector3, pace: float, burning: bool, reach: float, dt: float) -> void:
	var up: Vector3 = flight.world.up(origin)
	var nose := ahead.slide(up).normalized()
	var goal := nose
	var flat := way.slide(up)
	if flat.length()>5.0:
		# The view turns with the nose. Only a real drift holds it back towards the motion, so that
		# the hull is seen swinging round.
		var ahead_by := flat.dot(nose)
		var loose := maxf(smoothstep(5.0,14.0,(flat-nose*ahead_by).length()),float(ahead_by< -11.0))
		goal = nose.lerp(flat.normalized(),.6*loose)
		goal = goal.normalized() if goal.length()>.15 else flat.normalized()
	heading = heading.slide(up).normalized().slerp(goal,1.0-exp(-9.0*dt)).normalized() if heading.slide(up).length()>.1 and heading.slide(up).normalized().dot(goal)>-.98 else goal
	idle_look += dt
	if idle_look>1.6: orbit = orbit.lerp(Vector2.ZERO,1.0-exp(-2.5*dt))
	var fast := clampf(pace/50.0,0.0,1.0)
	var back := heading.rotated(up,orbit.x)
	var side := back.cross(up).normalized()
	var tall := clampf(.30+orbit.y,-.1,1.2)
	var arm := (back*-cos(tall)+up*sin(tall))*(reach+1.5*fast)
	var from := origin+up*.85
	var at := from+arm
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,at,1))
	if hit and not hit.collider.is_in_group("chubz_kicker") and not hit.collider.get_parent().is_in_group("chubz_kicker"): at = from+arm*clampf((hit.position-from).length()/arm.length()*.92,.2,1.0)
	at += up*maxf(0.0,.45-flight.ground.clearance(at))
	camera.global_transform = Transform3D(Basis.looking_at((from+back*1.6-at).normalized(),up),at)
	camera.fov = lerpf(camera.fov,72.0+20.0*fast+(6.0 if burning else 0.0),1.0-exp(-4.0*dt))
