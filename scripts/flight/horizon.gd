extends Node
## A private Jolt space for each occupied Horizon. Only the host simulates it.
## Seats stay reserved while the crew move, and all poses stay in module metres.
const Props = preload("res://scripts/props.gd")
const Seats=preload("res://scripts/flight/seats.gd")
const MIN_ALT:=70000.
const FLOOR:=-1.57
const EYE:=.72
const RATE:=1./24.
var flight
var rooms:Dictionary={}
var walkers:Dictionary={}
var poses:Dictionary={}
var views:Dictionary={}
var controls:Dictionary={}
var direction:=Vector2.ZERO
var step_timer:=0.
var previous_mouse:=Input.MOUSE_MODE_VISIBLE
var ui:=CanvasLayer.new()
var hint:=Label.new()
var beat:=preload("res://scripts/flight/buddy_beat.gd").new()

func _ready():
	name="HorizonSpace"
	flight=get_parent()
	process_priority=-12
	ui.layer=7
	add_child(ui)
	ui.add_child(hint)
	hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hint.offset_left=-450
	hint.offset_right=450
	hint.offset_top=120
	hint.offset_bottom=150
	hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size",19)
	hint.add_theme_color_override("font_outline_color",Color("071823"))
	hint.add_theme_constant_override("outline_size",7)
	hint.hide()
	add_child(beat)

func seat_id(peer:int) -> int:
	if flight.net:
		var uid=flight.net.seats.find_key(peer)
		if uid==null or flight.net.eva_crew.has(peer): return -1
		return uid
	return -1 if flight.boarding.outside else flight.boarding.seat_uid

func module(uid:int) -> Dictionary:
	if uid<0: return {}
	var where:=Seats.locate(flight.boarding.all_bodies(),uid)
	if where.is_empty() or where.body.broken or where.body.stack.parts[where.index].id!="horizon": return {}
	return where

func walking() -> bool:
	return poses.has(Session.me())

func free_to_move(where:Dictionary) -> bool:
	return not where.is_empty() and where.body.altitude()>=MIN_ALT and flight.warp.factor==1 and flight.warp.proposal.is_empty()

func _input(e):
	if Navigation.page!="" or flight.chart.visible: return
	if e is InputEventKey and not e.echo and e.pressed and e.physical_keycode==KEY_U:
		var seat:=module(seat_id(Session.me()))
		if seat.is_empty(): return
		get_viewport().set_input_as_handled()
		if not walking() and not free_to_move(seat):
			flight.social.note("Horizon   •   70 km or higher at 1×")
			return
		if Session.is_client(): stand.rpc_id(1,not walking())
		else: change(Session.me(),not walking())
		return
	if not walking(): return
	if e is InputEventMouseMotion and not flight.social.wheel:
		var sens:float=[.0015,.003,.005,.008][Navigation.options.sensitivity]
		direction.x=wrapf(direction.x-e.relative.x*sens,-PI,PI)
		direction.y=clampf(direction.y-e.relative.y*sens*(-1 if Navigation.options.invert else 1),-1.42,1.42)
		get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.physical_keycode in [KEY_SPACE,KEY_I,KEY_M,KEY_F,KEY_W,KEY_S,KEY_A,KEY_D,KEY_CTRL,KEY_SHIFT]:
		get_viewport().set_input_as_handled()

func block(parent:Node,center:Vector3,size:Vector3,angle:=0.):
	Props.collider(parent,size,center).rotation.y=angle

