extends SubViewport
## The live screen of the Duo's dashboard: height, speed, climb, fuel and a level that shows which
## way the rocket leans. One picture hangs in front of both seats. Redrawn ten times a second.

const SIZE := Vector2i(408,236)
const RATE := .1
const INK := Color("#6ff5dc")
const DIM := Color("#2c6f6c")
const AMBER := Color("#ffb650")
const RED := Color("#ff6a4c")
const BACK := Color("#061a1f")
## Middle of the glass in front of the pilot (tools/build_duo_cabin.py prints it), the friend has the mirror image.
const PLACE := Vector3(.31,-.0495,.3819)
const TILT := .5
const GLASS := Vector2(.200,.1157)

var flight: Node
var face := Control.new()
var wait := 0.
var signal_ok := true
var values := {"alt":0.,"speed":0.,"climb":0.,"fuel":1.,"lean":Vector2.ZERO,"deg":0.}


## Puts both screens into a cabin; without a flight (tools) they show a rocket at rest.
static func fit(cabin: Node3D, from: Node = null) -> SubViewport:
	var screen: SubViewport = load("res://scripts/flight/duo_screen.gd").new()
	screen.name = "DuoScreen"
	screen.flight = from
	cabin.add_child(screen)
	var picture := StandardMaterial3D.new()
	picture.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	picture.albedo_texture = screen.get_texture()
	for side in [1,-1]:
		var glass := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = GLASS
		quad.material = picture
		glass.mesh = quad
		glass.name = "ScreenL" if side>0 else "ScreenR"
		# Upright for somebody who looks along +Z, leaning back with the panel.
		glass.transform = Transform3D(Basis(Vector3.UP,PI)*Basis(Vector3.RIGHT,-TILT),PLACE*Vector3(side,1,1))
		cabin.add_child(glass)
	return screen


func _init() -> void:
	size = SIZE
	disable_3d = true
	render_target_update_mode = SubViewport.UPDATE_ONCE
	face.size = SIZE
	face.draw.connect(_paint)
	add_child(face)


func _process(delta: float) -> void:
	wait -= delta
	if wait>0 or not flight: return
	wait = RATE
	read(flight.telemetry)
	signal_ok = not (flight.faults and flight.faults.blind())
	face.queue_redraw()
	render_target_update_mode = SubViewport.UPDATE_ONCE


func read(t: RefCounted) -> void:
	values.alt = maxf(0.,t.altitude_agl)
	values.speed = t.speed
	values.climb = t.velocity.dot(t.up)
	values.fuel = clampf(t.fuel/t.capacity,0.,1.) if t.capacity>0. else 0.
	var high: Vector3 = t.basis.orthonormalized().inverse()*t.up
	# The seats look along +Z: their right hand is -X.
	values.lean = Vector2(-high.x,-high.z)
	values.deg = rad_to_deg(acos(clampf(high.y,-1.,1.)))


static func metres(h: float) -> String:
	return "%d m" % roundi(h) if h<10000. else "%.1f km" % (h/1000.)


func _paint() -> void:
	var font := SetDressing.font("bold")
	face.draw_rect(Rect2(Vector2.ZERO,SIZE),BACK)
	if not signal_ok:
		face.draw_string(font,Vector2(0,128),"NO SIGNAL",HORIZONTAL_ALIGNMENT_CENTER,SIZE.x,34,RED)
		return
	# The level: the bubble goes to the high side.
	var c := Vector2(98,104)
	for r in [78.,52.,26.]: face.draw_arc(c,r,0,TAU,40,DIM,2.,true)
	face.draw_line(c-Vector2(78,0),c+Vector2(78,0),DIM,2.)
	face.draw_line(c-Vector2(0,78),c+Vector2(0,78),DIM,2.)
	var tint := INK if values.deg<20. else AMBER if values.deg<60. else RED
	face.draw_circle(c+Vector2(values.lean).limit_length(1.)*78.,11.,tint,true,-1.,true)
	face.draw_string(font,Vector2(20,222),"LEAN %d°" % roundi(values.deg),HORIZONTAL_ALIGNMENT_CENTER,156,24,tint)
	var rows := [["HEIGHT",metres(values.alt),INK],["SPEED","%d m/s" % roundi(values.speed),INK],["CLIMB","%+d m/s" % roundi(values.climb),INK if values.climb> -12. else AMBER]]
	for i in rows.size():
		var y := 26+i*56
		face.draw_string(font,Vector2(200,y),rows[i][0],HORIZONTAL_ALIGNMENT_LEFT,-1,16,DIM.lightened(.25))
		face.draw_string(font,Vector2(200,y+29),rows[i][1],HORIZONTAL_ALIGNMENT_LEFT,-1,30,rows[i][2])
	face.draw_string(font,Vector2(200,194),"FUEL",HORIZONTAL_ALIGNMENT_LEFT,-1,16,DIM.lightened(.25))
	for i in 12:
		var on: bool = values.fuel*12.>i+.02
		face.draw_rect(Rect2(200+i*16,203,12,18),(INK if values.fuel>.2 else RED) if on else DIM.darkened(.5))
