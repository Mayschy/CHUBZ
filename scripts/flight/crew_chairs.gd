extends Node3D
## v0.0.40: the jump seats on the J-1 crew rails. Every unbroken column of rail sections carries
## one chair. W / S drive it along the hull, A / D swing it around, E repairs or climbs into a
## crew module. The sitter is strapped in: he goes wherever the section under him goes, also away
## with a dropped stage (crew_watch.gd). Only the looks live in scripts/parts/crew_chair.gd.
##
## A chair is a seat of kind "chair" like any pod (seats.gd, flight_net.gd). Whoever sits in it
## moves it and sends its place; the host passes that on and closes the hoods.
##
## v0.0.41: the pilot may ride too, alone or as the host: in flight a tap on E takes him out while
## the engines rest, E takes him back, and heat or the ground do it for him. His cockpit stays his,
## everything it does is locked meanwhile (launch.gd eva_busy), an autopilot waits for him.

const Seats = preload("res://scripts/flight/seats.gd")
const Chubz = preload("res://scripts/chubz/chubz.gd")
const Hull = preload("res://scripts/flight/eva_hull.gd")
const Wall = preload("res://scripts/flight/chair_wall.gd")
const Spray = preload("res://scripts/social/spray.gd")
const BODY_LAYER := 1 << 19        # the sitter's own body, hidden from his own eyes
const CLIMB := 1.9                 # m/s along the rail
const SWING := .95                 # rad/s around the hull
const END := .28                   # m the carriage keeps from the end of the track
const CLOSE_AT := 100.0            # degrees of the hottest part: the hood comes down
const OPEN_AT := 80.0
const HOOD_TIME := .8
const LINK := 3.2                  # m between a chair and the module it can be left for
const EYE := .68
const YAW := 1.9
const PITCH := Vector2(-1.35,1.25)
const SEND := 1./20.
const TAP := 280                   # ms: a short E is the way out, a long one rolls the ship
const HOME_AGL := 2000.0           # m: falling below this the pilot is back in his seat

var flight
var list: Array = []               # see _column()
var active := false                # first person from the local chair
var camera := Camera3D.new()
var look := Vector2(0,-.1)
var view := Vector2(0,-.1)
var speed := Vector2.ZERO          # along, around
var hidden := false                # the instruments, while he looks through his own eyes
var stopped := ""                  # what stands in the way
var sent := 0.0
var told := 0.0
var clock := 0.0
var ui := CanvasLayer.new()
var hint: Label
var home := -1                     # the cockpit that waits for the local pilot
var kept := ""                     # and what its autopilot was doing
var pressed_at := 0
var offered := 0.0
## Test hook: Vector2(around, along) instead of the keys.
var test_drive: Variant = null
var test_heat := -1.0


func _ready() -> void:
	name = "Chairs"
	process_priority = -9             # with cockpit_view: before launch.gd reads the camera
	Seats.riding.clear()
	for row in RocketStack.chair_rows(flight.rocket.stack.entries):
		_column(row)
		for part in flight.rocket.stack.entries:
			if int(part.uid) in row.sections: part.seat = int(part.uid)==row.uid
	camera.near = .03
	camera.far = 220000
	camera.fov = 76
	camera.cull_mask = 0xFFFFF & ~BODY_LAYER
	camera.top_level = true
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	ui.layer = 7
	add_child(ui)
	hint = Label.new()
	ui.add_child(hint)
	hint.add_theme_font_size_override("font_size",20)
	hint.add_theme_font_override("font",SetDressing.font("bold"))
	hint.add_theme_color_override("font_outline_color",Color("#071823"))
	hint.add_theme_constant_override("outline_size",7)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hint.offset_left = -520
	hint.offset_right = 520
	hint.offset_top = 222
	hint.hide()
	flight.boarding.seat_changed.connect(_seated)
	flight.boarding.disembarking.connect(_seated)
	_seated()


func _exit_tree() -> void:
	Seats.riding.clear()


