extends Node3D
## The Puffins in the assembly hall: one stands on the turntable, E buys it (once and for good),
## G a second one. E sends one into a Vehicle Bay of the rocket and brings it back. Those that
## stay here wait beside the launch pad. Online the host pays; everybody may load it.

const Props := preload("res://scripts/props.gd")
const SPOT := Vector3(22,0,22)
const NEAR := 5.6                     # m from the middle of the stand
const BAY := 7.0
const FLY := 1.5                      # s from the stand to the bay

var hall: HallSession
var model: Node3D
var spare: Node3D                     # holds the stand while the other one flies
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
	spare = load("res://assets/models/puffin.glb").instantiate()
	spare.visible = false
	add_child(spare)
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


## Puffins that are not in a bay. Creative has enough: one for every bay.
func left() -> int:
	if not Career.on(): return 9
	return maxi(0,Career.at_hand()-bays().filter(func(g): return g.loaded()).size())


func beside(at := hall.player.global_position) -> bool:
	return at.distance_to(global_position)<NEAR


## The bay E is about: the one at hand, or from the stand the next empty one. Null: nothing to do.
func pick(at := hall.player.global_position) -> Garage:
	if not beside(at):
		var near: Garage = null
		for g: Garage in bays():
			if at.distance_to(g.global_position)<BAY and (not near or at.distance_to(g.global_position)<at.distance_to(near.global_position)): near = g
		if near and (near.loaded() or left()>0): return near
		return null
	return empty() if empty() and left()>0 else full()


func _second() -> bool:
	return Career.on() and not Session.is_client() and flying<0.0 and beside() and Career.puffins()==1


## What E does here, and the words for it.
func offer() -> Array:
	if flying>=0.0 or not nearby(): return ["",""]
	if not Career.has_puffin():
		if not beside(): return ["",""]
		if Session.is_client(): return ["","H-3 Puffin   %s\nThe host pays" % Career.cash(Career.PUFFIN)]
		if Career.money()<Career.PUFFIN: return ["","H-3 Puffin   %s\n%s short" % [Career.cash(Career.PUFFIN),Career.cash(Career.PUFFIN-Career.money())]]
		return ["buy","E   Buy the H-3 Puffin   %s\nYours for good" % Career.cash(Career.PUFFIN)]
	var more := "\nG   Buy a second one   %s" % Career.cash(Career.PUFFIN) if _second() else ""
	var g := pick()
	if g: return ["swap",("E   Take the Puffin out of the bay" if g.loaded() else "E   Load the Puffin into the Vehicle Bay")+more]
	return ["","The Puffin will wait at the launch pad\nTo take it along, build in a G-12 Vehicle Bay"+more] if beside() else ["",""]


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
func swap(at := hall.player.global_position) -> void:
	if flying>=0.0 or not Career.has_puffin(): return
	var g := pick(at)
	if not g: return
	Cargo.set_slot(g.row,0,"" if g.loaded() else "puffin")
	hall.assembly.weigh()
	hall.refresh()
	if hall.cargo.net: hall.cargo.net.push()


func second() -> bool:
	if not _second(): return false
	var no := Career.buy_puffin()
	hall.show_notice(no if no else "Two Puffins, one for each of you",Color("#ffc36b") if no else Color("#7fe6d6"))
	return true


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or not hall.player.active \
			or hall.console_open or hall.crane.on_gantry() or hall.cargo.prompt.text!="": return
	var code: int = event.physical_keycode if event.physical_keycode else event.keycode
	if code==KEY_E and press() or code==KEY_G and second(): get_viewport().set_input_as_handled()


var was := {}                         # uids of the bays that had one a moment ago


func _process(dt: float) -> void:
	var now := {}
	for g: Garage in bays():
		if g.loaded(): now[g.uid()] = true
		if seen and g.loaded()!=was.has(g.uid()): _go(g,g.loaded())
	was = now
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
		model.visible = left()>0 or not Career.has_puffin()
	spare.transform = stand
	spare.visible = flying>=0.0 and left()>(0 if inward else 1)
	shape.disabled = not (model.visible if flying<0.0 else spare.visible)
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
