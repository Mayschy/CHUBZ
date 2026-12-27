extends CanvasLayer
## One authoritative inventory per peer, retained across hangar / pad transitions.
const Props = preload("res://scripts/props.gd")
const Kit = preload("res://scripts/social/kit.gd")
const Chubz = preload("res://scripts/chubz/chubz.gd")
const Spray = preload("res://scripts/social/spray.gd")
const TABLE := Vector3(4.4,0,21)
var scene
var hall := false
var state := {}
var props := []
var desk:StaticBody3D
var sign_label:=Label3D.new()
var markers := []
var snow := preload("res://scripts/social/snowballs.gd").new()
var cooldown := {}
var moves := {}
var wheel := false
var cursor := Vector2.ZERO
var hover := -1
var hint := ""
var remaining := 0.
var zoom := false
var overlay := Control.new()           # what changes every frame: splats, scope, cursor
var dial := preload("res://scripts/social/dial.gd").new()
var plate := preload("res://scripts/ui/still.gd").new(dial)   # wheel and hotbar, painted once
var flash := 0.
var busy := false
var last_change:=0.
var honks:=0
var sprays := {}                      # peer -> powder is coming out
var asked_spray := false
var swing_at := 0.
var test_use := false                 # tests: the mouse button is down
var me := 1
var clock := 0.
var arcade := false                   # Buddy Beat plays the same tune itself
var tune := AudioStreamPlayer.new()   # one player, so two dancers never double up

func _ready():
	name="FieldKit"
	set_meta("keep_outside",true)
	layer=8
	scene=get_parent()
	hall=scene.scene_file_path.ends_with("hall.tscn")
	me=Session.me()
	state={"crew":{},"flags":[]}
	if not Session.is_client():
		if Session.expedition.is_empty(): Session.expedition=state
		else: state=Session.expedition
		enroll(me)
		Session.roster_changed.connect(roster)
		roster()
	else:
		request.call_deferred("sync",0)
	tune.stream=preload("res://assets/music/buddy_bop.ogg")
	tune.stream.loop=true
	add_child(tune)
	snow.scene=scene
	add_child(snow)
	snow.struck.connect(struck)
	add_child(overlay)
	overlay.add_child(plate)
	plate.show_behind_parent=true
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter=Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(draw_ui)
	table()
	refresh()

## Everybody flies the same balls: a hit on a station person needs no message.
func struck(peer: int, push: Vector3):
	if peer<0: scene.people.snowed(peer,push)
	elif not Session.is_client(): publish(["hit",peer,push*2.2,true])

func enroll(peer):
	if not state.crew.has(peer): state.crew[peer]={"slot":0,"bag":Kit.BAG.duplicate(),"packed":false}

func roster():
	if Session.online():
		for peer in state.crew.keys():
			if not Session.players.has(peer): state.crew.erase(peer)
		for peer in Session.players: enroll(peer)
	if hall:
		for peer in state.crew: state.crew[peer].packed=false
	refresh()

func table():
	desk = StaticBody3D.new()
	scene.add_child(desk)
	desk.position=TABLE if hall else Vector3(5,0,4)
	if not hall: desk.scale=Vector3.ONE*.5
	Props.collider(desk,Vector3(3.6,.9,1.1),Vector3(0,.45,0))
	desk.add_child(Kit.model("Bench"))
	for i in 9:                       # three of each: spyglasses, horns, skis in the middle
		var id := goods(i)
		var obj := Kit.prop(id)
		desk.add_child(obj)
		obj.position=Vector3((i%3-1)*.36,.955,0) if id==7 else Vector3((-1.5 if id==4 else .82)+(i%3)*.34,1.045 if id==4 else 1.10,0)
		obj.rotation.y=PI+.22 if id!=7 else 0.
		props.append(obj)
	var label := sign_label
	label.text="FIELD KIT    /    Y     TAKE  •  RETURN"
	label.font_size=42
	label.pixel_size=.003
	label.modulate=Kit.ICE
	label.position=Vector3(0,1.48,-.41)
	desk.add_child(label)

static func goods(i: int) -> int: return [4,5,7][i/3]