## uid: the seat (its lowest section at the start). section, y: where the carriage stands, m from
## the middle of that section. angle: around the hull. closed: the hood is wanted down.
func _column(row: Dictionary) -> void:
	var c := {"uid": int(row.uid),"sections": row.sections,"section": int(row.sections[0]),"y": -.95+END,"angle": 0.0,"reach": 0.0,
		"hood": 0.0,"closed": false,"work": 0,"goal": [],"body": null,"index": -1,"chair": CrewChair.new(),"person": null,"radius": .68,"spray": null,"wall": preload("res://scripts/flight/chair_wall.gd").new()}
	var chair: CrewChair = c.chair
	chair.top_level = true
	chair.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_find(c)
	c.radius = _hull(c)
	c.reach = CrewChair.min_reach(c.radius)
	chair.radius = c.radius
	add_child(chair.build())
	add_child(c.wall)
	list.append(c)
	_publish(c)


## Body and row of the section under the carriage, looked up again after every separation.
func _find(c: Dictionary) -> bool:
	if is_instance_valid(c.body) and c.index>=0 and c.index<c.body.stack.entries.size() and int(c.body.stack.entries[c.index].uid)==c.section: return true
	c.body = null
	c.index = -1
	for body in flight.boarding.all_bodies():
		if not is_instance_valid(body) or body.stack==null: continue
		for i in body.stack.entries.size():
			if int(body.stack.entries[i].uid)==c.section:
				c.body = body
				c.index = i
				return true
	return false


## Radius of the hull that carries the rail.
func _hull(c: Dictionary) -> float:
	if c.index<0: return .68
	var stack: RocketStack = c.body.stack
	var row: Dictionary = stack.entries[c.index]
	var foot: Vector3 = stack.positions[c.index]-RocketPart.orientation(row).x*CrewChair.OFFSET
	var best := .68
	var gap := INF
	for i in stack.parts.size():
		if String(stack.parts[i].id) in RocketPart.RADIAL or RocketPart.lying(stack.entries[i]): continue
		var p: Vector3 = stack.positions[i]
		if absf(foot.y-p.y)>stack.parts[i].height*.5+.95: continue
		var off := absf(Vector2(foot.x-p.x,foot.z-p.z).length()-stack.parts[i].radius)
		if off<gap:
			gap = off
			best = stack.parts[i].radius
	return best


func of(uid: int) -> Dictionary:
	for c in list:
		if c.uid==uid: return c
	return {}


func mine() -> Dictionary:
	return of(flight.boarding.seat_uid) if flight.boarding.seat==Seats.CHAIR else {}


func sitter(c: Dictionary) -> int:
	if not flight.net: return Session.me() if mine().get("uid",-2)==c.uid else 0
	var peer: int = flight.net.seats.get(c.uid,0)
	return 0 if flight.net.eva_crew.has(peer) else peer      # out on the cable


# ---------------------------------------------------------------- where it stands, in the body


## The track at the carriage: +x out from the hull, +y up the rocket.
func track(c: Dictionary) -> Transform3D:
	var stack: RocketStack = c.body.stack
	return Transform3D(Basis(Vector3.UP,float(stack.entries[c.index].turn)*PI/2),stack.positions[c.index]+Vector3.UP*c.y)


## Soles of the sitter in the body, -Z at the hull.
func seat_local(c: Dictionary) -> Transform3D:
	return track(c)*c.chair.seat_transform()


## Belt of the sitter in the scene: what he can reach is measured from here.
func belt(c: Dictionary) -> Vector3:
	return c.body.global_transform*(seat_local(c)*Vector3(0,.45,0)) if _find(c) else Vector3.INF


func _publish(c: Dictionary) -> void:
	var at := seat_local(c) if c.index>=0 else Transform3D.IDENTITY
	Seats.riding[c.uid] = {"section": c.section,"local": at*Vector3(0,.45,0),"out": at.basis.z.normalized()}


## Lowest and highest place of the carriage on the unbroken track, m up the body.
func _ends(c: Dictionary) -> Vector2:
	var stack: RocketStack = c.body.stack
	var at := {}
	for i in stack.entries.size():
		if int(stack.entries[i].uid) in c.sections: at[int(stack.entries[i].uid)] = stack.positions[i].y
	var here: int = c.sections.find(c.section)
	var low := here
	var high := here
	while low>0 and at.has(c.sections[low-1]): low -= 1
	while high<c.sections.size()-1 and at.has(c.sections[high+1]): high += 1
	return Vector2(at[c.sections[low]]-.95+END,at[c.sections[high]]+.95-END)


