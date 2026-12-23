extends Node3D
## Career mode: things break and the crew repairs them by hand. Creative never breaks.
##
## - engine: gives no thrust. Only while nobody depends on it: resting away from home,
##   or coasting on an orbit that clears the air.
## - lights: the lamps of an occupied Horizon go out. The fuse box is on its wall.
## - solar:  one opened wing stops charging. The others keep working.
##
## Repair: hold E beside the broken part (on foot, on the EVA cable, or floating in the
## cabin), or from any seat with K, three times slower. The host rolls and
## judges; guests mirror `list` and send "I am holding".

const Props = preload("res://scripts/props.gd")
const Kit = preload("res://scripts/fx/fx_kit.gd")
const EVA = preload("res://scripts/flight/eva.gd")
const NAMES := {"engine": "ENGINE OFFLINE", "lights": "CABIN LIGHTS OUT", "solar": "SOLAR WING DEAD"}
const FUSE := Vector3(-1.05, -.02, .84)   # fuse box in the Horizon, module metres
const FUSE_REACH := .85
const REACH := 1.7                        # from the hull of the broken part
const HAND := 3.5                         # seconds of holding: with the wrench, or outside on the cable
const BARE := 7.0                         # on foot without the wrench
const REMOTE := HAND*3.0                    # K from any seat: three times slower
const FIRST := Vector2(45, 80)            # real seconds from launch to the first roll
const GAP := Vector2(80, 150)
const MOST := 5                           # per flight
const HOLD_TIMEOUT := .5

var flight
var list: Array = []          # [{kind, uid, fix}]
var wait := 0.0
var made := 0
var last := ""
var repairs := 0              # finished on this machine (tests, HUD)
var holders := {}             # host: peer -> [index in list, seconds a repair takes, time]
var clock := 0.0
var sent := 0.0
var asked := 0.0
var random := RandomNumberGenerator.new()
var job := {}                 # what the local Chubz could repair now: {index, time, key, text}
var ui := CanvasLayer.new()
var panel: PanelContainer
var rows: Array = []
var signs := {}               # "kind uid" -> Node3D with label and sparks


func _ready() -> void:
	name = "Faults"
	random.randomize()
	wait = random.randf_range(FIRST.x, FIRST.y)
	_build_ui()


func authority() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- queries

func engine_out() -> bool:
	return list.any(func(f): return f.kind=="engine" and _index(f.uid)>=0 and flight.rocket.stack.entries[_index(f.uid)].get("active",false))


func lights_out(module_uid: int) -> bool:
	return list.any(func(f): return f.kind=="lights" and f.uid==(module_uid & ~RocketStack.OPPOSITE))


func _index(uid: int) -> int:
	var entries: Array = flight.rocket.stack.entries
	for i in entries.size():
		if int(entries[i].uid)==uid: return i
	return -1


## Nobody needs the engine right now.
func calm() -> bool:
	var b: RocketBody = flight.rocket
	if b.delivered_thrust>0 or b.throttle>0 or not flight.warp or flight.warp.factor>10: return false
	if b.on_ground:
		var home := false
		if not flight.world.icy:
			var pad: Vector3 = flight.world.local(PackedFloat64Array([0.0,flight.world.radius,0.0]))
			home = b.global_position.distance_to(pad)<flight.HOME_RANGE
		return flight.finished and not home and b.linear_velocity.length()<.3
	if not flight.pilot.mode in ["","Departure window","Kryos orbit"]: return false
	return EVA.reentry_time(flight.boarding)==INF


# ---------------------------------------------------------------- host: rolling