func body(peer):
	if peer==me:
		if hall: return scene.player
		if scene.boarding.outside and not scene.boarding.eva.active: return scene.boarding.player
	elif scene.net:
		if hall: return scene.net.avatars.get(peer)
		if scene.net.avatars and scene.net.avatars.avatars.has(peer):
			var a=scene.net.avatars.avatars[peer]
			if a.outside and not a.has("rail"): return a.body
	return null

## The Chubz with hands to see, on foot or on the cable.
func hands(peer):
	var p=body(peer)
	if p or not floating(peer): return p
	return scene.boarding.player if peer==me else scene.net.avatars.avatars.get(peer,{}).get("body")

## The local Chubz has its hands free: the left mouse button uses what they hold.
func handy() -> bool:
	if hall: return not (scene.carried or scene.net and scene.net.holding>=0)
	return body(me)!=null or floating(me) or scene.chairs.active or scene.cabin.walking()

## The item in the hand is being used, for as long as this is true.
func using() -> bool:
	return test_use or not wheel and allowed() and handy() and (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_physical_key_pressed(KEY_Z))

func spraying(peer) -> bool:
	return sprays.get(peer,false) and held(peer)==6

func held(peer) -> int:
	if not state.crew.has(peer): return 0
	var row=state.crew[peer]
	var id:int=row.bag[row.slot]
	return 0 if id==3 and not row.packed else id

## The item of the slot, a snowball not yet made included.
func chosen(peer) -> int:
	return state.crew[peer].bag[state.crew[peer].slot] if state.crew.has(peer) else 0

## On the EVA cable: gestures, the wrench, the horn and the extinguisher.
func floating(peer) -> bool:
	if hall: return false
	return scene.net.eva_crew.has(peer) if scene.net else scene.boarding.eva.active

func near_table(p) -> int:
	if not is_instance_valid(p) or not desk or not desk.visible: return 0
	var offset:Vector3=desk.to_local(p.global_position)
	if absf(offset.x)>2.43 or absf(offset.z)>1.65 or absf(offset.y)>1.6: return 0
	return 7 if absf(offset.x)<.55 else 4 if offset.x<0 else 5

func refresh():
	for i in props.size():
		var count:=0
		for row in state.crew.values(): count+=row.bag.count(goods(i))
		props[i].visible=i%3>=count
	while markers.size()<state.flags.size():
		var data=state.flags[markers.size()]
		var flag:=Kit.prop(2,data[2])
		scene.add_child(flag)
		flag.scale=Vector3.ONE*.84
		markers.append(flag)
	for i in markers.size():
		var data=state.flags[i]
		var flag=markers[i]
		flag.visible=not hall and scene.world.icy==data[0]
		if flag.visible:
			var at:Vector3=scene.world.local(data[1])
			flag.global_position=at+scene.world.up(at)*.39
			flag.global_basis=scene.world.tangent(data[1]).scaled(Vector3.ONE*.84)

func note(line):
	hint=line
	remaining=2.

func request(kind:String,n:int):
	if Session.is_client(): submit.rpc_id(1,kind,n)
	else: decide(me,kind,n)

@rpc("any_peer","call_remote","reliable")
func submit(kind:String,n:int):
	var peer:=Session.caller(self)
	if Session.players.has(peer): decide(peer,kind,n)

func publish(event:Array,only:=0):
	if Session.is_host():
		if only and only!=me: receive.rpc_id(only,event)
		elif not only: receive.rpc(event)
	if not only or only==me: receive(event)

@rpc("authority","call_remote","reliable")
func receive(event:Array):
	var peer:int=event[1]
	if peer==me: last_change=clock
	match event[0]:
		"state":
			state=event[2]
			refresh()
		"note": note(event[2])
		"move":
			var from:float=event[3] if event[2]==Kit.DANCE else 0.
			moves[peer]=[event[2],clock-from]
			var p=body(peer)
			if is_instance_valid(p):
				p.perform(event[2],from)
				if event[2]==11: p.partner=body(event[3])
			elif not hall:
				var view=scene.flight_hud.crew_panel.portrait(peer)
				if view: view.gesture(event[2],from)
				if floating(peer):
					var q=scene.boarding.player if peer==me else scene.net.avatars.avatars.get(peer,{}).get("body")
					if is_instance_valid(q): q.perform(event[2],from)
		"hit":
			var p=body(peer)
			if is_instance_valid(p) and (peer==me or hall and Session.is_host()):
				p.shove=p.get_parent_node_3d().global_basis.inverse()*event[2] if p.get_parent_node_3d() else event[2]
			if peer==me and event[3]: flash=.78
		"ball":
			snow.throw(event[2],event[3],peer)
		"spray": sprays[peer]=event[2]
		"sound":
			honks+=int(event[2]==5)
			if peer==me or (is_instance_valid(body(me)) and is_instance_valid(body(peer)) and body(me).global_position.distance_to(body(peer).global_position)<22) or (not hall and not body(me)):
				Navigation.sound.toy(event[2])