## What the arm can hit: [angle, half width as an angle, outer edge from the axis, bottom, top, title, core].
func _walls(c: Dictionary) -> Array:
	var body: RocketBody = c.body
	var stack: RocketStack = body.stack
	var frame := track(c)
	frame.origin.y = 0
	var pivot := frame*Vector3(-(c.radius+CrewChair.OFFSET),0,0)
	var turn := frame.basis.inverse()
	var out := []
	for i in stack.parts.size():
		var part: RocketPart = stack.parts[i]
		var id := String(part.id)
		if id=="crew_rail": continue
		var p: Vector3 = turn*(stack.positions[i]-pivot)
		var d := Vector2(p.x,p.z).length()
		var size: Array = Hull.RADIAL.get(id,[])
		var wide: float = size[1] if size else part.radius
		var half: float = size[2] if size else part.height*.5
		var edge: float = d+(size[0] if size else part.radius)
		if part.is_leg() and body.gear_down:
			var open: Array = Hull.OPEN_LEGS[id]
			edge = maxf(edge,d+open[0])
			out.append([atan2(-p.z,p.x),asin(clampf((open[1]+.12)/d,0,1)),edge,p.y+open[2],p.y+open[3],part.title,false])
			continue
		if RocketPart.lying(stack.entries[i]):
			out.append([atan2(-p.z,p.x),asin(clampf((part.radius+.12)/maxf(d-part.height*.5,.1),0,1)),d+part.height*.5,p.y-part.radius,p.y+part.radius,part.title,false])
			continue
		if d<.05: out.append([0.,PI,part.radius,p.y-half,p.y+half,part.title,true])
		elif edge>c.radius+.30: out.append([atan2(-p.z,p.x),asin(clampf((wide+.12)/d,0,1)),edge,p.y-half,p.y+half,part.title,false])
	return out


## [free from, free to, reach of the seat, name of what is in the way] with the carriage at `h`.
func _room(c: Dictionary, h: float, angle: float, walls: Array) -> Array:
	var from := -CrewChair.MOST
	var to := CrewChair.MOST
	var reach := CrewChair.min_reach(c.radius)
	var what := ""
	var boom := h+CrewChair.BOOM_Y
	for w in walls:
		var edge: float = w[2]
		if edge>c.radius+.30 and w[3]<boom+.13 and w[4]>boom-.13:
			if w[6] or absf(w[0])<w[1]:
				from = 1.
				to = -1.
				what = w[5]
			elif w[0]>0 and w[0]-w[1]<to: to = w[0]-w[1]
			elif w[0]<0 and w[0]+w[1]>from: from = w[0]+w[1]
		if w[3]<h+1.05 and w[4]>h-.45:
			var near: float = w[1]+asin(clampf(.75/reach,0,1))
			if w[6] or absf(wrapf(w[0]-angle,-PI,PI))<near: reach = maxf(reach,edge+.72)
	return [from,to,reach,what]


## One step of the local sitter. wish: x around (+ = D), y along (+ = W).
func drive(c: Dictionary, wish: Vector2, dt: float) -> void:
	if not _find(c): return
	speed = speed.lerp(Vector2(wish.x*SWING,wish.y*CLIMB),1.-exp(-7.*dt))
	stopped = ""
	var stack: RocketStack = c.body.stack
	var ends := _ends(c)
	var walls := _walls(c)
	var h: float = stack.positions[c.index].y+c.y
	var next := clampf(h+speed.y*dt,ends.x,ends.y)
	if next!=h+speed.y*dt: speed.y = 0
	if next<h and _underfoot(c,next):
		next = h
		speed.y = 0
		stopped = "Somebody stands under the seat"
	var here := _room(c,h,c.angle,walls)
	var there := _room(c,next,c.angle,walls)
	if next!=h and (c.angle<there[0] or c.angle>there[1]) and c.angle>=here[0] and c.angle<=here[1]:
		next = h
		speed.y = 0
		there = here
		if wish.y!=0: stopped = "Something is in the way: swing back first"
	var turned: float = c.angle+speed.x*dt
	var limited: float = clampf(turned,there[0],there[1]) if there[0]<=there[1] else c.angle
	if limited!=turned:
		speed.x = 0
		if wish.x!=0 and absf(limited)<CrewChair.MOST-.01: stopped = "Something is in the way: go around it, higher or lower"
	c.angle = move_toward(c.angle,limited,SWING*2.*dt)
	c.reach = lerpf(c.reach,there[2],1.-exp(-9.*dt))
	_stand(c,next)


