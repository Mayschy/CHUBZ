class_name LoadingReel
extends Control
## Full-screen loading animation: black stage, procedural cartoon of the chubz.
## Everything is drawn in _draw() from cached unit shapes, in a 1920x1080
## reference frame scaled to `size`. Time comes from accumulated delta, so the
## loop is frame-rate independent and keeps running while the tree is paused.
##   boot   - three chubz roll a giant fuel barrel; one trips and catches up.
##   hangar - a chubz totem resets a giant ratchet, another hangs on its end.
##   launch - a chubz pumps a tiny rocket full, the other counts it down.

var kind: StringName = &"boot"   # &"boot" | &"hangar" | &"launch"
var progress: float = 0.0
var caption: String = ""
## Use 4x MSAA on the hosting viewport while the reel is visible (restored on exit).
var smooth_edges := true

const REF := Vector2(1920.0, 1080.0)
const K := 140.0          # pixels per chubz model metre (a chubz is ~1.64 m)
const OW := 3.6           # outline width
const GROUND := 690.0
const ZOOM := 1.12        # scene layer zoom around the ground centre

const OUTLINE := Color("#0a1a1f")
const INK := Color("#14161d")
const YELLOW := Color("#ffc935")
const YELLOW_SH := Color("#ec9c1e")
const YELLOW_HI := Color(1.0, 0.97, 0.78, 0.75)
const SUIT := Color("#3fb9a9")
const SUIT_SH := Color("#1d7f7d")
const SUIT_HI := Color(0.62, 0.95, 0.9, 0.55)
const SUIT_FAR := Color("#16807d")
const ORANGE := Color("#f0692a")
const ORANGE_SH := Color("#b9431a")
const AMBER := Color("#ffa92a")
const AMBER_SH := Color("#e07d14")
const ORANGE_HI := Color(1.0, 0.85, 0.62, 0.7)
const PETROL := Color("#103844")
const GRAPHITE := Color("#2a3438")
const METAL := Color("#aebbbe")
const METAL_SH := Color("#6b7c82")
const METAL_HI := Color(1, 1, 1, 0.65)
const IVORY := Color("#efe3c8")
const BLUSH := Color("#ff5fb8")
const GLASS := Color(0.62, 0.88, 1.0, 0.09)
const GLASS_RIM := Color(0.78, 0.96, 1.0, 0.6)
const MOUTH_IN := Color("#4a1820")
const TONGUE := Color("#ff7a7a")
const DUST := Color(0.78, 0.71, 0.62)
const UI_ORANGE := Color("#f39230")
const UI_TEAL := Color("#42d3c4")
const UI_DARK := Color("#10262d")

enum { EYE_OPEN, EYE_SQUINT, EYE_HAPPY, EYE_WIDE, EYE_DIZZY }
enum { M_SMILE, M_GRIN, M_O, M_GRIT, M_WAVY, M_FLAT, M_FROWN }

const TIPS := {
	&"boot": ["Tip: rockets work better pointy end up.",
		"Tip: fuel goes in the tank, not in the chubz.",
		"Tip: if it wobbles, add boosters. Or fewer boosters."],
	&"hangar": ["Tip: righty-tighty, lefty-loosey. Mostly.",
		"Tip: every bolt is load-bearing if you believe in it.",
		"Tip: hold on to the wrench, not to the chubz under it."],
	&"launch": ["Tip: count down, not up. It feels better.",
		"Tip: helmets on before ignition, please.",
		"Tip: parachutes are cheaper than rockets."],
}


## One chubz pose. Scene code fills it every frame (objects are reused).
class Chub:
	var root := Vector2.ZERO      # ground point under the feet (body pivot)
	var lean := 0.0               # body rotation around root
	var squash := 1.0             # >1 tall, <1 flat (area-ish preserving)
	var size := 1.0
	var facing := 0.0             # body turn -1 (left) .. 1 (right)
	var look_dir := 0.0           # head/face turn
	var head_tilt := 0.0
	var head_off := Vector2.ZERO  # model units, body space
	var hand_near := Vector2.ZERO # world
	var hand_far := Vector2.ZERO
	var foot_near := Vector2.ZERO # world, sole contact point
	var foot_far := Vector2.ZERO
	var foot_near_rot := 0.0
	var foot_far_rot := 0.0
	var eyes := 0
	var eye_open := 1.0
	var gaze := Vector2.ZERO      # pupil shift, model units
	var brow := 0.0               # +1 determined/angry, -1 worried
	var brow_up := 0.0
	var mouth := 0
	var mouth_open := 0.5
	var sweat := 0.0
	var vel := Vector2.ZERO       # world px/s, drives the aerial lag
	var variant := 0


var _t := 0.0
var _shown := 0.0
var _circ := PackedVector2Array()
var _circ_c := PackedVector2Array()
var _fan := PackedInt32Array()     # triangle fan over _circ: no per-call triangulation
var _one := PackedColorArray([Color.WHITE])
var _drop := PackedVector2Array()
var _hb := PackedVector2Array()
var _stage := Transform2D.IDENTITY
var _cur := Transform2D.IDENTITY
var _font: Font
var _font_ui: Font
var _logo: Texture2D
var _pool: GradientTexture2D
var _stars: Array[Vector3] = []
var _sparks: Array[PackedFloat32Array] = []
var _swing: PackedFloat32Array = PackedFloat32Array()
var _c: Array[Chub] = []
var _prev_msaa := -1
var _big_puffs: Array[Vector4] = []   # x, y, age/life, size  (drawn over characters)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 40:
		var a := TAU * i / 40.0
		_circ.append(Vector2(cos(a), sin(a)))
	_circ_c = _circ.duplicate()
	for i in range(1, _circ.size() - 1):
		_fan.append_array([0, i, i + 1])
	_circ_c.append(_circ[0])
	for i in 15:
		var a := PI * 0.15 + TAU * 0.85 * i / 14.0
		_drop.append(Vector2(sin(a) * 0.55, -cos(a) * 0.55 + 0.45) if i > 0 and i < 14 else Vector2(0, -1.0))
	_hb.resize(9)
	for i in 3:
		_c.append(Chub.new())
	_font = SetDressing.font("title")
	_font_ui = SetDressing.font("bold")
	if ResourceLoader.exists("res://assets/brand/logo.png"):
		_logo = load("res://assets/brand/logo.png") as Texture2D
	var g := Gradient.new()
	g.set_color(0, Color(0.36, 0.5, 0.52, 0.34))
	g.set_color(1, Color(0.36, 0.5, 0.52, 0.0))
	g.add_point(0.55, Color(0.3, 0.44, 0.47, 0.13))
	_pool = GradientTexture2D.new()
	_pool.gradient = g
	_pool.fill = GradientTexture2D.FILL_RADIAL
	_pool.fill_from = Vector2(0.5, 0.5)
	_pool.fill_to = Vector2(0.5, 0.0)
	_pool.width = 128
	_pool.height = 128
	var rng := RandomNumberGenerator.new()
	rng.seed = 1808
	for i in 70:
		_stars.append(Vector3(rng.randf() * REF.x, rng.randf() * 560.0, rng.randf()))
	for i in 56:
		# spawn, angle, speed, life, length
		_sparks.append(PackedFloat32Array([rng.randf(), rng.randf_range(-0.35, 1.2),
			rng.randf_range(280.0, 700.0), rng.randf_range(0.3, 0.6), rng.randf_range(16.0, 38.0)]))
	_build_swing()


func _enter_tree() -> void:
	if smooth_edges:
		var vp := get_viewport()
		if vp and vp.msaa_2d == Viewport.MSAA_DISABLED:
			_prev_msaa = vp.msaa_2d
			vp.msaa_2d = Viewport.MSAA_4X


func _exit_tree() -> void:
	var vp := get_viewport()
	if vp and _prev_msaa >= 0:
		vp.msaa_2d = _prev_msaa as Viewport.MSAA
		_prev_msaa = -1


func set_progress(value: float) -> void:
	progress = clampf(value, 0.0, 1.0)
	if progress < _shown:
		_shown = progress


func set_caption(text: String) -> void:
	caption = text


func _process(dt: float) -> void:
	dt = minf(dt, 0.1)
	_t += dt
	_shown = move_toward(_shown, progress, maxf(absf(progress - _shown) * (1.0 - exp(-dt * 7.0)), dt * 0.05))
	queue_redraw()


func loop_length() -> float:
	return 4.0 if kind == &"launch" else 3.6


# ------------------------------------------------------------------ frame

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	if size.x < 8.0 or size.y < 8.0:
		return
	var s := minf(size.x / REF.x, size.y / REF.y)
	var off := (size - REF * s) * 0.5
	_stage = Transform2D(0.0, Vector2(s, s), 0.0, off)
	draw_set_transform_matrix(_stage)
	_big_puffs.clear()
	var t := fposmod(_t, loop_length())
	_backdrop()
	_cur = _stage * Transform2D(0.0, Vector2(ZOOM, ZOOM), 0.0, Vector2(960.0, 725.0)) * Transform2D(0.0, Vector2.ONE, 0.0, Vector2(-960.0, -GROUND))
	draw_set_transform_matrix(_cur)
	_floor()
	match kind:
		&"hangar": _scene_hangar(t)
		&"launch": _scene_launch(t)
		_: _scene_boot(t)
	_cur = _stage
	draw_set_transform_matrix(_cur)
	_hud()
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _backdrop() -> void:
	for st in _stars:
		var tw := 0.5 + 0.5 * sin(_t * (0.8 + st.z * 1.7) + st.z * 40.0)
		draw_circle(Vector2(st.x, st.y), 1.0 + st.z * 1.4, Color(0.75, 0.9, 1.0, 0.12 + 0.3 * tw * st.z), true, -1.0, true)


func _floor() -> void:
	draw_texture_rect(_pool, Rect2(960.0 - 760.0, GROUND - 150.0, 1520.0, 300.0), false)
	draw_line(Vector2(330, GROUND), Vector2(1590, GROUND), Color(0.45, 0.6, 0.62, 0.22), 2.0, true)


# ------------------------------------------------------------------ primitives

func _ell(xf: Transform2D, fill: Color, line := true, w := OW) -> void:
	_fill(xf * _circ, fill)
	if line:
		draw_polyline(xf * _circ_c, OUTLINE, w, true)


## Fills a convex _circ ellipse (already transformed). Same triangles as
## draw_colored_polygon, without Godot triangulating the 40 points every call.
func _fill(points: PackedVector2Array, col: Color) -> void:
	_one[0] = col
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _fan, points, _one)


func _ring(xf: Transform2D, col: Color, w: float) -> void:
	draw_polyline(xf * _circ_c, col, w, true)


## Cel-shaded ellipse: shade crescent bottom-right, base, soft highlight, outline.
func _blob(px: Transform2D, c: Vector2, r: Vector2, base: Color, shade: Color, hi: Color, rot := 0.0, line := true) -> void:
	var xf := px * Transform2D(rot, r, 0.0, c)
	_fill(xf * _circ, shade)
	_fill((xf * Transform2D(0.0, Vector2(0.88, 0.84), 0.0, Vector2(-0.08, -0.13))) * _circ, base)
	if hi.a > 0.0:
		_fill((xf * Transform2D(-0.6, Vector2(0.3, 0.15), 0.0, Vector2(-0.4, -0.5))) * _circ, hi)
	if line:
		draw_polyline(xf * _circ_c, OUTLINE, OW, true)


func _shadow(at: Vector2, w: float, height: float) -> void:
	var k := clampf(1.0 - height / 260.0, 0.25, 1.0)
	_fill(Transform2D(0.0, Vector2(w * (0.55 + 0.45 * k), 9.0 * (0.6 + 0.4 * k)), 0.0, Vector2(at.x, GROUND + 2.0)) * _circ, Color(0, 0, 0, 0.55 * k))


