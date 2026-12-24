extends RefCounted
## What the station people say. Short and dry; the names in brackets below are the moments.
##   first       never met           low, mid, high   greeting by reputation level 0-1, 2-3, 4-5
##   dawn night storm                greetings that go before the level ones when they fit
##   waiting     our contract runs   done, opened     it is finished, and what that opened
##   accept      a contract taken    nothing          no work on offer
##   landed crash snow               spoken without a window, as a caption
##   chat        Creative and small talk
## Only Latch (latch.gd): pull, line, hard, leave as captions, idle while the crew sits there.

const SAY := {
	&"kettle": {
		"first": ["You are new. Sit anywhere. The chairs left on the last supply run."],
		"low": ["Tea? There is water. There was tea on Tuesday.","Kitchen is open. The pantry is a different question.","You look hungry. So does the pantry."],
		"mid": ["Good, you. The shelf looked at me funny this morning.","I kept you a cup. Just the cup.","You land softer than the last one. The plates noticed."],
		"high": ["Your cup is on its own hook now. Do not make it strange.","I told the kettle you were coming. It boiled.","Family eats first. Family also brings the food."],
		"dawn": ["Breakfast is at six. It is a concept, mostly."],
		"night": ["Kitchen closes at ten. It is after ten. Come in.","Night shift gets soup. Today it gets the smell of soup."],
		"storm": ["Good weather for soup. Bad weather for ingredients."],
		"waiting": ["Any sign of my crates? I am stirring water here.","No rush. I have told the guests it is a fasting day.","The pot is on. The pot is empty. You see the problem."],
		"done": ["That is everything on the list. I will need a longer list.","Look at that. Actual food. I will write it down.","You are hired. You were already hired. Still."],
		"opened": ["I had a word with the depot. They owe me for lunch."],
		"accept": ["Good. I will put the water on. Again.","Bring it the right way up. It is soup."],
		"nothing": ["Shelves are full. I do not trust it. Come back later.","Nothing today. Enjoy it. I will not."],
		"landed": ["Mind the washing up.","Down in one piece. I will set a place."],
		"crash": ["That was my good saucepan. Somewhere under there.","I will put the kettle on. You sit down."],
		"snow": ["Not near the soup.","Cold starter. Unusual."],
		"chat": ["The building is a kettle. I did not choose it. I would have chosen it.","People ask what is in the stew. People stop asking.","We ran out of forks in March. Chopsticks in April. It is a learning place.","Fuel and tea use the same pipe gauge. Different pipes. I check twice."]},
	&"dune": {
		"first": ["You are late. We had no appointment. You are still late."],
		"low": ["Talk fast. The sand charges by the hour.","I have a price. You have a face that pays it.","Buying, selling or blocking the breeze?"],
		"mid": ["You again. Good. You count properly.","For you, the honest scales.","I was about to say your name at a profit."],
		"high": ["My friend. I say that to nine people. To you I say it free.","Best pilot on this route. Also the only one. Still.","I would lend you money. Let us both forget I said that."],
		"dawn": ["Early. Early costs less. Do not tell anyone."],
		"night": ["Night prices. Same as day prices, but whispered.","The sand is cold now. Only the deals are warm."],
		"storm": ["Storm coming. Everything outdoors is now half off. Literally."],
		"waiting": ["My goods are not here. I have checked everywhere they are not.","Each minute has a price. I am writing them down.","I sold them already. So do bring them."],
		"done": ["Weighed. Counted. Annoyingly, all there.","Paid in full. I feel ill.","Fast. I will pretend it was slow and pay the same."],
		"opened": ["I know somebody at the depot. Now you do too."],
		"accept": ["Done. No receipts. Fine, one receipt.","Agreed. The clock started before you nodded."],
		"nothing": ["Nothing to move. It hurts me more than you.","The market sleeps. Come back when it panics."],
		"landed": ["Parking is free for the first glance.","You are standing on merchandise. All of this is merchandise."],
		"crash": ["I buy scrap. I will be fair. I will not be fair.","Did it have insurance? It does not have a shape."],
		"snow": ["Snow. In a desert. How much for the rest?","I am keeping that. It is evidence."],
		"chat": ["The well gives sand. I bottle it. People like local products.","These scales are exact. It is the weights that have opinions.","Waiting is the only thing I never sold. Nobody returns it.","A rug is a floor with ambition."]},
	&"ridge": {
		"first": ["Do not stand there. There is where Kryos rises. Hello."],
		"low": ["Have you looked up today? You should have.","I have eleven charts of Kryos. All of them are too small.","One moment. It is doing something. No. It is not."],
		"mid": ["You have been closer to it than most of my lenses.","Ah, you. Tell me again about the fog. Slowly.","I named a crater after your landing. It was a similar shape."],
		"high": ["You I would lend the long lens. For a minute. Supervised.","When you look at Kryos, does it look back? Asking for a chart.","The only pilot who comes back with observations."],
		"dawn": ["Morning. The worst part of the night."],
		"night": ["Dark enough. Please turn your landing lights off next time.","There. Two fingers above the ridge. Do not point, it is shy."],
		"storm": ["Cloud. I have been staring at cloud since noon. Good cloud, at least."],
		"waiting": ["Is it done? I ask between exposures.","Take your time. Kryos takes twenty hours. You may take less.","I keep a page free for your results. It is a white page."],
		"done": ["Good data. You can hardly see the screaming.","It fits the curve. I may need to sit down.","Excellent. This changes one decimal."],
		"opened": ["The depot had this in a drawer. A drawer. Take it up."],
		"accept": ["Good. Bring back numbers. A feeling is not a number.","Fly steady. Think of the exposure time."],
		"nothing": ["Nothing to measure until it rises again.","The book is full tonight. Ask me about the book."],
		"landed": ["You shook the pier. That was a four hour exposure.","Dust on the mirror. I saw it leave your engines."],
		"crash": ["Impact noted. Shallow. Good rays.","I have seen craters with a better approach."],
		"snow": ["Low density. Poor cohesion. Rude.","A direct hit on the front element."],
		"chat": ["People say it is just a ball of ice. It is never just.","Somebody put a flag on it. It is in none of my plates. That bothers me.","It has a dark side. So does the ridge. We get on.","The cable car goes to the summit. The summit is under review."]},
	&"polar": {
		"first": ["There is nobody here. You can read. It is on the sign."],
		"low": ["This is a recording. Please leave a message, or crates.","The station is empty. I just checked, on nobody's behalf.","You are talking to the wind. The wind is busy."],
		"mid": ["Nobody expected you. Nobody was pleased.","Still not here. Close the door you did not see.","The absent staff says hello."],
		"high": ["If I were here, I would be glad it is you.","I left you the warm chair. By which I mean it was always warm.","Between us, staff might be one. Do not write it down."],
		"dawn": ["Sun is up. It will not help."],
		"night": ["Lights on in an empty station. Draughts do that.","It is dark until spring. The sign says spring. Nobody wrote it."],
		"storm": ["That is not a storm. That is outside.","You flew through that. On purpose."],
		"waiting": ["Nobody is waiting for that delivery. Rather eagerly.","The order form is signed. I cannot say by whom.","It is cold. I have heard."],
		"done": ["Received with thanks. Signed, nobody.","Perfect. The station remains empty and is now warm.","Leave it there. It will be gone when you look back."],
		"opened": ["A form was sent to the depot. Unsigned. They know the handwriting."],
		"accept": ["Then it is agreed, between you and no one.","Good. This conversation did not happen on a Thursday."],
		"nothing": ["The station needs nothing. It has nobody.","No requests. Try the wind again tomorrow."],
		"landed": ["Unscheduled arrival. Logged by no one.","Nice landing. I did not see it."],
		"crash": ["The report will say nobody was hurt. I am fine, thank you.","Leave it. The snow does the tidying."],
		"snow": ["Snow. At the pole. How original.","You threw the pole at me."],
		"chat": ["The other crew went home. I must have been somewhere else.","I water the plant. It is plastic. We have an understanding.","Four hundred kilometres to the nearest question. You brought it with you.","The radio asks who is there. I turn it down."]},
	&"volcano": {
		"first": ["Is that the biggest one you have? No matter. We will fix that."],
		"low": ["Small rocket. Good start.","That engine is a hair dryer. A brave one.","Mind the ground. Parts of it are not finished."],
		"mid": ["Now that is getting wide. I approve.","I heard you from two ridges away. Lovely.","I measured your landing. It was off the gauge. It is a small gauge."],
		"high": ["There is the big one. The rocket is fine too.","I would trust you with the large wrench. There is a larger one.","They told me it was too heavy to fly. They told me that about lunch."],
		"dawn": ["Morning. The floor is already up."],
		"night": ["You see the glow? Free lighting. Free everything.","Best hours. The metal talks when it cools."],
		"storm": ["Ash again. It is only the mountain exhaling."],
		"waiting": ["Is it here? Is it big?","I cleared a space for it. I cleared a wall for it.","Take your time. Things that size deserve it."],
		"done": ["Look at the size of that. Look at it.","Solid work. Heavy work. The good kind.","I felt it land through the floor. Ten out of ten."],
		"opened": ["I called the depot. They asked how big. I said yes."],
		"accept": ["Good. Bring more engines than you think.","Right. If it bends, it was too small."],
		"nothing": ["All bolted down. Unnatural. Come back later.","No work. I am tightening things that are tight."],
		"landed": ["Pad held. Next time bring something heavier.","Hear that? The pad liked it."],
		"crash": ["Not big enough. That was the problem.","Good parts in there. Under the other parts."],
		"snow": ["It was gone before it hit me. Try a bigger one.","Hah. Coolant."],
		"chat": ["Everything bends. I just ask first.","They built the lab on stilts. I said thicker stilts. They are thicker now.","I named the wrench. It is not a cute name. It is a part number.","The mountain is a pressure vessel with poor paperwork."]},
	&"halfway": {
		"first": ["Latch. I do doors. You are the first one to use this one the right way round."],
		"low": ["Seal is good. You may stop holding your breath.","State your business. There is a box for it. It is a small box.","Welcome to Halfway. Halfway to what was never settled."],
		"mid": ["You again. I left the light on. It does not switch off.","Nose first, no paint lost. I made a note. A kind one.","The port asked about you. I ask on its behalf."],
		"high": ["I would know that approach anywhere. Mostly by the restraint.","I told the relief crew about you. There is no relief crew.","Yours is the only docking I watch without my hand on the alarm."],
		"dawn": ["Sunrise. The next one is in an hour and a half. Do not get attached."],
		"night": ["Night side. Good for reading. There is one book. It is the manual."],
		"storm": ["Weather below. I wave at it."],
		"waiting": ["Your paperwork is open. I put a cup on it so it stays open.","No hurry. I will be right here. That is the job.","I have a space cleared for it. In space that is easy."],
		"done": ["Received, checked, signed twice. Once for you.","That is in order. I had a remark prepared. I will keep it.","Good. I can close a file. It has been a while."],
		"opened": ["The depot owes me a form. I took it in parts."],
		"accept": ["Noted. I have stamped it. The stamp says noted.","Good. Same door on the way back. There is one door."],
		"nothing": ["Nothing on the clipboard. I have turned it over as well.","No traffic planned. You are the traffic."],
		"landed": ["Contact. Latches closed. That is where the name comes from.","Hard seal. Soft arrival. Thank you.","Docked. Wipe your feet, if you can find a direction."],
		"crash": ["That is not one of the approved approaches.","I am filing that under debris. Sorry."],
		"snow": ["Something hit the glass. I am glad about the glass."],
		"pull": ["Halfway has you. Hands in your lap, please.","I see you. Engines off, I will do the last bit.","Caught. Nobody touch anything shiny."],
		"line": ["Line is on. That is four times quicker and ten times more regular.","Good knot. Mind your fingers, the winch does not."],
		"hard": ["You came in fast. The port and I have both aged.","The limit is on the clipboard. You were too quick to read it."],
		"leave": ["Latches open. Pushing you off. It is nothing personal.","Go gently. The door stays where it is."],
		"idle": ["Take your time. The tanks fill by themselves.","If you hear knocking, that is the hull. If it is rhythmic, tell me."],
		"chat": ["Two years at this window. Eleven thousand sunrises. I liked the fourth.","People ask if it is lonely. I say there is a queue. There is no queue.","The coffee floats. You have to approach it like a ship. Slowly, nose first.","Somebody has to be exactly here. I checked. It is me."]},
}
## Which face goes with a moment.
const MOOD := {"first":"EXCITED","done":"JOY","opened":"JOY","crash":"SCARED","snow":"ANGRY","high":"JOY","accept":"EXCITED","storm":"NERVOUS","hard":"NERVOUS","line":"JOY"}

static var _last := {}


## One line for the moment, never the same twice in a row.
static func pick(client: StringName, moment: String) -> String:
	var list: Array = SAY[client].get(moment,[])
	if list.is_empty(): return ""
	var key := "%s/%s" % [client,moment]
	var n := randi()%list.size()
	if n==_last.get(key,-1): n = (n+1)%list.size()
	_last[key] = n
	return list[n]


## The next line in order: a talk that does not repeat until it has said everything.
static func next(client: StringName, moment: String) -> String:
	var key := "%s/%s>" % [client,moment]
	_last[key] = (int(_last.get(key,-1))+1)%SAY[client][moment].size()
	return SAY[client][moment][_last[key]]


static func by_level(level: int) -> String:
	return "low" if level<2 else "mid" if level<4 else "high"


static func mood(moment: String, client := &"") -> String:
	var face: String = MOOD.get(moment,"IDLE")
	return "IDLE" if client==&"halfway" and face=="EXCITED" else face      # nothing excites Latch


## Seconds a line needs to be said.
static func length(text: String) -> float:
	return clampf(.6+text.length()*.045,1.2,4.5)