func seated(peer) -> bool:
	if hall: return false
	if scene.net: return peer in scene.net.seats.values() and not scene.net.eva_crew.has(peer)
	return not scene.boarding.outside

func decide(peer:int,kind:String,n:int):
	enroll(peer)
	var row=state.crew[peer]
	var p=body(peer)
	var inside:=seated(peer)
	if kind=="sync":
		publish(["state",peer,state],peer)
		return
	if kind=="slot" and n>=0 and n<row.bag.size():
		row.slot=n
	elif kind=="take":
		var id:=near_table(p)
		if not id: return
		if row.bag.has(id):
			row.bag[row.bag.find(id)]=0
			row.slot=0
		else:
			var slot:int=row.slot if row.slot>=4 and not row.bag[row.slot] else row.bag.find(0,4)
			if slot<0: return
			row.bag[slot]=id
			row.slot=slot
	elif kind=="spray":
		if n and (held(peer)!=6 or not hall and inside and scene.boarding.seat_kind(peer)!="chair"):
			publish(["note",peer,"Not in here. We have to breathe that."],peer)
			return
		publish(["spray",peer,n>0])
		return
	elif kind in ["move","use"]:
		var cable:=floating(peer)
		if cooldown.get(peer,0.)>clock or (not inside and not cable and not is_instance_valid(p)): return
		if cable:
			if kind=="move" and (n<1 or n>9) or kind=="use" and held(peer) not in [1,5]: return
			if kind=="use":
				p=hands(peer)
				if not is_instance_valid(p): return
		cooldown[peer]=clock+.32
		if kind=="move":
			if (n<1 or n>11) and n!=Kit.DANCE or (inside and n==10): return
			if n==Kit.DANCE:
				if not inside and (p.holding_rail or not p.cargo_hands.is_empty() or (hall and p.grip.pulling())): return
				publish(["move",peer,n,dance_start(peer,p)])
				return
			if n in [10,11]:
				var other:=partner(peer,p,inside)
				if not other:
					publish(["note",peer,"Face a nearby friend"],peer)
					return
				if n==11:
					publish(["move",other,n,peer])
					publish(["move",peer,n,other])
					return
				else:
					var direction:Vector3=body(other).global_position-p.global_position
					publish(["hit",other,direction.normalized()*(7. if hall else 3.5),false])
			publish(["move",peer,n])
			return
		var item:int=row.bag[row.slot]
		if inside and item not in [1,4,5]: return
		if not inside and (p.holding_rail or not p.cargo_hands.is_empty() or (hall and p.grip.pulling())): return
		if item in [1,5]:
			publish(["move",peer,12 if item==1 else 1])
			publish(["sound",peer,item])
			return
		if item in [0,4,6,7]: return
		if hall:
			publish(["note",peer,"Use outside on the planet"],peer)
			return
		var at:Vector3=p.global_position
		var world=scene.world
		var up:Vector3=world.up(at)
		if item==3 and row.packed:
			var dir:Vector3=-p.global_basis.z.normalized()
			dir=dir*cos(p.look_x)+up*sin(p.look_x)
			if n and scene.puffins.passenger(peer): dir=aimed(n)
			publish(["move",peer,13])
			publish(["ball",peer,world.planet(at+up*.7+dir*.36),dir*12.+up*1.1+scene.puffins.pace_of(peer)])
			row.packed=false
		else:
			var aboard:bool=scene.puffins.passenger(peer)      # snow is scooped up on the way
			if p.swimming or absf(scene.ground.agl(at))>(1.6 if aboard else 1.) or (peer==me and not aboard and not p.is_on_floor()) or aboard and item==2:
				publish(["note",peer,"Stand on solid ground"],peer)
				return
			if item==3:
				if not world.icy and Terrain.main().biome_v(up)!=Terrain.Biome.SNOW:
					publish(["note",peer,"Find snow on Chubterra or Kryos"],peer)
					return
				row.packed=true
				publish(["move",peer,13])
			elif item==2:
				if state.flags.size()>=48:
					publish(["note",peer,"Expedition flag limit reached"],peer)
					return
				at-=p.global_basis.z.normalized()*.93
				at-=up*scene.ground.agl(at)
				state.flags.append([world.icy,world.planet(at),Session.player_color(peer) if Session.online() else Kit.GOLD])
				publish(["move",peer,12])
	else: return
	publish(["state",peer,state])

