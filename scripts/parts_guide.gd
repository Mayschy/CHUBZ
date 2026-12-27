class_name PartsGuide
extends RefCounted
## What the parts counter says about the stock: shelf, one line of advice, figures.
## A part that is not listed goes to the last shelf and describes itself from its data.

const SHELVES := [
	["Command",["capsule","duo","passenger","lounge","horizon","cargo","hold","garage","fairing","dock","shield","titan_shield"]],
	["Tanks",["tank","wide","titan","taper","shoulder","adapter","collar"]],
	["Engines",["engine","heavy","quad","aurora","booster","big_booster"]],
	["Joints",["ring","wide_ring","titan_ring","brace","ejector"]],
	["Landing",["leg","big_leg","chute","side_chute","drogue","ladder","crew_rail"]],
	["Wings",["fin","wing"]],
	["Utility",["lamp","battery","solar","sunbook","rcs"]],
]
const ABOUT := {
	"capsule": "The pilot's seat and the only cockpit. Every rocket starts by hanging this one on the hook.",
	"duo": "Wide cockpit for two: pilot and friend, side by side. Lighter than a capsule and a pod.",
	"hold": "Six crates behind two large doors. For XL stacks and for people who say one more.",
	"garage": "A garage for one Puffin. The deck comes down on four cables, so please do not stand under it.",
	"big_booster": "The large solid. Hangs on the side, burns half a minute, ignores all requests.",
	"passenger": "A second seat for a friend. Goes under or over the capsule.",
	"lounge": "Large crew module with proper windows. The view is included in the mass.",
	"horizon": "The biggest crew module: room to walk around on a long flight.",
	"cargo": "Bay with doors and a loading beam. Contract crates travel in here.",
	"fairing": "Pointed cover for the top of a small stack. Less drag, more dignity.",
	"dock": "Lets the ship hold on to the space station. Goes on the very top, nothing goes on it.",
	"shield": "Burns away instead of the capsule on the way home. Small parts.",
	"titan_shield": "The same idea for an XL stack.",
	"tank": "Small fuel tank. Light, cheap, soon empty.",
	"wide": "Large fuel tank, the usual first stage.",
	"titan": "Six tonnes of propellant. It arrives slowly for a reason.",
	"taper": "Fuel tank that narrows from XL to Large.",
	"shoulder": "Fuel tank that narrows from XL to Small.",
	"adapter": "Carries a Small part on a Large one, with some fuel inside.",
	"collar": "Short, dry step from Large to Small.",
	"engine": "Small and thrifty. Good for the last stage and for landing.",
	"heavy": "The workhorse of the first stage.",
	"quad": "Four bells for an XL stack. Bring fuel.",
	"aurora": "Plasma engine: hardly drinks, needs electricity from batteries and panels.",
	"booster": "Solid fuel. Once lit it does not take questions.",
	"ring": "Splits a Small stack when its stage fires.",
	"wide_ring": "Splits a Large stack when its stage fires.",
	"titan_ring": "Splits an XL stack when its stage fires.",
	"brace": "Rail that holds a side part for the whole flight.",
	"ejector": "Rail that lets a side booster go.",
	"leg": "Folding leg for a small lander. Three or more, please.",
	"big_leg": "Tall folding leg for wide and heavy landers.",
	"chute": "Main parachute for the top of the capsule. Key P.",
	"drogue": "Small side parachute that slows the fall early.",
	"side_chute": "Main parachute that hangs on a side and leaves the nose free. One or several. Key P.",
	"ladder": "Rungs from the hatch to the ground.",
	"crew_rail": "Track for the jump seat. No charge. The chair weighs 60 kg, every further section 3.",
	"fin": "Keeps the pointed end in front.",
	"wing": "Larger fin for larger doubts.",
	"lamp": "Flat amber beacon. It blinks, so nobody can say they did not see you.",
	"battery": "Stores electricity for the plasma engine and the lamps.",
	"solar": "Folding panel, charges the batteries in sunlight.",
	"sunbook": "Large folding panel for long flights.",
	"rcs": "Small thrusters that nudge and turn the ship without the main engine.",
}


static func shelf(id: String) -> String:
	for row in SHELVES:
		if id in row[1]: return row[0]
	return SHELVES.back()[0]


## Ids of one shelf ("" is everything), shelf by shelf in the order of the shop.
static func stock(name := "") -> Array:
	var out := []
	for row in SHELVES:
		if name!="" and name!=row[0]: continue
		for id in Workshop.SHOP_ORDER:
			if shelf(id)==row[0]: out.append(id)
	return out


static func about(id: String) -> String:
	if ABOUT.has(id): return ABOUT[id]
	var part: RocketPart = Workshop.CATALOG[id]
	return "Engine." if part.thrust>0 else "Fuel tank." if part.propellant>0 else "New on the shelf. The manual is in the post."


static func fits(id: String) -> String:
	var part: RocketPart = Workshop.CATALOG[id]
	for port in part.sockets({"id":id,"pos":Vector3.ZERO,"turn":0.,"flipped":false,"uid":-1}):
		if port.name=="inner": return "Side rail"
	var low := part.diameter(false)
	var high := part.diameter(true)
	return low if low==high else "%s to %s" % [low,high]


## [caption, value] pairs for the details strip.
static func figures(id: String) -> Array:
	var part: RocketPart = Workshop.CATALOG[id]
	var out := [["MASS","%d kg" % roundi(part.dry_mass+part.propellant)],["HEIGHT","%.2f m" % part.height],["FITS",fits(id)]]
	if part.propellant>0: out.append(["FUEL","%d kg" % roundi(part.propellant)])
	if part.thrust>0:
		out.append(["THRUST","%d kN" % roundi(part.thrust/1000.)])
		out.append(["ISP","%d s" % roundi(part.specific_impulse)])
	return out
