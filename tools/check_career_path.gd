extends SceneTree
## A simulated player starts with an empty career and works through it: what is on offer can be
## flown with the parts open at that moment, the money lasts with one crash in three, and in the
## end every part and every built-in rocket is open. Prints the way: -- quiet  hides the table.
## godot --headless --path . --script res://tools/check_career_path.gd

## The rocket each flight of the office needs. Deliveries and trips name theirs (`design`).
const SMALL := {"capsule":1,"tank":2,"engine":1,"chute":1,"leg":4}
## Flown up to 82 km with the throttle held back in the thick air.
const SPACE := {"heavy":1,"wide":1,"adapter":1,"capsule":1,"chute":1}
const FLIGHTS := {
	&"office_ground": {"capsule":1,"tank":1,"engine":1,"chute":1},
	&"office_ten": {"capsule":1,"tank":2,"engine":1,"chute":1},
	&"office_crew": SMALL, &"office_soft": SMALL, &"office_engine": SMALL,
	&"office_stage": {"capsule":1,"tank":2,"engine":2,"chute":1,"ring":1},
	&"office_space": SPACE,
	&"office_wave": {"heavy":1,"wide":2,"adapter":1,"passenger":1,"capsule":1,"chute":1},
	&"office_orbit": "orbiter",
	&"duo_wave": SMALL, &"duo_fire": SMALL, &"duo_sign": {"heavy":1,"wide":2,"duo":1,"chute":1}, &"halfway_photo": "courier",
	&"office_dock": "courier", &"halfway_line": "courier",
}
const KINDS := ["flight","delivery","return","parcel","passenger"]
var failures := 0
var quiet := false


func _initialize(): run.call_deferred()


func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func rocket(c: Dictionary) -> Array:
	var spec = FLIGHTS.get(c.id,c.design)
	var rows := []
	if spec is String:
		for row in JSON.parse_string(FileAccess.get_file_as_string("res://data/%s.json" % spec)).parts: rows.append({"id":row[0]})
	else:
		for id in spec:
			for i in spec[id]: rows.append({"id":id})
	return rows


func all_jobs() -> Array:
	var list := []
	for client in Career.CLIENTS: list.append_array(CareerJobs.of(client))
	return list


func book_checks():
	var seen := {}
	var sound := true
	for client in Career.CLIENTS:
		var jobs := CareerJobs.of(client)
		if client!=&"office":
			check(jobs.size()>=5 and jobs.size()<=11,"%s has %d jobs" % [Career.CLIENTS[client].name,jobs.size()])
			for n in 5:
				if not jobs.any(func(c): return c.level==n and not c.once): check(false,"%s: nothing to repeat at level %d" % [client,n])
		var last := -1
		for c in jobs:
			sound = sound and not seen.has(c.id) and Contracts.by_id(c.id).id==c.id and c.kind in KINDS and (c.level>=last or c.crew>1) and c.level<=4
			sound = sound and c.pay>=400 and c.pay<=15000 and c.rep>=7 and c.rep<=23 and c.brief.length()>60 and c.brief.length()<330 and c.goal.length()<80
			if c.kind!="flight":
				sound = sound and (c.station in [&"home",&"kryos",&"halfway"] or not Stations.place(c.station).is_empty())
				sound = sound and (c.from in [&"home",&"halfway"] or not Stations.place(c.from).is_empty()) and c.from!=c.station
				var far: float = load("res://scripts/ui/route_picture.gd").distance(c)
				if c.station!=&"kryos" and far>475000: check(false,"%s: %d km is out of reach" % [c.id,far/1000])
			if c.kind=="passenger": sound = sound and c.passenger==client and c.from==client and "lounge" in CareerJobs.parts_of(c.design)
			elif c.kind!="flight": sound = sound and c.need.keys().all(func(k): return k in Cargo.KINDS and (k!="W" or c.from==&"crater")) and (CareerJobs.crates(c)<=2 and "cargo" in CareerJobs.parts_of(c.design) or CareerJobs.crates(c)==6 and "hold" in CareerJobs.parts_of(c.design))
			if not sound:
				check(false,"Row %s" % c.id)
				sound = true
			seen[c.id] = true
			last = maxi(last,c.level)
	check(seen.size()>=35,"%d jobs, ids and places are sound" % seen.size())


