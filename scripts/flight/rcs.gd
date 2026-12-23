extends RefCounted
## Cold gas thrusters: the R-4 blocks of one rocket. Adds to the reaction wheels
## of RocketBody and never replaces them, so a rocket without blocks is untouched.
## All vectors are in rocket space. The flight computer fires only nozzles that
## help and pulses them in balance: turning never shoves the rocket sideways and a
## sideways push never turns it.

const THRUST := 5200.0          # N per nozzle in vacuum
const SUPPLY := 60.0            # seconds of full firing in one block
const PUSH := .7                # m/s2, the most a sideways push asks for
const DAMP := .72               # turn rate feedback: same end speed as the wheels alone
const QUIET := .02              # demand the stabilizer leaves to the wheels
const MIN_ARM := .25            # m
const THICK_AIR := .4           # thrust left at sea level
const GASES := [Vector3.UP,Vector3.DOWN,Vector3.FORWARD,Vector3.BACK]
# Nozzle mouths of tools/build_gear.py: 12 degrees away from the hull.
const MOUTH := .278
const STAND := .014
const CANT := .2126

var rows: Array[Dictionary] = []
var spots: Array[Vector3] = []          # per block
var frames: Array[Basis] = []
var kicks: Array[Vector3] = []          # per nozzle: the way it pushes the rocket
var glow := PackedFloat32Array()        # per nozzle 0..1, what everyone sees
var torque := Vector3.ZERO
var force := Vector3.ZERO
var auto := false                       # the autopilot flies on the wheels alone
var _level := PackedFloat32Array()


func configure(stack: RocketStack) -> void:
	for i in stack.entries.size():
		var row: Dictionary = stack.entries[i]
		if row.id!="rcs": continue
		row.nitrogen = row.get("nitrogen",SUPPLY)
		rows.append(row)
		spots.append(stack.positions[i])
		frames.append(RocketPart.orientation(row))
		for gas in GASES: kicks.append(-(frames.back()*gas))
	glow.resize(kicks.size())
	_level.resize(kicks.size())


func fitted() -> bool:
	return not rows.is_empty()


## Nitrogen left, 0..1; -1 without blocks.
func supply() -> float:
	if rows.is_empty(): return -1.0
	var total := 0.0
	for row in rows: total += row.nitrogen
	return total/(rows.size()*SUPPLY)


func ready() -> bool:
	return rows.any(func(row): return row.nitrogen>0)


func full() -> bool:
	return rows.all(func(row): return row.nitrogen>=SUPPLY)


func refill(seconds: float) -> void:
	for row in rows: row.nitrogen = minf(SUPPLY,row.nitrogen+seconds)


## Steering keys as a push: W A S D move the rocket the way they would lean its
## nose, E up, Q down.
static func slide(keys: Vector3) -> Vector3:
	return Vector3(-keys.z,-keys.y,keys.x)


## One tick. `hold` is the stabilizer, `spin` the turn rate, `centre` the centre of mass.
func step(steer: Vector3, push: Vector3, spin: Vector3, centre: Vector3, mass: float, density: float, hold: bool, dt: float) -> void:
	torque = Vector3.ZERO
	force = Vector3.ZERO
	for n in glow.size(): glow[n] = maxf(0,glow[n]-dt/.12)
	if auto: return
	var want := steer
	if hold:
		for axis in 3:
			var rest := steer[axis]-spin[axis]*DAMP
			want[axis] = 0. if absf(steer[axis])<.01 and absf(rest)<QUIET else clampf(rest,-1,1)
	if want==Vector3.ZERO and push==Vector3.ZERO: return
	var thrust := THRUST*lerpf(1,THICK_AIR,clampf(density/RocketForces.SEA_LEVEL_DENSITY,0,1))
	_level.fill(0)
	var arms: Array[Vector3] = []
	for n in kicks.size():
		arms.append((spots[n>>2]-centre).cross(kicks[n]))
	for n in kicks.size():
		if rows[n>>2].nitrogen<=0: continue
		for axis in 3:
			if arms[n][axis]*signf(want[axis])>MIN_ARM: _level[n] += absf(want[axis])
	for axis in 3:
		if push[axis]==0: continue
		var total := 0.0
		for n in kicks.size():
			if rows[n>>2].nitrogen>0: total += maxf(0,kicks[n][axis]*signf(push[axis]))*thrust
		if total<=0: continue
		var duty := minf(1,PUSH*mass/total)*minf(1,absf(push[axis]))
		for n in kicks.size():
			var along := kicks[n][axis]*signf(push[axis])
			if rows[n>>2].nitrogen<=0 or along<.05: continue
			_level[n] += duty
			force[axis] += kicks[n][axis]*thrust*duty/maxf(1,_level[n])
	for n in kicks.size():
		if _level[n]<=0: continue
		# A nozzle wanted twice still has only one throat.
		var share := thrust/maxf(1,_level[n])
		_level[n] = minf(1,_level[n])
		for axis in 3:
			if arms[n][axis]*signf(want[axis])>MIN_ARM: torque[axis] += arms[n][axis]*absf(want[axis])*share
		glow[n] = maxf(glow[n],maxf(.3,_level[n]))
	for i in rows.size():
		var most := maxf(maxf(_level[i*4],_level[i*4+1]),maxf(_level[i*4+2],_level[i*4+3]))
		rows[i].nitrogen = maxf(0,rows[i].nitrogen-most*dt)


## Mouth and gas direction of nozzle n.
func mouth(n: int) -> Transform3D:
	var gas: Vector3 = GASES[n&3]
	var at := frames[n>>2]*(gas*MOUTH+Vector3.RIGHT*STAND)+spots[n>>2]
	var y := (frames[n>>2]*(gas*cos(CANT)+Vector3.RIGHT*sin(CANT))).normalized()
	var x := y.cross(frames[n>>2]*gas.cross(Vector3.RIGHT)).normalized()
	return Transform3D(Basis(x,y,x.cross(y)),at)


# --- online: one int per block, four nozzles of four bits and the nitrogen in eight

func pack() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in rows.size():
		var bits := roundi(rows[i].nitrogen/SUPPLY*255)<<16
		for k in 4: bits |= ceili(glow[i*4+k]*15)<<(k*4)
		out.append(bits)
	return out


func unpack(data: PackedInt32Array) -> void:
	for i in mini(rows.size(),data.size()):
		rows[i].nitrogen = (data[i]>>16&255)/255.0*SUPPLY
		for k in 4: glow[i*4+k] = (data[i]>>(k*4)&15)/15.0
