extends Node3D
## v0.0.18 rocket pack for Chubz outside the rocket on Chubterra (the pad and
## remote ground, never the hangar). boarding.gd attaches one to the local
## Chubz when it steps out (attach(player)); flight_avatars.gd attaches a
## visual-only one to every other player's Chubz (attach(chubz, false)).
##
## Hold Space in the air, after a jump or while falling, and the pack pushes
## along the local vertical: a hop of a few metres, never real flight. Thrust
## fades towards CEILING above the spot Chubz took off from. FUEL drains while
## burning and refills on the ground after a short pause. An empty pack
## sneezes (a backfire hiccup and a puff of soot) and refuses to light until
## it is REARM full again. It never burns while swimming or on a ladder.
##
## hall_player._physics_process calls step() before its own _move(), with the
## velocity already in the level frame (y = local up), so the usual gravity,
## air control and collisions still apply on top of the thrust.
## Online: outside Chubz are client-authoritative (flight_net.gd sends poses),
## so each player runs his own pack. net_flags() travels in the pose's emotion
## field above bit 8 and show_flags() drives a puppet's flame, soot and sound.

const SELF := "res://scripts/flight/jetpack.gd"
const MODEL := preload("res://assets/models/jetpack.glb")
const FLAME := preload("res://scripts/fx/flame.gdshader")
const FLAME_BODY := preload("res://scripts/fx/flame_body.gdshader")
const Kit := preload("res://scripts/fx/fx_kit.gd")

# --- tuning: planet metres and seconds (outside Chubz is half size, gravity 11 m/s²)
const THRUST := 17.5          # m/s² along the local up while burning
const RISE_MAX := 3.4         # m/s: no more push once climbing this fast
const CEILING := 5.0          # m above the take-off point where thrust reaches zero
const CEILING_FADE := 2.0     # m below CEILING over which thrust fades out (hovers near 4 m)
const IGNITE := .14           # s of Space held in the air before the pack lights
const BURN := 2.8             # s of continuous thrust from full to empty
const RECHARGE := 2.0         # s on the ground from empty to full
const RECHARGE_DELAY := .5    # s on the ground before refilling starts
const REARM := .35            # an empty pack lights again from this level
const LOW := .2               # below this the flame starts to stutter
const SNEEZE_KICK := 1.4      # m/s upward hiccup of the empty pack's backfire
const SNEEZE_TIME := .6       # s of sneeze wobble (also how long the flag is sent)
const SPUTTER_EVERY := .45    # s between dry coughs while an empty pack is held
# --- look
const MOUNT := Vector3(0,.60,-.585)   # service hatch on the back, suit-local (build_jetpack.py)
const NOZZLES := [Vector3(-.115,-.392,-.152),Vector3(.115,-.392,-.152)]   # fallback, model-local
const FLAME_SCALE := .2       # engine flame shader is sized for rocket nozzles
const ORANGE := Color("#f39230")
const TEAL := Color("#42d3c4")
# --- net flags (above the 8 emotion bits of the outside pose)
const FLAG_BURN := 1
const FLAG_SNEEZE := 2
const FLAG_LOW := 4
const FLAG_TUMBLE := 8                # not the pack: a fall on skis (v0.0.43.5)

var player: CharacterBody3D
var local := true             # false: puppet of another player, visuals only
var fuel := 1.0               # 0..1
var burning := false
var locked := false           # empty: waits for REARM on the ground
var sneezes := 0              # test hook
var choke := 1.0              # this tick's stutter factor (1 = clean)
var held_time := 0.0
var rest := 0.0
var ground_height := 0.0      # level-frame height of the last floor contact
var sneeze_time := 0.0
var cough_timer := 0.0
var remote_flags := 0
var clock := 0.0
var power := 0.0              # smoothed flame size 0..1
var hint_time := 7.0          # local: first-use caption over the gauge
var model: Node3D
var needle: Node3D
var nozzles: Array[Node3D] = []
var flames: Array[ShaderMaterial] = []
var cones: Array[MeshInstance3D] = []
var glow := OmniLight3D.new()
var smoke: GPUParticles3D
var smoke_process: ParticleProcessMaterial
var hiss := AudioStreamPlayer3D.new()
var cough := AudioStreamPlayer3D.new()
var hiss_gain := 0.0
var gauge: Control