func room(uid:int) -> SubViewport:
	if rooms.has(uid): return rooms[uid]
	var viewport:=SubViewport.new()
	viewport.size=Vector2i(2,2)
	viewport.own_world_3d=true
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(viewport)
	rooms[uid]=viewport
	var shell:=StaticBody3D.new()
	viewport.add_child(shell)
	block(shell,Vector3(0,FLOOR-.05,0),Vector3(3,.1,3))
	block(shell,Vector3(0,1.55,0),Vector3(3,.1,3))
	for i in 32:
		var a:=i*TAU/32
		block(shell,Vector3(sin(a),0,cos(a))*1.40,Vector3(.32,3.8,.12),a)
	for side in [-1,1]:
		block(shell,Vector3(0,-1.03,side*1.1),Vector3(.59,1.08,.49))
	block(shell,Vector3(-1.133,-.928,0),Vector3(.423,1.27,.72))
	block(shell,Vector3(1.02,-1.097,0),Vector3(.63,.08,.82))
	block(shell,Vector3(1.07,-1.36,0),Vector3(.16,.44,.16))
	# Arcade with its speakers, greenhouse, the two bunks and the upper lockers.
	block(shell,Vector3(1.23,.03,0),Vector3(.22,.90,1.12))
	for side in [-1,1]:
		block(shell,Vector3(1.10,-.045,side*.68),Vector3(.30,.46,.20))
		block(shell,Vector3(0,.80,side*1.28),Vector3(.64,1.06,.20))
	block(shell,Vector3(-1.26,.30,0),Vector3(.20,.64,1.10))
	for degrees in [52,128,232,308]:
		var a:=deg_to_rad(degrees)
		block(shell,Vector3(sin(a)*1.27,.92,cos(a)*1.27),Vector3(.50,.44,.16),a)
	return viewport

@rpc("any_peer","call_remote","reliable")
func stand(up:bool):
	var peer:=Session.caller(self)
	if peer: change(peer,up)

func change(peer:int,up:bool):
	if not up:
		if not walkers.has(peer): return
		var walker=walkers[peer]
		walker.body.queue_free()
		walkers.erase(peer)
		controls.erase(peer)
		var cabin:int=walker.uid & ~RocketStack.OPPOSITE
		if not walkers.values().any(func(w): return (w.uid & ~RocketStack.OPPOSITE)==cabin):
			rooms[cabin].queue_free()
			rooms.erase(cabin)
		poses.erase(peer)
	else:
		var uid:=seat_id(peer)
		if walkers.has(peer) or not free_to_move(module(uid)): return
		var person:=CharacterBody3D.new()
		var shape:=CollisionShape3D.new()
		shape.shape=CapsuleShape3D.new()
		shape.shape.radius=.212
		shape.shape.height=.89
		shape.position.y=.445
		person.add_child(shape)
		person.floor_snap_length=.04
		var side:=1 if uid & RocketStack.OPPOSITE else -1
		person.position=Vector3(0,FLOOR+.015,side*.54)
		room(uid & ~RocketStack.OPPOSITE).add_child(person)
		walkers[peer]={"uid":uid,"body":person,"last":null}
		poses[peer]=[person.position,Vector2(0 if side==1 else PI,0),uid]
		views[peer]=poses[peer].duplicate()
	if peer==Session.me(): local_change(up)
	if Session.is_host(): occupancy.rpc(poses)

func local_change(up:bool):
	if up:
		direction=poses[Session.me()][1]
		previous_mouse=Input.mouse_mode
		flight.boarding.holding=false
		flight.boarding.hold=0.
		flight.cockpit.aim=Vector2.ZERO
		flight.cockpit.look=Vector2.ZERO
		if not flight.cockpit.active: flight.cockpit.enable()
		Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode=previous_mouse
		flight.boarding.wait_release=true

@rpc("authority","call_remote","reliable")
func occupancy(data:Dictionary):
	var old:=walking()
	poses=data
	for peer in poses:
		if not views.has(peer): views[peer]=poses[peer].duplicate()
	if old!=walking(): local_change(walking())

@rpc("authority","call_remote","unreliable_ordered")
func positions(data:Dictionary):
	for peer in data:
		if poses.has(peer) and poses[peer][2]==data[peer][2]: poses[peer]=data[peer]

@rpc("any_peer","call_remote","unreliable_ordered")
func steer(wish:Vector3,aim:Vector2):
	var peer:=Session.caller(self)
	if walkers.has(peer) and wish.is_finite() and aim.is_finite():
		controls[peer]=[wish.limit_length(1.),aim,Time.get_ticks_msec()]

