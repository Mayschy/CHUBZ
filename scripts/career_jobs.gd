class_name CareerJobs
extends RefCounted
## The work of the career, client by client (Career.CLIENTS), easiest first. Creative keeps
## the five deliveries of Contracts.LIST. Rows are completed by all(): see DEFAULTS.
##
## level: reputation with that client a job needs. once: gone after it is done. The flights of
## the office come one after another and pay a third when flown again (SHARE).
## limits: g (peak while the goods are aboard), minutes (from lift-off with them), soft
## (touchdown m/s at the destination), night (land there after dark).

const SHARE := 1./3.
const HOME := &"home"
const DEFAULTS := {"kind": "delivery", "station": &"", "from": &"", "need": {}, "limits": {}, "passenger": &"",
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
		"brief": "A telescope club has paid for a wave. Climb out of a crew pod, face any direction and wave. They will not see you. They have been told that you will be there."},
	{"id": &"office_orbit", "title": "Full circle", "pay": 3000, "rep": 13, "level": 3,
		"goal": "Fly once around Chubterra above the air",
		"brief": "Go up, turn right and keep missing the ground until you are back where you started. The Orbiter in Saved Rockets was drawn for exactly this. The office will not have moved."},
]

const KETTLE := [
	{"id": &"kettle_tea", "title": "Tea and bolts", "station": &"kettle", "pay": 3000, "rep": 10, "level": 0, "design": "hopper",
		"goal": "Bring 1 L + 1 S to Kettle Flats",
		"brief": "Out of tea, out of bolts. The bolts hold the kettle together, so really it is one problem. Large crate is tea. Small crate is bolts. I will know if you mixed them."},
	{"id": &"kettle_dishes", "title": "The good plates", "kind": "return", "from": &"kettle", "station": HOME, "pay": 3500, "rep": 15, "level": 1, "design": "hopper",
		"goal": "Collect 1 L + 1 S at Kettle Flats and bring them home",
		"brief": "These plates belong to the spaceport canteen. I borrowed them for one evening, four years ago. Take them back and say they were always there."},
	{"id": &"kettle_eggs", "title": "Two hundred eggs", "station": &"kettle", "pay": 4300, "rep": 12, "level": 2, "design": "hopper", "limits": {"g": 4.0},
		"goal": "Bring the eggs to Kettle Flats without shaking them",
		"brief": "Two hundred eggs, packed by somebody who has never met an egg. Go easy on the throttle, and remember that a parachute opens with a jerk. An omelette I can make here, but I would like to be the one who decides."},
	{"id": &"kettle_soup", "title": "Soup of the day", "station": &"kettle", "pay": 4200, "rep": 8, "level": 2, "design": "hopper", "once": true, "limits": {"minutes": 14},
		"goal": "Bring the soup to Kettle Flats while it is hot",
		"brief": "The spaceport makes one good soup a year and today is the day. The label says the soup of the day, so tomorrow it is just evidence."},
	{"id": &"kettle_lunch", "title": "Hot lunch", "kind": "parcel", "from": &"kettle", "station": &"dune", "pay": 6200, "rep": 15, "level": 3,
		"goal": "Collect 1 L + 1 S at Kettle Flats and bring them to the Dune Sea",
		"brief": "Haggle ordered lunch for twelve. Haggle lives alone. I do not ask, I cook. Refuel here before you go, it is a long way to carry a stew."},
	{"id": &"kettle_holiday", "title": "Day off", "kind": "passenger", "from": &"kettle", "station": HOME, "passenger": &"kettle", "pay": 5200, "rep": 12, "level": 4, "design": VISTA,
		"goal": "Fly Crumb from Kettle Flats to the spaceport",
		"brief": "I want to eat something that somebody else cooked. One seat with a window, please. If the food at the spaceport is what I remember, I will need the flight back too."},
]