## Adds a pack to `chubz` (a hall_player body already in the tree).
## own=false: another player's Chubz, driven by show_flags().
static func attach(chubz: CharacterBody3D, own := true) -> Node3D:
	var pack: Node3D = load(SELF).new()
	pack.name = "Jetpack"
	pack.player = chubz
	pack.local = own
	chubz.add_child(pack)
	chubz.set("jetpack",pack)
	return pack


func _ready() -> void:
	model = MODEL.instantiate()
	model.name = "JetpackModel"
	model.position = MOUNT
	player.suit.torso.add_child(model)       # rides the walk bounce and the wobble
	for mesh in model.find_children("*","MeshInstance3D",true,false):
		# Own Chubz: hidden from the first-person camera like the body, shadow stays.
		mesh.layers = player.BODY_LAYER if local else 1
	needle = model.find_child("Needle",true,false)
	for i in 2:
		var nozzle: Node3D = model.find_child(["NozzleL","NozzleR"][i],true,false)
		if not nozzle:
			nozzle = Node3D.new()
			nozzle.position = NOZZLES[i]
			model.add_child(nozzle)
		nozzles.append(nozzle)
	_build_flames()
	glow.light_color = Color("#ff9a45")
	glow.omni_range = 2.6
	glow.omni_attenuation = 1.4
	glow.light_energy = 0.0
	glow.shadow_enabled = false
	glow.light_specular = .2
	glow.position = Vector3(0,-.62,-.15)
	glow.visible = false
	model.add_child(glow)
	_build_smoke()
	var sound := _sound()
	for p in [hiss,cough]:
		p.unit_size = 4.0
		p.max_distance = 70.0
		p.attenuation_filter_cutoff_hz = 9000.0
		add_child(p)
	if sound:
		hiss.stream = sound.jet_sample("jet")
		cough.stream = sound.jet_sample("sneeze")
	if local:
		var layer := CanvasLayer.new()
		layer.layer = 2
		add_child(layer)
		gauge = Gauge.new()
		gauge.pack = self
		layer.add_child(gauge)


func _sound() -> Node:
	var nav := get_node_or_null("/root/Navigation")
	return nav.get("sound") if nav else null


# ------------------------------------------------------------------ physics

## Space as hall_player reads it for a jump (keyboard, or forced_jump for
## remote bodies and tests).
func held() -> bool:
	if player.puppet and not player.remote: return false     # on the Puffin Space is the slide
	return player.active and (Input.is_physical_key_pressed(KEY_SPACE) or player.forced_jump) or player.remote and player.forced_jump


## One physics tick of the local pack. player.velocity is in the level frame.
func step(delta: float, eva := false, thrust := false) -> void:
	clock += delta
	sneeze_time = maxf(0.0,sneeze_time-delta)
	choke = 1.0
	var space := thrust if eva else held()
	var grounded: bool = player.is_on_floor() or player.climbing or player.swimming
	# v0.0.21: the pack refills whenever it is not burning (walking on bumpy
	# ground made is_on_floor() flicker and the old floor-only timer never ran).
	# Holding Space in the air counts as using the pack (no refill mid-burn,
	# an empty pack cannot relight while Space stays held).
	if burning or (space and not grounded):
		rest = 0.0
	else:
		rest += delta
		if rest>=RECHARGE_DELAY:
			fuel = minf(1.0,fuel+delta/RECHARGE)
		if locked and fuel>=REARM:
			locked = false
	if grounded:
		ground_height = player.position.y
		held_time = 0.0
		burning = false
		return
	held_time = held_time+delta if space else 0.0
	var lift := 0.0 if eva else player.position.y-ground_height
	var low_g: bool = not eva and player.lake_world!=null and player.lake_world.icy
	var ceiling := 12.0 if low_g else CEILING
	if locked and space and held_time>=IGNITE:
		# An empty pack only coughs, no push.
		cough_timer -= delta
		if cough_timer<=0.0:
			cough_timer = SPUTTER_EVERY
			_cough_fx(false)
	burning = space and not locked and held_time>=IGNITE and fuel>0.0 and lift<ceiling
	if not burning:
		return
	fuel = maxf(0.0,fuel-delta/(4.8 if low_g else BURN))
	# A nearly empty pack stutters: short gaps in the flame and the push.
	if fuel<LOW and fmod(clock*7.0,1.0)<.12+.35*(1.0-fuel/LOW):
		choke = .2
	var fade := clampf((ceiling-lift)/CEILING_FADE,0.0,1.0)
	var gravity: float = player.GRAVITY*(1.0 if player.hall_mode else .5)
	if not eva and player.velocity.y<RISE_MAX:
		player.velocity.y = minf(player.velocity.y+THRUST*fade*choke*delta,RISE_MAX+gravity*delta)
	if fuel<=0.0:
		_sneeze()


