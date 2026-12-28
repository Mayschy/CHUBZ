class_name Goods
extends RefCounted
## v0.0.39.5: what is in the crates. Every kind is one more key of the Cargo tables; how it
## suffers and what it does to whoever carries it is a row here, the acting is in goods_care.gd.
##
## A crate has a condition 1..0 (crate.cond; row.cargo_state in a bay). It is what the client pays
## for. For dynamite it is the nerve that is left: it comes back, and at 0 the crate goes off.
##
## g: from here on it suffers in flight, `per_g` a second for every g above. touch: the same for the
## touchdown (m/s, `per_touch`). bump: a loose crate dropped or thrown (m/s, `per_bump`).

const TABLE := {
	"dynamite": {"title": "Dynamite", "calm": .1,
		"g": 5., "per_g": .55, "touch": 6.5, "per_touch": .3, "bump": 2.6, "per_bump": .3,
		"tag": "DYNAMITE  do not shake", "ruin": "The dynamite did what dynamite does."},
	"eggs": {"title": "Eggs",
		"g": 4., "per_g": .7, "touch": 5., "per_touch": .3, "bump": 2.2, "per_bump": .2,
		"tag": "EGGS  crack above 4 g", "ruin": "That is an omelette now."},
	"glass": {"title": "Glass",
		"g": 4.5, "per_g": .9, "touch": 4.5, "per_touch": .4, "bump": 1.8, "per_bump": .22,
		"tag": "GLASS  4.5 g, soft landing", "ruin": "The glass is in more pieces than ordered."},
	"soup": {"title": "Hot soup", "clock": true,
		"tag": "HOT  gets cold", "ruin": "The soup is cold."},
	"ice": {"title": "Ice", "clock": true, "melts": true,
		"tag": "ICE  melts, faster in the heat", "ruin": "This is water."},
	"hens": {"title": "Hens", "hops": true,
		"tag": "HENS  the crate walks by day", "ruin": ""},
	"balloon": {"title": "Balloon", "floats": true, "jump": 1.55,
		"tag": "BALLOON  floats", "ruin": ""},
	"lava": {"title": "Lava", "burns": 7.,
		"tag": "HOT  7 seconds in the hands", "ruin": ""},
	"anvil": {"title": "Anvil", "jump": .55, "throw": .3,
		"tag": "HEAVY  240 kg", "ruin": ""},
	"film": {"title": "Film", "dark": 40.,
		"tag": "FILM  no daylight", "ruin": "The film has seen the sun. It shows a very bright nothing."},
	"scanner": {"title": "Ice scanner",
		"tag": "SCANNER  finds ice under Kryos", "ruin": ""},
	"drill": {"title": "Drill",
		"tag": "DRILL  wants a cable and now and then a kick", "ruin": ""},
	"core": {"title": "Block of ice",
		"tag": "ICE from Kryos, too cold to melt", "ruin": ""},
	"drillhead": {"title": "Drill head",
		"tag": "DRILL HEAD  flew off, wants to go home", "ruin": ""},
	"mastbox": {"title": "Folded mast",
		"tag": "POWER MAST  put it on its place, then pull the lever", "ruin": ""},
	"domebox": {"title": "Folded dome",
		"tag": "DOME  put it on its place, pull the lever and run", "ruin": ""},
	"meltbox": {"title": "Folded melter",
		"tag": "ICE MELTER  ice in, fuel out", "ruin": ""},
	"shedbox": {"title": "Folded shed",
		"tag": "SHED  room for two Puffins", "ruin": ""},
	"lightbox": {"title": "Landing lights",
		"tag": "LIGHTS  they find their places themselves", "ruin": ""},
	"probes": {"title": "Probe rack",
		"tag": "SIX PROBES  push them off in orbit of Kryos", "ruin": "The rack is empty."},
}
## Full pay from this condition on, less below it.
const FINE := .9


static func trait_of(kind: String, key: String, fallback = 0.):
	return TABLE.get(kind,{}).get(key,fallback)


static func title(kind: String) -> String:
	return TABLE[kind].title if TABLE.has(kind) else {"S": "Crate S","L": "Crate L","W": "Wreck core"}.get(kind,kind)


## "2 × Eggs", "Dynamite + Crate S".
static func list(need: Dictionary) -> String:
	var out := []
	for kind in need: out.append(("%d × " % need[kind] if need[kind]>1 else "")+title(kind))
	return " + ".join(out)


## What the goods ask of the flight: {g, soft} for the autopilot and the gauges.
static func limits(need: Dictionary) -> Dictionary:
	var out := {}
	for kind in need:
		for pair in [["g","g"],["touch","soft"]]:
			var most: float = trait_of(kind,pair[0])
			if most>0.: out[pair[1]] = minf(out.get(pair[1],INF),most)
	return out


static func ruined(kind: String, cond: float) -> bool:
	return kind!="" and cond<=0.


## Part of the pay for goods in this condition.
static func share(cond: float) -> float:
	return 1. if cond>=FINE else .4+.6*cond/FINE


static func state_word(kind: String, cond: float) -> String:
	match kind:
		"dynamite": return "calm" if cond>.75 else "nervous" if cond>.4 else "ABOUT TO GO"
		"probes": return "%d of 6" % roundi(cond*6.)
		"soup": return "hot" if cond>.8 else "warm" if cond>.35 else "almost cold"
	if not TABLE.has(kind) or not (TABLE[kind].has("g") or TABLE[kind].has("clock") or TABLE[kind].has("dark")): return ""
	return "%d%%" % ceili(cond*100.)