const DUNE := [
	{"id": &"dune_filters", "title": "Dry spell", "station": &"dune", "pay": 5200, "rep": 10, "level": 0,
		"goal": "Bring 1 L + 1 S to the Dune Sea",
		"brief": "The water machine makes sand. Very good sand, I have sold some. Bring filters and a crate of lemonade, and we will say the lemonade was my idea."},
	{"id": &"dune_antiques", "title": "Genuine antiques", "kind": "return", "from": &"dune", "station": HOME, "pay": 5600, "rep": 15, "level": 1,
		"goal": "Collect 1 L + 1 S at the Dune Sea and bring them home",
		"brief": "Two crates of antiques for a collector at the spaceport. Do not touch the paint, it is still an antique in progress. Each piece comes with a certificate and a spare certificate."},
	{"id": &"dune_vases", "title": "Older vases", "station": &"dune", "pay": 6500, "rep": 12, "level": 2, "limits": {"g": 5.0},
		"goal": "Bring the vases to the Dune Sea in one piece each",
		"brief": "Vases. Thin, old and already sold. A broken vase is worth half. Two halves are worth nothing, I have checked. So fly as if the crate belonged to you, then remember that it does not."},
	{"id": &"dune_visit", "title": "Business lunch", "kind": "passenger", "from": &"dune", "station": &"kettle", "passenger": &"dune", "pay": 7000, "rep": 10, "level": 2, "design": VISTA,
		"goal": "Fly Haggle from the Dune Sea to Kettle Flats",
		"brief": "Crumb wants to discuss a bill. I want to discuss the soup that came with it. I will take the window seat and I will not pay extra for the window."},
	{"id": &"dune_trade", "title": "Ice to the ice", "kind": "parcel", "from": &"dune", "station": &"polar", "pay": 7200, "rep": 15, "level": 3,
		"goal": "Collect 1 L + 1 S at the Dune Sea and bring them to the Polar Cap",
		"brief": "I am selling a refrigerator to the Polar Cap. The customer says that nobody lives there. Nobody paid in advance, so this is the best customer I have ever had."},
	{"id": &"dune_night", "title": "After dark", "station": &"dune", "pay": 7600, "rep": 14, "level": 4, "limits": {"night": true},
		"goal": "Land 1 L + 1 S in the Dune Sea at night",
		"brief": "Same crates as always, but come at night. It is cooler, it is quieter, and the customs officer goes to bed at sunset. That last part is only an observation."},
]

const RIDGE := [
	{"id": &"ridge_mast", "title": "Radio silence", "station": &"ridge", "pay": 5000, "rep": 10, "level": 0,
		"goal": "Bring 1 L + 1 S to Ash Ridge",
		"brief": "The antenna fell down in a storm. I have been answering messages with a lamp since spring. Most of them were not for me. A new mast would help everybody."},
	{"id": &"ridge_plates", "title": "Glass plates", "kind": "return", "from": &"ridge", "station": HOME, "pay": 6000, "rep": 15, "level": 1, "limits": {"g": 5.0},
		"goal": "Bring the glass plates from Ash Ridge to the spaceport",
		"brief": "Two crates of photographs on glass. Eleven winters of sky. Nine of them were cloudy, but those are mine too. Please do not brake suddenly."},
	{"id": &"ridge_mirror", "title": "The mirror", "station": &"ridge", "pay": 7400, "rep": 14, "level": 2, "limits": {"g": 4.5, "soft": 4.0},
		"goal": "Bring the mirror to Ash Ridge and put it down softly",
		"brief": "It took two years to polish and it is flat to the width of an atom. It does not know about rockets. I have not told it. Set it down softly and nobody will have to."},
	{"id": &"ridge_dark", "title": "Lights off", "station": &"ridge", "pay": 6800, "rep": 11, "level": 2, "limits": {"night": true},
		"goal": "Land 1 L + 1 S at Ash Ridge at night",
		"brief": "Film. It must not see daylight, and it is delivered in a box with a window. I have written to the box people. Until they answer, come at night."},
	{"id": &"ridge_trip", "title": "A darker place", "kind": "passenger", "from": &"ridge", "station": &"polar", "passenger": &"ridge", "pay": 7600, "rep": 20, "level": 3, "design": VISTA,
		"goal": "Fly Lens from Ash Ridge to the Polar Cap",
		"brief": "The night at the pole lasts for weeks. Here it stops every morning, always at the best moment. I need a seat by the window, and I would be grateful if you did not talk."},
	{"id": &"ridge_kryos", "title": "Ice breaker", "station": &"kryos", "pay": 15000, "rep": 20, "level": 4, "design": "kryos_express",
		"goal": "Bring 1 L + 1 S to the flag on Kryos",
		"brief": "I found a flag on Kryos. It has been in my telescope for six years and nobody will say who planted it. Take two crates there, so that the next person finds a camp and not a question."},
]