## Somebody on foot where the seat would come down on him.
func _underfoot(c: Dictionary, h: float) -> bool:
	var frame: Transform3D = c.body.global_transform*seat_local(c)
	for body in walkers():
		var p: Vector3 = frame.affine_inverse()*body.global_position
		p.y += c.body.stack.positions[c.index].y+c.y-h
		if Vector2(p.x,p.z).length()<Wall.SEAT+.25 and p.y<.2 and p.y>-1.05: return true
	return false


## Everybody on foot this machine knows of.
func walkers() -> Array:
	var out := []
	var b = flight.boarding
	if b.outside and not b.eva.active and is_instance_valid(b.player): out.append(b.player)
	if flight.net:
		for a in flight.net.avatars.avatars.values():
			if a.outside and not a.has("rail"): out.append(a.body)
	return out


func _stand(c: Dictionary, h: float) -> void:
	var stack: RocketStack = c.body.stack
	var best: int = c.index
	for i in stack.entries.size():
		if int(stack.entries[i].uid) in c.sections and absf(stack.positions[i].y-h)<absf(stack.positions[best].y-h)-.01: best = i
	c.index = best
	c.section = int(stack.entries[best].uid)
	c.y = h-stack.positions[best].y


# ---------------------------------------------------------------- in and out


func _pods(c: Dictionary) -> Array:
	var out := []
	if not flight.net or not _find(c): return out
	var h: float = c.body.stack.positions[c.index].y+c.y
	for hatch in flight.boarding.hatches():
		if hatch.kind!=Seats.PASSENGER or hatch.body!=c.body: continue
		var part: RocketPart = c.body.stack.parts[hatch.index]
		if absf(hatch.local.y-h)<part.half(c.body.stack.entries[hatch.index])+LINK: out.append(int(hatch.uid))
	return out


func _open(uid: int) -> bool:
	return not (flight.net and flight.net.seats.has(uid)) and flight.jobs.seat_uid!=uid


## The module seat the local sitter may climb into from here, -1 without one.
func way_in() -> int:
	var c := mine()
	if c.is_empty() or c.hood>.5: return -1
	for uid in _pods(c):
		if _open(uid): return uid
	return -1


## The free chair that can come up to the local module seat, -1 without one.
func way_out() -> int:
	var b = flight.boarding
	if not flight.net or b.outside or b.seat!=Seats.PASSENGER or flight.cabin.walking(): return -1
	for c in list:
		if not _open(c.uid) or c.closed or not _find(c): continue
		var where := Seats.locate(b.all_bodies(),b.seat_uid)
		if where.is_empty() or where.body!=c.body: return -1
		var ends := _ends(c)
		var part: RocketPart = c.body.stack.parts[where.index]
		var y: float = c.body.stack.positions[where.index].y
		if y+part.height*.5+LINK>ends.x and y-part.height*.5-LINK<ends.y: return c.uid
	return -1


# ---------------------------------------------------------------- the pilot goes out himself


## The local pilot sits in a chair (or hangs beside it) and his cockpit is empty.
func pilot_out() -> bool:
	if not flight or Session.is_client(): return false
	return home>=0 or not flight.net and flight.boarding.seat==Seats.CHAIR


## Host: the empty cockpit still belongs to somebody else than `peer`.
func keeps(uid: int, peer: int) -> bool:
	return home>=0 and uid==home and peer!=Session.me()


