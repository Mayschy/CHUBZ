class_name CareerJobs
extends RefCounted
## The work of the career, client by client (Career.CLIENTS), easiest first. Creative keeps
## the five deliveries of Contracts.LIST. Rows are completed by all(): see DEFAULTS.
##
## level: reputation with that client a job needs. once: gone after it is done. The flights of
## the office come one after another and pay a third when flown again (SHARE).
## need: what is carried (Cargo.KINDS, scripts/cargo/goods.gd), two crates because a bay holds two.
## limits: g (peak while the goods are aboard), minutes (from lift-off with them, full pay for the
## first half), soft (touchdown m/s at the destination), night (land there after dark). The goods
## bring limits of their own; those cost pay, the ones written here cost the contract.

const SHARE := 1./3.
const HOME := &"home"
const DEFAULTS := {"kind": "delivery", "station": &"", "from": &"", "need": {}, "limits": {}, "passenger": &"", "fault": "",
	"once": false, "design": "hopper_xl"}
const CRATES := {"L": 1, "S": 1}
## The Hopper XL parts: without them nobody but Crumb can be reached.
const FAR := "hopper_xl"
## Vista carriers are built like the Polar Express.
const VISTA := "polar"

const OFFICE := [
	{"id": &"office_ground", "title": "Leave the ground", "pay": 500, "rep": 10, "level": 0,
		"goal": "Reach 1 km and land alive",
		"brief": "The form asks for a flight of at least one kilometre and for a pilot who can still sign it afterwards. So far nobody has failed the first half."},
	{"id": &"office_ten", "title": "Ten kilometres", "pay": 900, "rep": 7, "level": 1,
		"goal": "Reach 10 km and land alive",
		"brief": "Ten times the last one, for less than twice the money. The office calls this a career. Open the parachute on the way down, not on the way up."},
	{"id": &"office_crew", "title": "Minor leak", "pay": 1300, "rep": 8, "level": 1, "fault": "leak",
		"goal": "Reach 10 km, repair the leak on the way and land alive",
		"brief": "Training. Somewhere above two kilometres a tank will start to leak, we have seen to that. A friend on a J-1 jump seat fixes it with a wrench in a few seconds. Alone you do it from the cabin with K, which takes longer and impresses nobody."},
	{"id": &"office_soft", "title": "Soft hands", "pay": 1200, "rep": 8, "level": 1,
		"goal": "Climb over 3 km, then touch down under 5 m/s",
		"brief": "The landing field has filed a complaint about the last few arrivals. Please put one down gently, so that we have something to enclose with the reply."},
	{"id": &"office_engine", "title": "Bring it back", "pay": 1400, "rep": 7, "level": 2,
		"goal": "Climb over 5 km and land an engine in one piece",
		"brief": "Engines are the expensive end of a rocket and, by tradition, the end that arrives first. Bring one home that can be used again."},
	{"id": &"office_stage", "title": "Two is better", "pay": 1700, "rep": 7, "level": 2,
		"goal": "Separate a stage in flight and land the capsule",
		"brief": "Leave half of the rocket behind on purpose this time. A D-1 ring does it on request. What falls off is no longer our department, as long as you are not in it."},
	{"id": &"office_space", "title": "Technically space", "pay": 2300, "rep": 8, "level": 2,
		"goal": "Reach 70 km and come back alive",
		"brief": "At seventy kilometres the sky gives up. There is nothing to sign there and nobody to meet, but the insurance changes, and the insurance would like to know."},
	{"id": &"office_wave", "title": "Wave", "pay": 2700, "rep": 12, "level": 3,
		"goal": "Leave the hatch on an EVA above 80 km and wave (B)",
		"brief": "A telescope club has paid for a wave. Open the hatch, climb out, face any direction and wave. They will not see you. They have been told that you will be there."},
	{"id": &"office_orbit", "title": "Full circle", "pay": 3000, "rep": 13, "level": 3,
		"goal": "Fly once around Chubterra above the air",
		"brief": "Go up, turn right and keep missing the ground until you are back where you started. The Orbiter in Saved Rockets was drawn for exactly this. The office will not have moved."},
]

