extends Node
## Scan probes over Kryos (v0.0.44.5). A rack of six travels in a cargo bay. In orbit, on the cable:
## LMB opens the bay, takes a probe, pushes it off. It flies where it was pushed: straight down it maps
## what lies below, towards the horizon it goes round to the far side, past the horizon it is gone.
## The host decides and keeps the map (Contracts.scan); everybody sees the probe leave (job_event).

const RACK := 6
const REACH := 3.6                    # m from the mouth of the bay
const FLOOR := 11000.0                # m, the same as for the suit
const FAR := 125.0                    # degrees round the moon for a push at the horizon
const SLACK := 1.05                   # .. and this much over it still counts
const DRIFT := 3.0                    # s until the wings are out and the engine starts
const DELAY := 7.0                    # s until its part of the map is there
const SIZE := .95

var flight
var held := {}                        # peer -> true
var models := {}                      # peer -> the probe in the hands
var flying: Array = []                # {node, off, way, spin, t, hit}
var due: Array = []                   # host: [seconds left, direction]
var known := 0
var was := 0.0
var clock := 0.0
var bay: CargoBay = null              # local: the one in reach
var what := ""                        # local: open, take, push
var layer := CanvasLayer.new()
var words := Label.new()
var chart := Control.new()
var aim := {}                         # {hit, dir, gain}
var tests := false


func _ready() -> void:
	name = "Probes"
	process_physics_priority = 50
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
	words.offset_top = 70
	words.offset_bottom = 150
	words.offset_left = -700
	words.offset_right = 700
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(words)
	chart.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chart.draw.connect(_draw)
	layer.add_child(chart)
	layer.hide()
	known = Contracts.scan().size()
	was = Contracts.coverage()


func authority() -> bool:
	return not Session.is_client()


# ---------------------------------------------------------------- queries


func _orbit() -> bool:
	var b: RocketBody = flight.rocket
	return flight.launched and flight.world.icy and not b.broken and not b.on_ground and b.delivered_thrust<=0.0 and b.altitude()>=FLOOR


func _crew() -> Array:
	if flight.net: return flight.net.eva_crew.keys()
	return [Session.me()] if flight.boarding.eva.active else []


## Somebody is out there and the bay has probes: its doors may move (cargo_yard.gd).
func opens(b: CargoBay) -> bool:
	return _orbit() and not _crew().is_empty() and (left(b.row)>0 or not held.is_empty()) and flight.cargo.vehicle_of(b)==flight.rocket


static func left(row: Dictionary) -> int:
	var n := 0
	var cells := Cargo.contents(row)
	var state := Cargo.conditions(row)
	for i in cells.size():
		if cells[i]=="probes": n += roundi(state[i]*RACK)
	return n


func _body(peer: int) -> Node3D:
	if peer==Session.me(): return flight.boarding.player if flight.boarding.eva.active and is_instance_valid(flight.boarding.player) else null
	if flight.net and flight.net.avatars and flight.net.avatars.avatars.has(peer): return flight.net.avatars.avatars[peer].body
	return null


## Where a push from the planet point `r` along `d` leads: {hit, dir}. The angle from straight down
## decides how far round the moon it goes.
static func course(r: Vector3, d: Vector3) -> Dictionary:
	var up := r.normalized()
	var a := (-up).angle_to(d)
	var horizon := asin(clampf(75000.0/r.length(),0.0,1.0))
	if a>horizon*SLACK: return {"hit":false,"dir":up}
	var side := d.slide(up)
	if side.length()<.0001: return {"hit":true,"dir":up}
	return {"hit":true,"dir":up.rotated(up.cross(side.normalized()).normalized(),deg_to_rad(FAR)*pow(clampf(a/horizon,0.0,1.0),1.2))}


# ---------------------------------------------------------------- host