## Join a friend's dance on the same beat, or start from the top.
func dance_start(peer:int,p) -> float:
	for other in moves:
		var move:Array=moves[other]
		var t:float=clock-move[1]
		if other==peer or move[0]!=Kit.DANCE or t>Kit.DANCE_TIME-1.: continue
		var q=body(other)
		if is_instance_valid(q) and q.action!=Kit.DANCE: continue
		if not is_instance_valid(p) or not is_instance_valid(q) or p.global_position.distance_to(q.global_position)<14.: return t
	return 0.

func partner(peer,p,inside:bool) -> int:
	if not scene.net: return 0
	if inside:
		var uid:int=scene.net.seats.find_key(peer)
		return scene.net.seats.get(uid ^ RocketStack.OPPOSITE,0)
	var best:=0
	var reach:=2.25 if hall else 1.18
	for other in state.crew:
		var q=body(other)
		if other==peer or not is_instance_valid(q): continue
		var d:Vector3=q.global_position-p.global_position
		if d.length()<reach and -p.global_basis.z.normalized().dot(d.normalized())>.35:
			best=other
			reach=d.length()
	return best

func _physics_process(dt):
	recoil(dt)
	if not hall:
		var home:bool=not scene.world.icy and Vector3(scene.world.origin).length_squared()<16000000
		if desk.visible!=home:
			desk.visible=home
			desk.collision_layer=1 if home else 0
		if home: desk.position=Vector3(5,0,4)-Vector3(scene.world.origin)
	if snow.flying or snow.stuck:
		var targets:={}
		for peer in state.crew:
			var p=body(peer)
			if is_instance_valid(p): targets[peer]=p
		if not hall and scene.get("people"): targets.merge(scene.people.targets())
		snow.step(dt,targets)


func allowed() -> bool:
	if not state.crew.has(me) or Navigation.page!="": return false
	if hall: return not scene.console_open and scene.player.active
	if scene.get("people") and scene.people.talking(): return false
	if scene.puffins.seat==0: return false       # both hands on the bars
	return not scene.chart.visible and (seated(me) or body(me)!=null or scene.boarding.eva.active)

func _input(e):
	if not allowed(): return
	if wheel and e is InputEventMouseButton:
		get_viewport().set_input_as_handled()
		return
	if e is InputEventKey and not e.echo:
		var code:int=e.physical_keycode if e.physical_keycode else e.keycode
		if code==KEY_B:
			if e.pressed:
				wheel=true
				cursor=Vector2.ZERO
				hover=-1
			elif wheel:
				wheel=false
				if hover>=0: request("move",Kit.move_id(hover))
		elif not e.pressed: return
		elif code>=KEY_1 and code<=KEY_7:
			zoom=false
			request("slot",code-KEY_1)
		elif code==KEY_Y and near_table(body(me)): request("take",0)
		elif code==KEY_Z: use()
		else: return
	elif wheel and e is InputEventMouseMotion:
		var previous:=hover
		cursor=(cursor+e.relative).limit_length(195)
		hover=posmod(roundi((cursor.angle()+PI/2)*Kit.MOVES.size()/TAU),Kit.MOVES.size()) if cursor.length()>36 else -1
		if hover!=previous: dial.growth=0.
	elif e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT and handy() and state.crew[me].slot!=0 and not wheel:
		use()
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and not hall and handy() and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:
		zoom=false
		request("slot",posmod(state.crew[me].slot+(1 if e.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1),state.crew[me].bag.size()))
	else: return
	get_viewport().set_input_as_handled()

