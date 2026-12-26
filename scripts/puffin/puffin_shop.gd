extends Node3D
## The Puffin in the assembly hall: it stands on its turntable, E buys it (once and for good),
## E sends it into the Vehicle Bay of the rocket and brings it back. A Puffin that stays here
## waits beside the launch pad. Online the host pays; everybody may load it.

const Props := preload("res://scripts/props.gd")
const SPOT := Vector3(22,0,22)
const NEAR := 5.6                     # m from the middle of the stand
const BAY := 7.0
const FLY := 1.5                      # s from the stand to the bay

var hall: HallSession
var model: Node3D
var shape: CollisionShape3D
var turn := 0.0
var flying := -1.0                    # 0..1 on the way, -1 at rest
var inward := true
var bay: Garage
var prompt := Label.new()
var fan := 0.0


func _ready() -> void:
	name = "PuffinShop"
	position = SPOT
	var steel := Props.paint(Color("#2c343a"),.55,.6)
	var rim := Props.paint(Color("#e2662c"),.45,.2)
	Props.mesh(self,Props.tube(3.45,3.3,.16),Vector3(0,.08,0),steel)
	Props.drum(self,3.12,.05,Vector3(0,.18,0),Props.paint(Color("#454f56"),.7,.35))
	for i in 24:
		var a := TAU*i/24.0
		var pad := Props.box(self,Vector3(.34,.05,.1),Vector3(sin(a)*3.26,.17,cos(a)*3.26),rim if i%2 else steel)
		pad.rotation.y = a
	var plate := StaticBody3D.new()
	var disc := CylinderShape3D.new()
	disc.radius = 3.4
	disc.height = .2
	var base := CollisionShape3D.new()
	base.shape = disc
	base.position.y = .1
	plate.add_child(base)
	var box := BoxShape3D.new()
	box.size = Vector3(2.7,1.7,5.0)
	shape = CollisionShape3D.new()
	shape.shape = box
	shape.position.y = 1.0
	plate.add_child(shape)
	add_child(plate)
	model = load("res://assets/models/puffin.glb").instantiate()
	add_child(model)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.add_theme_font_size_override("font_size",26)
	prompt.add_theme_color_override("font_color",Color("#dffcf6"))
	prompt.add_theme_color_override("font_outline_color",Color.BLACK)
	prompt.add_theme_constant_override("outline_size",6)
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt.offset_left = -700
	prompt.offset_right = 700
	prompt.offset_top = 110
	var canvas := CanvasLayer.new()
	canvas.layer = 21
	add_child(canvas)
	canvas.add_child(prompt)


## Vehicle Bays of the rocket being built (not of parts lying around).
func bays() -> Array:
	var out := []
	for g: Garage in get_tree().get_nodes_in_group("chubz_garage"):
		if hall.is_ancestor_of(g) and hall.assembly.index_of(g.uid())>=0 and hall.rocket.is_ancestor_of(g):
			g.row = Workshop.layout[hall.assembly.index_of(g.uid())]      # a guest gets new rows with every change
			out.append(g)
	return out


func full() -> Garage:
	for g: Garage in bays():
		if g.loaded(): return g
	return null


func empty() -> Garage:
	for g: Garage in bays():
		if not g.loaded(): return g
	return null


func nearby(at := hall.player.global_position) -> bool:
	if at.distance_to(global_position)<NEAR: return true
	for g: Garage in bays():
		if at.distance_to(g.global_position)<BAY: return true
	return false


## What E does here, and the words for it. Creative has Puffins enough: one for every bay.
func offer() -> Array:
	if flying>=0.0 or not nearby(): return ["",""]
	var beside := hall.player.global_position.distance_to(global_position)<NEAR
	if not Career.has_puffin():
		if not beside: return ["",""]
		if Session.is_client(): return ["","H-3 Puffin   %s\nThe host pays" % Career.cash(Career.PUFFIN)]
		if Career.money()<Career.PUFFIN: return ["","H-3 Puffin   %s\n%s short" % [Career.cash(Career.PUFFIN),Career.cash(Career.PUFFIN-Career.money())]]
		return ["buy","E   Buy the H-3 Puffin   %s\nYours for good" % Career.cash(Career.PUFFIN)]
	if full(): return ["swap","E   Take the Puffin out of the bay"]
	if empty(): return ["swap","E   Load the Puffin into the Vehicle Bay"]
	return ["","The Puffin will wait at the launch pad\nTo take it along, build in a G-12 Vehicle Bay"] if beside else ["",""]