## Rubber-hose limb from a to b with natural length; bends toward `side`.
func _hose(a: Vector2, b: Vector2, length: float, side: Vector2, width: float, col: Color) -> Vector2:
	var d := a.distance_to(b)
	var n := Vector2.ZERO
	if d > 0.01:
		n = (b - a).orthogonal() / d
		if n.dot(side) < 0.0:
			n = -n
	var sag := sqrt(maxf(length * length - d * d, 0.0)) * 0.55
	var c := (a + b) * 0.5 + n * sag
	for i in 9:
		var u := i / 8.0
		_hb[i] = a.lerp(c, u).lerp(c.lerp(b, u), u)
	draw_polyline(_hb, OUTLINE, width + OW * 2.0, true)
	draw_circle(a, width * 0.5 + OW, OUTLINE, true, -1.0, true)
	draw_polyline(_hb, col, width, true)
	draw_circle(a, width * 0.5, col, true, -1.0, true)
	return (b - c).normalized() if b.distance_to(c) > 0.01 else Vector2.DOWN


## Telescopic arm: a straight steel boom in a coiled lead, cuff at the wrist.
func _boom(a: Vector2, b: Vector2, u: float, dim: bool) -> Vector2:
	var d := b - a
	var dir := d.normalized() if d.length() > 0.01 else Vector2.DOWN
	var n := dir.orthogonal()
	var w := 0.085 * u
	draw_line(a, b, OUTLINE, w + OW * 2.0, true)
	draw_line(a, b, METAL_SH if dim else METAL, w, true)
	draw_line(a - n * w * 0.2, b - n * w * 0.2, METAL_HI, w * 0.22, true)
	var turns := 7
	for i in turns:
		var p := a.lerp(b, (i + 0.5) / turns)
		draw_line(p - n * w * 0.8 - dir * w * 0.3, p + n * w * 0.8 + dir * w * 0.3, ORANGE_SH if dim else ORANGE, 0.028 * u, true)
	var cuff := b - dir * 0.13 * u
	_blob(Transform2D.IDENTITY, cuff, Vector2(0.105, 0.098) * u, SUIT_FAR if dim else SUIT, SUIT_SH, SUIT_HI, dir.angle())
	draw_line(b - dir * 0.03 * u - n * 0.085 * u, b - dir * 0.03 * u + n * 0.085 * u, OUTLINE, 0.04 * u + OW, true)
	draw_line(b - dir * 0.03 * u - n * 0.085 * u, b - dir * 0.03 * u + n * 0.085 * u, ORANGE_SH if dim else ORANGE, 0.04 * u, true)
	return dir


func _glove(h: Vector2, dir: Vector2, u: float, dim: bool) -> void:
	var n := dir.orthogonal()
	var tone := GRAPHITE if dim else GRAPHITE.lightened(0.12)
	for k: float in [-1.0, 0.0, 1.0]:
		var root := h + n * k * 0.042 * u
		var tip := h + dir * 0.085 * u + n * k * 0.062 * u
		draw_line(root, tip, OUTLINE, 0.040 * u + OW, true)
		draw_circle(tip, 0.020 * u + OW * 0.5, OUTLINE, true, -1.0, true)
		draw_line(root, tip, tone, 0.040 * u, true)
		draw_circle(tip, 0.020 * u, tone, true, -1.0, true)
	_blob(Transform2D.IDENTITY, h, Vector2(0.062, 0.075) * u, METAL_SH if dim else METAL, METAL_SH, METAL_HI, dir.angle())


func _boot(f: Vector2, fd: float, rot: float, u: float, dim: bool) -> void:
	var xf := Transform2D(rot, Vector2(u, u), 0.0, f)
	var base := ORANGE.darkened(0.12) if dim else ORANGE
	_ell(xf * Transform2D(0.0, Vector2(0.2, 0.065), 0.0, Vector2(fd * 0.03, -0.055)), PETROL)
	_blob(xf, Vector2(fd * 0.025, -0.15), Vector2(0.175, 0.125), base, ORANGE_SH, ORANGE_HI)
	if absf(fd) > 0.15:
		_blob(xf, Vector2(signf(fd) * 0.105, -0.1), Vector2(0.07, 0.06), PETROL, OUTLINE, Color(1, 1, 1, 0.18))
	draw_polyline(PackedVector2Array([xf * Vector2(-0.14, -0.2), xf * Vector2(0.0, -0.215), xf * Vector2(0.14, -0.2)]), IVORY, 0.035 * u, true)


