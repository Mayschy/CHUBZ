class_name Career
extends RefCounted
## Career mode: money, prices, reputation and what it opens. Reputation opens parts for good,
## money pays for each rocket sent to the pad. All of it lives in the career book of
## contracts.gd (Contracts._own(), user://career.json); guests read the host's mirror.
## Creative never asks this class anything: every call answers "open" and "free".

const PAD := "res://scenes/launch.tscn"
const HALL := "res://scenes/hall.tscn"
const MENU := "res://scenes/menu.tscn"
const START := 3000
const BASIC := 1500           # capsule, tank, engine, parachute: the office always pays up to this
const KEPT := .9              # refund for a part that came back whole
const INSURED := .5           # and for one that did not
const FRIEND_PAY := .10
const FRIEND_REP := .25
const LEVELS := [0, 10, 25, 45, 70, 100]      # reputation points of level 0..5

const PRICES := {"capsule":600,"duo":1200,"hold":1600,"garage":2200,"big_booster":1300,"passenger":500,"lounge":1400,"horizon":3500,"cargo":400,"fairing":80,"shield":200,
	"titan_shield":900,"tank":250,"wide":600,"titan":1500,"taper":900,"shoulder":1100,"adapter":450,"collar":150,
	"engine":500,"heavy":1200,"quad":3600,"aurora":6000,"booster":450,"ring":100,"wide_ring":160,"titan_ring":300,
	"brace":40,"ejector":90,"leg":90,"big_leg":350,"chute":150,"drogue":100,"side_chute":220,"dock":700,"ladder":10,"crew_rail":0,"fin":30,"wing":70,"lamp":20,
	"battery":500,"solar":300,"sunbook":900,"rcs":200}

## Who gives work. `opens`: parts by reputation level. Station ids match Stations.LIST.
const CLIENTS := {
	&"office": {"name":"Dispatch","role":"flight office","place":"Spaceport",
		"opens":[["capsule","engine","tank","chute","shield","leg","ladder","crew_rail","ring","fin"],["fairing","passenger","lamp","brace"],
			["heavy","wide","adapter","duo"],["cargo","wide_ring","booster","ejector","dock","side_chute"],["collar"],[]]},
	&"kettle": {"name":"Crumb","role":"cook","place":"Kettle Flats",
		"opens":[[],["taper"],["titan"],["quad"],[],[]]},
	&"dune": {"name":"Haggle","role":"trader","place":"Dune Sea",
		"opens":[[],["lounge"],["drogue","hold"],["wing"],[],[]]},
	&"ridge": {"name":"Lens","role":"astronomer","place":"Ash Ridge",
		"opens":[[],["rcs"],["horizon"],["aurora"],[],[]]},
	&"polar": {"name":"Nobody","role":"officially not here","place":"Polar Cap",
		"opens":[[],["battery","garage"],["solar"],["sunbook"],[],[]]},
	&"volcano": {"name":"Rivet","role":"engineer","place":"Caldera",
		"opens":[[],["big_leg","big_booster"],["titan_ring"],["shoulder"],["titan_shield"],[]]},
	# Parts of its own come later.
	&"halfway": {"name":"Latch","role":"docking officer","place":"Halfway Station",
		"opens":[[],[],[],[],[],[]]},
}


static var note := ""         # for the hangar: why the rocket did not go to the pad


static func on() -> bool:
	var session := Contracts._session()
	return session != null and session.career


## The autoload, looked up: tests load this class before autoloads have names.
static func shop() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Workshop")


# ---------------------------------------------------------------- reputation


static func rep(client: StringName) -> int:
	return int(Contracts.state().get("rep",{}).get(String(client),0))


static func level(client: StringName) -> int:
	var points := rep(client)
	var n := 0
	while n+1<LEVELS.size() and points>=LEVELS[n+1]: n += 1
	return n


## [points into this level, points this level needs]; [0, 0] at the top.
static func progress(client: StringName) -> Array:
	var n := level(client)
	return [0,0] if n+1>=LEVELS.size() else [rep(client)-LEVELS[n],LEVELS[n+1]-LEVELS[n]]


## {client, level} that opens a part.
static func opener(id: String) -> Dictionary:
	for client in CLIENTS:
		for n in CLIENTS[client].opens.size():
			if id in CLIENTS[client].opens[n]: return {"client":client,"level":n}
	return {"client":&"office","level":0}


static func is_open(id: String) -> bool:
	if not on(): return true
	var o := opener(id)
	return level(o.client)>=o.level


## "Crumb, Kettle Flats  ·  level 2", "" for an open part.
static func lock_text(id: String) -> String:
	if is_open(id): return ""
	var o := opener(id)
	return "%s, %s  ·  level %d" % [CLIENTS[o.client].name,CLIENTS[o.client].place,o.level]


static func locked_in(layout: Array) -> Array:
	var out := []
	for row in layout:
		var id := String(row.id if row is Dictionary else row[0])
		if not id in out and not is_open(id): out.append(id)
	return out


# ---------------------------------------------------------------- the Puffin


const PUFFIN := 2500          # each, for good: it cannot be lost
const PUFFINS := 2            # one for each of two friends (v0.0.43.1)


static func has_puffin() -> bool:
	return puffins()>0


## How many the crew owns. Creative always has two.
static func puffins() -> int:
	return puffin_count(Contracts.state().get("puffin",0)) if on() else PUFFINS


## What the crew may load: its own, or the one that comes with the contract.
static func at_hand() -> int:
	var b := Contracts.base()       # what stands in the shed on Kryos is not here
	return maxi(puffins()-(int(b.sleds)-int(b.gift)) if on() else puffins(),1 if KryosBase.lends() else 0)


