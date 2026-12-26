class_name RocketPart
extends Resource
## Describes one part and the sockets available for its current orientation.

const RAIL_COUNT := 24
## Parts that hang on a side rail instead of joining the stack.
const RADIAL := ["solar","sunbook","drogue","side_chute","lamp","fin","wing","brace","ejector","ladder","crew_rail","leg","big_leg","rcs"]
## A crew rail section may bridge a joint: its middle can stand this far past the end of the tank.
const RAIL_SLACK := .62
## Cabins are a centimetre wider than tanks. One straight track serves both.
const RAIL_PLAY := .012

@export var id: StringName
@export var title: String
@export var model: PackedScene
@export var height: float
@export var radius: float
@export var dry_mass: float
@export var propellant: float
@export var solid := false
@export var thrust: float
@export var specific_impulse: float


func attachment_y(top: bool) -> float:
	return height * (0.5 if top else -0.5)


func action() -> String:
	if thrust > 0:
		return "Start"
	if id in ["ring","wide_ring","titan_ring","ejector"]:
		return "Split"
	return ""


## Folding landing gear, for a layout row or a part id.
static func leg(kind: StringName) -> bool:
	return kind==&"leg" or kind==&"big_leg"


func is_leg() -> bool:
	return leg(id)


func ablative() -> bool:
	return id in ["shield","titan_shield"]


func diameter(top: bool) -> String:
	if id in ["titan","quad","aurora","titan_ring","titan_shield","horizon","hold","garage"] or (id in ["taper","shoulder"] and not top):
		return "XL"
	if id in ["wide","heavy","wide_ring","lounge","taper","big_booster"] or (id in ["adapter","collar","duo"] and not top):
		return "Large"
	return "Small"


## How a part lies, in quarter turns around its own X: 0 upright, 2 upside down ("flipped", as in
## old saves), 1 and 3 on its side ("tilt"): the lower or the upper end on a hull, the axis outwards.
static func tilt(entry: Dictionary) -> int:
	return 2 if entry.get("flipped",false) else int(entry.get("tilt",0))


static func lying(entry: Dictionary) -> bool:
	return tilt(entry)%2==1


## Hardware for side rails, couplers and the capsule on the hook only make sense on their feet.
static func can_lie(kind: String) -> bool:
	return not kind in ["capsule","duo","big_booster"] and not kind in RADIAL and not kind in ["ring","wide_ring","titan_ring"]


static func orientation(entry: Dictionary) -> Basis:
	var yaw := Basis(Vector3.UP,entry.turn*PI/2)
	var steps := tilt(entry)
	if steps==0: return yaw
	yaw *= Basis(Vector3.RIGHT,steps*PI/2)
	return yaw*Basis(Vector3.UP,entry.get("roll",0)*PI/2) if steps!=2 else yaw


## Half of what the part measures from bottom to top as it is mounted.
func half(entry: Dictionary) -> float:
	return radius if lying(entry) else height*.5


## Distance from the part (a drum) to a point `off` from its middle, both in the rocket's frame.
func clearance(entry: Dictionary, off: Vector3) -> float:
	if lying(entry): off = orientation(entry).transposed()*off
	return Vector2(maxf(0.,Vector2(off.x,off.z).length()-radius),maxf(0.,absf(off.y)-height*.5)).length()


# A mount is a vertical rail. Use the same projection for snapping
# and graph reconstruction after loading or separating stages.
static func align(fixed: Dictionary, moving: Dictionary, desired: Vector3) -> Vector3:
	var pos: Vector3 = fixed.pos-moving.pos
	var span: float = fixed.get("span",moving.get("span",0.0))+maxf(fixed.get("slack",0.0),moving.get("slack",0.0))
	pos.y = clampf(desired.y,pos.y-span,pos.y+span)
	return pos


## The foot of a crew rail section at `at` rests on this mount.
static func rail_rests(mount: Dictionary, at: Vector3) -> bool:
	var off: Vector3 = at-mount.pos
	var out: float = off.dot(mount.dir)
	return absf(off.y)<=mount.span+RAIL_SLACK+.0005 and absf(out)<=RAIL_PLAY and (off.slide(Vector3.UP)-mount.dir*out).length()<.001


func sockets(entry: Dictionary) -> Array:
	if lying(entry):                  # held by one end; nothing else finds a hold on it
		return [port(entry,"end",Vector3.DOWN if tilt(entry)==1 else Vector3.UP,height/2,"end","Rail",["mount"])]
	var result := []
	var radial := id in RADIAL
	if not radial:
		# Plain cylindrical couplings are reversible. The adapter swaps diameters.
		var reversed: bool = entry.get("flipped",false) and id in ["titan","taper","collar","wide","tank","adapter","shield","titan_shield","ring","wide_ring","titan_ring","capsule","duo","hold","garage","passenger","lounge","horizon","shoulder","battery","cargo"]
		var up := Vector3.DOWN if reversed else Vector3.UP
		var bottom := "bell" if thrust else "base"
		result.append(port(entry,"bottom",-up,height/2,bottom,diameter(reversed),
			["release"] if thrust else ["top","release"]))
		if id not in ["chute","fairing","dock","big_booster"]:
			var kind := "release" if id in ["ring","wide_ring","titan_ring"] else "top"
			result.append(port(entry,"top",up,height/2,kind,diameter(not reversed),
				["base","bell"] if kind == "release" else ["base"]))
	if solid or id in ["titan","wide","tank","capsule","duo","hold","garage","passenger","lounge","horizon","shoulder","battery","cargo"]:
		var fittings := ["rung","utility","end"] if id in ["capsule","duo","passenger","lounge","horizon","shoulder","battery"] else ["foot","clamp","rung","utility","end"]
		# The K-9 saddle needs a straight wall at least 2.1 m across.
		if radius>1.0 and not id in ["shoulder","duo"]: fittings.append("saddle")
		for n in RAIL_COUNT:
			result.append(port(entry,str(n),Vector3.RIGHT.rotated(Vector3.UP,n*TAU/RAIL_COUNT),
				radius,"mount","Rail",fittings))
			result.back().span = height*.5-.045
	if radial:
		var fitting := "rung" if id in ["ladder","crew_rail"] else "foot"
		if id in ["solar","sunbook","drogue","side_chute","lamp","leg","rcs"]: fitting = "utility"
		if id=="big_leg": fitting = "saddle"
		result.append(port(entry,"inner",Vector3.LEFT,radius,fitting,"Rail",["mount"]))
		if id=="crew_rail": result.back().slack = RAIL_SLACK
		if id in ["brace","ejector"]:
			result.append(port(entry,"outer",Vector3.RIGHT,radius,"clamp","Rail",["mount"]))
	if entry.get("flipped",false) and (thrust or id=="chute"):
		var coupling: Dictionary = result[1] if solid else result.back()
		coupling.kind = "base" if thrust else "top"
		coupling.accepts = ["top","release"] if thrust else ["base"]
	return result


func port(entry: Dictionary, key: String, axis: Vector3, distance: float, kind: String,
		size: String, accepts: Array) -> Dictionary:
	var direction := orientation(entry)*axis
	return {"key":str(entry.uid)+"/"+key,"uid":entry.uid,"name":key,"local":axis*distance,
		"dir":direction,"pos":entry.pos+direction*distance,"kind":kind,"size":size,
		"accepts":accepts,"occupied":false}


static func compatible(a: Dictionary,b: Dictionary) -> bool:
	return a["size"] == b["size"] and a.dir.dot(b.dir) < -.999 and a.kind in b.accepts and b.kind in a.accepts
