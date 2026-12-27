extends CanvasLayer
## Where the others are: name and distance over every Chubz who is too far for the tag on his back.
## Only for whoever is outside himself (v0.0.44.6). The same list feeds the map (map.gd).

const NEAR := 22.0                    # m: closer the name over the head is enough
const FAR := 60000.0

var flight
var sheet := Control.new()


func _ready() -> void:
	name = "CrewMarks"
	layer = 4
	set_meta("keep_outside",true)
	sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.draw.connect(_draw_marks)
	add_child(sheet)


## Everybody outside: [body, name, colour, is it me].
func crew() -> Array:
	var out := []
	for pair in flight.cargo.everyone():
		var me: bool = pair[0]==Session.me()
		if me and not flight.boarding.outside: continue
		out.append([pair[1],"YOU" if me else Session.player_name(pair[0]),Session.player_color(pair[0]),me])
	return out


func _process(_dt: float) -> void:
	visible = Session.online() and flight.boarding.outside and not flight.chart.visible and not flight.mission.open
	if visible: sheet.queue_redraw()


func _draw_marks() -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera: return
	var face := SetDressing.font("bold")
	for row in crew():
		if row[3]: continue
		var body: Node3D = row[0]
		var at: Vector3 = body.get_global_transform_interpolated().origin
		at += flight.world.up(at)*2.4
		var gap := camera.global_position.distance_to(at)
		if gap<NEAR or gap>FAR or camera.is_position_behind(at): continue
		var p := camera.unproject_position(at).clamp(Vector2(60,40),sheet.size-Vector2(60,60))
		var tint: Color = row[2]
		var text := "%s   %s" % [row[1],"%.0f m" % gap if gap<1000.0 else "%.1f km" % (gap*.001)]
		var w := face.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
		sheet.draw_rect(Rect2(p-Vector2(w*.5+9,34),Vector2(w+18,25)),Color(.02,.07,.11,.62))
		sheet.draw_string(face,p-Vector2(w*.5,15),text,HORIZONTAL_ALIGNMENT_LEFT,-1,17,tint)
		sheet.draw_colored_polygon(PackedVector2Array([p+Vector2(-7,-7),p+Vector2(7,-7),p+Vector2(0,3)]),tint)
