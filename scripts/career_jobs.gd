class_name CareerJobs
extends RefCounted
## The work of the career, client by client (Career.CLIENTS), easiest first. Creative keeps
## the five deliveries of Contracts.LIST. Rows are completed by all(): see DEFAULTS.
##
## level: reputation with that client a job needs. once: gone after it is done. The flights of
## the office come one after another and pay a third when flown again (SHARE).
## need: what is carried (Cargo.KINDS, scripts/cargo/goods.gd): two crates for a G-01, up to six for a G-06.
## crew: Chubz it takes. Those above 1 are only open with friends in the session.
## parts: what has to be open in the shop besides the parts of `design`.
## Places without a station: crater, beacon (Stations.place).
## limits: g (peak while the goods are aboard), minutes (from lift-off with them, full pay for the
## first half), soft (touchdown m/s at the destination), night (land there after dark). The goods
## bring limits of their own; those cost pay, the ones written here cost the contract.

const SHARE := 1./3.
const HOME := &"home"
const HALFWAY_ID := &"halfway"   # in orbit, not one of Stations: scripts/flight/orbital.gd
const DEFAULTS := {"kind": "delivery", "station": &"", "from": &"", "need": {}, "limits": {}, "passenger": &"", "fault": "",
	"once": false, "design": "hopper_xl", "crew": 1, "parts": []}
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
	{"id": &"office_dock", "title": "Knock first", "pay": 4800, "rep": 14, "level": 3,
		"goal": "Dock at Halfway Station and land alive",
		"brief": "There is a station up there at 160 km. It has a door, and the door has an officer. Bring something with an N-3 port on its nose: the Courier in Saved Rockets was drawn for it. Get within 150 metres and they will do the rest. Somebody has to say hello before we can send them bills."},
]