func _cockpit() -> int:
	for h in flight.boarding.hatches():
		if h.kind==Seats.PILOT: return h.uid
	return -1


## Hot, or the ground comes closer: no time for a ride.
func _late(c: Dictionary) -> bool:
	var b: RocketBody = flight.rocket
	if b.on_ground or not flight.launched: return false
	return c.closed or b.broken or b.linear_velocity.dot(b.up())<-1. and flight.ground.agl(b.position)<HOME_AGL


## The chair that would come up to the cockpit now, -1 without one.
func pilot_way() -> int:
	var b = flight.boarding
	if b.outside or b.seat!=Seats.PILOT or Session.is_client() or not flight.launched or flight.rocket.on_ground or flight.rocket.broken: return -1
	if flight.rocket.throttle>0. or flight.rocket.delivered_thrust>0. or flight.throttle_command>0. or flight.ignite_wait.running(): return -1
	if ["Brake","descent","Descend","approach","Retro","Capture","Insert","Rendezvous","Deorbit","Clear"].any(func(word): return word in flight.pilot.mode): return -1
	var h: float = flight.rocket.stack.positions[flight.rocket.stack.parts.find(RocketStack.CAPSULE)].y
	var best := -1
	var gap := INF
	for c in list:
		if not _open(c.uid) or not _find(c) or c.body!=flight.rocket or _late(c) or c.hood>.5: continue
		var d := absf(flight.rocket.stack.positions[c.index].y+c.y-h)
		if d<gap:
			gap = d
			best = c.uid
	return best


## He leaves `kind` for a seat of kind `to`: a chair keeps the cockpit for him.
func leaves(uid: int, kind: String, to: String) -> void:
	if kind!=Seats.PILOT or to!=Seats.CHAIR or Session.is_client(): return
	home = uid
	if flight.pilot.mode!="": kept = flight.pilot.mode


func ride(uid: int) -> void:
	leaves(flight.boarding.seat_uid,flight.boarding.seat,Seats.CHAIR)
	if flight.net: flight.net.request_seat(uid)
	else: flight.boarding.enter_seat(uid,Seats.CHAIR)


## Back into the cockpit.
func return_home(why := "") -> void:
	var uid := home if home>=0 else _cockpit()
	if uid<0: return
	if flight.boarding.eva.active:
		if flight.net: flight.net.request_eva(false)
		else: flight.boarding.eva.finish(flight.boarding)
	if flight.net: flight.net.request_seat(uid)
	else: flight.boarding.enter_seat(uid,Seats.PILOT)
	if why!="": flight.social.note(why)


## After every change of seats: is the pilot home, or on foot?
func _account() -> void:
	var b = flight.boarding
	if b.seat==Seats.PILOT:
		if kept!="" and flight.launched and not flight.rocket.on_ground and flight.pilot.mode=="":
			flight.pilot.mode = kept
			if "last_v" in flight.pilot: flight.pilot.last_v = Vector3.ZERO      # it measures drag between two steps
			flight.social.note("Autopilot continues")
		home = -1
		kept = ""
	elif b.outside and not b.eva.active or b.seat==Seats.PASSENGER:
		home = -1
		kept = ""