## Plays a career with a crash on every third flight, the first one on flight `crash`.
func play(crash: int, show: bool) -> Dictionary:
	Contracts.reset()
	var shop: Node = root.get_node("Workshop")
	var keep: Array = shop.layout
	var step := 0
	var tries := 0
	var tight := INF             # least money left over when the next rocket was paid
	var broke := []
	var undoable := []
	var gifts := 0
	var flown := {}
	if show and not quiet: print("%4s  %-20s %-8s %-6s %8s  %s" % ["step","contract","client","level","balance","opened"])
	while step<160:
		var open := []
		for client in Career.CLIENTS:
			for c in Contracts.offers(client):
				if Contracts.gate(c)=="": open.append(c)
		if open.is_empty(): break
		for c in open:
			var shut := Career.locked_in(rocket(c))
			if shut and not c.id in undoable: undoable.append([c.id,shut])
		# New things first, cheap rockets before dear ones; then whatever still brings a level.
		open = open.filter(func(c): return Career.locked_in(rocket(c)).is_empty())
		var fresh := open.filter(func(c): return not flown.has(c.id))
		if fresh.is_empty(): fresh = open.filter(func(c): return Career.level(c.client_id)<4 and c.client_id!=&"office")
		if fresh.is_empty(): break
		fresh.sort_custom(func(a,b): return Career.cost(rocket(a))<Career.cost(rocket(b)) if Career.cost(rocket(a))!=Career.cost(rocket(b)) else a.pay>b.pay)
		var c: Dictionary = fresh[0]
		var parts := rocket(c)
		if Career.top_up()>0: gifts += 1
		if Career.cost(parts)>Career.money():
			broke.append("%s: %d of %d" % [c.id,Career.money(),Career.cost(parts)])
			var cheap := open.filter(func(o): return Career.cost(rocket(o))<=Career.money())
			if cheap.is_empty(): break
			var gain := func(o): return o.pay-Career.cost(rocket(o))*(1.-Career.KEPT)
			cheap.sort_custom(func(a,b): return gain.call(a)>gain.call(b))
			c = cheap[0]
			parts = rocket(c)
		tight = minf(tight,Career.money()-Career.cost(parts))
		Contracts.accept(c.id)
		shop.layout = parts
		Career.charge()
		Career.flown()
		tries += 1
		if tries%3==crash:
			Career.settle({})
			Contracts.decline()
			continue
		if c.kind!="flight":
			for id in [c.from,c.station]:
				if Career.CLIENTS.has(id): Contracts.visit(id)
		Contracts.complete(["Test"])
		var whole := {}
		for row in parts: whole[row.id] = int(whole.get(row.id,0))+1
		Career.settle(whole)
		flown[c.id] = true
		step += 1
		if show and not quiet:
			var r: Dictionary = Contracts.last_reward
			print("%4d  %-20s %-8s %-6d %8s  %s" % [step,c.id,Career.CLIENTS[c.client_id].name,r.level,Career.cash(Career.money()),", ".join(r.opened)])
	shop.layout = keep
	return {"steps":step,"tries":tries,"tight":tight,"broke":broke,"undoable":undoable,"gifts":gifts,"flown":flown,"money":Career.money()}


func run():
	quiet = "quiet" in OS.get_cmdline_user_args()
	root.get_node("Session").career = true
	Contracts.reset()
	book_checks()
	var first := Contracts.offers(&"office")
	check(first.size()==1 and first[0].id==&"office_ground" and Contracts.gate(first[0])=="","A new book offers one flight: %s" % first[0].title)
	var others := [&"kettle",&"dune",&"ridge",&"polar",&"volcano"].all(func(k): return Contracts.offers(k).all(func(c): return Contracts.gate(c)!=""))
	check(others,"Nobody else has work yet: %s, %s" % [Contracts.gate(Contracts.offers(&"kettle")[0]),Contracts.gate(Contracts.offers(&"dune")[0])])
	check(Contracts.accept(&"dune_filters")!="","A locked job is refused")
	# The order of the office and the levels it brings.
	var levels := []
	for i in 8:
		var now := Contracts.offers(&"office").filter(func(c): return Contracts.times_done(c.id)==0 and c.crew<2)
		if now.size()>2 or now[0].id!=CareerJobs.OFFICE[i].id or Contracts.gate(now[0])!="": check(false,"Office flight %d" % i)
		Contracts.accept(now[0].id)
		Contracts.complete(["Test"])
		levels.append(Career.level(&"office"))
		if i<7 and Contracts.lock(Contracts.offers(&"kettle")[0]).is_empty()!=(levels[-1]>=3): check(false,"Kettle opens at office level 3")
	check(levels[0]==1 and levels[2]==2 and levels[4]<3 and levels[5]==3,"Office levels after each flight: %s" % [levels])
	var again := Contracts.by_id(&"office_ground")
	check(again.pay==170 and again.rep==3,"A flight already done pays a third (%d, rep %d)" % [again.pay,again.rep])
	for crash in 3:
		var r := play(crash,crash==0)
		print("  crash phase %d: %d jobs in %d flights, least spare money %d, gifts %d, %d at the end" % [crash,r.steps,r.tries,r.tight,r.gifts,r.money])
		check(r.undoable.is_empty(),"Everything on offer can be flown with open parts %s" % str(r.undoable))
		check(r.broke.is_empty(),"The next rocket is always affordable %s" % str(r.broke))
		var shut := []
		for client in Career.CLIENTS:
			for list in Career.CLIENTS[client].opens:
				for id in list:
					if not Career.is_open(id): shut.append(id)
		check(shut.is_empty(),"Every part opens %s" % str(shut))
		var hidden := []
		for file in DirAccess.get_files_at("res://data"):
			if file.ends_with(".json") and CareerJobs.shut(file.trim_suffix(".json")): hidden.append(file)
		check(hidden.is_empty(),"Every built-in rocket can be built %s" % str(hidden))
		var missed := all_jobs().filter(func(c): return not r.flown.has(c.id) and c.crew<2).map(func(c): return c.id)
		check(missed.is_empty(),"Every job was flown once %s" % str(missed))
	Contracts.reset()
	print("Failures: ",failures)
	quit(failures)