## Halfway Station. Deliveries go through the port, the crew unloads: nobody carries a crate.
const HALFWAY := [
	{"id": &"halfway_first", "title": "First handshake", "station": &"halfway", "pay": 5600, "rep": 12, "level": 0, "design": "courier",
		"goal": "Dock at Halfway with 1 L + 1 S",
		"brief": "One large, one small. Approach from below, nose first, slower than you would like. I have been looking at this port for two years and would prefer it to stay round."},
	{"id": &"halfway_laundry", "title": "Down with the laundry", "kind": "return", "from": &"halfway", "station": HOME, "pay": 6100, "rep": 12, "need": {"L": 1, "S": 1}, "level": 1, "design": "courier",
		"goal": "Collect the laundry at Halfway and bring it to the spaceport",
		"brief": "Everything that comes up has to go down again, some of it washed. Large crate is laundry. Small crate is a list of complaints. Dock with an empty bay, we load."},
	{"id": &"halfway_soup", "title": "Something warm", "station": &"halfway", "pay": 6900, "rep": 12, "need": {"soup": 1, "S": 1}, "limits": {"minutes": 26}, "level": 1, "design": "courier",
		"goal": "Bring the soup to Halfway while it is warm",
		"brief": "All food here comes out of a tube and tastes of the tube. I would like soup. It has twenty-six minutes, and for the second half of those it is only technically soup."},
	{"id": &"halfway_line", "title": "Take a line across", "kind": "flight", "once": true, "pay": 5200, "rep": 14, "level": 1,
		"goal": "Dock with a line of the crew and land alive",
		"brief": "The winch of the station is older than I am. If one of you floats over with a line and hooks it to an orange ring, we both get to lunch four times sooner. Regulations want to see it done once before they allow it."},
	{"id": &"halfway_photo", "title": "Group photo", "kind": "flight", "pay": 6400, "rep": 14, "level": 2, "crew": 2,
		"goal": "Two of you outside above 80 km, waving (B) at the same time",
		"brief": "For the wall in the lock. All pictures there show one Chubz, because the other one held the camera. This time I hold the camera. Both of you outside, both waving. Whoever flies the ship meanwhile is not my department."},
	{"id": &"halfway_film", "title": "Holiday pictures", "kind": "return", "from": &"halfway", "station": HOME, "pay": 7900, "rep": 14, "need": {"film": 1, "glass": 1}, "level": 2, "design": "courier",
		"goal": "Collect film and a lens at Halfway and bring them home",
		"brief": "Lens from Ash Ridge asked for pictures of the sky without the air in front of it. I took forty. In thirty-one of them there is a glove. Do not mention the glove. Leave them at the spaceport and keep them out of the sun, the film is still open."},
	{"id": &"halfway_eyes", "title": "Eyes on Kryos", "kind": "flight", "from": HOME, "station": &"kryos", "map": true, "once": true, "pay": 14000, "rep": 18, "need": {"probes": 1}, "level": 2, "design": "kryos_express",
		"goal": "Map Kryos with probes from orbit",
		"brief": "I can see all of Chubterra from here and nothing of Kryos worth writing down. One rack, six probes. Wait in orbit of Kryos, go outside, open the bay, take one and push it where you want to see something. It flies there by itself. Then push the next one another way. Four fifths will do, the computer is good at guessing the rest. Whoever wants to live there one day should start with a map."},
	{"id": &"halfway_ice", "title": "Something to drink", "kind": "flight", "from": HOME, "station": &"kryos", "base": true, "once": true, "pay": 21000, "rep": 22, "need": {"scanner": 1, "drill": 3}, "level": 3, "design": "colossus",
		"goal": "Find ice on Kryos, drill and load 3 blocks",
		"brief": "Pick one of the six places, that is where the base will stand. Walk about until the scanner cannot stop beeping, put a drill there, run a cable from the rocket. The drills are older than me and stop when they feel like it. A kick is in the manual, page one. Three blocks of ice and I believe that somebody can live there."},
	{"id": &"halfway_storm", "title": "After the storm", "kind": "flight", "from": HOME, "station": &"kryos", "base": true, "storm": true, "after": &"halfway_ice", "once": true, "pay": 24000, "rep": 24, "need": {}, "level": 3, "design": "colossus",
		"goal": "Get the drills running and keep them",
		"brief": "The drills stand where you left them, only the cables went home with the rocket. Run them again. I also see something white on the horizon, moving, and I would like you to be behind a rock when it gets there. Whatever is missing afterwards has gone the way the wind went. There is a Puffin in the vehicle bay. It is mine, I counted it."},
	{"id": &"halfway_home", "title": "Home, cold home", "kind": "flight", "from": HOME, "station": &"kryos", "base": true, "home": true, "after": &"halfway_storm", "once": true, "pay": 27000, "rep": 26, "need": {}, "level": 3, "design": "colossus",
		"goal": "Build the mast and the dome, then go inside",
		"brief": "You have drills, a storm every ten minutes and nowhere to sit down. I have sent two boxes: a mast that makes power and a house that makes itself. Put each on its place, pull the lever and do not stand there admiring it. The Puffin is mine again."},
	{"id": &"halfway_town", "title": "All the comforts", "kind": "flight", "from": HOME, "station": &"kryos", "base": true, "town": true, "after": &"halfway_home", "once": true, "pay": 30000, "rep": 28, "need": {}, "level": 3, "design": "colossus",
		"goal": "Build the lights, the melter and the shed, then fill the rocket",
		"brief": "Three more boxes. Lights, so that you stop landing by feel. A shed, so that my Puffin stops sleeping outside. And a machine that eats ice and gives fuel. It eats nothing else and it is not polite about it. Fill your rocket once from the hose and I will believe that somebody lives there."},
	{"id": &"halfway_glass", "title": "A clear view", "station": &"halfway", "pay": 7600, "rep": 12, "need": {"glass": 1, "L": 1}, "level": 3, "design": "courier",
		"goal": "Bring a new window to Halfway in one piece",
		"brief": "The window I sit behind has a scratch. It moves when I move, so by now I salute it. New glass in one crate, new air for the time in between in the other. Fly as if you had to look through it afterwards."},
	{"id": &"halfway_debris", "title": "Traffic control", "station": &"halfway", "pay": 9000, "rep": 16, "need": {"dynamite": 1, "anvil": 1}, "level": 4, "design": "courier",
		"goal": "Bring dynamite and an anvil to Halfway",
		"brief": "A dead satellite passes the port every four days, closer each time. The anvil is to hold it still. The dynamite is the actual plan. I would take it kindly if the plan arrived calm."},
]

