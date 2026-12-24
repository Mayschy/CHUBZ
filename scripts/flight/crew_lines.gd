extends RefCounted
## What the crew says. `watch` notices events in the telemetry, `tell` picks a
## line that was not used lately. Every Chubz talks about the same flight, but
## each computer rolls its own lines, so a crew never speaks in chorus.
const Emote:={"LAUGH":1,"SAD":2,"JOY":3,"ANGRY":4}
## event: [priority, seconds before it may repeat, face (0 none), lines]
const BOOK:={
	"pad":[1,16,0,["Harness snug.","Is that lever important?","I packed three snacks.","I can see my house. It is the hangar.","This seat smells like victory. And glue.","Helmet on. Nose itchy. Classic.","Did anyone check the roof?","Everything is green. I like green.","Somebody left a wrench in here."]],
	"no_tank":[4,60,2,["Did we pack a tank?","The tank! We forgot the tank!"]],
	"launch":[6,20,3,["HERE WE GOOO!","Bye, ground!","Oh. It is loud.","Tell my plant I love it!","Up! Up is good!","That is a LOT of fire!","Three, two... oh, already?"]],
	"climb":[2,60,0,["The hangar is tiny!","Look, ants! No. Trees.","Going up nicely.","My ears popped. All of them.","We are officially tall."]],
	"clouds":[3,90,0,["Cloud! It tastes of nothing.","Fluffy bit coming up!","Hello, cloud."]],
	"sonic":[4,90,3,["We just outran our own noise!","Faster than sound! What? WHAT?","Boom! That was us!"]],
	"g":[3,14,0,["My cheeks are vibrating.","I weigh... three... of me.","Can not... lift... snack.","My face is in my boots.","Breathing is... optional.","Somebody is sitting on me!"]],
	"stage":[5,4,3,["Bye, big tank!","Something fell off! On purpose!","Lighter already!","Clunk! Good clunk.","Was that ours?","It waved back!"]],
	"cutoff":[3,20,0,["It got very quiet.","Engine nap time.","Shh. Listen. Nothing.","Why does my tea float?"]],
	"space":[6,120,3,["Space! Actual space!","The sky ran out!","It is so dark. And so sparkly.","We are astronauts now!","No more air. Hold it in!"]],
	"orbit":[6,120,3,["Look! A whole planet.","We are falling and missing it!","Orbit! Round and round!","We live here now.","I can see tomorrow from here."]],
	"suborbit":[2,60,0,["What goes up... oh no.","We are going to need a lower gear.","Nice view. Short view."]],
	"coast":[1,26,0,["Are we there yet?","I spy something black.","My sock is floating. Only one.","I counted the stars. Lost count at nine.","Do we have a map? Is it this way up?","If I sneeze, do we turn?","I named that star Kevin.","Somebody hum something.","This button does nothing. I checked twice.","Snack number two. Going well.","Space is mostly parking space."]],
	"cruise":[1,30,0,["Flight systems nominal. Probably.","So far so round.","I like this part.","That rattle is normal. Right?","Still flying. Good sign.","The needle is in the nice bit."]],
	"warp":[4,20,3,["Wheeee, time!","Skip the boring bit!","My tea just went cold!","Fast forward!"]],
	"unwarp":[3,20,0,["Back to normal seconds.","How old am I now?","Oof. Time stopped running."]],
	"night":[3,150,0,["Who turned off the sun?","Night side. Spooky.","Lights! Where are the lights?","I am not scared of the dark. You are."]],
	"dawn":[3,150,3,["Good morning, planet!","Sunrise! Again!","Sun is back. I missed you."]],
	"snow":[3,150,0,["Everything is white! And cold!","Snow! Can we keep some?","I should have packed the thick socks."]],
	"desert":[3,150,0,["Sand. So much sand.","Biggest beach ever. Where is the sea?","It will get everywhere. It always does."]],
	"alpine":[3,150,0,["Pointy ground! Careful!","Those are big rocks.","Mountains. Please stay down there."]],
	"sea":[3,150,0,["Lots of puddle down there.","I can swim! I think!","Is anyone else thirsty?"]],
	"volcano":[4,120,3,["That mountain is on fire!","Hot soup! Do not land in it!","Can we toast something?"]],
	"dust":[4,120,0,["I can taste the desert.","Who is throwing sand?","Brown. Everything is brown."]],
	"low_fuel":[4,60,2,["The fuel needle is lying down.","We are flying on fumes and hope.","Did we turn the tap off?"]],
	"dry":[5,40,2,["The tank is empty. I looked.","Fuel: no.","Everybody blow downwards!","Now we are a very tall glider."]],
	"battery":[5,60,2,["The lights feel sleepy.","Battery low! Pedal!","Open the solar wings, please!"]],
	"panels":[3,20,3,["Ooh, wings!","Sunbathing time.","Free electricity!"]],
	"legs":[3,12,0,["Legs out!","We have feet!","Standing gear, standing by."]],
	"chute_arm":[3,20,0,["Umbrella ready.","Big blanket armed."]],
	"drogue":[5,30,3,["Small umbrella first!","Pop! Tiny one!"]],
	"chute":[6,30,3,["Nice and slow.","Big umbrella! Yes!","I love that blanket.","Floating like a leaf. A heavy leaf."]],
	"chute_bad":[6,30,2,["The umbrella has a hole!","That is not how blankets work!"]],
	"heat":[4,40,0,["Is it warm in here?","The window is orange!","We are a shooting star!","Somebody make a wish. On us!"]],
	"hot":[6,14,0,["HOT HOT HOT!","The paint is leaving!","I am medium rare!","Too toasty! TOO TOASTY!"]],
	"spin":[4,9,0,["Which way was up?","Make it stoooop!","I see everything. Twice.","My lunch is orbiting!","Round! Too round!"]],
	"tilt":[2,20,0,["We are leaning. Is that a plan?","I am sliding!","A bit sideways, are we?"]],
	"fall":[5,12,0,["The ground is getting bigger!","Brakes! Do we have brakes?","Pull up! Pull anything up!","I would like to stop falling now."]],
	"soft":[6,20,3,["Back on solid ground.","Perfect! Not a drop spilled!","Do we get a sticker?","Kissed the ground. Politely.","Ten out of ten! From me!"]],
	"hard":[6,20,2,["That was a rough one.","My teeth! All present. Good.","We arrived. Loudly.","Is the floor supposed to be here?","Ouch. In every direction."]],
	"float":[6,40,3,["We float! Mostly.","Boat mode!","Are my socks wet? Yes."]],
	"crash":[9,8,2,["Vehicle lost.","It was like that when I got here.","I blame the wind.","We can glue that. Right?","Next time, less ground."]],
	"kryos_near":[6,200,3,["It is so foggy down there.","Kryos! It looks like a snow globe.","Who lives in all that fog?"]],
	"kryos_low":[5,90,0,["Cold. I can feel it through the hull.","I can not see the ground. Is there one?","Everything glitters."]],
	"kryos_land":[8,60,3,["We are on ANOTHER WORLD!","First footprints! Dibs!","Ice! And nobody slipped yet!"]],
	"homebound":[6,200,3,["Home is the blue one!","Next stop: hangar soup.","I brought a souvenir. It melted."]],
	"stretch":[4,25,3,["I can fly! Look! Look!","No floor needed!","I am upstairs. Or downstairs."]],
	"walkies":[4,30,0,["Do not drop them!","Hold on tight out there!","Wave at the window!","Bring back a star!"]],
	"honk":[3,12,1,["HONK!","Excuse me!","That is my favourite tool."]],
	"dance":[4,20,1,["That is my song!","Shake that suit!","Boop, boop, boop!"]],
	"joke":[3,10,1,["Hihi!","Stop, my visor is fogging!"]],
	"lights":[2,15,0,["Ooh, disco.","Better. I saw nothing. Now I see that."]],
	"fault_engine":[8,5,2,["The engine sneezed and died!","Uh oh. No more whoosh.","Engine says no. Who has the wrench?"]],
	"fault_lights":[7,5,0,["Who sat on the light switch?","It is dark! Hold my hand!","Fuse box! Where is the fuse box?"]],
	"fault_solar":[7,5,2,["A wing went to sleep!","The sun fell off our panel.","Somebody unplugged the sun."]],
	"fault_leak":[8,5,2,["We are leaking!","That was fuel. We needed that.","Somebody put a finger in the hole!"]],
	"fault_fire":[9,5,2,["FIRE! The small kind! No, the big kind!","The engine is on fire. More than usual.","Extinguisher! The red thing!"]],
	"fault_leg":[7,5,2,["The leg says no.","Something bent. It was us.","Legs jammed. Nobody move."]],
	"fault_door":[7,5,2,["The cargo door is waving at us.","Who had the key to the hold?","The cargo is looking out."]],
	"fault_valve":[8,5,2,["The tap is stuck. On.","Less throttle, please. Hello? Throttle?","It only knows one speed now."]],
	"fault_chute_jam":[8,5,2,["The parachute will not come out.","The box says pull. I pulled.","Chute jammed. We have until the ground."]],
	"fault_wiring":[9,5,2,["It smells of burnt cable.","The lights went out. The other light is fire.","Something in the wall is on fire."]],
	"repaired":[7,5,3,["Fixed! I only used two screws!","Good as new. Newer!","Repaired! There is one part left over.","We are engineers now!"]],
	"record":[5,60,3,["Higher than ever!","New high score!"]],
}
var flight
var line:=""
var left:=0.
var weight:=0
var clock:=0.
var spoken:={}             # event -> time
var bags:={}               # event -> lines not used yet
var last:={}               # event -> line said last
var was:={}                # last seen state, for edges
var idle:=6.
var next:=[]               # [event, time] waiting for the bubble
var history:PackedStringArray=[]