const POLAR := [
	{"id": &"polar_boots", "title": "Cold feet", "station": &"polar", "pay": 5900, "rep": 10, "level": 0,
		"goal": "Bring 1 L + 1 S to the Polar Cap",
		"brief": "There is no staff at this station. The staff needs boots, size 46, and batteries. If anybody asks who signed for them, it was the wind."},
	{"id": &"polar_unmarked", "title": "Unmarked crates", "kind": "return", "from": &"polar", "station": HOME, "pay": 6300, "rep": 15, "level": 1,
		"goal": "Collect 1 L + 1 S at the Polar Cap and bring them home",
		"brief": "Two crates that were never here are going to a spaceport that did not order them. Put them on the ground near the pad and walk away in a normal manner."},
	{"id": &"polar_quiet", "title": "No lights", "station": &"polar", "pay": 7700, "rep": 12, "level": 2, "limits": {"night": true},
		"goal": "Land 1 L + 1 S at the Polar Cap at night",
		"brief": "Arrive after dark. Not because it is a secret. There is nothing here to keep secret, and it is easier to see that at night."},
	{"id": &"polar_batteries", "title": "Warm batteries", "kind": "parcel", "from": &"polar", "station": &"volcano", "pay": 7000, "rep": 10, "level": 2, "limits": {"minutes": 16},
		"goal": "Bring the batteries from the Polar Cap to the Caldera before they freeze",
		"brief": "Batteries for an engineer. They leave this building warm. After a while they are only heavy. Nobody will be watching the clock. I mean me."},
	{"id": &"polar_nobody", "title": "Nobody travels", "kind": "passenger", "from": &"polar", "station": &"dune", "passenger": &"polar", "pay": 7900, "rep": 23, "level": 3, "design": VISTA,
		"goal": "Fly Nobody from the Polar Cap to the Dune Sea",
		"brief": "One seat for nobody. The seat should have a belt and a window with a blind. On arrival please say, clearly, that the seat was empty."},
	{"id": &"polar_cores", "title": "Old ice", "kind": "return", "from": &"polar", "station": HOME, "pay": 9000, "rep": 15, "level": 4, "limits": {"g": 5.0, "minutes": 22},
		"goal": "Bring the ice cores home, quickly and gently",
		"brief": "Ice from forty thousand years ago. It has waited very patiently and it will now start to melt. Do not shake it. It contains the only weather report I trust."},
]

const VOLCANO := [
	{"id": &"volcano_gaskets", "title": "Gaskets", "station": &"volcano", "pay": 5600, "rep": 10, "level": 0,
		"goal": "Bring 1 L + 1 S to the Caldera",
		"brief": "The station stands on a volcano. The volcano is fine, the gaskets are not. Mind the pad: it is short on three sides and warm on the fourth."},
	{"id": &"volcano_scrap", "title": "Used parts", "kind": "return", "from": &"volcano", "station": HOME, "pay": 6000, "rep": 15, "level": 1,
		"goal": "Collect 1 L + 1 S at the Caldera and bring them home",
		"brief": "Two crates of parts I took out of a machine that still works. The spaceport can have them. If the machine stops, I will want them back."},
	{"id": &"volcano_drill", "title": "The big drill", "station": &"volcano", "pay": 7000, "rep": 12, "level": 2, "limits": {"soft": 3.5},
		"goal": "Bring the drill head to the Caldera and put it down softly",
		"brief": "A drill head for basalt. It goes through anything it is dropped on, and it does not know when to stop. Under you is my roof. Softly, please."},
	{"id": &"volcano_spare", "title": "Next door", "kind": "parcel", "from": &"volcano", "station": &"ridge", "pay": 5900, "rep": 10, "level": 2,
		"goal": "Collect 1 L + 1 S at the Caldera and bring them to Ash Ridge",
		"brief": "Lens lives forty kilometres away and has a loose bolt. I can hear it from here. Take a wrench and a bigger wrench. It is a short hop, so do not enjoy it."},
	{"id": &"volcano_leave", "title": "Safety training", "kind": "passenger", "from": &"volcano", "station": HOME, "passenger": &"volcano", "pay": 7200, "rep": 23, "level": 3, "design": VISTA,
		"goal": "Fly Rivet from the Caldera to the spaceport",
		"brief": "I have to attend a course about working near hot surfaces. It is indoors. I checked your rocket through the telescope and I have a list. We can go through it on the way."},
	{"id": &"volcano_sample", "title": "Fresh sample", "kind": "return", "from": &"volcano", "station": HOME, "pay": 9000, "rep": 15, "level": 4, "limits": {"g": 4.5, "soft": 5.0},
		"goal": "Bring the sample home without shaking or dropping it",
		"brief": "One crate of lava, one crate of paperwork about the lava. The first is stable until it is not. The second explains what I mean by that. Fly gently and read it later."},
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
			elif row.kind!="passenger": row.need = CRATES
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
	if limits.has("g"): out.append("FRAGILE  max %.1f g" % limits.g)
	if limits.has("minutes"): out.append("%d MIN from lift-off" % limits.minutes)
	if limits.has("soft"): out.append("SOFT  under %.1f m/s" % limits.soft)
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