const FREIGHTER := "freighter"
## For two. Kept apart: the office lists them beside its exams (Contracts.offers).
const OFFICE_DUO := [
	{"id": &"duo_wave", "title": "Fresh air", "pay": 1500, "rep": 8, "level": 1, "crew": 2,
		"goal": "Wave (B) from the jump seat above 5 km, land together",
		"brief": "The J-1 jump seat has a certificate for five kilometres and nobody who has read it. One of you flies. The other one sits outside and waves, to show that the seat was occupied and that the occupant agreed."},
	{"id": &"duo_fire", "title": "Fire drill", "pay": 2200, "rep": 9, "level": 2, "crew": 2, "fault": "fire",
		"goal": "Put out the engine fire on the way to 10 km, land together",
		"brief": "Training again. This time it is the engine, and it will burn, we have seen to that. The extinguisher travels with the jump seat. The pilot keeps the rocket straight, the friend keeps it a rocket. Please do not swap halfway."},
	{"id": &"duo_sign", "title": "Two signatures", "pay": 3000, "rep": 9, "level": 2, "crew": 2, "parts": ["duo"],
		"goal": "Reach 70 km side by side in a P-02 Duo and land alive",
		"brief": "The P-02 has two seats because the form has two lines. Go up to where the sky ends and come back down, both of you, in the same capsule. The second seat has no controls. Experience shows that it has opinions."},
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
	{"id": &"kettle_outside", "title": "Open-top", "kind": "flight", "station": &"kettle", "pay": 5600, "rep": 12, "level": 2, "crew": 2, "design": "hopper",
		"goal": "Bring a friend to Kettle Flats on the jump seat, outside all the way",
		"brief": "A visitor is coming who wants to see something on the way. I told them that windows cost extra. So one of you sits outside, from the pad to my doorstep. No going in when it gets warm. There will be soup for the one with the eyebrows."},
	{"id": &"kettle_eggs", "title": "Two hundred eggs", "station": &"kettle", "pay": 5400, "rep": 12, "need": {"eggs": 2}, "level": 3,
		"goal": "Bring the eggs to Kettle Flats without shaking them",
		"brief": "Two hundred eggs a crate, packed by somebody who has never met an egg. They crack above 4 g and they do not like to be thrown. Take the bigger rocket, it brakes more gently. I pay for what is still round. An omelette I can make myself."},
	{"id": &"kettle_lunch", "title": "Hot lunch", "kind": "parcel", "from": &"kettle", "station": &"dune", "pay": 6200, "rep": 15, "need": {"soup": 1, "hens": 1}, "limits": {"minutes": 30}, "level": 3,
		"goal": "Collect lunch at Kettle Flats and bring it to the Dune Sea",
		"brief": "Haggle ordered lunch for twelve. Haggle lives alone. One pot is hot and the other crate is still walking, so there will be eggs tomorrow. The hens sleep at night. By day you had better hold on to them."},
	{"id": &"kettle_canteen", "title": "Full board", "station": &"kettle", "pay": 9800, "rep": 14, "need": {"L": 3, "eggs": 1, "hens": 1, "S": 1}, "level": 4, "design": FREIGHTER, "parts": ["hold"],
		"goal": "Bring six crates to Kettle Flats in one flight",
		"brief": "Winter supplies, all of them, once. Three crates of flour, eggs, hens for when the eggs are gone, and a small crate of forks. Your little bay takes two, so bring the big one. If something moves back there, count the hens."},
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
	{"id": &"dune_core", "title": "Finders keepers", "kind": "parcel", "from": &"crater", "station": &"dune", "pay": 7800, "rep": 14, "need": {"W": 1}, "level": 2,
		"goal": "Bring the core of the wreck to the Dune Sea",
		"brief": "Fifty kilometres from here a rocket made a hole. In the hole there is a core, and it still glows. The owner has not complained, so it is mine. Land beside the rim, walk down, and carry it out before somebody honest finds it."},
	{"id": &"dune_visit", "title": "Business lunch", "kind": "passenger", "from": &"dune", "station": &"kettle", "passenger": &"dune", "pay": 7000, "rep": 10, "level": 2, "design": VISTA,
		"goal": "Fly Haggle from the Dune Sea to Kettle Flats",
		"brief": "Crumb wants to discuss a bill. I want to discuss the soup that came with it. I will take the window seat and I will not pay extra for the window."},
	{"id": &"dune_trade", "title": "Ice to the ice", "kind": "parcel", "from": &"dune", "station": &"polar", "pay": 7200, "rep": 15, "need": {"ice": 2}, "limits": {"minutes": 34}, "level": 3,
		"goal": "Collect the ice at the Dune Sea and bring it to the Polar Cap",
		"brief": "I am selling ice to the Polar Cap. Everybody laughs, and then I show them the order. The customer says that nobody lives there. Nobody paid in advance, so this is the best customer I have ever had."},
	{"id": &"dune_bulk", "title": "Wholesale", "station": &"dune", "pay": 11500, "rep": 15, "need": {"L": 4, "S": 2}, "level": 3, "design": FREIGHTER, "parts": ["hold"],
		"goal": "Bring six crates to the Dune Sea in one flight",
		"brief": "Six crates at once is wholesale. Two crates, three times, is a hobby. You have my G-06, so use it. Do not ask what is in them. I ordered by weight, it was cheaper, and I am looking forward to finding out."},
	{"id": &"dune_night", "title": "After dark", "station": &"dune", "pay": 8600, "rep": 14, "need": {"dynamite": 2}, "level": 4, "limits": {"night": true},
		"goal": "Land the fireworks in the Dune Sea at night",
		"brief": "Fireworks, for a birthday. Yes, they look like dynamite. Everything looks like dynamite if you are nervous, and so does the dynamite. Do not shake it, do not drop it, and come at night: the customs officer goes to bed at sunset."},
]