const KETTLE := [
	{"id": &"kettle_tea", "title": "Tea and bolts", "station": &"kettle", "pay": 3000, "rep": 10, "level": 0, "design": "hopper",
		"goal": "Bring 1 L + 1 S to Kettle Flats",
		"brief": "Out of tea, out of bolts. The bolts hold the kettle together, so really it is one problem. Large crate is tea. Small crate is bolts. I will know if you mixed them."},
	{"id": &"kettle_dishes", "title": "Lost property", "kind": "return", "from": &"kettle", "station": HOME, "pay": 3500, "rep": 15, "need": {"hens": 1, "S": 1}, "level": 1, "design": "hopper",
		"goal": "Collect the hens at Kettle Flats and bring them home",
		"brief": "These hens belong to the spaceport canteen. They walked in four years ago and I did not ask questions. By day the crate walks too, so hold on to it. At night they sleep. The small crate is what they left behind."},
	{"id": &"kettle_party", "title": "Tea party", "station": &"kettle", "pay": 4000, "rep": 10, "need": {"balloon": 1, "S": 1}, "level": 2, "design": "hopper",
		"goal": "Bring the balloon and the cake to Kettle Flats",
		"brief": "The kettle is forty today. I need a cake and a balloon. The cake is in the small crate. The balloon goes where it likes, so do not let go of it outside. It is lighter than it looks. You may notice that when you jump."},
	{"id": &"kettle_soup", "title": "Soup of the day", "station": &"kettle", "pay": 4200, "rep": 8, "need": {"soup": 2}, "level": 2, "design": "hopper", "once": true, "limits": {"minutes": 18},
		"goal": "Bring the soup to Kettle Flats while it is hot",
		"brief": "The spaceport makes one good soup a year and today is the day. It stays hot for nine minutes and then it starts to lie about it. Do not let anybody tell you that it is also good cold."},
	{"id": &"kettle_eggs", "title": "Two hundred eggs", "station": &"kettle", "pay": 5400, "rep": 12, "need": {"eggs": 2}, "level": 3,
		"goal": "Bring the eggs to Kettle Flats without shaking them",
		"brief": "Two hundred eggs a crate, packed by somebody who has never met an egg. They crack above 4 g and they do not like to be thrown. Take the bigger rocket, it brakes more gently. I pay for what is still round. An omelette I can make myself."},
	{"id": &"kettle_lunch", "title": "Hot lunch", "kind": "parcel", "from": &"kettle", "station": &"dune", "pay": 6200, "rep": 15, "need": {"soup": 1, "hens": 1}, "limits": {"minutes": 30}, "level": 3,
		"goal": "Collect lunch at Kettle Flats and bring it to the Dune Sea",
		"brief": "Haggle ordered lunch for twelve. Haggle lives alone. One pot is hot and the other crate is still walking, so there will be eggs tomorrow. The hens sleep at night. By day you had better hold on to them."},
	{"id": &"kettle_holiday", "title": "Day off", "kind": "passenger", "from": &"kettle", "station": HOME, "passenger": &"kettle", "pay": 5200, "rep": 12, "level": 4, "design": VISTA,
		"goal": "Fly Crumb from Kettle Flats to the spaceport",
		"brief": "I want to eat something that somebody else cooked. One seat with a window, please. If the food at the spaceport is what I remember, I will need the flight back too."},
]