func run(peer: int, args: Array) -> String:
	if args.is_empty(): return ""
	if not peer in _crew(): return ""
	match String(args[0]):
		"open":
			var b: CargoBay = flight.cargo.bay_by_uid(int(args[1]))
			if not b or not opens(b): return ""
			flight.cargo.door_open[b.uid()] = true
			_push_state()
		"take":
			var b: CargoBay = flight.cargo.bay_by_uid(int(args[1]))
			if not b or held.has(peer) or not opens(b): return ""
			if not _change(b,-1): return "The rack is empty"
			held[peer] = true
			_push_state()
			flight.jobs.news("probe",["take",peer])
		"back":
			if not held.has(peer): return ""
			_put_back(peer)
		"push":
			if not held.has(peer): return ""
			var from := args[1] as PackedFloat64Array
			var way := (args[2] as Vector3).normalized()
			if not from or from.size()!=3 or way.length()<.5: return ""
			held.erase(peer)
			var path := course(Vector3(from[0],from[1],from[2]),way)
			if path.hit: due.append([DELAY,path.dir])
			flight.jobs.news("probe",["push",peer,from,way,path.hit])
	return ""


func _put_back(peer: int) -> void:
	held.erase(peer)
	for b in flight.cargo.bays():
		if flight.cargo.vehicle_of(b)==flight.rocket and _change(b,1): break
	_push_state()
	flight.jobs.news("probe",["back",peer])


func _change(b: CargoBay, by: int) -> bool:
	var cells := Cargo.contents(b.row)
	var state := Cargo.conditions(b.row)
	for i in cells.size():
		if cells[i]!="probes": continue
		var n := roundi(state[i]*RACK)+by
		if n<0 or n>RACK: continue
		Cargo.set_condition(b.row,i,float(n)/RACK)
		return true
	return false


func _push_state() -> void:
	if flight.cargo.net: flight.cargo.net.push()


# ---------------------------------------------------------------- every machine


func receive(args: Array) -> void:
	var peer := int(args[1])
	match String(args[0]):
		"take": held[peer] = true
		"back": held.erase(peer)
		"push":
			held.erase(peer)
			var from := args[2] as PackedFloat64Array
			_launch(flight.world.local(from),args[3],bool(args[4]))
			if not args[4]: flight.social.note("%s   •   it waves, it is not coming back" % ("Missed Kryos" if peer==Session.me() else Session.player_name(peer)+" missed Kryos"))


func _model() -> Node3D:
	var node: Node3D = load("res://assets/models/kryos_probe.glb").instantiate()
	node.scale = Vector3.ONE*SIZE
	return node


## `open` 0..1: the wings lie along the body or stand out.
static func unfold(node: Node3D, open: float) -> void:
	for k in 3:
		var wing := node.find_child("Wing%d" % k,true,false) as Node3D
		if wing: wing.rotation.x = deg_to_rad(100.0)*smoothstep(0.0,1.0,open)


func _launch(at: Vector3, way: Vector3, hit: bool) -> void:
	var node := _model()
	node.top_level = true
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	var jet := OmniLight3D.new()
	jet.light_color = Color("#9fe8ff")
	jet.omni_range = 5.0
	jet.light_energy = 0.0
	jet.position.z = .35
	jet.name = "Jet"
	node.add_child(jet)
	var flame := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = .045
	cone.bottom_radius = .0
	cone.height = .6
	flame.mesh = cone
	flame.name = "Flame"
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.albedo_color = Color(.45,.85,1.0,.75)
	flame.material_override = glow
	flame.rotation.x = PI*.5
	flame.position.z = .54
	flame.hide()
	node.add_child(flame)
	flying.append({"node":node,"off":at-flight.rocket.global_position,"way":way,"t":0.0,"hit":hit,"roll":randf_range(-1.6,1.6),"tip":Vector3(randf()-.5,randf()-.5,randf()-.5)})