const RIDGE := [
	{"id": &"ridge_mast", "title": "Radio silence", "station": &"ridge", "pay": 5000, "rep": 10, "need": {"anvil": 1, "balloon": 1}, "level": 0,
		"goal": "Bring the mast foot and the balloon to Ash Ridge",
		"brief": "The antenna fell down in a storm. I need a foot for the new one, which is heavy, and a balloon to pull the wire up, which is not. Please do not tie them together to save a walk. Somebody has tried."},
	{"id": &"ridge_beacon", "title": "Every 3.8 seconds", "kind": "flight", "station": &"beacon", "pay": 6200, "rep": 12, "level": 1, "design": "hopper_xl",
		"goal": "Find the distress beacon near Ash Ridge and walk up to it",
		"brief": "Something on the ridge blinks. Three flashes, a pause, three flashes. It is in all my pictures. Whoever switched it on is no longer there, I have looked. Go to it on foot and turn it off. It will be somewhere else next time. I do not know why either."},
	{"id": &"ridge_plates", "title": "Glass plates", "kind": "return", "from": &"ridge", "station": HOME, "pay": 6000, "rep": 15, "need": {"glass": 1, "film": 1}, "level": 1,
		"goal": "Bring the glass plates and the film home from Ash Ridge",
		"brief": "Eleven winters of sky: the old ones on glass, the new ones on film. Glass does not like to be shaken. Film does not like the sun, not even for a minute, so carry it from the bay to the shade. There is no shade."},
	{"id": &"ridge_mirror", "title": "The mirror", "station": &"ridge", "pay": 7400, "rep": 14, "need": {"glass": 1, "anvil": 1}, "level": 2, "limits": {"g": 4.5, "soft": 4.0},
		"goal": "Bring the mirror to Ash Ridge and put it down softly",
		"brief": "A mirror, flat to the width of an atom, and the mount that holds it, flat to the width of a hammer. They travel in the same bay. The mirror does not know about rockets. Set both down softly and nobody will have to tell it."},
	{"id": &"ridge_dark", "title": "Lights off", "station": &"ridge", "pay": 6800, "rep": 11, "need": {"film": 2}, "level": 2,
		"goal": "Bring the film to Ash Ridge, best at night",
		"brief": "Unused film. In daylight it lasts forty seconds outside the bay, and I would like to take the pictures myself. Come at night. If you must come by day, run."},
	{"id": &"ridge_camp", "title": "In case of somebody", "station": &"beacon", "pay": 7600, "rep": 13, "need": {"soup": 1, "L": 1}, "level": 3, "limits": {"minutes": 28},
		"goal": "Leave hot soup and blankets at the distress beacon",
		"brief": "It is blinking again. I counted the footprints there and arrived at one and a half people. Please leave them something warm. If nobody comes to fetch it, at least the soup was seen by somebody."},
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
	{"id": &"polar_round", "title": "The long way round", "kind": "flight", "from": &"polar", "station": &"polar", "pay": 6600, "rep": 12, "level": 1,
		"goal": "Drive the Puffin through all gates in 3:40",
		"brief": "Somebody has put eleven gates into the snow. Nobody knows who. The Puffin beside the pad is for rent and the rent is that you do not ask. Under four minutes, please. It has no brakes, so that should not be difficult."},
	{"id": &"polar_drops", "title": "Air mail", "kind": "flight", "from": &"polar", "station": &"polar", "pay": 7800, "rep": 13, "need": {"S": 1, "L": 1, "hens": 1}, "level": 1, "zone": 90.,
		"goal": "Collect three crates that fell short and bring them to the station",
		"brief": "Three crates were dropped for the station from a great height by a pilot in a great hurry. They missed. The snow is soft and the hens are only offended. The Puffin carries one crate at a time, and it is happier when it is late."},
	{"id": &"polar_quiet", "title": "No lights", "station": &"polar", "pay": 8300, "rep": 12, "need": {"film": 1, "dynamite": 1}, "level": 2,
		"goal": "Bring the film and the other crate to the Polar Cap",
		"brief": "Arrive after dark. The film prefers it. The other crate prefers not to be shaken, and I prefer not to say why. There is nothing here to blow up. That is exactly what the paper will say."},
	{"id": &"polar_batteries", "title": "Hot and cold", "kind": "parcel", "from": &"polar", "station": &"volcano", "pay": 7000, "rep": 10, "need": {"soup": 1, "ice": 1}, "level": 2, "limits": {"minutes": 28},
		"goal": "Bring the hot pot and the cold crate from the Polar Cap to the Caldera",
		"brief": "One crate must stay hot. The other one must stay cold. They are going to a volcano. I did not write this order, nobody did. The pot goes cold on the way and the ice melts when you get there. Good luck."},
	{"id": &"polar_breakfast", "title": "Breakfast, not scrambled", "kind": "flight", "from": &"polar", "station": &"camp", "pay": 8600, "rep": 14, "need": {"eggs": 1}, "level": 2, "zone": 40.,
		"goal": "Drive the eggs from the Polar Cap to the camp",
		"brief": "There are people in a tent two and a half kilometres from here, and there are not. They would like eggs. Every jump on the way is an omelette, so I will count the jumps by looking at the eggs."},
	{"id": &"polar_air", "title": "Hang time", "kind": "flight", "from": &"polar", "station": &"polar", "pay": 7400, "rep": 14, "level": 2, "crew": 2,
		"goal": "Stay in the air for a second and a half with two aboard the Puffin",
		"brief": "The heaps of snow around the station are for shelter from the wind. That is the official use. I would like to know how long two of you can stay above the ground. Slide first, it fills the boosters. Then point it at the biggest heap and stop thinking."},
	{"id": &"polar_nobody", "title": "Nobody travels", "kind": "passenger", "from": &"polar", "station": &"dune", "passenger": &"polar", "pay": 7900, "rep": 23, "level": 3, "design": VISTA,
		"goal": "Fly Nobody from the Polar Cap to the Dune Sea",
		"brief": "One seat for nobody. The seat should have a belt and a window with a blind. On arrival please say, clearly, that the seat was empty."},
	{"id": &"polar_camp", "title": "Nothing in bulk", "station": &"polar", "pay": 13000, "rep": 15, "need": {"L": 3, "S": 2, "balloon": 1}, "level": 4, "design": FREIGHTER, "parts": ["hold"],
		"goal": "Bring six crates to the Polar Cap in one flight",
		"brief": "The camp that does not exist is getting bigger. Six crates of nothing, in one flight, so that nobody has to not see you twice. The balloon is for morale. Morale is not here either."},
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
	{"id": &"volcano_core", "title": "What went wrong", "kind": "return", "from": &"crater", "station": HOME, "pay": 8200, "rep": 14, "need": {"W": 1}, "level": 2,
		"goal": "Bring the core of the wreck to the spaceport",
		"brief": "That crater in the dunes was a rocket, and I tightened some of its bolts. I need to know which ones. The core remembers. Bring it to the workshop at the spaceport before Haggle sells it to you."},
	{"id": &"volcano_drill", "title": "The cork", "station": &"volcano", "pay": 7900, "rep": 12, "need": {"dynamite": 1, "anvil": 1}, "level": 2, "limits": {"soft": 3.5},
		"goal": "Bring dynamite and a drill head to the Caldera, softly",
		"brief": "There is a cork in my volcano. The drill head goes in first, the dynamite goes in second, and I go home. Under you is my roof: touch down under 3.5 m/s. The dynamite has a wish of its own, it is printed on the box."},
	{"id": &"volcano_spare", "title": "Next door", "kind": "parcel", "from": &"volcano", "station": &"ridge", "pay": 6700, "rep": 10, "need": {"dynamite": 1, "S": 1}, "level": 2,
		"goal": "Collect dynamite at the Caldera and bring it to Ash Ridge",
		"brief": "Lens lives forty kilometres away and has a loose bolt. I can hear it from here. One crate is a wrench. The other one is for when the wrench does not help. It is a short hop, so do not enjoy it, and do not shake it."},
	{"id": &"volcano_hot", "title": "Hot potato", "kind": "parcel", "from": &"volcano", "station": &"ridge", "pay": 9400, "rep": 15, "need": {"lava": 2}, "level": 3, "crew": 2, "limits": {"minutes": 20},
		"goal": "Carry two pots of lava to Ash Ridge, hand to hand",
		"brief": "Lens wants to heat a telescope. Two pots, seven seconds each in the hands, and the walk is longer than that. One Chubz cannot do this. Two can, if they talk to each other. Pass it on before it hurts, that is the whole training."},
	{"id": &"volcano_leave", "title": "Safety training", "kind": "passenger", "from": &"volcano", "station": HOME, "passenger": &"volcano", "pay": 7200, "rep": 23, "level": 3, "design": VISTA,
		"goal": "Fly Rivet from the Caldera to the spaceport",
		"brief": "I have to attend a course about working near hot surfaces. It is indoors. I checked your rocket through the telescope and I have a list. We can go through it on the way."},
	{"id": &"volcano_sample", "title": "Fresh sample", "kind": "return", "from": &"volcano", "station": HOME, "pay": 9000, "rep": 15, "need": {"lava": 2}, "level": 4, "limits": {"g": 4.5, "soft": 5.0},
		"goal": "Bring the fresh lava home without spilling or dropping it",
		"brief": "Two pots, straight from the source. Under 4.5 g, or it leaves the pot. Under 5 m/s at the pad, for the same reason. Seven seconds in the hands. If you travel alone, bring thick gloves and no plans for the evening."},
]

