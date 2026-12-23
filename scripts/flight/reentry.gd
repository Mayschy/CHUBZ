extends Node3D
## Tracks heating, shielding and parachute state and updates their visible effects.

## Drag area of one fully open canopy, m². Sized so a typical engine + tank +
## capsule + chute stack (about 0.8 t dry) sinks at about 5.5 m/s, a fuelled one
## (1.4 t) at about 7 m/s: both below FlightSession.SAFE_TOUCHDOWN_SPEED (9).
## Every extra chute part on the stack adds its own canopy area.
const AREA := 430.0
## Opening-shock cap: a canopy never pulls harder than this many g.
const MAX_BRAKING_G := 6.0
const OPEN_SECONDS := 2.4
const LIMIT_PA := 6500.0
const GORE_COUNT := 16
## Seconds the released canopy needs to sag, drift off and fade out.
const CUT_SECONDS := 2.4

var status: String = ""
var chute_state: String = "Packed"
const DROGUE_AREA:=32.0
const DROGUE_LIMIT_PA:=45000.0
const DROGUE_SPEED:=450.0
var drogue:=0.0
var packs:Array[int]=[]
var drogue_failed:=false
var pilots:Array[Node3D]=[]

func configure(stack:RocketStack):
	for i in stack.parts.size():
		if stack.parts[i].id=="drogue": packs.append(i)

var inflation: float = 0.0
var heat: float = 20.0
var heat_load: float = 0.0
var warning: String = ""
var damaged: bool = false
var has_shield: bool = false
var shield_left: float = 0.0
var canopy: Node3D
var outlet: Vector3 = Vector3.ZERO
var elapsed: float = 0.0
var effects: Dictionary = {}
var sparks: GPUParticles3D
var plasma: MeshInstance3D
var hot_spot: Vector3 = Vector3.ZERO
var wake: Vector3 = Vector3.ZERO
var flux: float = 0.0
## Seconds since the canopy was cut loose; negative while nothing is falling away.
var cut_time: float = -1.0
var cut_side: Vector3 = Vector3.RIGHT


var vertical: Vector3 = Vector3.UP
var braking: Vector3 = Vector3.ZERO
var canopies: int = 1


func arm() -> void:
	if chute_state == "Packed":
		chute_state = "Armed"


## v0.0.20: P arms a packed chute or takes the arming back. An armed chute
## still opens by itself on the way down once it is safe to deploy.
## Returns true when something changed.
func toggle_arm() -> bool:
	match chute_state:
		"Packed":
			chute_state = "Armed"
			status = "PARACHUTE ARMED"
			return true
		"Armed":
			chute_state = "Packed"
			status = "PARACHUTE DISARMED"
			return true
	return false


## Any touchdown releases a used parachute. Only EVA repacking resets it.
func cut() -> void:
	if chute_state not in ["Drogue", "Deploying", "Deployed", "Damaged"]:
		return
	chute_state = "Cut"
	status = "PARACHUTE CUT"
	inflation = 0
	braking = Vector3.ZERO
	# May run inside _integrate_forces: only flag the drop, _process animates it.
	cut_time = 0
	drogue=0


func repack() -> void:
	if chute_state == "Cut":
		drogue_failed=false
		# v0.0.20: packed, not armed. The pilot arms it with P when the next
		# descent should end under the canopy (an engine landing stays possible).
		chute_state = "Packed"
		status = "PARACHUTE PACKED - P TO ARM"


func step(body: RocketBody, state: PhysicsDirectBodyState3D) -> void:
	var stack := body.stack
	var velocity := state.linear_velocity
	braking = Vector3.ZERO
	if body.on_ground:
		cut()
	vertical = body.up()
	var altitude := maxf(body.altitude(),0)
	var density := RocketForces.air(altitude)
	var q := .5 * density * velocity.length_squared()
	var chute := -1
	canopies = 0
	for i in stack.parts.size():
		match stack.parts[i].id:
			&"chute":
				chute = i
				canopies += 1
	if chute >= 0 or packs:
		if chute >= 0: outlet = stack.positions[chute] + Vector3.UP * stack.parts[chute].height * .5
		_recover(state, density, q, body.on_ground)
	else:
		status = ""
		inflation = 0
		chute_state = "Packed"
	wake = -(state.transform.basis.inverse() * velocity.normalized())
	_heat_step(stack, velocity.length(), density, state.step)