func _sneeze() -> void:
	locked = true
	burning = false
	sneezes += 1
	sneeze_time = SNEEZE_TIME
	cough_timer = SPUTTER_EVERY*2.0
	# Backfire: a small hiccup up, then gravity takes over.
	player.velocity.y = maxf(player.velocity.y,0.0)+SNEEZE_KICK
	_cough_fx(true)


## Flags for the outside pose (flight_net._pose_tick).
func net_flags() -> int:
	var flags := 0
	if burning: flags |= FLAG_BURN
	if sneeze_time>0.0: flags |= FLAG_SNEEZE
	if locked or fuel<LOW: flags |= FLAG_LOW
	if player.tumble>0.0: flags |= FLAG_TUMBLE
	return flags


## Puppet: flags from the owner's pose (flight_net._show_pose).
func show_flags(flags: int) -> void:
	if local:
		return
	if flags&FLAG_SNEEZE and not remote_flags&FLAG_SNEEZE:
		sneeze_time = SNEEZE_TIME
		_cough_fx(true)
	if flags&FLAG_TUMBLE and not remote_flags&FLAG_TUMBLE: player.tumble = 1.3
	elif flags&FLAG_TUMBLE: player.tumble = maxf(player.tumble,.35)      # the storm holds on longer
	remote_flags = flags


# ------------------------------------------------------------------ looks

func _build_flames() -> void:
	# [layer, shader, priority] from exhaust.gd: flame body, flame glow, core.
	for entry in [[1,FLAME_BODY,1],[1,FLAME,2],[0,FLAME,3]]:
		var shader := ShaderMaterial.new()
		shader.shader = entry[1]
		shader.set_shader_parameter("layer",float(entry[0]))
		shader.set_shader_parameter("seed",randf()*20.0)
		shader.set_shader_parameter("expand",0.0)
		shader.set_shader_parameter("ground",1000.0)
		shader.render_priority = entry[2]
		flames.append(shader)
	var mesh := CylinderMesh.new()
	mesh.height = 1
	mesh.top_radius = .5
	mesh.bottom_radius = .5
	mesh.radial_segments = 14
	mesh.rings = 12
	mesh.cap_top = false
	mesh.cap_bottom = false
	for nozzle in nozzles:
		for shader in flames:
			var cone := MeshInstance3D.new()
			cone.mesh = mesh
			cone.material_override = shader
			cone.scale = Vector3.ONE*FLAME_SCALE
			cone.custom_aabb = AABB(Vector3(-4,-8,-4),Vector3(8,8.5,8))
			cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cone.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			cone.visible = false
			nozzle.add_child(cone)
			cones.append(cone)


func _build_smoke() -> void:
	smoke_process = ParticleProcessMaterial.new()
	smoke_process.direction = Vector3.DOWN
	smoke_process.spread = 16.0
	smoke_process.initial_velocity_min = 1.1
	smoke_process.initial_velocity_max = 1.9
	smoke_process.damping_min = 2.2
	smoke_process.damping_max = 3.2
	smoke_process.gravity = Vector3.UP*.7
	smoke_process.scale_min = .55
	smoke_process.scale_max = 1.0
	smoke_process.scale_curve = Kit.curve([[0,.3],[1,1.0]])
	smoke_process.angle_min = -180
	smoke_process.angle_max = 180
	smoke_process.color_ramp = Kit.ramp(PackedColorArray([Color(1,.78,.5,0),Color(.9,.86,.82,.42),Color(.78,.78,.8,0)]),PackedFloat32Array([0,.14,1]))
	var amount: int = [8,16,24,28][Kit.quality()]
	smoke = Kit.emitter(amount,1.0,smoke_process,Kit.sprite(Kit.smoke(),false,true,false,.25),Vector2(.34,.34))
	smoke.top_level = true
	add_child(smoke)