func use():
	swing_at=clock+1.2
	if held(me)==4:
		if sees(): zoom=not zoom
		else: note("I   Switch to cabin view")
	else: request("use",aim() if not hall and scene.puffins.passenger(me) else 0)

## Where the middle of the screen points, for a throw from a moving seat: he sits as the seat turns
## him, so the pose the others know is no help. Ten bits an axis, never 0.
func aim() -> int:
	var cam=get_viewport().get_camera_3d()
	var p=body(me)
	if not cam or not is_instance_valid(p): return 0
	var far:Vector3=cam.global_position-cam.global_basis.z*28.
	var d:Vector3=(far-p.global_position-scene.world.up(p.global_position)*.5).normalized()
	return 1<<30|roundi((d.x+1.)*511.)<<20|roundi((d.y+1.)*511.)<<10|roundi((d.z+1.)*511.)

static func aimed(n: int) -> Vector3:
	return (Vector3(n>>20&1023,n>>10&1023,n&1023)/511.-Vector3.ONE).normalized()

## Through its own eyes, so a spyglass helps.
func sees() -> bool:
	return handy() or not hall and scene.cockpit.active

## Holding the button down keeps the powder coming and the wrench turning.
func work():
	var want:=using() and held(me)==6
	if want!=asked_spray:
		asked_spray=want
		request("spray",int(want))
	if not hall and held(me)==1 and clock>swing_at and scene.faults.holding() and scene.faults.job.key==scene.faults.BY_HAND: use()
	for peer in sprays:
		var p=hands(peer)
		if not is_instance_valid(p) or not is_instance_valid(p.prop) or p.equipped!=6: continue
		var cloud:Node3D=p.prop.get_node_or_null("Spray")
		if not cloud:
			if not spraying(peer): continue
			cloud=Spray.cloud(p.prop,Spray.NOZZLE,Vector3.BACK,1.3)
		cloud.emitting=spraying(peer)
		cloud.basis=Basis(Vector3.RIGHT,-p.look_x)

## The powder pushes whoever has nothing to stand on.
func recoil(dt):
	if not spraying(me): return
	var p=hands(me)
	if not is_instance_valid(p): return
	var way:Vector3=-(p.basis*p.head.basis).z.normalized()
	if floating(me):
		var eva=scene.boarding.eva
		if not eva.held and not eva.winding: eva.drift=(eva.drift-way*Spray.KICK*dt).limit_length(4.)
	elif not hall and not p.is_on_floor(): p.velocity-=p.get_parent_node_3d().global_basis.orthonormalized()*way*Spray.KICK*dt if p.get_parent_node_3d() else way*Spray.KICK*dt

var zoom_cam: Camera3D
var normal_fov:=78.
func _process(dt):
	clock+=dt/maxf(1.,Engine.time_scale)
	remaining-=dt
	flash=maxf(0,flash-dt)
	overlay.visible=allowed()
	if not overlay.visible: wheel=false
	sign_label.visible=not wheel and (hall or body(me)!=null)
	var cam=get_viewport().get_camera_3d()
	if not allowed() or held(me)!=4 or not sees(): zoom=false
	if is_instance_valid(zoom_cam) and (not zoom or cam!=zoom_cam):
		zoom_cam.fov=normal_fov
		zoom_cam=null
	if zoom and cam:
		if zoom_cam!=cam:
			normal_fov=cam.fov
			zoom_cam=cam
		cam.fov=17
	work()
	for peer in state.crew:
		var p=hands(peer)
		var id:=held(peer)
		# Suit lights carry the colour of the name tag, so friends tell apart.
		var glow:Color=Session.player_color(peer) if Session.online() else Chubz.SUIT_LIGHT
		if is_instance_valid(p):
			p.suit.accent=glow
			p.equip(id)
			if peer==me and p.prop: p.prop.visible=not zoom and not p.holding_rail and p.cargo_hands.is_empty() and (p.action==0 or p.action in [12,13]) and (not hall or not p.grip.pulling())
		if not hall:
			var view=scene.flight_hud.crew_panel.portrait(peer)
			if view: view.suit.accent=glow
			if view: view.gear=id if seated(peer) and id in [1,4,5,6] else 0
	if not hall and markers.size():
		refresh()
		for flag in markers:
			if flag.visible:
				for i in range(2,14): flag.get_child(i).position.z=.055*sin(i*.62-clock*4.)
	play_tune()
	dial.growth=move_toward(dial.growth,1.,dt*7.)
	show_plate()
	var now:=wheel or zoom or flash>0 or sighting()
	if now or busy: overlay.queue_redraw()
	busy=now