## Careers of v0.0.43 kept a yes or no here.
static func puffin_count(value: Variant) -> int:
	return clampi(int(value),0,PUFFINS) if value is bool or value is int or value is float else 0


## Host or Solo. "" or why not.
static func buy_puffin() -> String:
	if Contracts._client(): return "The host pays."
	if puffins()>=PUFFINS: return "You own two already."
	if money()<PUFFIN: return "%s short." % cash(PUFFIN-money())
	var s := Contracts._own()
	s.puffin = puffins()+1
	s.money = money()-PUFFIN
	Contracts._changed()
	return ""


# ---------------------------------------------------------------- money


static func money() -> int:
	return int(Contracts.state().get("money",START))


static func price(id: String) -> int:
	return int(PRICES.get(id,200))


static func cost(layout: Array) -> int:
	var sum := 0
	for row in layout: sum += price(String(row.id if row is Dictionary else row[0]))
	return sum


static func cash(n: int) -> String:
	var text := str(absi(n))
	for i in range(text.length()-3,0,-3): text = text.insert(i," ")
	return ("-" if n<0 else "")+text


## "" when the rocket on the crane may go to the pad, otherwise why not.
static func refusal() -> String:
	if not on() or Contracts._client(): return ""
	var shut := locked_in(shop().layout)
	if shut: return "Not open yet: "+", ".join(shut.map(func(id): return shop().CATALOG[id].title))
	# A rocket already paid for and not flown comes back in full first.
	var short := cost(shop().layout)-money()-open_refund()
	return "Short by %s. Make the rocket cheaper." % cash(short) if short>0 else ""


## From the menu into a career: the rocket it had on the crane.
static func _unpack() -> void:
	var saved: String = Contracts._own().get("rocket","")
	if saved!="": shop().decode(saved)
	elif Contracts.switched: shop().restore(shop().get_node("/root/Navigation").starter.duplicate(true))
	Contracts.switched = false


static func bill() -> Dictionary:
	return Contracts._own().get("bill",{})


## Pays for the rocket that goes to the pad.
static func charge() -> void:
	settle()
	var s := Contracts._own()
	var parts := []
	for row in shop().layout: parts.append(String(row.id))
	s.bill = {"total":cost(shop().layout),"parts":parts,"flown":false}
	s.money = money()-s.bill.total
	Contracts._changed()


## The engines lit: from now on it is a flight.
static func flown() -> void:
	if not on() or Contracts._client() or bill().is_empty() or bill().flown: return
	Contracts._own().bill.flown = true
	Contracts.save()


## Somebody was left behind: the rocket flies home by itself, all of it counts as kept.
static func spare() -> void:
	if not on() or Contracts._client() or bill().is_empty(): return
	Contracts._own().bill.spared = true
	Contracts.save()


static func open_refund(whole := {}) -> int:
	var b := bill()
	if b.is_empty(): return 0
	if not b.flown: return int(b.total)
	if b.get("spared",false): return roundi(int(b.total)*KEPT)
	var left: Dictionary = whole.duplicate()
	var sum := 0.
	for id in b.parts:
		var kept: bool = int(left.get(id,0))>0
		if kept: left[id] -= 1
		sum += price(id)*(KEPT if kept else INSURED)
	return roundi(sum)


## Host and Solo, on the way out of any scene: the old flight is settled, a new one is paid.
## Returns the scene to open instead when the rocket may not go.
static func leave(scene: Node, path: String) -> String:
	if not on() or Contracts._client(): return path
	if scene and scene.scene_file_path==MENU: _unpack()
	elif scene: Contracts._own().rocket = shop().encode()
	var whole: Dictionary = scene.standing() if scene and scene.has_method("standing") else {}
	settle(whole)
	if path!=PAD:
		Contracts.save()
		return path
	if KryosBase.waking: return path      # that rocket was paid for when it left
	note = refusal()
	if note!="": return HALL
	charge()
	return path


## Closes the bill. `whole`: how many parts of each id stand unbroken on the ground.
static func settle(whole := {}) -> void:
	if not on() or Contracts._client() or bill().is_empty(): return
	var s := Contracts._own()
	var back := open_refund(whole)
	s.receipt = {"total":int(s.bill.total),"back":back,"flown":bool(s.bill.flown),"pay":int(s.get("earned",0))}
	s.money = money()+back
	s.bill = {}
	s.earned = 0
	Contracts._changed()


## In the hangar, nothing out flying: nobody is left without the simplest rocket.
static func top_up() -> int:
	if not on() or Contracts._client() or not bill().is_empty() or money()>=BASIC: return 0
	var gift := BASIC-money()
	Contracts._own().money = BASIC
	Contracts._changed()
	return gift


## A contract is done: pays, raises the reputation, returns {pay, rep, client, opened: part ids}.
## `quality`: how much of the pay the goods are still worth. `friends`: crew aboard at the landing
## besides the pilot, each worth FRIEND_PAY and FRIEND_REP more.
static func reward(contract: Dictionary, quality := 1., friends := 0) -> Dictionary:
	var client: StringName = contract.get("client_id",&"office")
	var before := level(client)
	var s := Contracts._own()
	var pay := roundi(int(contract.get("pay",0))*quality/10.)*10 if quality<1. else int(contract.get("pay",0))
	pay = roundi(pay*(1.+FRIEND_PAY*friends))
	s.money = money()+pay
	s.earned = int(s.get("earned",0))+pay
	var points := ceili(int(contract.get("rep",0))*(1.+FRIEND_REP*friends)-.001)
	s.rep[String(client)] = rep(client)+points
	var opened := []
	for n in range(before+1,level(client)+1): opened.append_array(CLIENTS[client].opens[n])
	return {"friends":friends,"quality":quality,"pay":pay,"rep":points,"client":client,"opened":opened,"level":level(client)}
