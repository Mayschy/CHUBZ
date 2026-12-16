class_name RocketPart
extends Resource

@export var id: StringName
@export var title: String
@export var model: PackedScene
@export var height: float
@export var radius: float
@export var dry_mass: float
@export var propellant: float
@export var thrust: float
@export var specific_impulse: float


func attachment_y(top: bool) -> float:
	return height * (0.5 if top else -0.5)


func action() -> String:
	if thrust > 0:
		return "Start"
	if id in ["ring","wide_ring","ejector"]:
		return "Split"
	return "Arm" if id == "chute" else ""


func diameter(top: bool) -> String:
	if id in ["wide","heavy","wide_ring"] or (id == "adapter" and not top):
		return "Large"
	return "Small"


func sockets(entry: Dictionary) -> Array:
	var result := []
	var radial := id in ["lamp","fin","wing","brace","ejector"]
	if not radial:
		var bottom := "bell" if thrust else "base"
		result.append(port(entry,"bottom",Vector3.DOWN,height/2,bottom,diameter(false),
			["release"] if thrust else ["top","release"]))
		if id != "chute":
			var kind := "release" if id in ["ring","wide_ring"] else "top"
			result.append(port(entry,"top",Vector3.UP,height/2,kind,diameter(true),
				["base","bell"] if kind == "release" else ["base"]))
	if id in ["wide","tank"]:
		for n in 12:
			result.append(port(entry,str(n),Vector3.RIGHT.rotated(Vector3.UP,n*PI/6),
				radius,"mount","Rail",["foot","clamp"]))
	if radial:
		result.append(port(entry,"inner",Vector3.LEFT,radius,"foot","Rail",["mount"]))
		if id in ["brace","ejector"]:
			result.append(port(entry,"outer",Vector3.RIGHT,radius,"clamp","Rail",["mount"]))
	return result


func port(entry: Dictionary, key: String, axis: Vector3, distance: float, kind: String,
		size: String, accepts: Array) -> Dictionary:
	var direction := axis.rotated(Vector3.UP,entry.turn*PI/2)
	return {"key":str(entry.uid)+"/"+key,"uid":entry.uid,"name":key,"local":axis*distance,
		"dir":direction,"pos":entry.pos+direction*distance,"kind":kind,"size":size,
		"accepts":accepts,"occupied":false}


static func compatible(a: Dictionary,b: Dictionary) -> bool:
	return a["size"] == b["size"] and a.dir.dot(b.dir) < -.999 and a.kind in b.accepts and b.kind in a.accepts