func _recover(state: PhysicsDirectBodyState3D, density: float, q: float, grounded: bool) -> void:
	var velocity := state.linear_velocity
	var safe := density > .05 and q <= LIMIT_PA and velocity.length() <= 110
	if chute_state=="Drogue" and packs.is_empty():
		chute_state="Armed"
		drogue=0
	if chute_state=="Armed" and not grounded and velocity.dot(vertical)<-1:
		if safe and canopies>0:
			chute_state="Deploying"
		elif packs and not drogue_failed and density>.004 and velocity.length()<=DROGUE_SPEED and q<=DROGUE_LIMIT_PA and heat<600:
			chute_state="Drogue"
	if chute_state=="Drogue":
		if safe and canopies>0:
			drogue=0
			chute_state="Deploying"
		elif heat>650 or q>68000:
			drogue=0
			chute_state="Armed" if canopies>0 else "Damaged"
			drogue_failed=true
		else:
			drogue=minf(1.,drogue+state.step/1.65)
			var drag:=q*DROGUE_AREA*packs.size()*smoothstep(.1,1.,drogue)
			var cap:=minf(MAX_BRAKING_G*9.81,.65*velocity.length()/state.step)
			braking=-velocity.normalized()*minf(drag,cap/state.inverse_mass)
			state.apply_central_force(braking)
			state.apply_torque((state.transform.basis.y.cross(vertical)*5.-state.angular_velocity*3.)*drogue/state.inverse_mass)
	if chute_state in ["Deploying", "Deployed"]:
		if q > LIMIT_PA * 1.5 or heat > 600:
			chute_state = "Damaged"
			inflation = 0
		else:
			inflation = minf(1, inflation + state.step / OPEN_SECONDS)
			if inflation >= 1:
				chute_state = "Deployed"
			var area := AREA * maxi(canopies, 1) * smoothstep(.08, 1, inflation)
			# Cap one tick's braking impulse to prevent a reversal at low tick rates,
			# and the opening shock to MAX_BRAKING_G.
			var force := minf(q * area, .65 * velocity.length() / (state.inverse_mass * state.step))
			force = minf(force, MAX_BRAKING_G * RocketForces.STANDARD_GRAVITY / state.inverse_mass)
			braking = -velocity.normalized()*force
			state.apply_central_force(braking)
			var axis := state.transform.basis.y
			var tilt := axis.cross(vertical)
			if axis.dot(vertical) < -.999:
				tilt = state.transform.basis.x
			var correction := tilt * 14 - state.angular_velocity * 6
			state.apply_torque(correction * inflation / state.inverse_mass)
	match chute_state:
		"Packed": status = "PARACHUTE READY" if safe else "UNSAFE TO DEPLOY"
		"Armed": status = "PARACHUTE ARMED" if safe else "UNSAFE TO DEPLOY"
		"Drogue": status = "DROGUE   %d%%" % (drogue*100)
		"Deploying": status = "DEPLOYING   %d%%" % (inflation * 100)
		"Deployed": status = "PARACHUTE DEPLOYED"
		"Damaged": status = "PARACHUTE DAMAGED"
		"Cut": status = "PARACHUTE CUT"


