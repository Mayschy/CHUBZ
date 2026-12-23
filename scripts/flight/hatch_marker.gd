extends Node3D
## The ring at the hatch, drawn through the hull: green and pulsing when F will
## board, pale with a distance when Chubz still has to get there.

const Props = preload("res://scripts/props.gd")
const PALE := Color("#42d3c4")

var glow := Props.paint(PALE)
var key: Label3D
var caption: Label3D


func _init() -> void:
	top_level = true
	var torus := TorusMesh.new()
	torus.inner_radius = .27
	torus.outer_radius = .33
	torus.rings = 32
	torus.ring_segments = 6
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.no_depth_test = true
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.render_priority = 2
	var ring := Props.mesh(self,torus,Vector3.ZERO,glow)
	ring.rotation.x = PI/2
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	key = Props.tag(self,"F",Vector3.ZERO,96,.0032,18,BaseMaterial3D.BILLBOARD_ENABLED)
	caption = Props.tag(self,"",Vector3(0,-.5,0),52,.0026,14,BaseMaterial3D.BILLBOARD_ENABLED)
	for label in [key,caption]:
		label.no_depth_test = true
		label.render_priority = 3


func point(hatch: Vector3, up: Vector3, camera: Camera3D, ready: bool) -> void:
	var eye := camera.global_position
	var distance := eye.distance_to(hatch)
	var scale_by := clampf(distance*.16,.55,7.0)
	var pulse := 1.0+(.12*sin(Time.get_ticks_msec()*.008) if ready else 0.0)
	var toward := (eye-hatch).normalized()
	if absf(toward.dot(up))>.98: up = camera.global_basis.y
	global_transform = Transform3D(Basis.looking_at(-toward,up).scaled(Vector3.ONE*scale_by*pulse),hatch)
	var tint := SetDressing.HATCH_OPEN if ready else Color(PALE,.8)
	glow.albedo_color = tint
	key.modulate = tint
	key.text = "F" if ready else ""
	caption.modulate = tint
	caption.text = "BOARD" if ready else "HATCH  %.0f m" % distance
