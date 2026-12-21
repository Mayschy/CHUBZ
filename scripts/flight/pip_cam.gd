extends SubViewport
## Animates the Chubz portrait from flight telemetry and manual reactions.

const Telemetry = preload("res://scripts/flight/telemetry.gd")

# Eye height, mouth width, mouth height, brow tilt, head roll, lift.
const POSES = {
	"LAUGH": [.22,1.58,1.38,.22,.11,.056],
	"SAD": [1.12,.8,.42,-.49,-.18,-.025],
	"JOY": [.73,1.68,1.2,.35,.13,.084],
	"ANGRY": [.55,1.31,.28,.69,-.04,.018],
	"AWE": [1.32,.68,1.35,.17,.13,.054],
	"ORBIT": [.72,1.55,1.15,.42,-.22,.085],
	"RELIEF": [.53,1.26,.55,.18,-.045,.02],
	"IDLE": [1.0,.76,.37,.04,0.,0.],
	"EXCITED": [.78,1.48,.9,-.24,-.09,.025],
	"NERVOUS": [1.08,.88,.33,-.38,.13,-.018],
	"SCARED": [1.36,1.04,1.47,.45,-.04,.004],
	"HIGH_G": [.19,1.45,.26,.54,0.,-.018],
	"ZERO_G": [.87,1.62,1.08,.29,.21,.064],
	"NO_FUEL": [1.27,.68,.87,-.25,-.18,.01],
	"CRASH": [.11,1.34,.41,-.43,.34,-.008]
}
var space_time: float = 0.0
var orbit_time: float = 0.0
var stable: bool = false
var manual: String = ""
var manual_time: float = 0.0
var landed: bool = false
var separation: float = 0.0
var hands: Array = []
var suit: Node3D
var mood: String = "IDLE"
var held: float = 0.0
var time: float = 0.0
var spin: float = 0.0
var load_g: float = 1.0
var head := Node3D.new()
var features: Array = []
var smile := MeshInstance3D.new()
var crash_time: float = 0.0
## v22 warp: a raised hand (the crew vote). The right glove and sleeve swing up
## about the shoulder and wave a little; `raise` eases 0..1.
var hand_up: bool = false
var raise: float = 0.0
const SHOULDER := Vector3(.42, .78, 0)


func _ready() -> void:
	var room := Node3D.new()
	add_child(room)
	SetDressing.sky(room,true)
	SetDressing.box(room,Vector3(3,3,.1),Vector3(0,1,-.8),Color("#142d38"))
	SetDressing.box(room,Vector3(.93,1.51,.23),Vector3(0,.8,-.52),Color("#273844"))
	for side in [-1,1]:
		SetDressing.box(room,Vector3(.16,1.16,.33),Vector3(side*.53,.82,-.32),Color("#855638"))
		for i in 4:
			SetDressing.box(room,Vector3(.19,.035,.04),Vector3(side*.725,1.2+i*.11,-.68),
				Color("#6ed2d3") if i!=2 else Color("#ff9d59"))
	var pip := preload("res://assets/models/pip.glb").instantiate()
	room.add_child(pip)
	suit = pip
	Kit.patch(pip)
	for side in [-1,1]:
		var belt := Vector3(side*.31,.63,.351)
		SetDressing.box(room,Vector3(.069,.52,.039),belt,Color("#314044"))
		SetDressing.box(room,Vector3(.09,.066,.049),belt,Color("#9aaba7"))
	var fill := OmniLight3D.new()
	fill.position = Vector3(-.72,1.52,1.0)
	fill.light_energy = .32
	fill.light_color = Color("#ffdbbd")
	room.add_child(fill)
	room.add_child(head)
	head.position.y = 1.14
	for mesh in pip.find_children("*","MeshInstance3D",true,false):
		var id := String(mesh.name).get_slice(".",0).get_slice("_",0)
		if id in ["Glove","Thumb","Finger","Hand","Cuff","Sleeve"]:
			hands.append([mesh,mesh.position,mesh.rotation.z,mesh.transform])
		if id in ["Face","Eye","Catchlight","Cheek","Mouth","Brow"]:
			mesh.reparent(head)
			features.append([mesh,id,mesh.scale,mesh.position])
	var curve := ImmediateMesh.new()
	curve.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 21:
		var angle := lerpf(-1.22,1.22,i/20.0)
		for r in [.057,.078]:
			curve.surface_add_vertex(Vector3(sin(angle)*r,-cos(angle)*r*.69,0))
	curve.surface_end()
	smile.mesh = curve
	smile.position = Vector3(0,-.035,.354)
	var paint := StandardMaterial3D.new()
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.albedo_color = Color("#192734")
	smile.material_override = paint
	head.add_child(smile)
	var rim := OmniLight3D.new()
	rim.position = Vector3(.68,1.58,-.12)
	rim.light_color = Color("#58dbff")
	rim.light_energy = .68
	room.add_child(rim)
	var camera := Camera3D.new()
	camera.position = Vector3(0,1.077,1.79)
	camera.fov = 40
	room.add_child(camera)


