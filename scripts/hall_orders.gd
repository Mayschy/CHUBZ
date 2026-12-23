extends Node3D
## Parts counter: takes orders, keeps the queue and feeds the delivery tube
## (scripts/supply/delivery_tube.gd). Online the host decides; guests mirror its tube.

const DESK := HallSession.COUNTER
const DROP := HallSession.CHUTE
const QUEUE_MAX := 3              # orders waiting behind the part in the tube
const Desk = preload("res://scripts/ui/desk_kit.gd")
const Thumb = preload("res://scripts/supply/part_thumb.gd")
const Screen = preload("res://scripts/ui/world_screen.gd")
const BLOCKED := "Order cancelled. Clear the platform."
signal notice_requested(text: String, tint: Color)
signal close_requested

var hall: HallSession
var tube := preload("res://scripts/supply/delivery_tube.gd").new()
var ui := preload("res://scripts/supply/parts_window.gd").new()
var screen: Screen
var status: Label:                # the window's status line, null before it was opened
	get: return ui.status
var busy: float:                  # seconds until the tube is free
	get: return tube.left()
var pending: String = ""          # accepted, still inside the pipe
var orderer: int = 0              # online host: peer whose part is in the tube (0 = local)
var queue: Array = []             # [part id, peer] behind it
var nagged: bool = false          # the "clear the platform" notice was shown for this wait
var aim_left: float = 0.0
var aim_from: Vector2 = Vector2.ZERO
var aim_to: Vector2 = Vector2.ZERO


func _ready() -> void:
	var counter := SiteModel.new().build("parts_counter",Color("#5b646b"))
	counter.position = DESK
	add_child(counter)
	screen = Screen.new(Vector2(2.1,1.2),Vector2i(1050,600),paint_screen)
	screen.position = DESK+Vector3(-.55,2.03,-.352)
	add_child(screen)
	tube.hall = hall
	tube.position = DROP
	add_child(tube)
	tube.released.connect(deliver)
	tube.landed.connect(arrived)
	tube.finished.connect(func(_id): changed())
	ui.order_requested.connect(order)
	ui.close_requested.connect(close_requested.emit)
	add_child(ui)
	changed()


func nearby() -> bool:
	return hall.player.global_position.distance_to(DESK)<3.8


func open() -> void:
	aim_left = 0
	Desk.sit(hall)
	if not ui.grid: ui.build()
	ui.visible = true
	ui.show_queue(tube.id,waiting_ids())
	ui.refresh_locks()
	status.text = "Pick a part. It comes down the tube onto the platform."


func hide_ui() -> void:
	ui.visible = false


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.relative.length_squared()>0:
		aim_left = 0


func _physics_process(dt: float) -> void:
	if aim_left>0 and hall.player.active:
		aim_left = maxf(0,aim_left-dt)
		var t := smoothstep(0,.42,.42-aim_left)
		hall.player.rotation.y = lerp_angle(aim_from.x,aim_to.x,t)
		hall.player.look_x = lerpf(aim_from.y,aim_to.y,t)
		hall.player.head.rotation.x = hall.player.look_x
	if hall.net and Session.is_client(): return
	if tube.id!="":
		watch_platform()
	elif queue:
		next()


# ---------------------------------------------------------------- orders


func order(id: String) -> void:
	if not ui.visible or not id in Workshop.CATALOG:
		return
	# Online guest: the host decides and dispatches (hall_net act "order").
	if hall.net and hall.net.forward_order(id):
		status.text = "Sending the order to %s..." % Session.player_name(1)
		return
	var refusal := request(id)
	if refusal != "":
		status.text = refusal
		return
	accepted()


## Validates and queues a delivery; "" when accepted, otherwise the reason.
## Online the host also calls this for a guest's order (`peer`; no menu, no aim).
func request(id: String, peer := 0) -> String:
	if not id in Workshop.CATALOG:
		return "Unknown part."
	if not Career.is_open(id):
		return "Not open yet: "+Career.lock_text(id)
	if queue.size()>=QUEUE_MAX:
		return "The queue is full. %d parts are already waiting." % QUEUE_MAX
	if tube.id=="" and queue.is_empty():
		if blocked():
			return "Delivery blocked. Clear the platform first."
		begin(id,peer)
	else:
		queue.append([id,peer])
		changed()
	return ""


## The order went through (a guest hears it from the host): close the menu, look at the tube.
func accepted() -> void:
	close_requested.emit()
	aim_at_drop()


func begin(id: String, peer: int) -> void:
	pending = id
	orderer = peer
	nagged = false
	tube.start(id)
	changed()


## The next order waits until the last delivery has been carried away.
func next() -> void:
	if blocked():
		if not tube.waiting:
			tube.waiting = true
			changed()
		if not nagged:
			nagged = true
			say(queue[0][1],"Next in the tube: %s. Clear the platform." % Workshop.CATALOG[queue[0][0]].title,SetDressing.WARNING)
		return
	var row: Array = queue.pop_front()
	begin(row[0],row[1])


## Somebody walked in: before the part leaves the pipe the order is called off,
## later the part stops in the air until the platform is clear.
func watch_platform() -> void:
	if not tube.stoppable(): return
	var taken := blocked()
	if taken and pending!="":
		var peer := orderer
		pending = ""
		tube.cancel()
		say(peer,BLOCKED,Color.WHITE)
		changed()
	elif taken!=tube.hold:
		tube.hold = taken
		if taken: say(orderer,"Step off the platform.",SetDressing.WARNING)
		changed()


