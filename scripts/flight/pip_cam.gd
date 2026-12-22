extends SubViewport
## Animates the Chubz portrait from flight telemetry and manual reactions.

const Telemetry = preload("res://scripts/flight/telemetry.gd")

const Kit = preload("res://scripts/social/kit.gd")
const Chubz = preload("res://scripts/chubz/chubz.gd")
var space_time: float = 0.0
var orbit_time: float = 0.0
var stable: bool = false
var manual: String = ""
var manual_time: float = 0.0
var landed: bool = false
var separation: float = 0.0
var suit := Chubz.new()
var mood: String = "IDLE"
var held: float = 0.0
var spin: float = 0.0
var load_g: float = 1.0
var crash_time: float = 0.0
## v22 warp: a raised hand (the crew vote), `raise` eases 0..1.
var hand_up: bool = false
var raise: float = 0.0


func _ready() -> void:
	var room := Node3D.new()
	add_child(room)
	SetDressing.sky(room,true)
	SetDressing.box(room,Vector3(4,3,.1),Vector3(0,1,-1.0),Color("#142d38"))
	SetDressing.box(room,Vector3(1.24,1.72,.23),Vector3(0,.9,-.74),Color("#273844"))
	for side in [-1,1]:
		SetDressing.box(room,Vector3(.16,1.30,.33),Vector3(side*.70,.86,-.56),Color("#855638"))
		for i in 4:
			SetDressing.box(room,Vector3(.19,.035,.04),Vector3(side*.93,1.26+i*.11,-.90),
				Color("#6ed2d3") if i!=2 else Color("#ff9d59"))
	room.add_child(suit)
	suit.seated = true
	var fill := OmniLight3D.new()
	fill.position = Vector3(-1.0,1.75,1.7)
	fill.light_energy = .55
	fill.light_color = Color("#ffe4cc")
	room.add_child(fill)
	var rim := OmniLight3D.new()
	rim.position = Vector3(1.0,1.75,-.35)
	rim.light_color = Color("#58dbff")
	rim.light_energy = 1.1
	room.add_child(rim)
	var camera := Camera3D.new()
	camera.position = Vector3(0,1.20,2.62)
	camera.fov = 38
	room.add_child(camera)


var action:=0
var played:=99.
var gear:=0
var shown:=0
var tool_mesh:Node3D

func gesture(id:int,from:=0.):
	action=id
	played=from
	var face:int=Kit.FACE[id] if id<Kit.FACE.size() else 0
	if face:
		emote(face)
		mood=manual

func emote(index: int) -> void:
	manual = ["LAUGH","SAD","JOY","ANGRY"][index-1]
	manual_time = 3.2


func react(body: Telemetry, delta: float) -> void:
	var weight := 1.0-exp(-9*delta)
	spin = lerpf(spin,body.spin,weight)
	var drag := RocketForces.drag(body.velocity,body.altitude_asl,.75)
	var force := body.basis.y * body.thrust + drag
	load_g = lerpf(load_g,force.length() / (body.mass*9.80665),weight)
	var next := "IDLE"
	separation = maxf(0,separation-delta)
	if body.broken:
		crash_time += delta
		next = "CRASH" if crash_time < 1.35 else "NERVOUS"
	elif landed:
		next = "EXCITED"
	elif body.launched:
		if body.altitude_asl>body.air_top: space_time += delta
		if stable: orbit_time += delta
		if body.heat_load>.72 or body.flux>55:
			next = "SCARED"
		elif body.chute_state=="Deploying":
			next = "RELIEF"
		elif body.chute_state=="Deployed":
			next = "ZERO_G"
		elif separation>1.0:
			next = "NO_FUEL"
		elif separation>0:
			next = "EXCITED"
		elif stable and orbit_time<5:
			next = "ORBIT"
		elif body.altitude_asl>body.air_top and space_time<5:
			next = "AWE" if space_time<2.5 else "EXCITED"
		elif body.altitude_asl>body.air_top and load_g<.16:
			next = "ZERO_G"
		elif spin > 1.35 or body.velocity.dot(body.up) < -15:
			next = "SCARED"
		elif load_g > 2.45:
			next = "HIGH_G"
		elif body.fuel <= 0 and body.capacity>0:
			next = "NO_FUEL"
		elif spin > .48 or body.basis.y.dot(body.up) < .8:
			next = "NERVOUS"
		elif body.altitude_asl > 3 and load_g < .16:
			next = "ZERO_G"
		elif body.thrust > 0:
			next = "EXCITED"
	manual_time = maxf(0,manual_time-delta/maxf(1.,Engine.time_scale))
	if manual_time>0 and not body.broken:
		next = manual
	held += delta
	if next != mood and (held > .55 or next == "CRASH"):
		mood = next
		held = 0
	animate(delta)


func animate(delta: float) -> void:
	raise = move_toward(raise,1.0 if hand_up else 0.0,delta*3.5)
	played+=delta/maxf(1.,Engine.time_scale)
	if action and played>=Kit.length(action): action=0
	if shown!=gear:
		if tool_mesh: tool_mesh.queue_free()
		shown=gear
		tool_mesh=Kit.prop(gear) if gear else null
		if tool_mesh:
			suit.hands[1].add_child(tool_mesh)
			tool_mesh.position=Vector3(0,-.135,-.03)
			tool_mesh.scale=Vector3.ONE*.66
	if tool_mesh: tool_mesh.visible=(not action or action in [12,13]) and raise<.01
	suit.mood = mood
	suit.action = action
	suit.played = played
	suit.hand_up = raise
	suit.equipped = tool_mesh!=null and tool_mesh.visible
	suit.animate(delta)
	if tool_mesh: tool_mesh.basis = suit.hands[1].basis.orthonormalized().inverse().scaled_local(Vector3.ONE*.66)