func tell(event:String) -> bool:
	var row:Array=BOOK[event]
	if spoken.has(event) and clock-spoken[event]<row[1]: return false
	if left>0 and (row[0]<weight or (row[0]==weight and shown<1.4)):
		if row[0]>=3 and (not next or clock-next[1]>=6. or row[0]>=BOOK[next[0]][0]): next=[event,clock]
		return false
	if not bags.get(event,[]):
		bags[event]=row[3].duplicate()
		bags[event].shuffle()
		# Never the same line twice in a row across a refill.
		if bags[event].size()>1 and bags[event].back()==last.get(event,""): bags[event].push_front(bags[event].pop_back())
	line=bags[event].pop_back()
	last[event]=line
	left=2.9+line.length()*.055
	shown=0.
	weight=row[0]
	spoken[event]=clock
	idle=randf_range(11.,19.)
	history.append(event)
	if history.size()>40: history.remove_at(0)
	if row[2]: flight.portrait.speak(row[2])
	return true
var shown:=0.

## True only on the step where `now` turns true.
func rise(key:String,now:bool) -> bool:
	var before:bool=was.get(key,false)
	was[key]=now
	return now and not before

## Same for a value: true when it differs from the last one (not at first sight).
func turned(key:String,now) -> bool:
	var fresh:bool=was.has(key) and was[key]!=now
	was[key]=now
	return fresh