## In the hands: a child of the eye for the own Chubz, so that it points where the push will go, of the
## body for the others. The ship makes 350 m/s, a node of its own would hang metres behind.
func _hold(peer: int, body: Node3D) -> void:
	var own := peer==Session.me()
	var parent: Node3D = body.camera if own else body
	var k := 1.0/body.global_basis.get_scale().x
	if not models.has(peer) or not is_instance_valid(models[peer]) or models[peer].get_parent()!=parent:
		if models.has(peer) and is_instance_valid(models[peer]): models[peer].queue_free()
		models[peer] = _model()
		parent.add_child(models[peer])
		models[peer].scale = Vector3.ONE*SIZE*k
		models[peer].position = Vector3(0,-.27,-.66)*k if own else Vector3(0,.98,-.52-.17*k)
		unfold(models[peer],0.0)
	var here: Transform3D = body.global_transform.affine_inverse()*models[peer].global_transform
	var side: Vector3 = here.basis.x*.225
	body.set("cargo_hands",[models[peer].global_position,models[peer].global_position])
	body.set("grips",[here.origin-side,here.origin+side])


func _physics_process(dt: float) -> void:
	clock += dt
	for peer in models.keys():
		if held.has(peer) and _body(peer): continue
		var body := _body(peer)
		if body:
			body.set("cargo_hands",[])
			body.set("grips",[])
		if is_instance_valid(models[peer]): models[peer].queue_free()
		models.erase(peer)
	for peer in held:
		var body := _body(peer)
		if body: _hold(peer,body)
	if authority():
		var crew := _crew()
		for peer in held.keys():
			if not peer in crew: _put_back(peer)
		for d in due: d[0] -= dt
		for d in due.filter(func(d): return d[0]<=0.0): Contracts.add_scan(d[1])
		due = due.filter(func(d): return d[0]>0.0)
	_look()
	_news()


func _process(dt: float) -> void:
	# The ship moves 5 m a tick: only its drawn pose (between two ticks) holds still for the eye.
	var ship: Vector3 = flight.rocket.get_global_transform_interpolated().origin
	for f in flying:
		f.t += dt
		var node: Node3D = f.node
		var t: float = f.t
		var burn := maxf(0.0,t-DRIFT)
		f.off += f.way*(1.5+7.0*burn*burn)*dt
		var tumble := (1.0-smoothstep(1.6,DRIFT,t))*minf(1.0,t*2.0)
		var b := Basis.looking_at(f.way,Vector3.UP if absf(f.way.y)<.95 else Vector3.RIGHT)*Basis(Vector3.BACK,f.roll*minf(t,DRIFT)+(.0 if f.hit else burn*3.0))
		b = Basis(f.tip.normalized(),tumble*.5*sin(t*2.6))*b
		node.global_transform = Transform3D(b.scaled(Vector3.ONE*SIZE),ship+f.off)
		unfold(node,clampf((t-1.0)/1.3,0.0,1.0))
		var on := burn>0.0
		node.get_node("Flame").visible = on
		node.get_node("Flame").scale = Vector3.ONE*(1.0+.25*sin(t*61.0))
		node.get_node("Jet").light_energy = 1.4 if on else 0.0
		if t>16.0: node.queue_free()
	flying = flying.filter(func(f): return f.t<=16.0)


## A new part of the map came in: from this machine or from the host.
func _news() -> void:
	var n := Contracts.scan().size()
	if n==known: return
	var now := Contracts.coverage()
	if n>known:
		if now>=Contracts.ENOUGH and was<Contracts.ENOUGH:
			flight.station.plate("KRYOS IS MAPPED","The computer filled in the rest by itself.\nSix places for a base are on the map (M).",false)
		elif was<Contracts.ENOUGH:
			flight.station.plate("%d%% OF KRYOS" % roundi(now*100.0),"%d%% new.  %d%% are enough." % [roundi((now-was)*100.0),roundi(Contracts.ENOUGH*100.0)] if now-was>.01 else "It mapped what you had already. Push the next one somewhere else.",false)
	known = n
	was = now


# ---------------------------------------------------------------- the local Chubz