func intent() -> Vector3:
	if Navigation.page!="": return Vector3.ZERO
	var x:=float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A))
	var y:=float(Input.is_physical_key_pressed(KEY_SPACE))-float(Input.is_physical_key_pressed(KEY_CTRL))
	var z:=float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W))
	return (Basis(Vector3.UP,direction.x)*Vector3(x,y,z)).limit_length(1.)

func _physics_process(dt:float):
	step_timer-=dt
	if walking():
		if Session.is_client():
			if step_timer<=0: steer.rpc_id(1,intent(),direction)
		else: controls[Session.me()]=[intent(),direction,Time.get_ticks_msec()]
	if not Session.is_client():
		for peer in walkers.keys():
			var w=walkers[peer]
			var where:=module(w.uid)
			if seat_id(peer)!=w.uid or not free_to_move(where):
				change(peer,false)
				continue
			var input:Array=controls.get(peer,[Vector3.ZERO,poses[peer][1],0])
			var wish:Vector3=input[0] if Time.get_ticks_msec()-input[2]<350 else Vector3.ZERO
			simulate(w,where,wish,dt)
			poses[peer]=[w.body.position,input[1],w.uid]
		if step_timer<=0 and Session.is_host() and not poses.is_empty(): positions.rpc(poses)
	if step_timer<=0: step_timer=RATE

func simulate(w:Dictionary,where:Dictionary,wish:Vector3,dt:float):
	var person:CharacterBody3D=w.body
	var rocket:RocketBody=where.body
	var local:=RocketPart.orientation(rocket.stack.entries[where.index])
	var inverse:Basis=(rocket.global_basis*local).transposed()
	var spin:=inverse*rocket.angular_velocity
	var alpha:Vector3=Vector3.ZERO if w.last==null else ((spin-w.last)/dt).limit_length(8.)
	w.last=spin
	var r:=local.transposed()*(rocket.stack.positions[where.index]-rocket.center_of_mass)+person.position+Vector3.UP*.44
	# Gravity accelerates cabin and passenger together. Specific force excludes it.
	var inertial:Vector3=-(inverse*rocket.specific_force)-spin.cross(spin.cross(r))-2.*spin.cross(person.velocity)-alpha.cross(r)
	var anchored:=person.is_on_floor() and wish.y<=0 and inertial.y<1.
	if anchored:
		var flat:=person.velocity.slide(Vector3.UP).move_toward(wish.slide(Vector3.UP)*1.32,dt*7.)
		person.velocity=flat+Vector3.DOWN*.18
	else:
		person.velocity=(person.velocity+wish*dt*2.35)*exp(-dt*(.26 if wish.is_zero_approx() else 1.4))
	person.velocity=(person.velocity+inertial*dt).limit_length(6.)
	person.move_and_slide()

func _process(dt):
	for peer in views.keys():
		if not poses.has(peer): views.erase(peer)
	for peer in poses:
		if not views.has(peer): views[peer]=poses[peer].duplicate()
		var blend:=1.-exp(-dt*32.)
		views[peer][0]=views[peer][0].lerp(poses[peer][0],blend)
		views[peer][1]=poses[peer][1]
	hint.visible=Navigation.page=="" and not flight.chart.visible and not module(seat_id(Session.me())).is_empty()
	if walking():
		hint.text="HORIZON    •    WASD  Move     Space / Ctrl  Up / Down     U  Strap in     Enter  Buddy Beat"
		if Navigation.page=="": Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	elif hint.visible:
		hint.text="HORIZON    •    I  Cabin     U  Unstrap at 70 km / 1×     Enter  Buddy Beat"
	if walking() and not flight.faults.job.is_empty(): hint.text="FUSE BOX    •    "+flight.faults.job.text
	if beat.playing(): hint.text="BUDDY BEAT    •    ←  ↓  ↑  →  on the beat     Enter  Leave"

func _exit_tree():
	if walking(): Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