func _candidates() -> Array:
	var b: RocketBody = flight.rocket
	var found := []
	var stable := calm()
	for i in b.stack.entries.size():
		var row: Dictionary = b.stack.entries[i]
		var part: RocketPart = b.stack.parts[i]
		if stable and part.thrust>0 and not part.solid and row.get("active",false) and b.liquid_fuel()>0 and not engine_out():
			found.append(["engine",int(row.uid)])
		if row.id=="horizon" and _manned(int(row.uid)) and (b.on_ground or b.altitude()>20000):
			found.append(["lights",int(row.uid)])
	var wings: Array = b.bus.panels
	if b.bus.extension>=1 and (wings.size()>1 or stable) and not list.any(func(f): return f.kind=="solar"):
		var row: Dictionary = wings[random.randi()%wings.size()]
		found.append(["solar",int(row.uid)])
	return found.filter(func(c): return not list.any(func(f): return f.kind==c[0] and f.uid==c[1]))


func _manned(uid: int) -> bool:
	var peers: Array = Session.players.keys() if Session.online() else [Session.me()]
	return peers.any(func(p):
		var seat: int = flight.cabin.seat_id(p)
		return seat>=0 and (seat & ~RocketStack.OPPOSITE)==uid)


func _roll(real: float) -> void:
	if not flight.launched or flight.rocket.broken or not Session.career: return
	wait -= real
	if wait>0: return
	wait = 4.0
	if made>=MOST or list.size()>=2: return
	var options := _candidates()
	var fresh := options.filter(func(c): return c[0]!=last)
	if fresh: options = fresh
	if options.is_empty(): return
	var pick: Array = options[random.randi()%options.size()]
	# The engine waits for quiet moments, so take one when it comes.
	for c in options:
		if c[0]=="engine" and random.randf()<.6: pick = c
	strike(pick[0],pick[1])


## Breaks a part now. Also the entry for tests.
func strike(kind: String, uid: int) -> void:
	last = kind
	made += 1
	wait = random.randf_range(GAP.x,GAP.y)
	list.append({"kind":kind,"uid":uid,"fix":0.0})
	if flight.warp and flight.warp.factor>1: flight.warp.ask("stop")
	_changed()


func _changed() -> void:
	_apply()
	sent = 0.0
	if Session.is_host(): Session.send(Callable(Session,"rpc").bind("fault_state",packed()),24*list.size()+8)


func packed() -> Array:
	return list.map(func(f): return [f.kind,f.uid,snappedf(f.fix,.01)])


## Guest: the host's list.
func receive_state(data: Array) -> void:
	var fresh := []
	for row in data: fresh.append({"kind":String(row[0]),"uid":int(row[1]),"fix":float(row[2])})
	list = fresh
	_apply()


## Marks the broken parts on the rocket and tells the crew about news.
func _apply() -> void:
	var keys := {}
	for f in list: keys["%s %d" % [f.kind,f.uid]] = f
	for row in flight.rocket.stack.entries:
		row.fault = keys.has("engine %d" % row.uid) or keys.has("solar %d" % row.uid)
	for key in keys:
		if not signs.has(key):
			signs[key] = _sign(keys[key])
			Navigation.sound.alarm(true)
			flight.flight_hud.lines_book.tell("fault_"+keys[key].kind)
	for key in signs.keys():
		if keys.has(key): continue
		if is_instance_valid(signs[key]): signs[key].queue_free()
		signs.erase(key)
		repairs += 1
		Navigation.sound.alarm(false)
		flight.flight_hud.lines_book.tell("repaired")


# ---------------------------------------------------------------- repairing

## Where the broken part is, in the scene.
func spot(f: Dictionary) -> Vector3:
	var i := _index(f.uid)
	if i<0: return Vector3.INF
	var b: RocketBody = flight.rocket
	var at: Vector3 = b.stack.positions[i]
	if f.kind=="engine": at += RocketPart.orientation(b.stack.entries[i]).y*-.15*b.stack.parts[i].height
	return b.global_transform*at