const Kit = preload("res://scripts/social/kit.gd")
var action:=0
var played:=3.
var gear:=0
var shown:=0
var tool_mesh:Node3D

func gesture(id:int):
	action=id
	played=0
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
	time += delta
	var pose: Array = POSES[mood]
	var w := 1.0-exp(-12*delta)
	head.rotation.z = lerpf(head.rotation.z,pose[4]+sin(time*2)*.025,w)
	head.rotation.y = sin(time*1.6)*.07
	head.position.y = lerpf(head.position.y,1.14+pose[5]+sin(time*3)*.008,w)
	suit.scale.y = 1+.007*sin(time*2.7)
	raise = move_toward(raise,1.0 if hand_up else 0.0,delta*3.5)
	var swing := smoothstep(0.0,1.0,raise)*(2.4+.14*sin(time*7.0))
	played+=delta/maxf(1.,Engine.time_scale)
	if played>2.35: action=0
	if shown!=gear:
		if tool_mesh: tool_mesh.queue_free()
		shown=gear
		tool_mesh=Kit.prop(gear) if gear else null
		if tool_mesh:
			suit.add_child(tool_mesh)
			tool_mesh.position=Vector3(.43,.82,.39)
			tool_mesh.scale=Vector3.ONE*.66
	if tool_mesh: tool_mesh.visible=not action or action==12
	for hand in hands:
		var rest: Vector3 = hand[1]
		hand[0].basis=hand[3].basis
		var lift := .085 if mood in ["EXCITED","SCARED","ORBIT","AWE","JOY","LAUGH"] else .0
		var goal: Vector3 = rest+Vector3.UP*(lift+.009*sin(time*3+rest.x))
		if swing<.001 and (action or gear and rest.x>0):
			Kit.seat_hand(hand[0],hand[3],action,played,gear!=0)
			continue
		if rest.x>0.0 and swing>.001:
			# Raised hand: the whole right sleeve and glove swing up about the
			# shoulder (the meshes keep their geometry away from their origins)
			# and a little toward the camera, clear of the helmet.
			var turn := Basis(Vector3.BACK,swing)
			var about := Transform3D(turn,SHOULDER-turn*SHOULDER+Vector3(0,0,.07*raise))
			hand[0].transform = about*Transform3D(Basis.from_euler(Vector3(0,0,hand[2])),goal)
			continue
		hand[0].rotation.z = hand[2]
		hand[0].position = hand[0].position.lerp(goal,w)
	var blink := smoothstep(.0,.09,absf(fmod(time,3.8)-1.9))
	var happy := mood in ["EXCITED","ZERO_G","ORBIT","RELIEF","JOY"]
	smile.scale = smile.scale.lerp(Vector3.ONE if happy else Vector3.ONE*.002,w)
	for feature in features:
		var mesh: MeshInstance3D = feature[0]
		var size: Vector3 = feature[2]
		match feature[1]:
			"Eye","Catchlight":
				mesh.position.x = feature[3].x+.009*sin(time*1.32)
				size.y *= pose[0]*maxf(.08,blink)
			"Brow":
				mesh.rotation.z = lerpf(mesh.rotation.z,signf(mesh.position.x)*pose[3],w)
			"Mouth":
				size.x *= pose[1]
				size.y *= pose[2]
				if happy:
					size *= .01
		mesh.scale = mesh.scale.lerp(size,w)