func watch(t,delta:float) -> String:
	var dt:=delta/maxf(1.,Engine.time_scale)
	clock+=dt
	shown+=dt
	left-=dt
	idle-=dt
	if left<=0:
		line=""
		weight=0
		if next:
			var waiting:Array=next
			next=[]
			if clock-waiting[1]<6.: tell(waiting[0])
	if rise("broken",t.broken): tell("crash")
	if t.broken: return line
	crew_events()
	var alt:float=t.altitude_asl
	var agl:float=t.altitude_agl
	var icy:bool=flight.world.icy
	var fall:float=-t.velocity.dot(t.up)
	if not t.launched:
		if rise("no_tank",t.capacity<=0): tell("no_tank")
		if turned("lamps",Workshop.lights): tell("lights")
		if idle<0: tell("pad")
		return line
	if rise("launch",t.launched): tell("launch")
	var space:bool=alt>t.air_top
	var down:bool=t.on_ground or t.afloat
	# Touchdown, judged by the speed just before it.
	if rise("down",down):
		if t.duration>4. and was.get("up_for",0.)>2.:
			if t.afloat: tell("float")
			elif was.get("fall",0.)>6.5: tell("hard")
			else: tell("kryos_land" if icy and not spoken.has("kryos_land") else "soft")
	was["up_for"]=0. if down else was.get("up_for",0.)+dt
	was["fall"]=lerpf(was.get("fall",0.),maxf(0,fall),1.-exp(-dt*9.))
	if turned("icy",icy): tell("kryos_near" if icy else "homebound")
	if icy and rise("kryos_low",agl<2500 and not down): tell("kryos_low")
	if rise("hot",t.heat_load>.72): tell("hot")
	elif rise("heat",t.flux>38 or t.heat_load>.35): tell("heat")
	match t.chute_state if turned("chute",t.chute_state) else "":
		"Armed": tell("chute_arm")
		"Drogue": tell("drogue")
		"Deploying": tell("chute")
		"Damaged": tell("chute_bad")
	if rise("stage",flight.portrait.separation>0): tell("stage")
	if turned("legs",flight.rocket.gear_down): tell("legs" if flight.rocket.gear_down else "cruise")
	if turned("lamps",Workshop.lights): tell("lights")
	var bus=flight.rocket.bus
	if rise("panels",bus.opened and not bus.panels.is_empty()): tell("panels")
	if rise("battery",bus.capacity>0 and bus.charge<bus.capacity*.15): tell("battery")
	if rise("dry",t.capacity>0 and t.fuel<=0): tell("dry")
	elif rise("low_fuel",t.capacity>0 and t.fuel<t.capacity*.12): tell("low_fuel")
	var warp:bool=flight.warp.factor>1
	if turned("warp",warp): tell("warp" if warp else "unwarp")
	if down:
		if idle<0: tell("pad")
		return line
	if t.spin>1.5: tell("spin")
	elif t.load_g>2.6: tell("g")
	elif not space and fall>45 and agl<2500 and t.inflation<=0 and t.thrust<=0: tell("fall")
	if rise("space",space): tell("space")
	if rise("orbit",flight.portrait.stable): tell("orbit")
	if rise("cutoff",t.thrust<=0 and t.fuel>0 and alt>8000): tell("cutoff")
	var sun:float=t.up.dot(Navigation.solar_dir())
	var r:float=1.+maxf(0,alt)/flight.world.radius
	var dark:bool=sun< -sqrt(maxf(0,1.-1./(r*r)))-.03
	if turned("dark",dark): tell("night" if dark else "dawn")
	if not space and not icy: sights(t,alt,agl)
	if rise("climb",agl>900): tell("climb")
	if rise("sonic",not space and not icy and t.speed>345 and alt<30000): tell("sonic")
	if space and not flight.portrait.stable and rise("over_top",fall>20): tell("suborbit")
	if not space and t.thrust>0 and t.basis.y.dot(t.up)<.72 and agl<9000: tell("tilt")
	if idle<0: tell("coast" if space else "cruise")
	return line

