extends StaticBody3D
## Renders the player from a reflected viewpoint clipped to the mirror plane.

# The reflected eye looks out through the mirror plane. The near plane hides
# geometry behind the frame, including the back of the stand.
const WIDTH := 3.2
const HEIGHT := 2.5
const MIRROR_LAYER := 1 << 18
var view := SubViewport.new()
var eye := Camera3D.new()
var player: CharacterBody3D

func _ready() -> void:
	position = Vector3(6,1.35,13)
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = Vector3(WIDTH+.3,HEIGHT+.24,.28)
	add_child(collision)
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
	for side in [-1,1]:
		var strip := MeshInstance3D.new()
		strip.mesh = BoxMesh.new()
		strip.mesh.size = Vector3(.055,2.3,.04)
		strip.position.x = side*1.68
		var glow := StandardMaterial3D.new()
		glow.emission_enabled = true
		glow.emission = Color("#90fbf2")
		glow.emission_energy_multiplier = 2
		strip.material_override = glow
		add_child(strip)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0,1,.43)
	lamp.omni_range = 5
	lamp.light_energy = 1.65
	lamp.shadow_enabled = get_node("/root/Navigation").options.shadows>0
	lamp.light_color = Color("#ffecd7")
	add_child(lamp)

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
