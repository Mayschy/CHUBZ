extends RefCounted
## The contracts a station person can hand out: Contracts.offers and Contracts.gate once
## contracts.gd has them, until then the deliveries of Contracts.LIST for that station.

static var _book: Script = load("res://scripts/contracts.gd")
static var fake: Callable                # tests: client -> Array of contracts


static func _has(method: String) -> bool:
	return _book.get_script_method_list().any(func(m): return m.name==method)


static func client_of(contract: Dictionary) -> StringName:
	return StringName(contract.get("client_id",contract.get("station",&"")))


static func offers(client: StringName) -> Array:
	if not Career.on(): return []
	if fake.is_valid(): return fake.call(client)
	if _has("offers"): return _book.call("offers",client)
	return Contracts.LIST.filter(func(c): return client_of(c)==client)


## At most `most` rows: what can be done now, hardest last, and the next locked ones.
static func shortlist(client: StringName, most := 5) -> Array:
	var all := offers(client)
	var ready := all.filter(func(c): return Contracts.lock(c)=="") if not fake.is_valid() else all
	var shut := all.filter(func(c): return not c in ready)
	var next := shut.slice(0,maxi(1,most-ready.size()))
	return ready.slice(maxi(0,ready.size()+next.size()-most))+next


## "" when it can be accepted now, else why not.
static func gate(contract: Dictionary) -> String:
	if not fake.is_valid() and _has("gate"): return _book.call("gate",contract)
	var need := int(contract.get("level",0))
	var client := client_of(contract)
	if Career.level(client)<need: return "Level %d with %s" % [need,Career.CLIENTS[client].name]
	return "Drop the current contract first" if Contracts.active() and Contracts.current().get("id")!=contract.id else ""


## The next thing this client opens: {level, parts}, {} when there is nothing left.
static func upcoming(client: StringName) -> Dictionary:
	var opens: Array = Career.CLIENTS[client].opens
	for n in range(Career.level(client)+1,opens.size()):
		if opens[n]: return {"level":n,"parts":opens[n]}
	return {}


## Some clients only have work.
static func gives(client: StringName) -> bool:
	return Career.CLIENTS[client].opens.any(func(row): return not row.is_empty())


static func titles(parts: Array) -> String:
	return ", ".join(parts.map(func(id): return Career.shop().CATALOG[id].title))


## "3 g max", "12 min", "at night": what a contract asks for besides the goal.
static func terms(contract: Dictionary) -> Array:
	var out := []
	for kind in contract.get("need",{}):
		if int(contract.need[kind])>0: out.append(Goods.list({kind:contract.need[kind]}))
	for kind in contract.get("need",{}):
		if Goods.TABLE.has(kind): out.append(String(Goods.TABLE[kind].tag).get_slice("  ",1))
	var limits: Dictionary = contract.get("strict",contract.get("limits",{}))
	for key in limits:
		var v: Variant = limits[key]
		match String(key):
			"g": out.append("under %s g" % String.num(v,1))
			"minutes": out.append("within %d min" % int(v))
			"night": if v: out.append("at night")
			"day": if v: out.append("by day")
			"speed","soft": out.append("touchdown under %s m/s" % String.num(v,1))
			_: out.append(String(key).replace("_"," ") if v is bool else "%s %s" % [String(key).replace("_"," "),v])
	if StringName(contract.get("passenger",&""))!=&"": out.append("needs a C-04 Vista")
	return out