func _gap(f: Dictionary, p: Vector3) -> float:
	var i := _index(f.uid)
	if i<0: return INF
	var b: RocketBody = flight.rocket
	var part: RocketPart = b.stack.parts[i]
	var d: Vector3 = b.global_transform.affine_inverse()*p-b.stack.positions[i]
	return Vector2(maxf(0,Vector2(d.x,d.z).length()-part.radius),maxf(0,absf(d.y)-part.height*.5)).length()


func _find_job() -> Dictionary:
	if list.is_empty() or flight.chart.visible or Navigation.page!="": return {}
	var boarding = flight.boarding
	if boarding.outside:
		var p = boarding.player
		if not is_instance_valid(p): return {}
		var eva: bool = boarding.eva.active
		if eva and (boarding.eva.held or boarding.eva.winding): return {}
		if not eva and flight.cargo and not flight.cargo.focus.is_empty(): return {}
		for i in list.size():
			if list[i].kind=="lights": continue
			if _gap(list[i],p.global_position+p.global_basis.y.normalized()*.4)<REACH:
				var tool: bool = eva or flight.social.held(Session.me())==1
				return {"index":i,"time":HAND if tool else BARE,"key":KEY_E,"text":"Hold E   Repair" if tool else "Hold E   Repair     2   Wrench is faster"}
		return {}
	var cabin = flight.cabin
	if cabin.walking():
		var pose: Array = cabin.poses[Session.me()]
		for i in list.size():
			if list[i].kind=="lights" and list[i].uid==(int(pose[2]) & ~RocketStack.OPPOSITE) and (pose[0] as Vector3+Vector3.UP*.45).distance_to(FUSE)<FUSE_REACH:
				return {"index":i,"time":HAND,"key":KEY_E,"text":"Hold E   Replace the fuse"}
		return {}
	return {"index":0,"time":REMOTE,"key":KEY_K,"text":"Hold K   Repair from the seat (slow)"}


func holding() -> bool:
	return not job.is_empty() and Input.is_physical_key_pressed(job.key)


## Host: a guest is holding (Session.scene_call).
func fault_hold(uid: int, kind: String, seconds: float) -> void:
	var peer := Session.caller(self)
	if peer: _hold(peer,uid,kind,maxf(HAND,seconds))


func _hold(peer: int, uid: int, kind: String, seconds: float) -> void:
	for i in list.size():
		if list[i].uid==uid and list[i].kind==kind: holders[peer] = [kind,uid,seconds,clock]


func _physics_process(dt: float) -> void:
	var real := dt/maxf(1.,Engine.time_scale)
	clock += real
	job = _find_job()
	if holding():
		var f: Dictionary = list[job.index]
		if authority(): _hold(Session.me(),f.uid,f.kind,job.time)
		elif clock>asked:
			asked = clock+.15
			Session.to_host(self,"fault_hold",[f.uid,f.kind,job.time],16)
	if not authority(): return
	_roll(real)
	for f in list.duplicate():
		if _index(f.uid)<0:       # staged away
			list.erase(f)
			_changed()
			continue
		var speed := 0.0
		for peer in holders.keys():
			var h: Array = holders[peer]
			if clock-h[3]>HOLD_TIMEOUT: holders.erase(peer)
			elif h[0]==f.kind and h[1]==f.uid: speed += 1./h[2]
		if speed>0: f.fix = minf(1.,f.fix+speed*real)
		else: f.fix = maxf(0.,f.fix-.1*real)
		if f.fix>=1.:
			list.erase(f)
			Contracts.repaired()
			_changed()
	if Session.is_host() and not list.is_empty():
		sent += real
		if sent>.2:
			sent = 0.
			Session.send(Callable(Session,"rpc").bind("fault_state",packed()),24*list.size()+8)


# ---------------------------------------------------------------- what the crew sees