## Landscape below, only where it can be made out.
func sights(t,alt:float,agl:float):
	if rise("clouds",alt>2600 and alt<5200): tell("clouds")
	if clock<was.get("look",0.) or agl>14000: return
	was["look"]=clock+1.
	var land:=Terrain.main()
	for v in land.volcanoes:
		if rise("volcano%s"%v[0],v[0].angle_to(t.up)*flight.world.radius<9000.): tell("volcano")
	for f in Navigation.sand.fronts:
		if f.w>0 and rise("dust",(t.up-Vector3(f.x,f.y,f.z)).length()*flight.world.radius<f.w*.8 and agl<5000): tell("dust")
	var place:String="sea" if alt-agl< -20 else ["","snow","desert","alpine"][land.biome_v(t.up)]
	if turned("place",place) and place: tell(place)

## Friends, gestures and walks.
func crew_events():
	if flight.cabin and rise("stretch",flight.cabin.walking()): tell("stretch")
	if flight.net and rise("walkies",flight.net.eva_crew.size()>0 and not flight.net.eva_crew.has(Session.me())): tell("walkies")
	if not flight.social: return
	if turned("honks",flight.social.honks): tell("honk")
	for peer in flight.social.moves:
		var move:Array=flight.social.moves[peer]
		if was.get("move%d"%peer)==move[1]: continue
		was["move%d"%peer]=move[1]
		match move[0]:
			1: tell("joke")
			14: tell("dance")
