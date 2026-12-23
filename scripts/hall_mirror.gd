extends StaticBody3D
## Renders the player from a reflected viewpoint clipped to the mirror plane.

# The reflected eye looks out through the mirror plane. The near plane hides
# geometry behind the frame, including the back of the stand.
const Props = preload("res://scripts/props.gd")
const WIDTH := 3.2
const HEIGHT := 2.5
const MIRROR_LAYER := 1 << 18
var view := SubViewport.new()
var eye := Camera3D.new()
var player: CharacterBody3D

func _ready() -> void:
	position = Vector3(6,1.35,13)
	Props.collider(self,Vector3(WIDTH+.3,HEIGHT+.24,.28))
	view.size = Vector2i(832,650)
	view.disable_3d = false
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# The reflection re-renders the hall: no shadow maps of its own (they doubled
	# every light's shadow pass), and it is cheap to look at from afar.
	view.positional_shadow_atlas_size = 0
	add_child(view)
	view.add_child(eye)
	eye.cull_mask = 0xFFFFF & ~MIRROR_LAYER
	var frame := Color("#163143")
	SetDressing.box(self,Vector3(3.54,2.77,.18),Vector3(0,0,-.11),frame)
	SetDressing.box(self,Vector3(3.6,.18,.55),Vector3(0,-1.26,0),Color("#ee962c"))
	var panel := MeshInstance3D.new()
	panel.mesh = QuadMesh.new()
	panel.mesh.size = Vector2(WIDTH,HEIGHT)
	panel.layers = MIRROR_LAYER
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var silver := StandardMaterial3D.new()
	silver.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	silver.albedo_texture = view.get_texture()
	silver.uv1_scale.x = -1
	silver.uv1_offset.x = 1
	panel.material_override = silver
	add_child(panel)
	var glow := Props.lit(Props.paint(Color.WHITE),Color("#90fbf2"),2)
	for side in [-1,1]:
		Props.box(self,Vector3(.055,2.3,.04),Vector3(side*1.68,0,0),glow)
	Props.lamp(self,Vector3(0,1,.43),Color("#ffecd7"),5,1.65).shadow_enabled = get_node("/root/Navigation").options.shadows>0

var tick: int = 0


func _process(_dt: float) -> void:
	var offset := to_local(player.camera.global_position)
	var visible_now: bool = offset.z>.05 and offset.length()<14
	if visible_now and offset.length()>3:
		visible_now = player.camera.is_position_in_frustum(global_position)
	if not visible_now:
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	# Close up: full size every frame. Further away: half size, every other frame.
	var near := offset.length()<8
	view.size = Vector2i(832,650) if near else Vector2i(416,325)
	tick += 1
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if near or tick%2==0 else SubViewport.UPDATE_DISABLED
	eye.global_position = to_global(Vector3(offset.x,offset.y,-offset.z))
	eye.rotation.y = PI
	eye.set_frustum(HEIGHT,Vector2(offset.x,-offset.y),offset.z+.02,45)