func _sign(f: Dictionary) -> Node3D:
	var node := Node3D.new()
	add_child(node)
	if f.kind=="lights": return node
	var mark := Props.tag(node,"!",Vector3.UP*.1,120,.0011,26,BaseMaterial3D.BILLBOARD_ENABLED)
	mark.name = "Mark"
	mark.fixed_size = true
	mark.no_depth_test = true
	mark.modulate = SetDressing.ORANGE
	mark.outline_modulate = Color("#10262d")
	var arc := ParticleProcessMaterial.new()
	arc.direction = Vector3.UP
	arc.spread = 180
	arc.initial_velocity_min = .8
	arc.initial_velocity_max = 2.6
	arc.gravity = Vector3.DOWN*(0. if flight.rocket.altitude()>flight.world.top else 3.)
	arc.scale_min = .4
	arc.scale_max = 1.
	arc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	var i := _index(f.uid)
	arc.emission_sphere_radius = flight.rocket.stack.parts[i].radius*.9 if i>=0 else .3
	arc.color = Color("#9fe8ff") if f.kind=="solar" else Color("#ffc26a")
	var sparks := Kit.emitter(26,.55,arc,Kit.sprite(Kit.streak(),true,false,true),Vector2(.035,.24))
	sparks.name = "Sparks"
	sparks.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	sparks.explosiveness = .75
	sparks.local_coords = true
	node.add_child(sparks)
	return node


func _process(_dt: float) -> void:
	position = Vector3.ZERO
	var show_marks: bool = flight.boarding.outside
	for f in list:
		var node = signs.get("%s %d" % [f.kind,f.uid])
		if not is_instance_valid(node) or f.kind=="lights": continue
		var at := spot(f)
		node.visible = at!=Vector3.INF
		if node.visible: node.global_position = at
		node.get_node("Mark").visible = show_marks
	panel.visible = not list.is_empty() and Navigation.page=="" and not flight.mission.open and not flight.chart.visible
	if not panel.visible: return
	for i in rows.size():
		var row: Dictionary = rows[i]
		row.box.visible = i<list.size()
		if i>=list.size(): continue
		var f: Dictionary = list[i]
		row.title.text = NAMES[f.kind]
		row.hint.text = job.text if not job.is_empty() and job.index==i else _advice(f)
		row.bar.value = f.fix*100.
		row.bar.visible = f.fix>.005
	panel.reset_size()


func _advice(f: Dictionary) -> String:
	if f.kind=="lights": return "Float to the fuse box   (U   Unstrap)" if not flight.cabin.walking() else "Red lamp on the wall: the fuse box"
	if flight.boarding.outside: return "Follow the  !  mark"
	if flight.rocket.on_ground: return "Go outside   (hold F)"
	return "Go outside: pilot  X,  crew  hold F"


func _build_ui() -> void:
	ui.layer = 4
	ui.set_meta("keep_outside",true)
	add_child(ui)
	panel = PanelContainer.new()
	var skin := SetDressing.surface(Color("#2a1410ee"),12,SetDressing.ORANGE,2)
	skin.content_margin_left = 16
	skin.content_margin_right = 18
	skin.content_margin_top = 8
	skin.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel",skin)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.position = Vector2(22,640)
	panel.custom_minimum_size.x = 400
	ui.add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",10)
	panel.add_child(stack)
	for i in 2:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation",1)
		stack.add_child(box)
		var title := SetDressing.label(box,"",21)
		title.add_theme_font_override("font",SetDressing.font("bold"))
		title.add_theme_color_override("font_color",SetDressing.ORANGE)
		var hint := SetDressing.label(box,"",17)
		hint.add_theme_font_override("font",SetDressing.font("bold"))
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(360,12)
		bar.show_percentage = false
		bar.add_theme_stylebox_override("background",SetDressing.surface(Color("#06151d"),6,SetDressing.PANEL_EDGE,1))
		bar.add_theme_stylebox_override("fill",SetDressing.surface(SetDressing.TEAL,6))
		box.add_child(bar)
		rows.append({"box":box,"title":title,"hint":hint,"bar":bar})
	panel.hide()