const BOOK := {&"office": OFFICE+OFFICE_DUO, &"kettle": KETTLE, &"dune": DUNE, &"ridge": RIDGE, &"polar": POLAR, &"volcano": VOLCANO, &"halfway": HALFWAY}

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
			if client==&"office" or row.kind=="flight":
				row.kind = "flight"
				if row.station==&"": row.design = ""
				elif row.from==&"": row.from = HOME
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
	if station==HALFWAY_ID: return "Halfway"
	if station==&"kryos": return "the flag on Kryos"
	if station==&"crater": return "the wreck crater"
	if station==&"beacon": return "the beacon"
	if station==&"camp": return "the camp"
	var s := Stations.by_id(station)
	return String(s.title).trim_suffix(" Station") if not s.is_empty() else ""


static func crates(contract: Dictionary) -> int:
	return contract.get("need",{}).values().reduce(func(a,b): return a+b,0)


## Limits as short tags for the terminal and the talk window.
static func tags(contract: Dictionary) -> Array:
	var out := []
	var limits: Dictionary = contract.get("limits",{})
	if contract.get("crew",1)>1: out.append("FOR TWO")
	if String(contract.get("id","")) in ["polar_round","polar_drops","polar_breakfast","polar_air"]: out.append("PUFFIN on site")
	elif crates(contract)>2: out.append("%d CRATES  G-06 Freight Hold" % crates(contract))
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