func _material(id: StringName) -> Dictionary:
	var properties := {
		"temperature": 20.0, "limit": 570.0, "damage": 0.0,
		"heating": 1.0, "cooling": .13, "ablator": 0.0
	}
	match id:
		&"shield":
			properties.limit = 1650.0
			properties.ablator = 1.0
			properties.cooling = .075
		&"titan_shield":
			properties.limit = 1650.0
			properties.ablator = 1.0
			properties.cooling = .06
			properties.wear = .6      # thicker bricks
		&"capsule", &"passenger":
			properties.limit = 480.0
			properties.cooling = .09
		&"heavy", &"engine":
			properties.heating = .68
			properties.limit = 930.0
		&"chute":
			properties.heating = .5
			properties.limit = 450.0
	return properties


func _heat_step(stack: RocketStack, speed: float, density: float, dt: float) -> void:
	heat = 20
	heat_load = 0
	warning = ""
	has_shield = false
	shield_left = 0
	# Game-scale convective heat flux. No lift or orbital heating model.
	flux = 350 * sqrt(density / RocketForces.SEA_LEVEL_DENSITY) * pow(speed * .001, 3)
	var incidence := smoothstep(.45, .96, wake.y)
	var cover := PackedFloat32Array()
	cover.resize(stack.parts.size())
	for i in stack.parts.size():
		if not stack.parts[i].ablative(): continue
		var entry: Dictionary = stack.entries[i]
		if not entry.has("thermal"):
			entry.thermal = _material(entry.id)
		var spent: float = maxf(flux - 12, 0) * incidence * dt / 12800 * entry.thermal.get("wear", 1.0)
		entry.thermal.ablator = maxf(entry.thermal.ablator - spent, 0)
		shield_left = minf(shield_left, entry.thermal.ablator) if has_shield else entry.thermal.ablator
		has_shield = true
		if entry.thermal.ablator > 0:
			_shelter(stack, i, incidence, cover)
	for i in stack.parts.size():
		var entry: Dictionary = stack.entries[i]
		if not entry.has("thermal"):
			entry.thermal = _material(stack.parts[i].id)
		var material: Dictionary = entry.thermal
		var area := .65 + .35 * absf(wake.y)
		if stack.parts[i].ablative():
			area *= 1 - cover[i] * .55
		elif cover[i] > 0:
			area *= 1 - cover[i] * .94
		elif stack.parts[i].id == &"chute":
			area *= 1 - .75 * maxf(wake.y, 0)
		var loss: float = material.cooling * (material.temperature - 20)
		material.temperature = maxf(20, material.temperature + (flux * area * material.heating - loss) * dt)
		var ratio: float = material.temperature / material.limit
		if ratio > 1:
			material.damage = minf(1, material.damage + dt * (.45 + ratio - 1))
			if material.damage >= 1:
				damaged = true
		if material.temperature >= heat:
			hot_spot = stack.positions[i]
			heat = material.temperature
		heat_load = maxf(heat_load, ratio)
	if heat_load > .72:
		warning = "OVERHEATING"
	if has_shield and shield_left <= 0:
		warning += "  ABLATOR DEPLETED"


## What stands in the wind shadow of shield k. H-1 covers the capsule on its seat,
## the big H-3 everything stacked above it that is no wider than itself.
func _shelter(stack: RocketStack, k: int, incidence: float, cover: PackedFloat32Array) -> void:
	var big := stack.parts[k].radius > 1.0
	for i in stack.parts.size():
		var gap: Vector3 = stack.positions[i] - stack.positions[k]
		var spacing := (stack.parts[i].height + stack.parts[k].height) * .5
		var behind := gap.distance_to(Vector3.UP * spacing) < .01 and stack.parts[i].id == &"capsule"
		if big:
			behind = i != k and gap.y > spacing - .01 and Vector2(gap.x, gap.z).length() + stack.parts[i].radius <= stack.parts[k].radius + .02
		if behind:
			cover[i] = maxf(cover[i], incidence)
			cover[k] = maxf(cover[k], incidence)