const DUNE := [
	{"id": &"dune_filters", "title": "Dry spell", "station": &"dune", "pay": 5200, "rep": 10, "need": {"ice": 1, "S": 1}, "limits": {"minutes": 30}, "level": 0,
		"goal": "Bring the ice to the Dune Sea before it is water",
		"brief": "The water machine makes sand. Very good sand, I have sold some. Bring me ice instead, it is water that stands still. Unload it quickly: here it melts while you look at it. The small crate is lemonade, for the price."},
	{"id": &"dune_antiques", "title": "Genuine antiques", "kind": "return", "from": &"dune", "station": HOME, "pay": 5600, "rep": 15, "need": {"anvil": 1, "S": 1}, "level": 1,
		"goal": "Collect the statue at the Dune Sea and bring it home",
		"brief": "A statue of a great man for a collector at the spaceport. It is an anvil. The great man was very modest. Two hundred and forty kilograms, so walk slowly and look proud. The certificate is in the small crate, with a spare."},
	{"id": &"dune_vases", "title": "Older vases", "station": &"dune", "pay": 6500, "rep": 12, "need": {"glass": 2}, "level": 2,
		"goal": "Bring the vases to the Dune Sea in one piece each",
		"brief": "Vases. Thin, old and already sold. A broken vase is worth half. Two halves are worth nothing, I have checked. Under 4.5 g, a soft landing, and please put them down like something that belongs to you."},
	{"id": &"dune_visit", "title": "Business lunch", "kind": "passenger", "from": &"dune", "station": &"kettle", "passenger": &"dune", "pay": 7000, "rep": 10, "level": 2, "design": VISTA,
		"goal": "Fly Haggle from the Dune Sea to Kettle Flats",
		"brief": "Crumb wants to discuss a bill. I want to discuss the soup that came with it. I will take the window seat and I will not pay extra for the window."},
	{"id": &"dune_trade", "title": "Ice to the ice", "kind": "parcel", "from": &"dune", "station": &"polar", "pay": 7200, "rep": 15, "need": {"ice": 2}, "limits": {"minutes": 34}, "level": 3,
		"goal": "Collect the ice at the Dune Sea and bring it to the Polar Cap",
		"brief": "I am selling ice to the Polar Cap. Everybody laughs, and then I show them the order. The customer says that nobody lives there. Nobody paid in advance, so this is the best customer I have ever had."},
	{"id": &"dune_night", "title": "After dark", "station": &"dune", "pay": 8600, "rep": 14, "need": {"dynamite": 2}, "level": 4, "limits": {"night": true},
		"goal": "Land the fireworks in the Dune Sea at night",
		"brief": "Fireworks, for a birthday. Yes, they look like dynamite. Everything looks like dynamite if you are nervous, and so does the dynamite. Do not shake it, do not drop it, and come at night: the customs officer goes to bed at sunset."},
]

const RIDGE := [
	{"id": &"ridge_mast", "title": "Radio silence", "station": &"ridge", "pay": 5000, "rep": 10, "need": {"anvil": 1, "balloon": 1}, "level": 0,
		"goal": "Bring the mast foot and the balloon to Ash Ridge",
		"brief": "The antenna fell down in a storm. I need a foot for the new one, which is heavy, and a balloon to pull the wire up, which is not. Please do not tie them together to save a walk. Somebody has tried."},
	{"id": &"ridge_plates", "title": "Glass plates", "kind": "return", "from": &"ridge", "station": HOME, "pay": 6000, "rep": 15, "need": {"glass": 1, "film": 1}, "level": 1,
		"goal": "Bring the glass plates and the film home from Ash Ridge",
		"brief": "Eleven winters of sky: the old ones on glass, the new ones on film. Glass does not like to be shaken. Film does not like the sun, not even for a minute, so carry it from the bay to the shade. There is no shade."},
	{"id": &"ridge_mirror", "title": "The mirror", "station": &"ridge", "pay": 7400, "rep": 14, "need": {"glass": 1, "anvil": 1}, "level": 2, "limits": {"g": 4.5, "soft": 4.0},
		"goal": "Bring the mirror to Ash Ridge and put it down softly",
		"brief": "A mirror, flat to the width of an atom, and the mount that holds it, flat to the width of a hammer. They travel in the same bay. The mirror does not know about rockets. Set both down softly and nobody will have to tell it."},
	{"id": &"ridge_dark", "title": "Lights off", "station": &"ridge", "pay": 6800, "rep": 11, "need": {"film": 2}, "level": 2,
		"goal": "Bring the film to Ash Ridge, best at night",
		"brief": "Unused film. In daylight it lasts forty seconds outside the bay, and I would like to take the pictures myself. Come at night. If you must come by day, run."},
	{"id": &"ridge_trip", "title": "A darker place", "kind": "passenger", "from": &"ridge", "station": &"polar", "passenger": &"ridge", "pay": 7600, "rep": 20, "level": 3, "design": VISTA,
		"goal": "Fly Lens from Ash Ridge to the Polar Cap",
		"brief": "The night at the pole lasts for weeks. Here it stops every morning, always at the best moment. I need a seat by the window, and I would be grateful if you did not talk."},
	{"id": &"ridge_kryos", "title": "Ice breaker", "station": &"kryos", "pay": 15000, "rep": 20, "need": {"hens": 1, "L": 1}, "level": 4, "design": "kryos_express",
		"goal": "Bring the hens to the flag on Kryos",
		"brief": "I found a flag on Kryos. Nobody will say who planted it. If there is to be a camp, somebody has to live there first, and the hens did not object. They will jump higher than they are used to. Please do not laugh at them."},
]