## Loudness of the dance tune here and the time inside it.
func play_tune():
	var gain:=0.
	var at:=0.
	for peer in moves:
		var t:float=clock-moves[peer][1]
		if moves[peer][0]!=Kit.DANCE or t>=Kit.DANCE_TIME or not state.crew.has(peer): continue
		var q=body(peer)
		var near:=1.
		if is_instance_valid(q):
			if q.action!=Kit.DANCE: continue
			var ear=body(me)
			if is_instance_valid(ear): near=1.-smoothstep(5.,24.,ear.global_position.distance_to(q.global_position))
		if near>gain:
			gain=near
			at=t
	gain*=smoothstep(0.,.1,at)*(1.-smoothstep(Kit.DANCE_TIME-.6,Kit.DANCE_TIME,at))
	if gain<=.001 or arcade:
		if tune.playing: tune.stop()
		return
	tune.volume_linear=gain*.55*Navigation.sound.effects*.01
	if not tune.playing and not Navigation.sound.muted_driver: tune.play(fmod(at,tune.stream.get_length()))

## A dot to aim the throw from the seat of a Puffin.
func sighting() -> bool:
	return not hall and held(me)==3 and scene.puffins.passenger(me)

func draw_ui():
	if not state.crew.has(me): return
	var mid:=overlay.size*.5
	if flash>0:
		for i in 12:
			overlay.draw_circle(mid+Vector2.from_angle(i*2.4)*i*16.,65.-3*i,Color(1,1,1,flash))
	if sighting(): overlay.draw_circle(mid,3.,Color(1,1,1,.8))
	if zoom:
		overlay.draw_arc(mid,mid.y*.76,0,TAU,120,Color("051420"),13,true)
		for i in 4:
			var dir:=Vector2.from_angle(i*PI/2)
			overlay.draw_line(mid+dir*16,mid+dir*71,Kit.ICE,2)
	if wheel: dial.pointer(overlay,mid,cursor)


## The wheel or the hotbar, whichever is due.
func show_plate():
	if not overlay.visible: return
	if not state.crew.has(me):
		plate.hide()
		return
	var row=state.crew[me]
	var sat:=seated(me) or floating(me)
	var mid:=overlay.size*.5
	if wheel:
		var side:=Vector2.ONE*600
		plate.put(Rect2(mid-side*.5,side),["wheel",hover,sat,dial.growth],func(): dial.radial(side*.5,hover,sat))
		return
	var free:=handy()
	if sat and not free and clock-last_change>4 and remaining<=0:
		plate.hide()
		return
	var base:=Vector2(mid.x,overlay.size.y-115 if hall else ((372 if scene.boarding.seat=="chair" else 281) if sat and not free else overlay.size.y-245))
	var tip:=hint if remaining>0 else usage(row,sat)
	var area:=Vector2(800,150)
	plate.put(Rect2(base-Vector2(area.x*.5,94),area),["bag",row.slot,row.bag.duplicate(),tip],func(): dial.hotbar(Vector2(area.x*.5,94),row,tip))


func usage(row:Dictionary,sat:bool) -> String:
	var near:=near_table(body(me))
	if not hall and not scene.faults.job.is_empty() and scene.faults.job.key!=KEY_K: return scene.faults.job.text
	if near: return "Y   "+("Return " if row.bag.has(near) else "Take ")+Kit.ITEMS[near]
	var id:int=row.bag[row.slot]
	if not row.slot or not id: return "B  Gestures     •     1–7  Kit"
	if id==7 and not sat: return "W  Push     A / D  Turn     S  Brake     •     R  Tow rope behind a Puffin" if not hall else "Skis    •    Snow is outside"
	if sat and id in [2,3,7]: return "On foot only    •    B  Gestures"
	return ("LMB   " if handy() else "Z   ")+["","Swing","Plant flag","Throw" if row.packed else "Pack snow","Zoom","Honk","Spray"][id]+"    •    B  Gestures"