func say(peer: int, text: String, tint: Color) -> void:
	notice_requested.emit(text,tint)
	if peer and hall.net: hall.net.tell(peer,text,tint)


func aim_at_drop() -> void:
	var dir: Vector3 = DROP+Vector3.UP*6.4-hall.player.camera.global_position
	aim_from = Vector2(hall.player.rotation.y,hall.player.look_x)
	aim_to = Vector2(atan2(-dir.x,-dir.z),asin(dir.normalized().y))
	aim_left = .42


func blocked() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var zone := CylinderShape3D.new()
	zone.radius = 3.3
	zone.height = 10.3
	query.shape = zone
	query.transform.origin = DROP+Vector3.UP*(tube.PLATE+5.2)
	query.collision_mask = hall.ATTACHED_LAYER | hall.FREE_LAYER | hall.GANTRY_LAYER | 8 | Cargo.CRATE_LAYER
	return not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()


## Host: the part gets its body inside the pipe; the tube brings it down.
func deliver(id: String) -> void:
	if hall.net and Session.is_client(): return
	pending = ""
	tube.take(hall.spawn_part(id,DROP+Vector3.UP*tube.PLATE))
	changed()


func arrived(id: String) -> void:
	if hall.net and Session.is_client(): return
	say(orderer,Workshop.CATALOG[id].title+"   /   Delivered",SetDressing.SIGN_TEXT)


# ---------------------------------------------------------------- what others see


func waiting_ids() -> Array:
	return queue.map(func(row): return row[0])


## Counter screen, open window and guests after any change of the tube or the queue.
func changed() -> void:
	screen.show_state([tube.id,tube.hold,tube.waiting,waiting_ids()])
	ui.show_queue(tube.id,waiting_ids())
	if hall.net and Session.is_host(): hall.net.share_supply()


## What a guest needs to play the same delivery.
func packed() -> Array:
	return [tube.id,tube.t,tube.hold,tube.waiting,waiting_ids()]


## Guest: the host's tube changed. `late` is how far the guest shows parts in the past.
func mirror(state: Array, late: float) -> void:
	queue = state[4].filter(func(id): return id in Workshop.CATALOG).map(func(id): return [id,0])
	var id := String(state[0])
	if not id in Workshop.CATALOG:
		# A finished part may still be on its way here: let the local clock run out.
		if tube.id!="" and float(state[1])<=0.: tube.cancel()
	elif tube.id!=id or float(state[1])<=0.:
		tube.start(id,float(state[1])-late)
	tube.hold = state[2]
	tube.waiting = state[3]
	changed()


func paint_screen(c: Control) -> void:
	var bold := SetDressing.font("bold")
	var heavy := SetDressing.font("heavy")
	var plain := ThemeDB.fallback_font
	c.draw_rect(Rect2(Vector2.ZERO,c.size),Color("#0c1a22"))
	c.draw_rect(Rect2(0,0,1050,92),Color("#13303c"))
	var line := "READY"
	var tint := Desk.TEAL
	if tube.hold: line = "STEP OFF THE PLATFORM"
	elif tube.id!="": line = "ON THE WAY"
	elif tube.waiting: line = "CLEAR THE PLATFORM"
	if line!="READY": tint = Desk.AMBER
	c.draw_circle(Vector2(56,46),15,tint)
	c.draw_string(heavy,Vector2(92,67),line,HORIZONTAL_ALIGNMENT_LEFT,-1,60,tint)
	if tube.id!="":
		var tile := Thumb.of(tube.id)
		if tile: c.draw_texture_rect(tile,Rect2(30,125,480,300),false)
		c.draw_string(bold,Vector2(40,480),Workshop.CATALOG[tube.id].title,HORIZONTAL_ALIGNMENT_LEFT,580,54,Desk.WARM)
	else:
		c.draw_string(heavy,Vector2(38,250),"ORDER",HORIZONTAL_ALIGNMENT_LEFT,-1,130,Desk.WARM)
		c.draw_string(heavy,Vector2(38,382),"PARTS",HORIZONTAL_ALIGNMENT_LEFT,-1,130,Desk.WARM)
		c.draw_string(plain,Vector2(42,456),"%d kinds in stock" % Workshop.SHOP_ORDER.size(),HORIZONTAL_ALIGNMENT_LEFT,-1,42,Desk.MUTED)
	c.draw_string(bold,Vector2(640,162),"QUEUE",HORIZONTAL_ALIGNMENT_LEFT,-1,42,Desk.MUTED)
	for i in QUEUE_MAX:
		var slot := Rect2(640,184+i*92,370,78)
		c.draw_rect(slot,Color("#17323f") if i<queue.size() else Color("#10242e"))
		if i<queue.size():
			var tile := Thumb.of(queue[i][0])
			if tile: c.draw_texture_rect(tile,Rect2(slot.position+Vector2(4,4),Vector2(112,70)),false)
			c.draw_string(bold,slot.position+Vector2(126,49),Workshop.CATALOG[queue[i][0]].title,HORIZONTAL_ALIGNMENT_LEFT,238,34,Desk.WARM)
	c.draw_rect(Rect2(0,508,1050,92),Color("#13303c"))
	c.draw_string(heavy,Vector2(40,574),"[ E ]   ORDER PARTS",HORIZONTAL_ALIGNMENT_LEFT,-1,58,Desk.AMBER)