const POLAR := [
	{"id": &"polar_boots", "title": "Many happy returns", "station": &"polar", "pay": 5900, "rep": 10, "need": {"L": 1, "balloon": 1}, "level": 0,
		"goal": "Bring the boots and the balloon to the Polar Cap",
		"brief": "There is no staff at this station. The staff needs boots, size 46. It is also nobody's birthday, so bring a balloon. Hold on to it. If anybody asks who it was for, it was the wind, and the wind has it now."},
	{"id": &"polar_unmarked", "title": "Unmarked crates", "kind": "return", "from": &"polar", "station": HOME, "pay": 6300, "rep": 15, "need": {"hens": 1, "S": 1}, "level": 1,
		"goal": "Collect 1 L + 1 S at the Polar Cap and bring them home",
		"brief": "Two crates that were never here are going to a spaceport that did not order them. One of them clucks. If it walks away by itself, that only proves that nobody sent it."},
	{"id": &"polar_quiet", "title": "No lights", "station": &"polar", "pay": 8300, "rep": 12, "need": {"film": 1, "dynamite": 1}, "level": 2,
		"goal": "Bring the film and the other crate to the Polar Cap",
		"brief": "Arrive after dark. The film prefers it. The other crate prefers not to be shaken, and I prefer not to say why. There is nothing here to blow up. That is exactly what the paper will say."},
	{"id": &"polar_batteries", "title": "Hot and cold", "kind": "parcel", "from": &"polar", "station": &"volcano", "pay": 7000, "rep": 10, "need": {"soup": 1, "ice": 1}, "level": 2, "limits": {"minutes": 28},
		"goal": "Bring the hot pot and the cold crate from the Polar Cap to the Caldera",
		"brief": "One crate must stay hot. The other one must stay cold. They are going to a volcano. I did not write this order, nobody did. The pot goes cold on the way and the ice melts when you get there. Good luck."},
	{"id": &"polar_nobody", "title": "Nobody travels", "kind": "passenger", "from": &"polar", "station": &"dune", "passenger": &"polar", "pay": 7900, "rep": 23, "level": 3, "design": VISTA,
		"goal": "Fly Nobody from the Polar Cap to the Dune Sea",
		"brief": "One seat for nobody. The seat should have a belt and a window with a blind. On arrival please say, clearly, that the seat was empty."},
	{"id": &"polar_cores", "title": "Old ice", "kind": "return", "from": &"polar", "station": HOME, "pay": 9000, "rep": 15, "need": {"ice": 2}, "level": 4, "limits": {"minutes": 32},
		"goal": "Bring the old ice home while it is still ice",
		"brief": "Ice from forty thousand years ago. There is something in it, and it looks surprised. It has waited very patiently and it will now start to melt. It contains the only weather report I trust."},
]

const VOLCANO := [
	{"id": &"volcano_gaskets", "title": "A small vice", "station": &"volcano", "pay": 5600, "rep": 10, "need": {"anvil": 1, "S": 1}, "level": 0,
		"goal": "Bring the anvil and the gaskets to the Caldera",
		"brief": "The volcano is fine, the gaskets are not. Bring new ones, and an anvil to hit them on. It weighs 240 kilograms, so mind your feet, and mind the pad: it is short on three sides and warm on the fourth."},
	{"id": &"volcano_scrap", "title": "Souvenir", "kind": "return", "from": &"volcano", "station": HOME, "pay": 6000, "rep": 15, "need": {"lava": 1, "L": 1}, "level": 1,
		"goal": "Bring a pot of lava and used parts home from the Caldera",
		"brief": "The spaceport asked for something from here, for the entrance hall. This is what there is. You can hold the pot for seven seconds. Then you put it down, or you find a friend and explain it to them later."},
	{"id": &"volcano_drill", "title": "The cork", "station": &"volcano", "pay": 7900, "rep": 12, "need": {"dynamite": 1, "anvil": 1}, "level": 2, "limits": {"soft": 3.5},
		"goal": "Bring dynamite and a drill head to the Caldera, softly",
		"brief": "There is a cork in my volcano. The drill head goes in first, the dynamite goes in second, and I go home. Under you is my roof: touch down under 3.5 m/s. The dynamite has a wish of its own, it is printed on the box."},
	{"id": &"volcano_spare", "title": "Next door", "kind": "parcel", "from": &"volcano", "station": &"ridge", "pay": 6700, "rep": 10, "need": {"dynamite": 1, "S": 1}, "level": 2,
		"goal": "Collect dynamite at the Caldera and bring it to Ash Ridge",
		"brief": "Lens lives forty kilometres away and has a loose bolt. I can hear it from here. One crate is a wrench. The other one is for when the wrench does not help. It is a short hop, so do not enjoy it, and do not shake it."},
	{"id": &"volcano_leave", "title": "Safety training", "kind": "passenger", "from": &"volcano", "station": HOME, "passenger": &"volcano", "pay": 7200, "rep": 23, "level": 3, "design": VISTA,
		"goal": "Fly Rivet from the Caldera to the spaceport",
		"brief": "I have to attend a course about working near hot surfaces. It is indoors. I checked your rocket through the telescope and I have a list. We can go through it on the way."},
	{"id": &"volcano_sample", "title": "Fresh sample", "kind": "return", "from": &"volcano", "station": HOME, "pay": 9000, "rep": 15, "need": {"lava": 2}, "level": 4, "limits": {"g": 4.5, "soft": 5.0},
		"goal": "Bring the fresh lava home without spilling or dropping it",
		"brief": "Two pots, straight from the source. Under 4.5 g, or it leaves the pot. Under 5 m/s at the pad, for the same reason. Seven seconds in the hands. If you travel alone, bring thick gloves and no plans for the evening."},
]