## Where somebody stands who gets off on the pad.
func step_off(c: Dictionary) -> Vector3:
	var at: Transform3D = c.body.global_transform*seat_local(c)
	var spot := at*Vector3(0,.4,1.05)
	var ray := PhysicsRayQueryParameters3D.create(spot,spot+Vector3.DOWN*60.,1|2|4|16)
	ray.exclude = [c.body.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.position+Vector3.UP*.02 if hit else Vector3(spot.x,flight.ground.elevation_at(spot)+.05,spot.z)


func _seated() -> void:
	_account()
	var c := mine()
	speed = Vector2.ZERO
	if c.is_empty():
		if active:
			active = false
			_clear_view(false)
			if camera.is_current(): flight.camera.make_current()
			if flight.boarding.outside or flight.boarding.seat!="": Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not active:
		view = Vector2(0,-.1)
		look = view
		_first_person(true)


func _first_person(on: bool) -> void:
	active = on
	_clear_view(on)
	if on: camera.make_current()
	else:
		flight.camera.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The big instruments belong to the pilot. From the chair they would cover the hull.
func _clear_view(on: bool) -> void:
	if on:
		if flight.hud.visible:
			flight.hud.hide()
			hidden = true
	elif hidden:
		hidden = false
		flight.hud.show()           # on foot its whole layer is away


## I from the chair: his own eyes, or the camera beside the rocket.
func toggle() -> void:
	if not mine().is_empty(): _first_person(not active)


func busy() -> bool:
	return Navigation.page!="" or flight.chart.visible or flight.mission.open


func _input(event: InputEvent) -> void:
	if active and not busy() and event is InputEventMouseMotion and not flight.social.wheel:
		var amount: float = [.0015,.003,.005,.008][Navigation.options.sensitivity]
		view.x = clampf(view.x-event.relative.x*amount,-YAW,YAW)
		view.y = clampf(view.y-event.relative.y*amount*(-1 if Navigation.options.invert else 1),PITCH.x,PITCH.y)
		return
	if not event is InputEventKey or event.echo or event.physical_keycode!=KEY_E or busy() or flight.boarding.outside: return
	if flight.people.talking() or flight.people.latch.addressed(): return      # docked: E talks to Latch
	if flight.boarding.seat==Seats.PILOT:
		# The same key rolls the ship, so only a short tap is the way out.
		if event.pressed: pressed_at = Time.get_ticks_msec()
		elif Time.get_ticks_msec()-pressed_at<TAP and pilot_way()>=0: ride(pilot_way())
		return
	if not event.pressed: return
	if pilot_out():
		get_viewport().set_input_as_handled()
		pressed_at = -TAP              # letting go of this key is no tap
		return_home()
		return
	if not flight.net: return
	var uid := way_in()
	if uid<0: uid = way_out()
	if uid<0: return
	get_viewport().set_input_as_handled()
	flight.net.request_seat(uid)


# ---------------------------------------------------------------- the net


## Host: a guest moved his chair (Session.scene_call_fast).
func chair_pose(uid: int, section: int, y: float, angle: float, work: int) -> void:
	var peer := Session.caller(self)
	if peer==0 or flight.net.seats.get(uid,0)!=peer or not is_finite(y) or not is_finite(angle): return
	_place(uid,section,y,angle,work)
	Session.to_peers(self,flight.net.ready_peers,"chair_at",[uid,section,y,angle,work],24,peer)


@rpc("authority","unreliable_ordered")
func chair_at(uid: int, section: int, y: float, angle: float, work: int) -> void:
	_place(uid,section,y,angle,work)


func _place(uid: int, section: int, y: float, angle: float, work: int) -> void:
	var c := of(uid)
	if c.is_empty() or not section in c.sections: return
	c.goal = [section,clampf(y,-.95,.95),clampf(angle,-CrewChair.MOST,CrewChair.MOST)]
	c.work = work


## Every chair once a second and whenever a hood moves: for whoever came late or missed it.
@rpc("authority","reliable")
func chairs_are(rows: Array) -> void:
	for row in rows:
		var c := of(int(row[0]))
		if c.is_empty(): continue
		c.closed = bool(row[4])
		if sitter(c)!=Session.me(): _place(row[0],row[1],row[2],row[3],int(row[5]))


func _tell() -> void:
	told = 1.
	Session.to_peers(self,flight.net.ready_peers,"chairs_are",[list.map(func(c): return [c.uid,c.section,snappedf(c.y,.001),snappedf(c.angle,.001),c.closed,c.work])],28*list.size())


func _physics_process(dt: float) -> void:
	if list.is_empty(): return
	var real := dt/maxf(1.,Engine.time_scale)
	if not Session.is_client():
		for c in list:
			var heat: float = test_heat if test_heat>0. else c.body.recovery.heat if _find(c) else 20.
			var was: bool = c.closed
			if heat>=CLOSE_AT: c.closed = true
			elif heat<OPEN_AT: c.closed = false
			if was!=c.closed: told = 0.
		told -= real
		if flight.net and told<=0.: _tell()
		if pilot_out() and home>=0 or not flight.net and flight.boarding.seat==Seats.CHAIR:
			var under := mine() if flight.boarding.seat==Seats.CHAIR else of(flight.boarding.eva.home_uid)
			if not under.is_empty() and _find(under) and _late(under): return_home("Back in the cockpit   •   "+("too hot outside" if under.closed else "the ground is close"))
	var own := mine()
	if not own.is_empty():
		var wish := Vector2.ZERO
		if test_drive!=null: wish = test_drive
		elif not busy() and not flight.social.wheel:
			wish = Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),
				float(Input.is_physical_key_pressed(KEY_W))-float(Input.is_physical_key_pressed(KEY_S)))
		drive(own,wish,real)
		own.work = flight.faults.hands()
		sent -= real
		if sent<=0.:
			sent = SEND
			if Session.is_client(): Session.to_host(self,"chair_pose",[own.uid,own.section,own.y,own.angle,own.work],24,false)
			elif Session.is_host(): Session.to_peers(self,flight.net.ready_peers,"chair_at",[own.uid,own.section,own.y,own.angle,own.work],24)
	var afoot: bool = flight.boarding.outside and not flight.boarding.eva.active
	for c in list:
		if sitter(c)==0: c.work = 0
		if _find(c): c.wall.follow(c.body.global_transform*track(c),c.radius,c.angle,c.reach,afoot and not c.body.broken and (not flight.launched or c.body.on_ground))
		if c.uid==own.get("uid",-2):
			_publish(c)
			continue
		if c.goal: _ease(c,1.-exp(-14.*real))
		if _find(c): _publish(c)


