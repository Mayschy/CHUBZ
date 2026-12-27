extends SubViewport
## Animates the Chubz portrait from flight telemetry and manual reactions.

const Telemetry = preload("res://scripts/flight/telemetry.gd")

const Props = preload("res://scripts/props.gd")
const Kit = preload("res://scripts/social/kit.gd")
const Chubz = preload("res://scripts/chubz/chubz.gd")
var space_time: float = 0.0
var orbit_time: float = 0.0
var stable: bool = false
var manual: String = ""
var manual_time: float = 0.0
const FACES := ["LAUGH","SAD","JOY","ANGRY"]
var said: String = ""
var said_time: float = 0.0
var landed: bool = false
var separation: float = 0.0
var suit := Chubz.new()
var outside := ShaderMaterial.new()    # the porthole behind the seat
var rush: float = 0.0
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
	# v0.0.44.6: a dim cabin, the light stays on the Chubz.
	var world: WorldEnvironment = SetDressing.sky(room,true)
	world.environment.ambient_light_energy = .32
	for light in room.find_children("*","DirectionalLight3D",true,false): light.light_energy = .55
	var set_piece: Node3D = preload("res://assets/models/portrait_interior.glb").instantiate()
	room.add_child(set_piece)
	for mesh: MeshInstance3D in set_piece.find_children("*","MeshInstance3D",true,false):
		for i in mesh.mesh.get_surface_count():
			var skin := mesh.get_active_material(i) as BaseMaterial3D
			if not skin: continue
			skin = skin.duplicate()
			skin.albedo_color = skin.albedo_color*Color(.50,.52,.56,1.0)
			skin.emission_energy_multiplier *= .6
			mesh.set_surface_override_material(i,skin)
	var pane := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(.60,.60)
	outside.shader = preload("res://scripts/fx/porthole.gdshader")
	quad.material = outside
	pane.mesh = quad
	pane.position = Vector3(-.874,1.44,-1.182)
	pane.rotation.y = deg_to_rad(36.5)
	room.add_child(pane)
	room.add_child(suit)
	suit.seated = true
	# Warm key over the camera, cool rim behind the seat, soft glow on the set.
	for row in [[Vector3(-1.0,1.85,1.7),"ffe4cc",.40,5.],[Vector3(1.0,1.75,-.35),"58dbff",.42,3.],
			[Vector3(-.35,2.15,-.35),"ffd2a0",.17,2.6],[Vector3(.75,.55,-.2),"ffb27a",.13,2.]]:
		Props.lamp(room,row[0],Color(row[1]),row[3],row[2]).light_specular = .4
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
	manual = FACES[index-1]
	manual_time = 3.2


## The face of a spoken line. What the flight does to the Chubz shows first.
func speak(index: int) -> void:
	said = FACES[index-1]
	said_time = 3.2


func react(body: Telemetry, delta: float) -> void:
	var weight := 1.0-exp(-9*delta)
	spin = lerpf(spin,body.spin,weight)
	var drag := RocketForces.drag(body.velocity,body.altitude_asl,.75)
	var force := body.basis.y * body.thrust + drag
	load_g = lerpf(load_g,force.length() / (body.mass*9.80665),weight)
	_window(body,delta)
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
	said_time = maxf(0,said_time-delta/maxf(1.,Engine.time_scale))
	if said_time>0 and next in ["IDLE","ZERO_G"]: next = said
	manual_time = maxf(0,manual_time-delta/maxf(1.,Engine.time_scale))
	if manual_time>0 and not body.broken:
		next = manual
	held += delta
	if next != mood and (held > .55 or next == "CRASH"):
		mood = next
		held = 0
	animate(delta)


func _window(body: Telemetry, delta: float) -> void:
	var icy := body.air_top<40000.0
	rush = fposmod(rush+clampf(body.velocity.dot(body.up)*.004,-1.4,1.4)*delta,1000.)
	outside.set_shader_parameter("height",body.altitude_agl)
	outside.set_shader_parameter("space",smoothstep(body.air_top*.35,body.air_top*.95,body.altitude_asl))
	outside.set_shader_parameter("dark",1.-smoothstep(-.12,.10,body.up.dot(Navigation.solar_dir())))
	outside.set_shader_parameter("rush",rush)
	outside.set_shader_parameter("glow",clampf((body.flux-25.)/50.,0.,1.))
	outside.set_shader_parameter("land",Color("9fc3dc") if icy else Color("55903f"))
	outside.set_shader_parameter("air",Color("7fa8c9") if icy else Color("5cb3f2"))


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