func _text(at: Vector2, text: String, fsize: int, col: Color, xf := Transform2D.IDENTITY, font: Font = null, outline := 0) -> void:
	var f := font if font else _font
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	draw_set_transform_matrix(_cur * xf)
	if outline > 0:
		draw_string_outline(f, at + Vector2(-w * 0.5, fsize * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, outline, OUTLINE)
	draw_string(f, at + Vector2(-w * 0.5, fsize * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)
	draw_set_transform_matrix(_cur)


func _puff(at: Vector2, k: float, sz: float, alpha := 1.0) -> void:
	# k: 0..1 age. Three lobes that grow, rise and fade.
	if k <= 0.0 or k >= 1.0:
		return
	var a := (1.0 - k) * (1.0 - k) * 0.75 * alpha
	var r := sz * (0.45 + 0.75 * sqrt(k))
	var up := Vector2(0, -sz * 0.6 * k)
	draw_circle(at + up + Vector2(-r * 0.6, r * 0.15), r * 0.7, Color(DUST, a), true, -1.0, true)
	draw_circle(at + up + Vector2(r * 0.55, r * 0.2), r * 0.62, Color(DUST, a), true, -1.0, true)
	draw_circle(at + up + Vector2(0, -r * 0.2), r * 0.82, Color(DUST.lightened(0.12), a), true, -1.0, true)


# ------------------------------------------------------------------ the chubz

func _body_xf(c: Chub) -> Transform2D:
	var u := K * c.size
	return Transform2D(c.lean, Vector2(u * pow(c.squash, -0.6), u * c.squash), 0.0, c.root)


func _chub(c: Chub) -> void:
	var f := clampf(c.facing, -1.0, 1.0)
	var af := absf(f)
	var sg := 1.0 if f >= 0.0 else -1.0
	var u := K * c.size
	var body := _body_xf(c)
	var fwd := Vector2(sg, 0.0).rotated(c.lean)
	var near_sh := body * Vector2(sg * lerpf(0.44, 0.1, af), -0.72)
	var far_sh := body * Vector2(-sg * lerpf(0.44, 0.02, af), -0.72)
	# far arm
	var dir := _boom(far_sh, c.hand_far, u, true)
	_glove(c.hand_far, dir, u, true)
	# legs
	for i in 2:
		var near := i == 1
		var foot := c.foot_near if near else c.foot_far
		var frot := c.foot_near_rot if near else c.foot_far_rot
		var hip := body * Vector2((sg if near else -sg) * lerpf(0.2, 0.05, af), -0.3)
		var ankle := foot + Vector2(0.0, -0.17 * u).rotated(frot)
		_hose(hip, ankle, 0.22 * u, fwd, 0.17 * u, GRAPHITE if near else OUTLINE)
		_boot(foot, f, frot, u, not near)
	# life pack peeking out behind
	if af > 0.12:
		_blob(body, Vector2(-sg * (0.3 + 0.16 * af), -0.62), Vector2(0.12 + 0.08 * af, 0.27), GRAPHITE.lightened(0.15), GRAPHITE, Color(1, 1, 1, 0.12))
		_blob(body, Vector2(-sg * (0.38 + 0.2 * af), -0.55), Vector2(0.05 + 0.03 * af, 0.17), ORANGE, ORANGE_SH, Color(0, 0, 0, 0))
	# torso
	_blob(body, Vector2(0.0, -0.56), Vector2(0.47, 0.37), SUIT, SUIT_SH, SUIT_HI)
	var belt := PackedVector2Array()
	for i in 7:
		var x := lerpf(-0.42, 0.42, i / 6.0)
		belt.append(body * Vector2(x, -0.34 + 0.05 * (1.0 - pow(x / 0.42, 2.0)) - 0.03 * f * x))
	draw_polyline(belt, OUTLINE, 0.075 * u + OW, true)
	draw_polyline(belt, PETROL, 0.075 * u, true)
	var sq := 1.0 - 0.42 * af
	var pc := Vector2(f * 0.27, -0.55)
	_blob(body, pc, Vector2(0.175 * sq, 0.175), ORANGE, ORANGE_SH, ORANGE_HI)
	_ell(body * Transform2D(0.0, Vector2(0.135 * sq, 0.135), 0.0, pc), Color("#c8ff6a"))
	_ell(body * Transform2D(0.0, Vector2(0.108 * sq, 0.108), 0.0, pc), METAL_SH, false)
	_ell(body * Transform2D(0.0, Vector2(0.045 * sq, 0.045), 0.0, pc), METAL, false)
	var na := _t * 1.7
	draw_line(body * pc, body * (pc + Vector2(cos(na) * sq, sin(na)) * 0.09), ORANGE, 0.022 * u, true)
	for k in 3:
		var lx := pc.x + (k - 1) * 0.06 * sq
		_ell(body * Transform2D(0.0, Vector2(0.022 * sq, 0.013), 0.0, Vector2(lx, -0.79)), [AMBER, Color("#c8ff6a"), ORANGE][k], false)
	# shoulder caps
	if af < 0.55:
		_blob(Transform2D.IDENTITY, far_sh, Vector2(0.13, 0.12) * u, AMBER, AMBER_SH, ORANGE_HI, c.lean)
	# collar
	_blob(body, Vector2(0, -0.895), Vector2(0.43, 0.075), PETROL, OUTLINE, Color(1, 1, 1, 0.1))
	_blob(body, Vector2(0, -0.94), Vector2(0.455, 0.07), ORANGE, ORANGE_SH, ORANGE_HI)
	_ell(body * Transform2D(0.0, Vector2(0.44, 0.035), 0.0, Vector2(0, -0.975)), METAL)
	# head
	var head := body * Transform2D(c.head_tilt, Vector2.ONE, 0.0, Vector2(0.0, -0.95) + c.head_off) * Transform2D(0.0, Vector2.ONE, 0.0, Vector2(0.0, -0.2))
	_face(c, head, u)
	# helmet glass
	var hx := head * Transform2D(0.0, Vector2(0.465, 0.465), 0.0, Vector2(0.0, -0.035))
	_fill(hx * _circ, GLASS)
	_ring(hx * Transform2D(0.0, Vector2(1.012, 1.012), 0.0, Vector2.ZERO), OUTLINE, OW)
	_ring(hx, GLASS_RIM, 2.2)
	var arc := PackedVector2Array()
	for i in 8:
		var a := deg_to_rad(lerpf(198.0, 246.0, i / 7.0))
		arc.append(hx * (Vector2(cos(a), sin(a)) * 0.8))
	draw_polyline(arc, Color(1, 1, 1, 0.55), 0.05 * u, true)
	draw_circle(hx * (Vector2(cos(deg_to_rad(258.0)), sin(deg_to_rad(258.0))) * 0.8), 0.026 * u, Color(1, 1, 1, 0.6), true, -1.0, true)
	arc.clear()
	for i in 8:
		var a := deg_to_rad(lerpf(20.0, 70.0, i / 7.0))
		arc.append(hx * (Vector2(cos(a), sin(a)) * 0.86))
	draw_polyline(arc, Color(1, 1, 1, 0.18), 0.03 * u, true)
	# two aerials with lag
	for k: float in [-1.0, 1.0]:
		var hs := k * lerpf(0.47, 0.2, af) - sg * 0.12 * af
		var base := head * Vector2(hs, -0.12)
		var tip := head * Vector2(hs * 1.1, -0.60)
		tip += (-c.vel * 0.035).limit_length(0.22 * u)
		var mid := base.lerp(tip, 0.5) + (-c.vel * 0.012).limit_length(0.08 * u)
		var aer := PackedVector2Array([base, mid.lerp(base, 0.3), mid, tip])
		draw_polyline(aer, OUTLINE, 0.02 * u + OW * 2.0, true)
		draw_polyline(aer, METAL, 0.02 * u, true)
		_blob(Transform2D.IDENTITY, tip, Vector2(0.058, 0.058) * u, IVORY, METAL, Color(1, 1, 1, 0.8))
		draw_circle(tip, 0.024 * u, AMBER, true, -1.0, true)
	# near arm on top of everything
	var near_hand := c.hand_near
	dir = _boom(near_sh, near_hand, u, false)
	_blob(Transform2D.IDENTITY, near_sh, Vector2(0.13, 0.12) * u, AMBER, AMBER_SH, ORANGE_HI, c.lean)
	_glove(near_hand, dir, u, false)


func _face(c: Chub, head: Transform2D, u: float) -> void:
	var lf := clampf(c.look_dir, -1.0, 1.0)
	var alf := absf(lf)
	var sg := 1.0 if lf >= 0.0 else -1.0
	# far headset (behind the face) when facing front
	if alf < 0.35:
		_headset(head, sg * 0.46, 0.45, u)
	_blob(head, Vector2.ZERO, Vector2(0.4, 0.37), YELLOW, YELLOW_SH, YELLOW_HI)
	var fc := Vector2(lf * 0.17, 0.02)
	var e := 0.175 * (1.0 - 0.34 * alf)
	# cheeks
	for side: float in [-1.0, 1.0]:
		var near_k := 1.0 + 0.12 * side * lf
		_ell(head * Transform2D(0.0, Vector2(0.044 * near_k * (1.0 - 0.3 * alf), 0.042), 0.0, fc + Vector2(side * (e + 0.062), 0.078)), BLUSH, false)
	for side: float in [-1.0, 1.0]:
		var ec := fc + Vector2(side * e, -0.02) + c.gaze
		var nk := 1.0 + 0.1 * side * lf
		_eye(c, head, ec, side, nk, u)
		# brow
		var a := side * -c.brow * 0.42
		var bc := ec + Vector2(-side * 0.0, -0.105 - c.brow_up * 0.05 - (0.012 if c.brow < 0.0 else 0.0) * absf(c.brow))
		var bh := Vector2(cos(a), sin(a)) * 0.048 * nk
		var b0 := head * (bc - bh)
		var b1 := head * (bc + bh)
		draw_line(b0, b1, INK, 0.028 * u, true)
		draw_circle(b0, 0.014 * u, INK, true, -1.0, true)
		draw_circle(b1, 0.014 * u, INK, true, -1.0, true)
	_mouth(c, head, fc + Vector2(0.0, 0.075), u)
	if c.sweat > 0.01:
		var k := fposmod(_t * 1.6, 1.0)
		var sp := Vector2(-sg * 0.33, -0.2) + Vector2(-sg * 0.06, 0.16) * k
		var dx := head * Transform2D(-sg * 0.3, Vector2(0.045, 0.06) * (1.0 - 0.3 * k), 0.0, sp)
		draw_colored_polygon(dx * _drop, Color(0.7, 0.93, 1.0, c.sweat * (1.0 - k)))
		draw_polyline(dx * _drop, Color(OUTLINE, c.sweat * (1.0 - k)), 2.0, true)
	_headset(head, -sg * lerpf(0.46, 0.3, alf), lerpf(0.45, 1.0, alf), u)


func _headset(head: Transform2D, x: float, sx: float, u: float) -> void:
	var c := Vector2(x, -0.03)
	_blob(head, c, Vector2(0.13 * sx, 0.14), GRAPHITE.lightened(0.1), GRAPHITE, Color(1, 1, 1, 0.15))
	_ell(head * Transform2D(0.0, Vector2(0.09 * sx, 0.1), 0.0, c), IVORY, false)
	_ell(head * Transform2D(0.0, Vector2(0.065 * sx, 0.072), 0.0, c), SUIT, false)
	_ell(head * Transform2D(0.0, Vector2(0.035 * sx, 0.04), 0.0, c), ORANGE_SH, false)


func _eye(c: Chub, head: Transform2D, ec: Vector2, side: float, nk: float, u: float) -> void:
	match c.eyes:
		EYE_SQUINT:
			var p := PackedVector2Array([head * (ec + Vector2(side * 0.04, -0.035) * nk), head * (ec + Vector2(-side * 0.035, 0.0) * nk), head * (ec + Vector2(side * 0.04, 0.035) * nk)])
			draw_polyline(p, INK, 0.03 * u, true)
		EYE_HAPPY:
			var p := PackedVector2Array()
			for i in 6:
				var a := PI + PI * i / 5.0
				p.append(head * (ec + Vector2(cos(a) * 0.045, sin(a) * 0.04 + 0.02) * nk))
			draw_polyline(p, INK, 0.028 * u, true)
		EYE_DIZZY:
			var p := PackedVector2Array()
			for i in 16:
				var a := i * 0.75 + _t * 9.0 * side
				p.append(head * (ec + Vector2(cos(a), sin(a)) * (0.006 + i * 0.0035) * nk))
			draw_polyline(p, INK, 0.018 * u, true)
		_:
			var wide := 1.32 if c.eyes == EYE_WIDE else 1.0
			var op := clampf(c.eye_open, 0.0, 1.0)
			if op < 0.18:
				var p := PackedVector2Array([head * (ec + Vector2(-0.045, -0.005) * nk), head * (ec + Vector2(0.0, 0.012) * nk), head * (ec + Vector2(0.045, -0.005) * nk)])
				draw_polyline(p, INK, 0.024 * u, true)
				return
			var r := Vector2(0.043, 0.064 * op) * wide * nk
			_ell(head * Transform2D(0.0, r, 0.0, ec), INK, false)
			draw_polyline((head * Transform2D(0.0, r, 0.0, ec)) * _circ_c, INK, 1.5, true)
			if op > 0.45:
				draw_circle(head * (ec + Vector2(-0.014, -0.026) * wide * nk), 0.017 * u * wide, Color(1, 1, 1, 0.95), true, -1.0, true)
				draw_circle(head * (ec + Vector2(0.012, 0.022) * wide * nk), 0.007 * u * wide, Color(1, 1, 1, 0.6), true, -1.0, true)


func _mouth(c: Chub, head: Transform2D, mc: Vector2, u: float) -> void:
	var o := clampf(c.mouth_open, 0.0, 1.0)
	match c.mouth:
		M_SMILE, M_FROWN:
			var p := PackedVector2Array()
			var s := 1.0 if c.mouth == M_SMILE else -1.0
			for i in 7:
				var a := lerpf(0.25, PI - 0.25, i / 6.0)
				p.append(head * (mc + Vector2(-cos(a) * 0.065, s * (sin(a) * 0.04 - 0.02))))
			draw_polyline(p, INK, 0.026 * u, true)
		M_GRIN:
			var p := PackedVector2Array()
			var w := 0.07 + 0.015 * o
			for i in 11:
				var a := lerpf(0.0, PI, i / 10.0)
				p.append(head * (mc + Vector2(cos(a) * w, sin(a) * (0.03 + 0.06 * o) - 0.012)))
			draw_colored_polygon(p, MOUTH_IN)
			_ell(head * Transform2D(0.0, Vector2(w * 0.55, 0.022 + 0.02 * o), 0.0, mc + Vector2(0.0, 0.018 + 0.04 * o)), TONGUE, false)
			p.append(p[0])
			draw_polyline(p, INK, 0.02 * u, true)
		M_O:
			_ell(head * Transform2D(0.0, Vector2(0.03 + 0.012 * o, 0.032 + 0.035 * o), 0.0, mc + Vector2(0, 0.01)), MOUTH_IN, false)
			_ring(head * Transform2D(0.0, Vector2(0.03 + 0.012 * o, 0.032 + 0.035 * o), 0.0, mc + Vector2(0, 0.01)), INK, 0.02 * u)
		M_GRIT:
			var r := PackedVector2Array([mc + Vector2(-0.07, -0.022), mc + Vector2(0.07, -0.022), mc + Vector2(0.065, 0.028), mc + Vector2(-0.065, 0.028)])
			for i in r.size():
				r[i] = head * r[i]
			draw_colored_polygon(r, Color.WHITE)
			draw_line(head * (mc + Vector2(-0.067, 0.003)), head * (mc + Vector2(0.067, 0.003)), INK, 0.012 * u, true)
			for x: float in [-0.025, 0.022]:
				draw_line(head * (mc + Vector2(x, -0.02)), head * (mc + Vector2(x, 0.026)), INK, 0.01 * u, true)
			r.append(r[0])
			draw_polyline(r, INK, 0.02 * u, true)
		M_WAVY:
			var p := PackedVector2Array()
			for i in 9:
				var x := lerpf(-0.065, 0.065, i / 8.0)
				p.append(head * (mc + Vector2(x, sin(i * PI * 0.5 + _t * 10.0) * 0.012)))
			draw_polyline(p, INK, 0.022 * u, true)
		_:
			draw_line(head * (mc + Vector2(-0.045, 0.0)), head * (mc + Vector2(0.045, 0.0)), INK, 0.024 * u, true)


# ------------------------------------------------------------------ pose helpers

static func _sm(a: float, b: float, x: float) -> float:
	return smoothstep(a, b, x)


## Time since `t0` inside a loop of length `period` (always >= 0).
static func _since(t: float, t0: float, period: float) -> float:
	return fposmod(t - t0, period)


static func _arc(x: float) -> float:
	return 4.0 * x * (1.0 - x) if x > 0.0 and x < 1.0 else 0.0


func _blink(t: float, offset: float) -> float:
	var k := fposmod(t + offset, 1.8)
	return clampf(absf(k - 0.06) / 0.06, 0.0, 1.0) if k < 0.12 else 1.0


func _reset(c: Chub) -> void:
	c.lean = 0.0
	c.squash = 1.0
	c.size = 1.0
	c.facing = 0.0
	c.look_dir = 0.0
	c.head_tilt = 0.0
	c.head_off = Vector2.ZERO
	c.foot_near_rot = 0.0
	c.foot_far_rot = 0.0
	c.eyes = EYE_OPEN
	c.eye_open = 1.0
	c.gaze = Vector2.ZERO
	c.brow = 0.0
	c.brow_up = 0.0
	c.mouth = M_SMILE
	c.mouth_open = 0.5
	c.sweat = 0.0
	c.vel = Vector2.ZERO


## Treadmill run: feet slide backward at the ground speed during stance.
## Returns the body bob so callers can lift the root.
func _run(c: Chub, ground: Vector2, ph: float, stride: float, lift: float, dir: float, puffs := false, ground_speed := 0.0) -> float:
	var cyc := ph / TAU
	for i in 2:
		var w := fposmod(cyc + 0.5 * i, 1.0)
		var x: float
		var y := 0.0
		var rot := 0.0
		if w < 0.5:
			x = lerpf(stride, -stride, w / 0.5)
			if puffs and w < 0.32 and ground_speed > 0.0:
				var age := w / 0.32
				_puff(ground + Vector2(dir * stride - ground_speed * w * 0.4 - dir * 10.0, -4.0), age, 13.0, 0.55)
		else:
			var k := (w - 0.5) / 0.5
			x = lerpf(-stride, stride, k * k * (3.0 - 2.0 * k))
			y = -lift * sin(PI * k)
			rot = -dir * 0.45 * sin(PI * k) + dir * 0.25 * sin(PI * k * 2.0)
		var p := ground + Vector2(dir * x + (3.0 if i == 1 else -5.0), y)
		if i == 1:
			c.foot_near = p
			c.foot_near_rot = rot
		else:
			c.foot_far = p
			c.foot_far_rot = rot
	var bob := absf(sin(ph * 1.0 + 0.6))
	return bob


func _stand(c: Chub, ground: Vector2, spread := 0.18) -> void:
	var sg := 1.0 if c.facing >= 0.0 else -1.0
	var sp := spread * K * c.size * (1.0 - 0.55 * absf(c.facing))
	c.foot_near = ground + Vector2(sg * sp + 4.0 * sg, 0.0)
	c.foot_far = ground + Vector2(-sg * sp - 2.0 * sg, 0.0)
	c.foot_near_rot = 0.0
	c.foot_far_rot = 0.0


## Converts a body-space point (model units) to world.
func _bp(c: Chub, local: Vector2) -> Vector2:
	return _body_xf(c) * local


# ------------------------------------------------------------------ BOOT: barrel

const B_R := 125.0
const B_SPEED := TAU * 2.0 * B_R / 3.6   # two barrel turns per loop
const B_X := 1075.0


func _scene_boot(t: float) -> void:
	var T := 3.6
	var v := B_SPEED
	var D := v * T
	# ground marks scroll with the treadmill
	var scroll := fposmod(t * v, D / 13.0)
	for i in 18:
		var x := 300.0 + i * D / 13.0 - scroll
		if x > 300.0 and x < 1620.0:
			var a := 0.35 * (1.0 - absf(x - 960.0) / 660.0)
			draw_line(Vector2(x, GROUND + 14.0), Vector2(x + 46.0, GROUND + 14.0), Color(UI_ORANGE, a), 5.0, true)
	# bump: one per loop length, phase so the barrel meets it at t = 0.25
	var x0 := B_X + 32.0 + v * 0.25
	var bumps: Array[float] = []
	for k: int in [-1, 0, 1]:
		var bx := x0 - v * t + D * k
		bumps.append(bx)
		if bx > 260.0 and bx < 1660.0:
			var bxf := Transform2D(0.0, Vector2(34.0, 20.0), 0.0, Vector2(bx, GROUND + 1.0))
			var top := PackedVector2Array()
			for i in 11:
				var a := PI + PI * i / 10.0
				top.append(bxf * Vector2(cos(a), sin(a)))
			draw_colored_polygon(top, Color("#5b4a3c"))
			_fill(Transform2D(0.0, Vector2(18.0, 8.0), 0.0, Vector2(bx - 8.0, GROUND - 9.0)) * _circ, Color("#7a6552"))
			draw_polyline(top, OUTLINE, OW, true)
	# barrel hop
	var tb := _since(t, 0.25, T)
	var bh := 58.0 * _arc(tb / 0.34)
	var land := _since(t, 0.59, T)
	var bsq := 1.0 - 0.09 * sin(clampf(land / 0.22, 0.0, 1.0) * PI) * exp(-land * 3.0) if land < 0.22 else 1.0
	var bc := Vector2(B_X, GROUND - B_R * bsq - bh)
	var ang := t * v / B_R
	var A := _c[0]
	var B := _c[1]
	var C := _c[2]
	var ph := TAU * 9.0 * t / T
	# --- A: pusher behind the barrel
	_reset(A)
	A.variant = 0
	A.facing = 0.75
	A.look_dir = 0.75
	var ahop := 42.0 * _arc(_since(t, 0.8, T) / 0.32)
	var bob := _run(A, Vector2(858.0, GROUND - ahop), ph, 44.0, 20.0 + ahop * 0.4, 1.0, ahop < 1.0, v)
	A.root = Vector2(858.0, GROUND - 6.0 * bob - ahop)
	A.lean = 0.42 - 0.04 * bob
	A.squash = 1.0 + 0.05 * (bob - 0.5)
	A.eyes = EYE_SQUINT
	A.mouth = M_GRIT
	A.brow = 1.0
	A.sweat = 1.0
	A.vel = Vector2(0, -60.0 * cos(ph))
	var ar := _since(t, 0.25, T)
	if ar < 0.5:  # the barrel jumps out of A's hands
		var k := sin(ar / 0.5 * PI)
		A.eyes = EYE_WIDE
		A.mouth = M_O
		A.mouth_open = k
		A.brow = -0.6 * k
		A.brow_up = k
		A.gaze = Vector2(0.02, -0.03) * k
	# glance back at C when C trips
	var gb := _since(t, 1.26, T)
	if gb < 0.75:
		var k := _sm(0.0, 0.15, gb) * (1.0 - _sm(0.55, 0.75, gb))
		A.look_dir = lerpf(0.75, -0.55, k)
		A.head_tilt = -0.25 * k
		if k > 0.3:
			A.eyes = EYE_OPEN
			A.mouth = M_O
			A.mouth_open = 0.2
			A.brow = -0.8
			A.sweat = 0.0
	var pl := Vector2(bc.x - B_R * 0.72, bc.y + 10.0)
	A.hand_near = pl + Vector2(-6.0, -10.0 + 3.0 * sin(ph))
	A.hand_far = pl + Vector2(4.0, -38.0 + 3.0 * sin(ph + 1.0))
	# --- C: follows behind, pushes A, trips on the bump and catches up
	_reset(C)
	C.variant = 2
	C.facing = 0.7
	C.look_dir = 0.7
	var cx := 690.0
	var since_trip := _since(t, 1.21, T)   # foot meets the bump
	var dx := 0.0
	var run_w := 1.0
	var lean := 0.34
	var lift_c := 0.0
	var sq := 1.0
	var cph := ph
	C.eyes = EYE_OPEN
	C.mouth = M_GRIN
	C.mouth_open = 0.35
	C.brow = 0.5
	if since_trip < 2.0:
		var s := since_trip
		if s < 0.24:           # stumble: tip forward like a plank
			var k := s / 0.24
			lean = lerpf(0.34, 1.52, k * k)
			lift_c = 26.0 * _arc(k * 0.9)
			dx = 30.0 * k - v * s * 0.35
			run_w = 1.0 - _sm(0.0, 0.3, k)
			C.eyes = EYE_WIDE
			C.mouth = M_O
			C.mouth_open = 1.0
			C.brow = -1.0
			C.brow_up = 1.0
		elif s < 0.66:         # face down, dragged by the ground
			var k := (s - 0.24)
			lean = 1.52
			dx = 30.0 - v * 0.24 * 0.35 - v * k
			lift_c = 9.0 * _arc(k / 0.14)
			sq = 1.0 - 0.18 * exp(-k * 14.0)
			run_w = 0.0
			C.eyes = EYE_DIZZY
			C.mouth = M_WAVY
			C.brow = -0.6
			if k < 0.02:
				pass
		elif s < 0.95:          # spring back up
			var k := (s - 0.66) / 0.29
			var e := 1.0 - pow(1.0 - k, 3.0)
			lean = lerpf(1.52, -0.12, e) + 0.12 * _sm(0.7, 1.0, k)
			dx = 30.0 - v * 0.084 - v * 0.42 - v * 0.29 * k * 0.6
			lift_c = 40.0 * _arc(k)
			sq = 1.0 + 0.16 * sin(k * PI)
			run_w = _sm(0.55, 1.0, k)
			C.eyes = EYE_DIZZY if k < 0.5 else EYE_OPEN
			C.mouth = M_WAVY if k < 0.5 else M_O
			C.head_tilt = 0.25 * sin(k * 18.0) * (1.0 - k)
			C.brow = 0.6 * k
		else:                    # sprint to catch up
			var k := clampf((s - 0.95) / 1.05, 0.0, 1.0)
			var start := 30.0 - v * 0.084 - v * 0.42 - v * 0.29 * 0.6
			dx = start * (1.0 - (1.0 - pow(1.0 - k, 2.2)))
			lean = lerpf(0.0, 0.34, _sm(0.0, 0.2, k))
			var rk := 1.0 - _sm(0.75, 1.0, k)
			cph = ph + rk * TAU * 1.2 * (s - 0.95) / 1.05 * 3.0
			C.eyes = EYE_SQUINT if k < 0.75 else EYE_OPEN
			C.mouth = M_GRIN
			C.mouth_open = 0.8
			C.brow = 1.0
			C.sweat = 1.0 - k
			if k < 0.8:
				var pk := fposmod(k * 9.0, 1.0)
				_puff(Vector2(cx + dx - 50.0 - pk * 60.0, GROUND - 8.0), pk, 18.0, 0.7)
	var cg := Vector2(cx + dx, GROUND)
	var cbob := _run(C, cg - Vector2(0, lift_c), cph, 44.0 * (1.0 + 0.3 * float(since_trip > 0.95 and since_trip < 1.8)), 22.0, 1.0, run_w > 0.99 and since_trip > 1.95, v)
	C.root = cg - Vector2(0, 6.0 * cbob * run_w + lift_c + 0.4 * K * pow(maxf(sin(lean), 0.0), 4.0))
	C.lean = lean
	C.squash = sq
	# feet when not running: stay under the pivot (plank) and kick
	if run_w < 1.0:
		var fk := 1.0 - run_w
		var kick := sin(_t * 22.0) * 10.0 * fk * float(since_trip > 0.24 and since_trip < 0.66)
		var fy := C.root.y + (GROUND - lift_c - C.root.y) * 0.75
		C.foot_near = C.foot_near.lerp(Vector2(C.root.x - 4.0, fy - kick), fk)
		C.foot_far = C.foot_far.lerp(Vector2(C.root.x - 20.0, fy + kick), fk)
		C.foot_near_rot = lerpf(C.foot_near_rot, lean * 0.8, fk)
		C.foot_far_rot = lerpf(C.foot_far_rot, lean * 0.7, fk)
	C.vel = Vector2(-v * (1.0 - run_w) * 0.5, -40.0 * cos(cph))
	# hands: on A's back while together, flailing forward while falling, pumping while sprinting
	var back := _bp(A, Vector2(-0.48, -0.5))
	var hands_on := since_trip > 1.95 or since_trip < 0.02
	if hands_on:
		C.hand_near = back + Vector2(2.0, 6.0 + 3.0 * sin(cph))
		C.hand_far = back + Vector2(-6.0, -22.0 + 3.0 * sin(cph + 1.3))
	else:
		var flail := since_trip < 0.95
		if since_trip > 0.24 and since_trip < 0.7:   # face down: arms splayed forward, twitching
			C.hand_near = _bp(C, Vector2(-0.3, -1.6 - 0.05 * sin(_t * 17.0)))
			C.hand_far = _bp(C, Vector2(0.05, -1.75))
		elif flail:
			C.hand_near = _bp(C, Vector2(0.75, -1.05 + 0.15 * sin(_t * 30.0)))
			C.hand_far = _bp(C, Vector2(0.55, -1.25 + 0.15 * cos(_t * 27.0)))
		else:
			var sw := sin(cph)
			C.hand_near = _bp(C, Vector2(0.25 + 0.38 * sw, -0.55 - 0.18 * absf(sw)))
			C.hand_far = _bp(C, Vector2(0.25 - 0.38 * sw, -0.55 - 0.18 * absf(sw)))
			var reach := _sm(1.75, 1.95, since_trip)
			C.hand_near = C.hand_near.lerp(back + Vector2(2.0, 6.0), reach)
			C.hand_far = C.hand_far.lerp(back + Vector2(-6.0, -22.0), reach)
	if since_trip > 0.24 and since_trip < 0.9:
		var dk := (since_trip - 0.24) / 0.66
		_big_puffs.append(Vector4(cx + 30.0 - v * 0.084 - v * (since_trip - 0.24) + 120.0, GROUND - 10.0, dk, 46.0))
		_big_puffs.append(Vector4(cx + 30.0 - v * 0.084 - v * (since_trip - 0.24) + 40.0, GROUND - 6.0, dk * 1.1, 34.0))
	# --- B: log-rolling on top of the barrel
	_reset(B)
	B.variant = 1
	B.facing = 0.35
	B.look_dir = 0.2
	var bfly := 88.0 * _arc(_since(t, 0.27, T) / 0.62)
	var bland := _since(t, 0.89, T)
	var btop := Vector2(B_X + 52.0, bc.y - B_R * bsq - 20.0 - bfly)
	var bph := TAU * 9.0 * t / T
	var bbob := _run(B, btop + Vector2(0, 0), bph, 34.0, 26.0 + bfly * 0.25, -1.0)
	var bsq2 := 1.0 - 0.2 * exp(-bland * 9.0) * float(bland < 0.5)
	B.root = btop - Vector2(0, 5.0 * bbob)
	B.squash = bsq2
	B.lean = -0.1 + 0.18 * sin(_t * 2.6) + 0.06 * sin(bph)
	B.eyes = EYE_OPEN
	B.mouth = M_WAVY
	B.brow = -0.9
	B.gaze = Vector2(0, 0.03)
	var wind := _t * 11.0
	var air := bfly > 2.0
	if air:
		B.eyes = EYE_WIDE
		B.mouth = M_O
		B.mouth_open = 1.0
		B.brow = -1.0
		B.brow_up = 1.0
		B.gaze = Vector2(0, -0.02)
		B.hand_near = _bp(B, Vector2(0.55, -1.55) + Vector2(cos(_t * 26.0), sin(_t * 26.0)) * 0.12)
		B.hand_far = _bp(B, Vector2(-0.6, -1.5) + Vector2(cos(_t * 23.0 + 1.0), sin(_t * 23.0 + 1.0)) * 0.12)
		B.foot_near = B.root + Vector2(22.0, -8.0 + 14.0 * sin(_t * 30.0))
		B.foot_far = B.root + Vector2(-20.0, -4.0 - 14.0 * sin(_t * 30.0))
	elif bland < 0.45:
		B.eyes = EYE_HAPPY
		B.mouth = M_GRIN
		B.mouth_open = 0.6
		B.brow = 0.0
		B.hand_near = _bp(B, Vector2(0.85, -0.85))
		B.hand_far = _bp(B, Vector2(-0.85, -0.85))
	else:
		B.hand_near = _bp(B, Vector2(0.9, -0.95 + 0.32 * sin(wind)))
		B.hand_far = _bp(B, Vector2(-0.9, -0.95 - 0.32 * sin(wind + 0.4)))
	B.vel = Vector2(-200.0 * cos(_t * 2.6), -bfly * 3.0 + 60.0 * cos(bph))
	B.eye_open = _blink(t, 0.4)
	C.eye_open = _blink(t, 1.1)
	# --- draw back to front
	_shadow(Vector2(bc.x, 0), 150.0, bh)
	_shadow(C.root + Vector2(25.0 * sin(C.lean), 0), 64.0 + 60.0 * absf(sin(C.lean)), lift_c)
	_shadow(A.root + Vector2(20, 0), 70.0, ahop)
	_chub(C)
	_chub(A)
	_barrel(bc, B_R, ang, bsq)
	_chub(B)
	for p in _big_puffs:
		_puff(Vector2(p.x, p.y), p.z, p.w)
	# landing dust for the barrel
	var bl := _since(t, 0.59, T)
	if bl < 0.55:
		_puff(Vector2(bc.x - 120.0 - v * bl * 0.6, GROUND - 6.0), bl / 0.55, 30.0)
		_puff(Vector2(bc.x + 110.0 - v * bl * 0.5, GROUND - 6.0), bl / 0.55, 24.0)


func _barrel(c: Vector2, R: float, ang: float, sq: float) -> void:
	var cap := Transform2D(0.0, Vector2(R * 0.74 / sq, R * sq), 0.0, c)
	var d := Vector2(128.0, -44.0)
	var back := Transform2D(0.0, Vector2(R * 0.74 / sq, R * sq), 0.0, c + d)
	var body_col := Color("#e2562b")
	var body_sh := Color("#a8361a")
	var hull := Geometry2D.convex_hull((cap * _circ) + (back * _circ))
	draw_colored_polygon(hull, body_sh)
	# lighter band on the visible side
	var band := Geometry2D.convex_hull((Transform2D(0.0, Vector2(R * 0.6, R * 0.82), 0.0, c + Vector2(6.0, -18.0)) * _circ) + (Transform2D(0.0, Vector2(R * 0.6, R * 0.82), 0.0, c + d * 0.9 + Vector2(6.0, -18.0)) * _circ))
	draw_colored_polygon(band, body_col)
	# rolling stave lines: run along the length, slide with the rotation
	for i in 8:
		var a := ang + TAU * i / 8.0
		var p := Vector2(cos(a), sin(a))
		if p.dot(Vector2(0.3, -1.0).normalized()) < -0.1:
			continue
		var q0 := cap * p
		var q1 := back * p
		draw_line(q0.lerp(q1, 0.05), q0.lerp(q1, 0.95), Color(body_sh, 0.6), 3.0, true)
	# hoops (visible half toward the back)
	for k: float in [0.3, 0.72]:
		var hx := Transform2D(0.0, Vector2(R * 0.74 / sq, R * sq), 0.0, c + d * k)
		var p := PackedVector2Array()
		for i in 17:
			var a := lerpf(-PI * 0.62, PI * 0.65, i / 16.0)
			p.append(hx * Vector2(cos(a), sin(a)))
		draw_polyline(p, OUTLINE, 14.0, true)
		draw_polyline(p, METAL_SH, 8.0, true)
		draw_polyline(p, METAL, 3.0, true)
	hull.append(hull[0])
	draw_polyline(hull, OUTLINE, OW, true)
	# front cap
	_blob(Transform2D.IDENTITY, c, Vector2(R * 0.74 / sq, R * sq), Color("#ef6a36"), body_sh, Color(1, 0.85, 0.7, 0.35))
	_ring(cap * Transform2D(0.0, Vector2(0.86, 0.86), 0.0, Vector2.ZERO), Color("#b8401d"), 7.0)
	var spin := cap * Transform2D(ang, Vector2.ONE, 0.0, Vector2.ZERO)
	for i in 10:
		var a := TAU * i / 10.0
		var bp := spin * (Vector2(cos(a), sin(a)) * 0.92)
		draw_circle(bp, 4.0, OUTLINE, true, -1.0, true)
		draw_circle(bp + Vector2(-0.8, -0.8), 2.4, METAL, true, -1.0, true)
	# hazard band across the cap
	var hz := PackedVector2Array([spin * Vector2(-0.8, 0.28), spin * Vector2(0.8, 0.28), spin * Vector2(0.8, 0.5), spin * Vector2(-0.8, 0.5)])
	draw_colored_polygon(hz, Color("#ffd23a"))
	for i in 7:
		var x := -0.78 + i * 0.24
		var st := PackedVector2Array([spin * Vector2(x, 0.28), spin * Vector2(x + 0.11, 0.28), spin * Vector2(x + 0.03, 0.5), spin * Vector2(x - 0.08, 0.5)])
		var ok := true
		for q: Vector2 in [Vector2(x, 0.28), Vector2(x + 0.11, 0.28), Vector2(x + 0.03, 0.5), Vector2(x - 0.08, 0.5)]:
			if q.length() > 0.84 or absf(q.x) > 0.8:
				ok = false
		if ok:
			draw_colored_polygon(st, INK)
	hz.append(hz[0])
	draw_polyline(hz, OUTLINE, 2.0, true)
	# stencils
	var lx := Transform2D(0.0, Vector2(0.74 / sq, sq), 0.0, c) * Transform2D(ang, Vector2.ONE, 0.0, Vector2.ZERO)
	_text(Vector2(0, -30), "FUEL", 54, IVORY, lx, _font, 0)
	_text(Vector2(0, 18), "CHUBZ", 20, Color("#3a1a10"), lx, _font_ui)
	# bung plug
	var plug := spin * Vector2(0.48, -0.42)
	draw_circle(plug, 10.0, OUTLINE, true, -1.0, true)
	draw_circle(plug, 7.0, METAL, true, -1.0, true)
	draw_line(plug - (spin.x.normalized() * 6.0), plug + spin.x.normalized() * 6.0, METAL_SH, 2.5, true)


# ------------------------------------------------------------------ HANGAR: ratchet

func _build_swing() -> void:
	# Precompute C's hanging pendulum angle over one loop by simulating a damped
	# pendulum driven by the wrench end for a few loops (steady state = seamless).
	var T := 3.6
	var n := 144
	_swing.resize(n)
	var phi := 0.0
	var w := 0.0
	var dt := 1.0 / 480.0
	var L := 1.3 * K
	var steps := int(T / dt)
	var prev_v := Vector2.ZERO
	var prev_p := _wrench_end(0.0)
	for loop in 5:
		for i in steps:
			var tt := i * dt
			var p := _wrench_end(tt)
			var vel := (p - prev_p) / dt
			var acc := (vel - prev_v) / dt if i > 0 or loop > 0 else Vector2.ZERO
			prev_p = p
			prev_v = vel
			acc = acc.limit_length(6000.0)
			# phi: angle of the body from straight down, positive = feet swing to +x
			var alpha := (-980.0 * sin(phi) - acc.x * cos(phi) + acc.y * sin(phi) * 0.0) / L - 2.2 * w
			alpha += 6.0 * sin(TAU * tt / T * 4.0)   # leg kicks pump the swing a bit
			w += alpha * dt
			phi += w * dt
			if loop == 4 and i % int(steps / n) == 0 and i / int(steps / n) < n:
				_swing[i / int(steps / n)] = phi


func _swing_at(t: float) -> float:
	var n := _swing.size()
	var x := fposmod(t / 3.6, 1.0) * n
	var i := int(x) % n
	return lerpf(_swing[i], _swing[(i + 1) % n], x - floorf(x))


const W_PIVOT := Vector2(700.0, 226.0)
const W_LEN := 560.0
const W_UP := -12.0
const W_DN := 12.0


## Wrench angle (radians, + = handle end down). Tightens 30 degrees per loop.
func _wrench_angle(t: float) -> float:
	var up := deg_to_rad(W_UP)
	var dn := deg_to_rad(W_DN)
	if t < 0.3:
		return up
	if t < 1.55:  # C's weight drags it down, with a few sticky stutters
		var k := (t - 0.3) / 1.25
		var e := _sm(0.0, 1.0, k)
		e += 0.025 * sin(k * TAU * 4.0) * (1.0 - k) * k * 4.0
		return lerpf(up, dn, clampf(e, 0.0, 1.0))
	if t < 1.8:
		return dn
	if t < 3.0:   # totem pushes it back up in three ratchet pushes
		var k := (t - 1.8) / 1.2
		var steps := 3.0
		var s := k * steps
		var i := floorf(s)
		var f := s - i
		var e := (i + _sm(0.15, 0.75, f)) / steps
		return lerpf(dn, up, clampf(e, 0.0, 1.0))
	return up


func _wrench_end(t: float) -> Vector2:
	var a := _wrench_angle(t)
	return W_PIVOT + Vector2(cos(a), sin(a)) * W_LEN


func _scene_hangar(t: float) -> void:
	var T := 3.6
	var a := _wrench_angle(t)
	var axis := Vector2(cos(a), sin(a))
	var A := _c[0]
	var B := _c[1]
	var C := _c[2]
	# hull plate + bolt
	_hull_plate()
	var turning := t > 0.3 and t < 1.55
	# bolt turns only while tightening (12-point head: 30 degrees per loop looks seamless)
	var bolt_rot := a - deg_to_rad(W_UP) if t < 1.8 else deg_to_rad(W_DN - W_UP)
	_bolt(W_PIVOT, bolt_rot)
	# --- B (bottom of the totem) and A (on B's shoulders)
	var tx := 880.0
	var handle_y := W_PIVOT.y + (tx - W_PIVOT.x) * tan(a)
	var push := 0.0
	if t > 1.8 and t < 3.0:
		push = sin(fposmod((t - 1.8) / 0.4, 1.0) * PI)
	var crush := _sm(0.9, 1.55, t) * (1.0 - _sm(1.8, 2.1, t))
	_reset(B)
	B.variant = 1
	B.facing = 0.15
	B.look_dir = 0.15
	B.squash = 1.0 - 0.14 * crush - 0.05 * push + 0.03 * sin(_t * 5.0)
	B.lean = 0.05 * sin(_t * 3.1) + 0.03 * push
	B.root = Vector2(tx - 6.0, GROUND)
	_stand(B, B.root, 0.26)
	var bk := 0.6 + 0.4 * crush
	B.eyes = EYE_SQUINT if (crush > 0.5 or push > 0.4) else EYE_OPEN
	B.mouth = M_GRIT if (crush > 0.5 or push > 0.3) else M_WAVY
	B.brow = lerpf(-0.6, 1.0, maxf(crush, push))
	B.sweat = maxf(crush, push)
	B.gaze = Vector2(0.0, -0.04)
	B.eye_open = _blink(t, 0.2)
	# shoulders of B are the floor for A
	var bshoulder := _bp(B, Vector2(0.0, -1.6))
	_reset(A)
	A.variant = 0
	A.facing = 0.12
	A.look_dir = 0.1 + 0.2 * sin(_t * 1.3)
	# A stretches up to the handle; when the handle is low A is crouched
	var gap := (bshoulder.y - handle_y)   # space between B's head and the handle
	var natural := 1.78 * K
	var st := clampf((gap - 6.0) / natural, 0.72, 1.2)
	A.squash = st
	A.root = Vector2(bshoulder.x + 2.0 + 3.0 * sin(_t * 3.1), bshoulder.y + 6.0)
	A.foot_near = A.root + Vector2(30.0, 0.0)
	A.foot_far = A.root + Vector2(-28.0, 0.0)
	var hy := W_PIVOT.y + (A.root.x - W_PIVOT.x) * tan(a)
	A.hand_near = Vector2(A.root.x + 84.0, W_PIVOT.y + (A.root.x + 84.0 - W_PIVOT.x) * tan(a) + 14.0)
	A.hand_far = Vector2(A.root.x - 80.0, W_PIVOT.y + (A.root.x - 80.0 - W_PIVOT.x) * tan(a) + 14.0)
	A.eyes = EYE_SQUINT if push > 0.3 or crush > 0.4 else EYE_OPEN
	A.mouth = M_GRIT if push > 0.3 else (M_O if crush > 0.4 else M_SMILE)
	A.mouth_open = 0.4
	A.brow = 1.0 if push > 0.3 else (-0.8 if crush > 0.4 else 0.2)
	A.sweat = push
	A.gaze = Vector2(0.0, -0.035)
	A.eye_open = _blink(t, 0.9)
	A.head_tilt = -0.08 * crush
	# B holds A's boots
	B.hand_near = A.foot_near + Vector2(44.0, -6.0)
	B.hand_far = A.foot_far + Vector2(-44.0, -6.0)
	# --- C hangs on the end
	var e := _wrench_end(t)
	var phi := _swing_at(t)
	_reset(C)
	C.variant = 2
	C.facing = 0.15
	C.look_dir = 0.0
	var grip := e - axis * 72.0
	var hang := Vector2(0.0, 1.0).rotated(-phi)
	var lean := -(-phi)
	C.lean = phi * -1.0
	var lh := 1.62 * K
	C.root = grip + Vector2(0.0, lh).rotated(C.lean)
	var floor_hit := maxf(C.root.y - GROUND, 0.0)
	if floor_hit > 0.0:
		C.squash = 1.0 - floor_hit / lh
		C.root.y = GROUND
	C.hand_near = grip + axis * 58.0 + Vector2(0, 6)
	C.hand_far = grip - axis * 58.0 + Vector2(0, 6)
	var kick := sin(_t * 13.0)
	var dangling := C.root.y < GROUND - 4.0
	if dangling:
		C.foot_near = C.root + Vector2(16.0 + 22.0 * kick, -6.0 - 26.0 * maxf(kick, 0.0)).rotated(C.lean)
		C.foot_far = C.root + Vector2(-16.0 - 22.0 * kick, -6.0 - 26.0 * maxf(-kick, 0.0)).rotated(C.lean)
		C.foot_near_rot = C.lean + 0.4 * kick
		C.foot_far_rot = C.lean - 0.4 * kick
	else:
		_stand(C, C.root, 0.2)
	var low := _sm(0.9, 1.5, t) * (1.0 - _sm(1.9, 2.4, t))
	C.eyes = EYE_HAPPY if (t > 2.0 and t < 3.2) else EYE_OPEN
	C.mouth = M_GRIN
	C.mouth_open = 0.7 if t > 2.0 else 0.4
	C.brow = -0.3 if t < 1.6 else 0.3
	C.gaze = Vector2(-0.02, 0.03 * low)
	C.eye_open = _blink(t, 0.5)
	if not dangling:
		C.eyes = EYE_SQUINT
		C.mouth = M_GRIN
	C.vel = Vector2(phi * 400.0, 0.0)
	# --- draw
	_shadow(Vector2(tx, 0), 82.0, 0.0)
	_shadow(Vector2(C.root.x, 0), 70.0, GROUND - C.root.y)
	_chub(B)
	_chub(A)
	_wrench(a)
	_chub(C)
	# sparks from the bolt while it turns
	if turning or t < 1.85:
		var src := W_PIVOT + Vector2(52.0, 58.0)
		for sp in _sparks:
			var ts := 0.35 + sp[0] * 1.2
			var age := t - ts
			if age < 0.0 or age > sp[3]:
				continue
			var dir := Vector2(cos(sp[1]), sin(sp[1]))
			var vel := dir * sp[2]
			var pos := src + vel * age + Vector2(0, 900.0) * age * age * 0.5
			var vv := vel + Vector2(0, 900.0) * age
			var k := age / sp[3]
			var col := Color(1.0, 0.95, 0.6).lerp(Color(1.0, 0.45, 0.1), k)
			var tail := pos - vv.normalized() * sp[4] * (1.0 - k * 0.5)
			draw_line(pos, tail, Color(1.0, 0.6, 0.15, 0.35 * (1.0 - k)), 9.0, true)
			draw_line(pos, tail, Color(col, 1.0 - k * k), 3.6, true)
		var flick := 0.5 + 0.5 * sin(_t * 61.0)
		draw_circle(src, 16.0 + 8.0 * flick, Color(1.0, 0.85, 0.4, 0.25), true, -1.0, true)
		draw_circle(src, 6.0 + 3.0 * flick, Color(1.0, 1.0, 0.85, 0.9), true, -1.0, true)
	# ratchet clicks
	for i in 3:
		var ct := 1.8 + 0.4 * i + 0.32
		var age := t - ct
		if age > 0.0 and age < 0.45:
			var k := age / 0.45
			var pop := 1.0 + 0.35 * sin(minf(k * 3.0, 1.0) * PI)
			_text(Vector2.ZERO, "click!", int(36 * pop), Color(UI_TEAL, 1.0 - k * k), Transform2D(-0.2 + 0.12 * i, Vector2.ONE, 0.0, W_PIVOT + Vector2(-70.0 + 60.0 * i, -120.0 - 34.0 * k)), _font, 7)
	# little effort marks
	if crush > 0.6:
		for i in 3:
			var aa := -PI * 0.5 + (i - 1) * 0.6
			var base := _bp(A, Vector2(0, -1.7))
			draw_line(base + Vector2(cos(aa), sin(aa)) * 20.0, base + Vector2(cos(aa), sin(aa)) * 34.0, Color(1, 0.9, 0.5, crush), 3.0, true)


func _hull_plate() -> void:
	# A slice of rocket hull: big rounded panel with rivets and hazard stripe.
	var r := Rect2(450.0, 60.0, 540.0, GROUND - 60.0)
	var rr := 34.0
	var p := PackedVector2Array()
	for i in 7:
		var a := PI + PI * 0.5 * i / 6.0
		p.append(Vector2(r.position.x + rr, r.position.y + rr) + Vector2(cos(a), sin(a)) * rr)
	for i in 7:
		var a := PI * 1.5 + PI * 0.5 * i / 6.0
		p.append(Vector2(r.end.x - rr, r.position.y + rr) + Vector2(cos(a), sin(a)) * rr)
	p.append(Vector2(r.end.x, r.end.y))
	p.append(Vector2(r.position.x, r.end.y))
	draw_colored_polygon(p, Color("#172f36"))
	var inner := PackedVector2Array()
	for q in p:
		inner.append(q.lerp(r.get_center(), 0.04))
	draw_colored_polygon(inner, Color("#1d3a41"))
	# cylinder shading: soft light column left of centre, dark rims
	for i in 6:
		var k := i / 5.0
		var x := r.position.x + r.size.x * lerpf(0.22, 0.5, k)
		draw_rect(Rect2(x, r.position.y + 30.0, r.size.x * 0.08, r.size.y - 74.0), Color(0.55, 0.85, 0.85, 0.018 + 0.01 * k))
	draw_rect(Rect2(r.position.x + 4.0, r.position.y + 34.0, 40.0, r.size.y - 76.0), Color(0, 0, 0, 0.18))
	draw_rect(Rect2(r.end.x - 60.0, r.position.y + 34.0, 56.0, r.size.y - 76.0), Color(0, 0, 0, 0.22))
	p.append(p[0])
	draw_polyline(p, OUTLINE, OW, true)
	for y: float in [r.position.y + 150.0, r.position.y + 330.0]:
		draw_line(Vector2(r.position.x + 10.0, y), Vector2(r.end.x - 10.0, y), Color("#163036"), 4.0, true)
		for i in 9:
			var x := r.position.x + 40.0 + i * (r.size.x - 80.0) / 8.0
			draw_circle(Vector2(x, y + 14.0), 5.0, Color("#3d6670"), true, -1.0, true)
			draw_circle(Vector2(x - 1.2, y + 12.8), 2.2, Color("#6f98a0"), true, -1.0, true)
	# hazard stripe along the bottom
	var hy := GROUND - 40.0
	draw_rect(Rect2(r.position.x + 4.0, hy, r.size.x - 8.0, 34.0), Color("#ffc935"))
	for i in 16:
		var x := r.position.x + 4.0 + i * 36.0
		var st := PackedVector2Array([Vector2(x, hy), Vector2(x + 18.0, hy), Vector2(x + 18.0 - 30.0, hy + 34.0), Vector2(x - 30.0, hy + 34.0)])
		for j in st.size():
			st[j].x = clampf(st[j].x, r.position.x + 4.0, r.end.x - 4.0)
		draw_colored_polygon(st, INK)
	draw_rect(Rect2(r.position.x + 4.0, hy, r.size.x - 8.0, 34.0), OUTLINE, false, 2.5, true)
	_text(Vector2(r.position.x + 110.0, r.end.y - 84.0), "CHZ-02", 40, Color(0.55, 0.85, 0.82, 0.35), Transform2D.IDENTITY, _font)


func _bolt(c: Vector2, rot: float) -> void:
	# Big 12-notch bolt boss behind the wrench ring.
	draw_circle(c + Vector2(6.0, 8.0), 92.0, Color(0, 0, 0, 0.35), true, -1.0, true)
	_blob(Transform2D.IDENTITY, c, Vector2(88.0, 88.0), Color("#5d7378"), Color("#3c5055"), Color(1, 1, 1, 0.12))
	_blob(Transform2D.IDENTITY, c, Vector2(40.0, 40.0), METAL, METAL_SH, METAL_HI)
	var p := PackedVector2Array()
	for i in 30:
		var a := rot + TAU * i / 30.0
		var r := 36.0 if i % 2 == 0 else 30.0
		p.append(c + Vector2(cos(a), sin(a)) * r)
	p.append(p[0])
	draw_polyline(p, METAL_SH, 3.0, true)
	draw_circle(c, 13.0, METAL_SH, true, -1.0, true)
	draw_circle(c, 6.0, OUTLINE, true, -1.0, true)


func _wrench(a: float) -> void:
	var xf := Transform2D(a, Vector2.ONE, 0.0, W_PIVOT)
	# handle: tapered bar
	var h := PackedVector2Array([Vector2(60, -26), Vector2(W_LEN + 30.0, -20), Vector2(W_LEN + 44.0, -8), Vector2(W_LEN + 44.0, 8), Vector2(W_LEN + 30.0, 20), Vector2(60, 26)])
	h = xf * h
	draw_colored_polygon(h, METAL_SH)
	var top := PackedVector2Array([Vector2(66, -20), Vector2(W_LEN + 28.0, -15), Vector2(W_LEN + 36.0, -4), Vector2(66, -2)])
	draw_colored_polygon(xf * top, METAL)
	draw_line(xf * Vector2(80, -14), xf * Vector2(W_LEN, -11), Color(1, 1, 1, 0.6), 3.0, true)
	h.append(h[0])
	draw_polyline(h, OUTLINE, OW, true)
	# grip wrap at the end
	for i in 5:
		var x := W_LEN - 70.0 + i * 16.0
		draw_line(xf * Vector2(x, -19), xf * Vector2(x + 8.0, 19), Color("#e2562b"), 6.0, true)
	_text(Vector2(250.0, 1.0), "CHUBZ  TOOL  CO.", 18, Color(0.2, 0.25, 0.27, 0.8), xf, _font_ui)
	# ring head around the bolt
	var ring := Transform2D(a, Vector2(72.0, 72.0), 0.0, W_PIVOT)
	draw_polyline(ring * _circ_c, OUTLINE, 34.0, true)
	draw_polyline(ring * _circ_c, METAL_SH, 27.0, true)
	draw_polyline((Transform2D(a, Vector2(68.0, 68.0), 0.0, W_PIVOT)) * _circ_c, METAL, 14.0, true)
	var hl := PackedVector2Array()
	for i in 9:
		var aa := deg_to_rad(lerpf(200.0, 260.0, i / 8.0))
		hl.append(W_PIVOT + Vector2(cos(aa), sin(aa)) * 70.0)
	draw_polyline(hl, Color(1, 1, 1, 0.7), 4.0, true)
	# ratchet pawl
	var pw := xf * Vector2(70, 0)
	draw_circle(pw, 12.0, OUTLINE, true, -1.0, true)
	draw_circle(pw, 9.0, Color("#e2562b"), true, -1.0, true)


# ------------------------------------------------------------------ LAUNCH: pump

const P_X := 760.0
const R_X := 1190.0


func _scene_launch(t: float) -> void:
	var T := 4.0
	var A := _c[0]
	var B := _c[1]
	# pump strokes: one per second, push down at 0.45..0.65 of each second
	var sp := fposmod(t, 1.0)
	var hdl: float   # 0 = handle down, 1 = up
	if sp < 0.45:
		hdl = _sm(0.0, 0.45, sp)
	elif sp < 0.65:
		var k := (sp - 0.45) / 0.2
		hdl = 1.0 - k * k
	else:
		hdl = 0.0
	var impact := 0.0
	if sp >= 0.65:
		impact = exp(-(sp - 0.65) * 12.0)
	# rocket inflation: each push lands 0.5 s later; GO hop at 3.05, deflate after
	var infl := 0.0
	for i in 3:
		infl += _sm(0.0, 0.18, t - (1.0 + i * 1.0)) / 3.0
	infl *= 1.0 - _sm(3.35, 3.9, t)
	var hop := 0.0
	var hk := t - 3.05
	if hk > 0.0 and hk < 0.36:
		hop = 46.0 * _arc(hk / 0.36)
	var land := t - 3.41
	var rsq := 1.0
	if land > 0.0 and land < 0.4:
		rsq = 1.0 - 0.14 * sin(land / 0.4 * PI * 2.0) * exp(-land * 6.0)
	var tremble := infl * (0.6 + 0.4 * sin(_t * 47.0)) * 0.03 * sin(_t * 63.0)
	# hose
	var bulge_s := -1.0
	var since_push := fposmod(t - 0.55, 1.0)
	if since_push < 0.5:
		bulge_s = since_push / 0.5
	_pump_base()
	_hose_line(bulge_s)
	# --- A pumps
	_reset(A)
	A.variant = 0
	A.facing = 0.8
	A.look_dir = 0.75
	var handle_y := 445.0 - 95.0 * hdl
	var grip_x := P_X
	A.root = Vector2(P_X - 95.0, GROUND)
	var reach := (A.root.y - handle_y) / K
	A.squash = clampf(reach / 1.4, 0.72, 1.18) + 0.05 * impact
	A.lean = 0.12 + 0.12 * (1.0 - hdl)
	if hdl > 0.55:
		A.root.y -= 26.0 * (hdl - 0.55) / 0.45
	_stand(A, Vector2(A.root.x, GROUND), 0.22)
	A.hand_near = Vector2(grip_x + 26.0, handle_y + 2.0)
	A.hand_far = Vector2(grip_x - 30.0, handle_y - 2.0)
	var pushing := sp >= 0.45 and sp < 0.7
	A.eyes = EYE_SQUINT if pushing else EYE_OPEN
	A.mouth = M_GRIT if pushing else M_SMILE
	A.brow = 1.0 if pushing else 0.3
	A.sweat = 0.6
	A.gaze = Vector2(0.03, 0.0)
	A.eye_open = _blink(t, 0.3)
	A.vel = Vector2(0, (hdl - 0.5) * 300.0)
	if t > 3.0 and t < 3.6:
		A.look_dir = 0.9
		A.eyes = EYE_WIDE if t < 3.4 else EYE_OPEN
		A.mouth = M_O if t < 3.4 else M_FLAT
		A.brow = -0.3
	# --- B counts down with a flag
	_reset(B)
	B.variant = 1
	B.facing = -0.35
	B.look_dir = -0.4
	B.root = Vector2(1470.0, GROUND)
	var counts := [[0.25, "3!"], [1.25, "2!"], [2.25, "1!"], [3.0, "GO!"]]
	var wave := 0.0
	for cnt in counts:
		var ck: float = t - cnt[0]
		if ck > 0.0 and ck < 0.4:
			wave = maxf(wave, sin(ck / 0.4 * PI))
	var shrug := _sm(3.45, 3.6, t) * (1.0 - _sm(3.85, 4.0, t))
	B.root.y -= 18.0 * wave * float(t > 2.9)
	B.squash = 1.0 + 0.08 * wave - 0.06 * shrug
	_stand(B, Vector2(B.root.x, GROUND), 0.22)
	B.eyes = EYE_HAPPY if wave > 0.5 else EYE_OPEN
	B.mouth = M_GRIN
	B.mouth_open = 0.4 + 0.6 * wave
	B.brow = 0.3
	B.gaze = Vector2(-0.03, 0.0)
	B.eye_open = _blink(t, 1.4)
	var flag_hand := _bp(B, Vector2(-0.35 - 0.25 * wave, -1.05 - 0.85 * wave))
	B.hand_near = flag_hand
	B.hand_far = _bp(B, Vector2(0.55, -0.45 + 0.1 * sin(_t * 3.0)))
	if shrug > 0.0:
		B.eyes = EYE_OPEN
		B.mouth = M_FLAT
		B.brow = -1.0
		B.brow_up = shrug
		B.sweat = shrug
		B.head_tilt = 0.18 * shrug
		B.hand_near = B.hand_near.lerp(_bp(B, Vector2(-0.75, -0.95)), shrug)
		B.hand_far = B.hand_far.lerp(_bp(B, Vector2(0.75, -0.95)), shrug)
		flag_hand = B.hand_near
	# --- draw
	_shadow(A.root, 76.0, GROUND - A.root.y)
	_shadow(B.root, 70.0, GROUND - B.root.y)
	_shadow(Vector2(R_X, 0), 90.0, hop)
	_rocket(Vector2(R_X, GROUND - hop), infl, tremble, rsq, t)
	_pump(handle_y)
	_chub(A)
	_flag(flag_hand, wave, shrug)
	_chub(B)
	# speech bubble
	for cnt in counts:
		var ck: float = t - cnt[0]
		var dur := 0.75 if cnt[1] != "GO!" else 0.45
		if ck > 0.0 and ck < dur:
			_bubble(Vector2(1420.0, 300.0), cnt[1], ck, dur)
	if t > 3.5 and t < 3.98:
		_bubble(Vector2(1420.0, 300.0), "...?", t - 3.5, 0.48)
	# hop flame and deflate steam
	if hk > -0.05 and hk < 0.3:
		var k := clampf((hk + 0.05) / 0.35, 0.0, 1.0)
		_flame(Vector2(R_X, GROUND - hop - 8.0), (1.0 - k) * (0.7 + 0.3 * sin(_t * 70.0)))
	if land > 0.0 and land < 0.6:
		_puff(Vector2(R_X - 70.0 - land * 60.0, GROUND - 10.0), land / 0.6, 30.0)
		_puff(Vector2(R_X + 70.0 + land * 60.0, GROUND - 10.0), land / 0.6, 28.0)
	var df := t - 3.4
	if df > 0.0 and df < 0.6:
		for i in 3:
			var k := clampf((df - i * 0.1) / 0.4, 0.0, 1.0)
			_puff(Vector2(R_X + 62.0 + 70.0 * k, 520.0 - 40.0 * k - i * 10.0), k, 16.0, 0.8)


func _pump_base() -> void:
	pass


func _hose_path(s: float) -> Vector2:
	var p0 := Vector2(P_X + 36.0, GROUND - 22.0)
	var p1 := Vector2(P_X + 200.0, GROUND + 18.0)
	var p2 := Vector2(R_X - 220.0, GROUND + 10.0)
	var p3 := Vector2(R_X - 58.0, GROUND - 70.0)
	var u := 1.0 - s
	return u * u * u * p0 + 3.0 * u * u * s * p1 + 3.0 * u * s * s * p2 + s * s * s * p3


func _hose_line(bulge: float) -> void:
	var n := 28
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in n + 1:
		var s := float(i) / n
		var p := _hose_path(s)
		var q := _hose_path(minf(s + 0.01, 1.0)) - _hose_path(maxf(s - 0.01, 0.0))
		var nrm := q.orthogonal().normalized()
		var w := 9.0
		if bulge >= 0.0:
			w += 9.0 * exp(-pow((s - bulge) / 0.07, 2.0))
		left.append(p + nrm * w)
		right.append(p - nrm * w)
	right.reverse()
	var poly := left + right
	draw_colored_polygon(poly, Color("#2c3a40"))
	var hi := PackedVector2Array()
	for i in n + 1:
		hi.append(left[i].lerp(right[n - i], 0.3))
	draw_polyline(hi, Color(1, 1, 1, 0.18), 3.0, true)
	poly.append(poly[0])
	draw_polyline(poly, OUTLINE, OW, true)


func _pump(handle_y: float) -> void:
	var base := Rect2(P_X - 70.0, GROUND - 24.0, 140.0, 24.0)
	draw_rect(base, METAL_SH)
	draw_rect(Rect2(base.position, Vector2(base.size.x, 8.0)), METAL)
	draw_rect(base, OUTLINE, false, OW, true)
	# cylinder
	var cy := Rect2(P_X - 30.0, GROUND - 250.0, 60.0, 228.0)
	draw_rect(cy, Color("#e2562b"))
	draw_rect(Rect2(cy.position + Vector2(8.0, 0.0), Vector2(14.0, cy.size.y)), Color(1, 0.8, 0.6, 0.35))
	draw_rect(Rect2(cy.position + Vector2(44.0, 0.0), Vector2(16.0, cy.size.y)), Color(0.4, 0.1, 0.05, 0.35))
	draw_rect(cy, OUTLINE, false, OW, true)
	draw_rect(Rect2(P_X - 36.0, GROUND - 262.0, 72.0, 16.0), METAL)
	draw_rect(Rect2(P_X - 36.0, GROUND - 262.0, 72.0, 16.0), OUTLINE, false, OW, true)
	# gauge
	var g := Vector2(P_X, GROUND - 130.0)
	draw_circle(g, 24.0, OUTLINE, true, -1.0, true)
	draw_circle(g, 20.0, IVORY, true, -1.0, true)
	draw_arc(g, 14.0, PI * 0.75, PI * 1.6, 10, Color("#3a9a6a"), 4.0, true)
	draw_arc(g, 14.0, PI * 1.6, PI * 2.25, 8, Color("#e2562b"), 4.0, true)
	var ga := PI * 0.75 + PI * 1.5 * clampf(_gauge, 0.0, 1.0)
	draw_line(g, g + Vector2(cos(ga), sin(ga)) * 16.0, INK, 3.0, true)
	draw_circle(g, 3.5, INK, true, -1.0, true)
	# rod + T handle
	draw_line(Vector2(P_X, GROUND - 262.0), Vector2(P_X, handle_y), OUTLINE, 14.0, true)
	draw_line(Vector2(P_X, GROUND - 262.0), Vector2(P_X, handle_y), METAL, 8.0, true)
	var th := Rect2(P_X - 62.0, handle_y - 12.0, 124.0, 24.0)
	draw_rect(th, Color("#2b3a40"))
	draw_rect(Rect2(th.position + Vector2(4.0, 3.0), Vector2(th.size.x - 8.0, 6.0)), Color(1, 1, 1, 0.2))
	draw_rect(th, OUTLINE, false, OW, true)


var _gauge := 0.0


func _rocket(foot: Vector2, infl: float, tremble: float, sq: float, t: float) -> void:
	_gauge = infl
	var sx := (1.0 + 0.16 * infl) / sq
	var sy := (1.0 + 0.06 * infl) * sq
	var xf := Transform2D(tremble, Vector2(sx, sy), 0.0, foot)
	# fins (behind)
	for side: float in [-1.0, 1.0]:
		var fin := PackedVector2Array([Vector2(side * 40, -120), Vector2(side * 92, -28), Vector2(side * 88, 0), Vector2(side * 30, -24)])
		fin = xf * fin
		draw_colored_polygon(fin, SUIT)
		fin.append(fin[0])
		draw_polyline(fin, OUTLINE, OW, true)
	# nozzle
	var nz := PackedVector2Array([Vector2(-26, -30), Vector2(26, -30), Vector2(34, -2), Vector2(-34, -2)])
	nz = xf * nz
	draw_colored_polygon(nz, GRAPHITE)
	nz.append(nz[0])
	draw_polyline(nz, OUTLINE, OW, true)
	# body
	_blob(xf, Vector2(0, -150), Vector2(66, 122), IVORY, Color("#c9b892"), Color(1, 1, 1, 0.8))
	# nose
	var nose := PackedVector2Array()
	for i in 13:
		var a := PI + PI * i / 12.0
		nose.append(Vector2(cos(a) * 58.0, -212.0 + sin(a) * 62.0 * (1.0 + 0.35 * (1.0 - absf(cos(a))))))
	nose = xf * nose
	draw_colored_polygon(nose, ORANGE)
	nose.append(nose[0])
	draw_polyline(nose, OUTLINE, OW, true)
	# band + window with a tiny chubz
	draw_line(xf * Vector2(-64, -100), xf * Vector2(64, -100), Color("#e2562b"), 12.0, true)
	var wc := xf * Vector2(0, -162)
	draw_circle(wc, 31.0 * sx, OUTLINE, true, -1.0, true)
	draw_circle(wc, 27.0 * sx, METAL, true, -1.0, true)
	draw_circle(wc, 21.0 * sx, Color("#0f3a48"), true, -1.0, true)
	var hk := t - 3.0
	var wide := hk > 0.0 and hk < 0.5
	draw_circle(wc + Vector2(0, 4), 15.0 * sx, YELLOW, true, -1.0, true)
	for side: float in [-1.0, 1.0]:
		var ep := wc + Vector2(side * 5.0 * sx, 1.0)
		if wide:
			draw_circle(ep, 3.4, INK, true, -1.0, true)
			draw_circle(ep + Vector2(-1, -1), 1.2, Color.WHITE, true, -1.0, true)
		else:
			_fill(Transform2D(0.0, Vector2(1.8, 2.6), 0.0, ep) * _circ, INK)
	if wide:
		draw_circle(wc + Vector2(0, 10), 3.0, MOUTH_IN, true, -1.0, true)
	else:
		draw_arc(wc + Vector2(0, 7), 4.0, 0.3, PI - 0.3, 6, INK, 1.8, true)
	draw_arc(wc, 18.0 * sx, deg_to_rad(200), deg_to_rad(250), 6, Color(1, 1, 1, 0.6), 3.0, true)
	_text(Vector2(0, -60), "CHUBZ", 20, Color("#e2562b"), xf, _font)
	# strain marks when it is very full
	if infl > 0.6:
		var k := (infl - 0.6) / 0.4
		for side: float in [-1.0, 1.0]:
			for i in 3:
				var y := -190.0 + i * 34.0
				var p0 := xf * Vector2(side * 80.0, y)
				draw_line(p0, p0 + Vector2(side * 18.0 * k, -6.0 + i * 6.0), Color(1, 1, 1, 0.7 * k), 3.0, true)


func _flame(at: Vector2, k: float) -> void:
	if k <= 0.0:
		return
	var xf := Transform2D(PI, Vector2(30.0, 70.0) * k, 0.0, at + Vector2(0, 50.0 * k))
	draw_colored_polygon(xf * _drop, Color(1.0, 0.55, 0.15, 0.9))
	var xf2 := Transform2D(PI, Vector2(16.0, 40.0) * k, 0.0, at + Vector2(0, 30.0 * k))
	draw_colored_polygon(xf2 * _drop, Color(1.0, 0.95, 0.6, 0.95))


func _flag(hand: Vector2, wave: float, shrug: float) -> void:
	var top := hand + Vector2(-18.0, -110.0).rotated(-0.25 * wave)
	draw_line(hand + Vector2(4.0, 24.0), top, OUTLINE, 9.0, true)
	draw_line(hand + Vector2(4.0, 24.0), top, METAL, 4.5, true)
	var fl := PackedVector2Array()
	var dir := (top - hand).normalized()
	var side := Vector2(-1.0, 0.0)
	for i in 9:
		var u := i / 8.0
		fl.append(top + side * 78.0 * u + Vector2(0, 8.0 * sin(u * 5.0 - _t * 12.0) * u))
	for i in 9:
		var u := 1.0 - i / 8.0
		fl.append(top - dir * 52.0 + side * 78.0 * u + Vector2(0, 8.0 * sin(u * 5.0 - _t * 12.0 + 0.6) * u))
	draw_colored_polygon(fl, Color("#e2562b"))
	# checker
	for i in 4:
		for j in 2:
			if (i + j) % 2 == 0:
				var a := top + side * (8.0 + 17.0 * i) - dir * (6.0 + 22.0 * j) + Vector2(0, 8.0 * sin((8.0 + 17.0 * i) / 78.0 * 5.0 - _t * 12.0) * (8.0 + 17.0 * i) / 78.0)
				draw_rect(Rect2(a, Vector2(14.0, 18.0)), Color(1, 1, 1, 0.9))
	fl.append(fl[0])
	draw_polyline(fl, OUTLINE, OW, true)


func _bubble(at: Vector2, text: String, age: float, dur: float) -> void:
	var pop := minf(age / 0.12, 1.0)
	var k := 1.0 + 0.25 * sin(pop * PI) - 0.0
	var fade := 1.0 - _sm(dur - 0.12, dur, age)
	var sz := Vector2(150.0, 104.0) * k * (0.6 + 0.4 * pop)
	var c := Color(1, 1, 1, fade)
	var xf := Transform2D(0.0, sz * 0.5, 0.0, at)
	var tail := PackedVector2Array([at + Vector2(10.0, sz.y * 0.36), at + Vector2(44.0, sz.y * 0.36), at + Vector2(52.0, sz.y * 0.5 + 64.0)])
	draw_colored_polygon(tail, c)
	draw_polyline(tail, Color(OUTLINE, fade), OW, true)
	_ell(xf, c, false)
	draw_polyline(xf * _circ_c, Color(OUTLINE, fade), OW, true)
	_text(at + Vector2(0, -2), text, int(56 * k), Color(UI_ORANGE.darkened(0.1), fade), Transform2D.IDENTITY, _font, 0)


# ------------------------------------------------------------------ HUD

func _hud() -> void:
	var y := 872.0
	var w := 600.0
	var x0 := 960.0 - w * 0.5
	var h := 12.0
	draw_line(Vector2(x0, y), Vector2(x0 + w, y), Color("#06141a"), h + 8.0, true)
	draw_circle(Vector2(x0, y), (h + 8.0) * 0.5, Color("#06141a"), true, -1.0, true)
	draw_circle(Vector2(x0 + w, y), (h + 8.0) * 0.5, Color("#06141a"), true, -1.0, true)
	draw_line(Vector2(x0, y), Vector2(x0 + w, y), UI_DARK.lightened(0.08), h, true)
	draw_circle(Vector2(x0, y), h * 0.5, UI_DARK.lightened(0.08), true, -1.0, true)
	draw_circle(Vector2(x0 + w, y), h * 0.5, UI_DARK.lightened(0.08), true, -1.0, true)
	var p := clampf(_shown, 0.0, 1.0)
	var xe := x0 + w * p
	if p > 0.002:
		draw_line(Vector2(x0, y), Vector2(xe, y), UI_ORANGE, h, true)
		draw_circle(Vector2(x0, y), h * 0.5, UI_ORANGE, true, -1.0, true)
		draw_circle(Vector2(xe, y), h * 0.5, UI_ORANGE, true, -1.0, true)
		draw_line(Vector2(x0 + 2.0, y + 3.0), Vector2(xe, y + 3.0), Color(UI_ORANGE.darkened(0.25), 0.8), 4.0, true)
		if xe - x0 > 10.0:
			draw_line(Vector2(x0 + 4.0, y - 2.5), Vector2(xe - 3.0, y - 2.5), Color(UI_TEAL, 0.85), 2.5, true)
		# travelling shimmer
		var sh := x0 + fposmod(_t * 260.0, w + 200.0) - 100.0
		if sh < xe - 6.0 and sh > x0:
			draw_line(Vector2(maxf(sh - 26.0, x0), y - 2.5), Vector2(minf(sh + 26.0, xe - 4.0), y - 2.5), Color(1, 1, 1, 0.7), 2.5, true)
		var glow := 0.5 + 0.5 * sin(_t * 5.0)
		draw_circle(Vector2(xe, y), 9.0 + 3.0 * glow, Color(UI_TEAL, 0.18), true, -1.0, true)
		draw_circle(Vector2(xe, y), 4.0, Color(0.85, 1.0, 0.97), true, -1.0, true)
	# caption / tips
	var text := caption
	var alpha := 1.0
	if text == "":
		var tips: Array = TIPS.get(kind, TIPS[&"boot"])
		var period := 4.2
		var idx := int(floorf(_t / period)) % tips.size()
		var k := fposmod(_t, period)
		alpha = _sm(0.0, 0.35, k) * (1.0 - _sm(period - 0.35, period, k))
		text = tips[idx]
	_text(Vector2(960.0, 920.0), text, 28, Color(0.84, 0.93, 0.91, 0.9 * alpha), Transform2D.IDENTITY, _font_ui)
	# small logo
	if _logo:
		var lh := 62.0
		var lw := lh * _logo.get_width() / maxf(1.0, _logo.get_height())
		draw_texture_rect(_logo, Rect2(960.0 - lw * 0.5, 972.0, lw, lh), false, Color(1, 1, 1, 0.92))
	else:
		_text(Vector2(960.0, 1002.0), "CHUBZ", 40, UI_ORANGE, Transform2D.IDENTITY, _font, 6)