## Somebody else's chair glides to where he says it is.
func _ease(c: Dictionary, weight: float) -> void:
	if not _find(c): c.section = c.goal[0]
	if not _find(c): return
	var to := -1
	for i in c.body.stack.entries.size():
		if int(c.body.stack.entries[i].uid)==c.goal[0]: to = i
	if to<0:                            # that stage left with him
		c.section = c.goal[0]
		c.y = c.goal[1]
		_find(c)
	else:
		var h: float = c.body.stack.positions[c.index].y+c.y
		_stand(c,lerpf(h,c.body.stack.positions[to].y+c.goal[1],weight))
	c.angle = lerpf(c.angle,c.goal[2],weight)
	if _find(c): c.reach = lerpf(c.reach,_room(c,c.body.stack.positions[c.index].y+c.y,c.angle,_walls(c))[2],weight)


# ---------------------------------------------------------------- the picture


func _process(dt: float) -> void:
	position = Vector3.ZERO
	clock += dt
	for c in list:
		var chair: CrewChair = c.chair
		chair.visible = _find(c) and not c.body.broken
		if not chair.visible: continue
		chair.global_transform = c.body.get_global_transform_interpolated()*track(c)
		chair.rack = chair.position.y-c.y         # the pinions turn with the way along the track
		chair.pose(c.angle,c.reach)
		c.hood = move_toward(c.hood,1. if c.closed else 0.,dt/HOOD_TIME)
		if chair.hood!=c.hood: chair.hood = c.hood
		if chair.working!=(c.work in [1,2,3]): chair.working = c.work in [1,2,3]
		_sit(c,sitter(c),dt)
		_tools(c,dt)
	var own := mine()
	hint.visible = not own.is_empty() and not busy() and not flight.finished
	if hint.visible: hint.text = _words(own)
	elif way_out()>=0 and not busy():
		hint.visible = true
		hint.text = "E   Out to the jump seat on the hull"
	else:
		# The pilot reads it for a while after the cut-off, and whenever something is broken.
		offered = offered+dt if pilot_way()>=0 and not busy() else 0.
		if offered>0. and (offered<9. or not flight.faults.list.is_empty()):
			hint.visible = true
			hint.offset_top = 326             # below the hotbar
			hint.text = "Tap E   Out to the jump seat     (autopilot waits)" if flight.pilot.mode!="" else "Tap E   Out to the jump seat"
	if not active: return
	hint.offset_top = 222
	if own.is_empty() or not own.chair.visible:
		_first_person(false)
		return
	if not flight.boarding.outside: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if busy() or flight.social.wheel else Input.MOUSE_MODE_CAPTURED
	if not camera.is_current() and not flight.chart.visible: camera.make_current()
	look = look.lerp(view,1.-exp(-22.*dt))
	var seat: Transform3D = own.chair.global_transform*own.chair.seat_transform()
	var quake: float = flight.ignite_wait.shake*.010+minf(.006,flight.rocket.specific_force.length()*.00012)*float(flight.rocket.delivered_thrust>0)
	var turn := Basis(Vector3.UP,look.x+sin(clock*47.)*quake)*Basis(Vector3.RIGHT,look.y+sin(clock*59.+1.)*quake)
	camera.global_transform = Transform3D((seat.basis*turn).orthonormalized(),seat*Vector3(0,EYE,.02))