const BOOK := {&"office": OFFICE, &"kettle": KETTLE, &"dune": DUNE, &"ridge": RIDGE, &"polar": POLAR, &"volcano": VOLCANO}

static var _all := {}           # client -> [complete rows]
static var _ids := {}           # id -> row


static func _fill() -> void:
	for client in BOOK:
		var rows := []
		for source in BOOK[client]:
			var row: Dictionary = DEFAULTS.duplicate()
			row.merge(source,true)
			row.client_id = client
			row.client = "%s, %s" % [Career.CLIENTS[client].name,Career.CLIENTS[client].place]
			if client==&"office":
				row.kind = "flight"
				row.design = ""
			elif row.kind!="passenger" and row.need.is_empty(): row.need = CRATES
			# strict: broken once, the contract has failed. Everything else only hurts the goods.
			row.strict = row.limits
			row.limits = Goods.limits(row.need).merged(row.limits,true)
			if row.kind=="delivery": row.from = HOME
			_ids[row.id] = row
			rows.append(row)
		_all[client] = rows


static func of(client: StringName) -> Array:
	if _all.is_empty(): _fill()
	return _all.get(client,[])


static func find(id: StringName) -> Dictionary:
	if _all.is_empty(): _fill()
	return _ids.get(id,{})


## The row as it is worth now: an office flight pays a third the second time.
static func today(row: Dictionary) -> Dictionary:
	if row.is_empty() or row.client_id!=&"office" or Contracts.times_done(row.id)==0: return row
	var again := row.duplicate()
	again.pay = int(round(row.pay*SHARE/10.))*10
	again.rep = maxi(1,int(row.rep*SHARE))
	return again


static func place(station: StringName) -> String:
	if station==HOME: return "the spaceport"
	if station==&"kryos": return "the flag on Kryos"
	var s := Stations.by_id(station)
	return String(s.title).trim_suffix(" Station") if not s.is_empty() else ""


## Limits as short tags for the terminal and the talk window.
static func tags(contract: Dictionary) -> Array:
	var out := []
	var limits: Dictionary = contract.get("limits",{})
	for kind in contract.get("need",{}):
		if Goods.TABLE.has(kind): out.append(Goods.TABLE[kind].tag)
	if contract.get("strict",{}).has("g"): out.append("MAX %.1f g" % limits.g)
	if limits.has("minutes"): out.append("FRESH for %d min" % (limits.minutes/2))
	if contract.get("strict",{}).has("soft"): out.append("SOFT  under %.1f m/s" % limits.soft)
	if limits.has("night"): out.append("NIGHT landing")
	if contract.get("kind","")=="passenger": out.append("NEEDS a C-04 Vista")
	return out


static var _designs := {}

## Part ids of a built-in design.
static func parts_of(design: String) -> Array:
	if design=="": return []
	if not _designs.has(design):
		var ids := []
		for row in JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % design)).parts:
			if not row[0] in ids: ids.append(row[0])
		_designs[design] = ids
	return _designs[design]


static func shut(design: String) -> Array:
	return parts_of(design).filter(func(id): return not Career.is_open(id))