func press() -> bool:
	var what: String = offer()[0]
	if what=="": return false
	if what=="buy":
		var no := Career.buy_puffin()
		hall.show_notice(no if no else "The Puffin is yours",Color("#ffc36b") if no else Color("#7fe6d6"))
	elif Session.is_client(): hall.net.send_act("puffin",[])
	else: swap()
	return true


## Host or Solo.
func swap() -> void:
	if flying>=0.0 or not Career.has_puffin(): return
	var g := full()
	if g:
		Cargo.set_slot(g.row,0,"")
	else:
		g = empty()
		if not g: return
		Cargo.set_slot(g.row,0,"puffin")
	hall.assembly.weigh()
	hall.refresh()
	if hall.cargo.net: hall.cargo.net.push()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_E and hall.player.active \
			and not hall.console_open and not hall.crane.on_gantry() and hall.cargo.prompt.text=="" and press():
		get_viewport().set_input_as_handled()


var was := -1                         # uid of the bay that had it a moment ago


func _process(dt: float) -> void:
	var g := full()
	var uid := g.uid() if g else -1
	if was== -1 and uid!=-1 and seen: _go(g,true)
	elif was!=-1 and uid== -1:
		var from: Garage = null
		for other: Garage in bays():
			if other.uid()==was: from = other
		if from: _go(from,false)
	was = uid
	seen = true
	turn += dt*.25
	var stand := Transform3D(Basis(Vector3.UP,turn),Vector3(0,.22,0)).scaled_local(Vector3.ONE*2.0)
	if flying>=0.0:
		flying += dt/FLY
		if flying>=1.0 or not is_instance_valid(bay) or not bay.is_inside_tree():
			flying = -1.0
			if is_instance_valid(bay): bay.t = 0.0
		else:
			var u := smoothstep(0.0,1.0,clampf((flying if inward else 1.0-flying)*1.15-.1,0.0,1.0))
			var a := global_transform*stand
			var b := bay.global_transform*Transform3D(Basis(Vector3.UP,PI),Vector3(0,Garage.REST,0))
			var out := bay.global_transform*Vector3(0,Garage.REST,3.2)
			var p := a.origin.bezier_interpolate(a.origin+Vector3.UP*6.0,out+(out-b.origin)*1.2,b.origin,u)
			model.global_transform = Transform3D(Basis(a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(),smoothstep(.15,.75,u))).scaled(Vector3.ONE*2.0),p)
			model.visible = true
			bay.t = Garage.DOOR*clampf(minf(flying,1.0-flying)*6.0,0.0,1.0)
			fan += dt*30.0
	for other: Garage in bays():
		if other==bay and flying>=0.0:
			other.pose()
			if other.load_model: other.load_model.visible = false
		elif other.load_model==null and other.loaded() or other.load_model and not other.loaded() or other.t>0.0:
			other.t = 0.0
			other.pose()
		if other.load_model and flying<0.0: other.load_model.visible = true
	if flying<0.0:
		model.transform = stand
		model.visible = g==null or not Career.on()
	shape.disabled = not model.visible or flying>=0.0
	shape.rotation.y = turn
	var blades := model.find_child("Fan",true,false) as Node3D
	if blades and flying>=0.0: blades.rotate_object_local(Vector3.FORWARD,dt*25.0)
	var line: String = offer()[1] if hall.player.active and not hall.console_open and not hall.crane.on_gantry() else ""
	prompt.text = line if hall.cargo.prompt.text=="" else ""


var seen := false


func _go(g: Garage, into: bool) -> void:
	bay = g
	inward = into
	flying = 0.0