func _look() -> void:
	what = ""
	bay = null
	aim = {}
	var me := Session.me()
	var p := _body(me)
	if not p or flight.mission.open or flight.chart.visible or not flight.world.icy:
		layer.hide()
		return
	if held.has(me):
		what = "push"
		var from: PackedFloat64Array = flight.world.planet(p.camera.global_position)
		aim = course(Vector3(from[0],from[1],from[2]),-p.camera.global_basis.z)
		aim.gain = Contracts.coverage(aim.dir)-Contracts.coverage() if aim.hit else 0.0
		words.text = "LMB   Push it off      RMB   Put it back\n"+("New ground: %d%% of Kryos" % roundi(aim.gain*100.0) if aim.hit and aim.gain>.01 else "Mapped already" if aim.hit else "That way it misses Kryos")
	else:
		var chest: Vector3 = p.global_position+p.global_basis.y*.86
		var gap := REACH
		for b: CargoBay in flight.cargo.bays():
			if left(b.row)<=0 or flight.cargo.vehicle_of(b)!=flight.rocket or b.reach(chest)>gap: continue
			gap = b.reach(chest)
			bay = b
		if bay and _orbit():
			what = "take" if bay.open>.6 else "open"
			words.text = "LMB   Take a probe      %d left" % left(bay.row) if what=="take" else "LMB   Open the bay"
	layer.visible = what!=""
	chart.visible = what=="push"
	if chart.visible: chart.queue_redraw()


func act(second := false) -> void:
	match what:
		"open": _ask(["open",bay.uid()])
		"take": if not second: _ask(["take",bay.uid()])
		"push":
			if second:
				_ask(["back"])
				return
			var cam: Camera3D = _body(Session.me()).camera
			var way := -cam.global_basis.z
			_ask(["push",flight.world.planet(cam.global_position+way*.5),way])
			# Every push has two ends.
			flight.boarding.eva.drift -= flight.boarding.eva.rail.global_basis.orthonormalized().transposed()*way*.12 if not flight.boarding.eva.held else Vector3.ZERO


func _ask(args: Array) -> void:
	if authority(): run(Session.me(),args)
	elif flight.cargo.net: flight.cargo.net.ask("probe",args)


func _input(event: InputEvent) -> void:
	if what=="" or not event is InputEventMouseButton or not event.pressed or Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED: return
	if event.button_index!=MOUSE_BUTTON_LEFT and (event.button_index!=MOUSE_BUTTON_RIGHT or what!="push"): return
	act(event.button_index==MOUSE_BUTTON_RIGHT)
	get_viewport().set_input_as_handled()


## Kryos laid flat round the ship: the middle is below, the rim is the far side, up is where one looks.
func _draw() -> void:
	var p := _body(Session.me())
	if not p or aim.is_empty(): return
	var size := chart.size
	var r := 104.0
	var mid := Vector2(size.x*.5+390.0,size.y*.5+40.0)
	var tint := Color("#38d9c5") if aim.hit else Color("#ff8a3a")
	chart.draw_arc(size*.5,13.0,0,TAU,32,Color(0,0,0,.5),4.0,true)
	chart.draw_arc(size*.5,13.0,0,TAU,32,tint,2.0,true)
	chart.draw_circle(mid,r+9.0,Color(.02,.07,.11,.72))
	chart.draw_arc(mid,r+9.0,0,TAU,64,Color("#bfe6f2",.5),1.5,true)
	var q: Vector3 = flight.world.radial(p.camera.global_position)
	var up := q.normalized()
	var fore: Vector3 = (-p.camera.global_basis.z).slide(up)
	if fore.length()<.05: fore = p.camera.global_basis.y.slide(up)
	fore = fore.normalized()
	var right := fore.cross(up)
	for i in Contracts.POINTS:
		var n: Vector3 = Contracts.point(i)
		var a := up.angle_to(n)
		var side := n.slide(up)
		var at := mid+Vector2(side.dot(right),-side.dot(fore)).normalized()*r*a/PI
		var done: bool = Contracts.covered(i)
		var next: bool = aim.hit and n.dot(aim.dir)>Contracts.CAP
		var c := Color("#38d9c5") if done else Color("#ffb347") if next else Color("#48606e",.8)
		chart.draw_circle(at,2.3 if done or next else 1.5,c)
	chart.draw_circle(mid,3.5,Color.WHITE)
	var face := SetDressing.font("bold")
	chart.draw_string(face,mid+Vector2(-r,r+34.0),"KRYOS   %d%%" % roundi(Contracts.coverage()*100.0),HORIZONTAL_ALIGNMENT_CENTER,r*2.0,18,Color("#dffcf6"))