## A soot puff from both nozzles; `big` for the sneeze, small for a dry cough.
func _cough_fx(big: bool) -> void:
	if big:
		power = 1.0          # the flame flashes once
	var sound := _sound()
	if sound and cough.is_inside_tree():
		cough.stream = sound.jet_sample("sneeze" if big else "puff")
		cough.pitch_scale = randf_range(.94,1.08)
		cough.volume_linear = (.55 if big else .3)*sound.effects*.01
		if not sound.muted_driver:
			cough.play()
	if Kit.quality()==0 or not is_inside_tree():
		return
	var process := ParticleProcessMaterial.new()
	var up := _up()
	process.direction = -up
	process.spread = 70.0 if big else 35.0
	process.initial_velocity_min = 1.2
	process.initial_velocity_max = 2.6 if big else 1.4
	process.damping_min = 3.0
	process.damping_max = 4.0
	process.gravity = up*.5
	process.scale_min = .7
	process.scale_max = 1.3 if big else .8
	process.scale_curve = Kit.curve([[0,.4],[1,1.0]])
	process.angle_min = -180
	process.angle_max = 180
	process.color_ramp = Kit.ramp(PackedColorArray([Color(.16,.15,.15,.85),Color(.24,.23,.23,.6),Color(.35,.35,.36,0)]),PackedFloat32Array([0,.3,1]))
	var puff := Kit.emitter(14 if big else 5,1.3 if big else .8,process,Kit.sprite(Kit.smoke(),false,true,false,.2),Vector2(.3,.3))
	puff.top_level = true
	add_child(puff)
	puff.global_position = _exhaust_point()
	Kit.burst(puff,.95)


func _up() -> Vector3:
	return player.global_basis.y.normalized() if player else Vector3.UP


func _exhaust_point() -> Vector3:
	return (nozzles[0].global_position+nozzles[1].global_position)*.5


func _process(delta: float) -> void:
	if not player:
		return
	hint_time = maxf(0.0,hint_time-delta)
	var on := burning if local else bool(remote_flags&FLAG_BURN)
	var stutter := choke<1.0 if local else (bool(remote_flags&FLAG_LOW) and fmod(Time.get_ticks_msec()*.007,1.0)<.3)
	if not local:
		# Cosmetic estimate of the other player's tank for the gauge needle.
		sneeze_time = maxf(0.0,sneeze_time-delta)
		fuel = clampf(fuel-delta/(4.8 if Terrain.icy else BURN) if on else fuel+delta/RECHARGE*.8,0.0,1.0)
	var target := 0.0
	if on:
		target = .25 if stutter else .62+.08*sin(Time.get_ticks_msec()*.031)
	power = move_toward(power,target,delta*(9.0 if target>power else 5.0))
	var visible_flame := power>.02
	var flicker := randf()
	for cone in cones:
		cone.visible = visible_flame
	if visible_flame:
		var clearance := _clearance()/(FLAME_SCALE*player.scale.y*model.scale.y)
		for shader in flames:
			shader.set_shader_parameter("power",power)
			shader.set_shader_parameter("flicker",flicker)
			shader.set_shader_parameter("ground",clearance)
	glow.visible = visible_flame
	glow.light_energy = 1.8*power
	var up := _up()
	smoke.global_position = _exhaust_point()
	smoke_process.direction = -up
	smoke_process.gravity = up*.7
	smoke.emitting = on and not stutter and Kit.quality()>0
	if needle:
		needle.rotation.z = -deg_to_rad(-120.0+240.0*fuel)
	# Sneeze: the pack jolts and the view shakes for a moment.
	var shake := sneeze_time/SNEEZE_TIME
	model.position = MOUNT+Vector3(0,.035*sin(sneeze_time*55.0),.02*sin(sneeze_time*41.0))*shake
	if local:
		player.head.rotation.z = .07*sin(sneeze_time*38.0)*shake
	_hiss(on,stutter,delta)