func _process(delta: float) -> void:
	var body := get_parent() as RocketBody
	if not body or not body.stack:
		return
	elapsed += delta
	_draw_drogues(body,delta)
	if body.on_ground or body.broken:
		cut()
	if cut_time >= 0:
		_drop_canopy(delta)
	else:
		if inflation > 0 and not canopy:
			_build_canopy()
		if canopy:
			canopy.visible = inflation > 0
			canopy.position = outlet
			var radius := .015 + smoothstep(.09, 1, inflation)
			canopy.scale = Vector3(radius, .01 + smoothstep(0,.68,inflation), radius)
			canopy.rotation.z = .047 * sin(2.1 * elapsed)
	if heat > 160 or not effects.is_empty() or (has_shield and shield_left < 1):
		_update_heat(body)


## The released canopy slides off to one side, sags and fades, then is freed.
## It stays in the rocket's local frame, so floating-origin shifts never tear it.
func _drop_canopy(delta: float) -> void:
	if cut_time == 0 and canopy:
		if not canopy.visible:
			cut_time = 1e9
		cut_side = Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
		for instance in canopy.get_children():
			var mesh := (instance as MeshInstance3D).mesh
			for i in mesh.get_surface_count():
				var fabric := mesh.surface_get_material(i) as StandardMaterial3D
				fabric.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cut_time += delta
	var t := clampf(cut_time / CUT_SECONDS, 0, 1)
	if t >= 1 or not canopy:
		if canopy:
			canopy.queue_free()
		canopy = null
		cut_time = -1
		return
	var fall := t * t
	canopy.position = outlet + cut_side * (9.0 * t) + Vector3.DOWN * (7.0 * fall)
	canopy.rotation = Vector3(0, 0, 0)
	canopy.rotate(cut_side.cross(Vector3.UP).normalized(), -1.3 * t)
	var radius := 1.0 + .35 * t
	canopy.scale = Vector3(radius, maxf(.05, 1.0 - .9 * t), radius)
	var alpha := 1.0 - smoothstep(.45, 1.0, t)
	for instance in canopy.get_children():
		var mesh := (instance as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var fabric := mesh.surface_get_material(i) as StandardMaterial3D
			fabric.albedo_color.a = alpha


func _update_heat(body: RocketBody) -> void:
	for entry in body.stack.entries:
		if not entry.has("thermal"):
			continue
		var material: Dictionary = entry.thermal
		var glow := smoothstep(150, 820, material.temperature)
		var charred: float = material.damage
		if entry.id in ["shield", "titan_shield"]:
			charred = 1 - material.ablator
		if not effects.has(entry.uid) or not is_instance_valid(effects[entry.uid][0]):
			if glow + charred <= 0:
				continue
			for child in body.get_children():
				if child.get_meta("part_uid",-1) != entry.uid:
					continue
				var overlay := StandardMaterial3D.new()
				overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				overlay.emission_enabled = true
				for mesh in child.find_children("*","MeshInstance3D",true,false):
					mesh.material_overlay = overlay
				effects[entry.uid] = [child, overlay]
				break
		if effects.has(entry.uid):
			var paint: StandardMaterial3D = effects[entry.uid][1]
			paint.albedo_color = Color(.07, .032, .01, maxf(glow, charred*.85))
			paint.emission = Color(1, .085 + .48 * glow, .018) * (glow * 3)
	var active := flux > 30 and heat > 190
	if active and not sparks:
		_build_sparks()
	if sparks:
		sparks.position = hot_spot
		sparks.emitting = active
		plasma.visible = active
		if active:
			sparks.process_material.direction = wake
			plasma.position = hot_spot + wake * 1.18
			plasma.quaternion = Quaternion(Vector3.UP,wake)
			plasma.material_override.set_shader_parameter("strength",smoothstep(30,75,flux))


func _build_sparks() -> void:
	plasma = MeshInstance3D.new()
	var sheath := SphereMesh.new()
	sheath.radius = 1.16
	sheath.height = 4.7
	plasma.mesh = sheath
	plasma.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plasma_shader := Shader.new()
	plasma_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never;
uniform float strength = 0.0;
void fragment() {
	float edge = pow(1.0 - abs(dot(VIEW, NORMAL)), 1.5);
	float ripple = sin(46.0 * UV.x + TIME*8.0) * 0.06;
	ALBEDO = vec3(1.6,0.2 + 0.4*UV.y,0.08);
	ALPHA = strength * (0.18 + edge + ripple) * smoothstep(0.0,0.84,UV.y);
}
"""
	var material := ShaderMaterial.new()
	material.shader = plasma_shader
	plasma.material_override = material
	add_child(plasma)
	sparks = GPUParticles3D.new()
	sparks.local_coords = true
	sparks.amount = 76
	sparks.lifetime = .38
	sparks.visibility_aabb = AABB(Vector3.ONE * -9, Vector3.ONE * 18)
	var flow := ParticleProcessMaterial.new()
	flow.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	flow.emission_sphere_radius = .79
	flow.gravity = Vector3.ZERO
	flow.initial_velocity_min = 6
	flow.initial_velocity_max = 19
	flow.spread = 12
	sparks.process_material = flow
	var dot := SphereMesh.new()
	dot.radial_segments = 6
	dot.rings = 3
	dot.radius = .025
	dot.height = .05
	dot.material = _fabric(Color(1.8,.4,.06))
	sparks.draw_pass_1 = dot
	add_child(sparks)


func _fabric(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	material.roughness = .87
	return material


func _dome(angle: float, t: float) -> Vector3:
	var radius := 6.7 * cos(t * 1.49) * (1.0+.026*cos(angle*GORE_COUNT/2))
	return Vector3(sin(angle)*radius, 8.6 + 3.8*sin(t * 1.49), cos(angle)*radius)


func _build_canopy() -> void:
	canopy = _fabric_mesh()

func _fabric_mesh() -> Node3D:
	var root:=Node3D.new()
	add_child(root)
	var mesh := ImmediateMesh.new()
	for stripe in 2:
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES,_fabric(Color("#e8501d") if stripe else Color("#ffecd3")))
		for i in range(stripe,GORE_COUNT,2):
			var a := i*TAU/GORE_COUNT
			var b := (i+1)*TAU/GORE_COUNT
			for j in 8:
				var p := _dome(a,j/8.)
				var q := _dome(b,j/8.)
				var r := _dome(b,(j+1)/8.)
				var s := _dome(a,(j+1)/8.)
				mesh.surface_set_normal((q-p).cross(s-p).normalized())
				for vertex in [p,q,r,p,r,s]:
					mesh.surface_add_vertex(vertex)
		mesh.surface_end()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, _fabric(Color("#333438")))
	for i in GORE_COUNT:
		mesh.surface_add_vertex(Vector3.ZERO)
		mesh.surface_add_vertex(_dome(i*TAU/GORE_COUNT,0))
	mesh.surface_end()
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	root.add_child(instance)
	return root

func _draw_drogues(body:RocketBody,_dt:float):
	if drogue>0:
		for i in packs.size():
			if i>=pilots.size(): pilots.append(_fabric_mesh())
			var root:=pilots[i]
			var index:=packs[i]
			var side:=RocketPart.orientation(body.stack.entries[index]).x
			root.position=body.stack.positions[index]+side*.17
			var axis:Vector3=body.basis.inverse()*(-body.linear_velocity.normalized())
			if axis.is_zero_approx(): axis=Vector3.UP
			var tilt:Vector3=(axis+side*.48).normalized()
			root.basis=Basis(Quaternion(Vector3.UP,tilt))
			var width:=.008+.47*smoothstep(.22,1.,drogue)*(1.+.022*sin(elapsed*5.+i))
			root.scale=Vector3(width,.015+1.05*smoothstep(0,.72,drogue),width)
	elif pilots:
		for root in pilots:
			var tween:=root.create_tween().set_parallel()
			tween.tween_property(root,"position",root.position+root.basis.y*9.,.55)
			tween.tween_property(root,"scale",Vector3.ONE*.01,.55)
			tween.chain().tween_callback(root.queue_free)
		pilots.clear()