func _words(c: Dictionary) -> String:
	if c.closed: return "HOOD CLOSED    •    too hot outside     K   Repair from in here (slow)"
	if flight.net==null and not flight.launched and stopped=="": return "JUMP SEAT    •    W / S   Along the rail     A / D   Around the hull     F   Get off     E   Cockpit"
	if stopped: return "JUMP SEAT    •    "+stopped
	var words := "JUMP SEAT    •    W / S   Along the rail     A / D   Around the hull"
	if pilot_out(): words += "     E   Back to the cockpit"
	elif flight.net and way_in()>=0: words += "     E   Climb inside"
	if flight.launched and flight.boarding.exit_state()[0]=="ok": words += "     F   "+("Get off" if c.body.on_ground else "Let go, on the cable")
	return words+"     I   Outside view"


func _sit(c: Dictionary, peer: int, dt: float) -> void:
	if peer==0:
		if c.person:
			c.person.queue_free()
			c.person = null
		return
	var me := peer==Session.me()
	if not c.person:
		c.person = Chubz.new()
		c.person.seated = true
		c.chair.add_child(c.person)
	var who = c.person
	who.set_layers(BODY_LAYER if me and active else 1,1)
	who.transform = c.chair.seat_transform()*Transform3D(Basis(Vector3.UP,PI).scaled(Vector3.ONE*.5),Vector3.ZERO)
	var mood = flight.flight_hud.crew_panel.portrait(peer)
	who.mood = mood.mood if mood else "IDLE"
	who.accent = Session.player_color(peer)
	var move: Array = flight.social.moves.get(peer,[0,-99.])
	who.played = flight.social.clock-move[1]
	who.action = move[0] if who.played<preload("res://scripts/social/kit.gd").length(move[0]) else 0
	who.targets = [null,null]
	if c.work>0: who.targets[1] = _grip(c)
	who.animate(dt)


## Where the working hand is, in the frame of the sitter. Codes of `work`: faults.hands().
func _grip(c: Dictionary) -> Vector3:
	return Vector3(-.34,.98+.07*sin(clock*9.)*float(c.work in [1,3]),.86)


## The wrench or the bottle leaves its holder with the choice in the hotbar.
func _tools(c: Dictionary, dt: float) -> void:
	var chair: CrewChair = c.chair
	var weight := 1.-exp(-10.*dt)
	var busy_hand := float(c.work==1)
	var front := Vector3(-.50,.50+.035*sin(clock*9.)*busy_hand,-.17)
	var wrench := Transform3D(Basis(Vector3.BACK,.6+.45*sin(clock*9.)*busy_hand),front) if c.work in [1,4] else CrewChair.WRENCH_AT
	var bottle := Transform3D(Basis(Vector3.UP,PI)*Basis(Vector3.BACK,-.25),front+Vector3(.06,-.08,0)) if c.work in [2,5] else CrewChair.BOTTLE_AT
	chair.wrench.transform = chair.wrench.transform.interpolate_with(wrench,weight)
	chair.bottle.transform = chair.bottle.transform.interpolate_with(bottle,weight)
	if c.work==2 and not c.spray: c.spray = Spray.cloud(chair.seat,front+Vector3(-.12,.10,0),Vector3.LEFT,1.3)
	if c.spray: c.spray.emitting = c.work==2