## Distance from the nozzles down to whatever is under them, in metres (capped).
func _clearance() -> float:
	var from := _exhaust_point()
	var query := PhysicsRayQueryParameters3D.create(from,from-_up()*1.5,1|16)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return from.distance_to(hit.position) if hit else 100.0


func _hiss(on: bool, stutter: bool, delta: float) -> void:
	var sound := _sound()
	if not sound or not hiss.stream:
		return
	var target := (.12 if stutter else .34) if on else 0.0
	hiss_gain = lerpf(hiss_gain,target,1.0-exp(-14.0*delta))
	if target==0.0 and hiss_gain<.003:
		hiss_gain = 0.0
		if hiss.playing: hiss.stop()
		return
	if not hiss.playing and not sound.muted_driver:
		hiss.play()
	hiss.volume_linear = hiss_gain*sound.effects*.01
	hiss.pitch_scale = lerpf(hiss.pitch_scale,(.82 if stutter else 1.0)+.12*power,1.0-exp(-8.0*delta))


## Stamina bar over the hint line. Hidden while the tank is full and Chubz
## stands on the ground.
class Gauge extends Control:
	var pack
	var shown := 0.0
	var plate: StyleBoxFlat

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		anchor_left = .5
		anchor_right = .5
		anchor_top = 1.0
		anchor_bottom = 1.0
		offset_left = -170
		offset_right = 170
		offset_top = -184
		offset_bottom = -140
		plate = SetDressing.surface(SetDressing.PANEL_FILL,10,SetDressing.FRAME_EDGE,2)
		modulate.a = 0.0

	func _process(delta: float) -> void:
		var player: CharacterBody3D = pack.player
		var resting: bool = player.is_on_floor() or player.climbing or player.swimming or player.puppet
		var want := 0.0 if pack.fuel>=.999 and resting and pack.hint_time<=0.0 else 1.0
		shown = move_toward(shown,want,delta*(5.0 if want>shown else 2.0))
		modulate.a = shown
		visible = shown>.01
		if visible:
			queue_redraw()

	func _draw() -> void:
		var face := SetDressing.font("caps")
		draw_style_box(plate,Rect2(Vector2.ZERO,size))
		SetDressing.engrave(self,Vector2(16,29),"JET",17)
		var bar := Rect2(64,13,size.x-64-70,18)
		draw_rect(bar.grow(2),Color("#04101a"))
		var fuel: float = pack.fuel
		var tint := TEAL
		if pack.locked:
			tint = SetDressing.LAMP_RED if fmod(Time.get_ticks_msec()*.004,1.0)<.5 else ORANGE.darkened(.35)
		elif pack.burning:
			tint = ORANGE
		var fill := Rect2(bar.position,Vector2(bar.size.x*fuel,bar.size.y))
		draw_rect(fill,tint)
		draw_rect(Rect2(fill.position,Vector2(fill.size.x,fill.size.y*.4)),Color(1,1,1,.18))
		for k in [.25,.5,.75]:
			var x: float = bar.position.x+bar.size.x*k
			draw_line(Vector2(x,bar.position.y),Vector2(x,bar.end.y),Color(0,0,0,.45),1.5)
		if pack.locked:
			var x: float = bar.position.x+bar.size.x*pack.REARM
			draw_line(Vector2(x,bar.position.y-4),Vector2(x,bar.end.y+4),SetDressing.TEXT,2)
		var text := "EMPTY" if pack.locked else "%d%%" % roundi(fuel*100)
		draw_string(face,Vector2(size.x-62,29),text,HORIZONTAL_ALIGNMENT_LEFT,58,16,
			SetDressing.LAMP_RED if pack.locked else SetDressing.TEXT)
		if pack.hint_time>0.0:
			var a := clampf(pack.hint_time,0.0,1.0)
			draw_string(face,Vector2(0,-10),"HOLD SPACE IN THE AIR   JETPACK",HORIZONTAL_ALIGNMENT_CENTER,size.x,16,Color(SetDressing.PROMPT,a))
