extends "check_net_flight.gd"
## Buddy Beat with two real processes, started by tools/run_net_buddy_beat_checks.sh.
const LEFT:=8
const RIGHT:=LEFT|1<<32
const FILE:="user://buddy_beat.cfg"
var bot:=false
var tried:={}
var came_back:=false

func beat():
	var f=flight()
	return f.cabin.beat if f and f.cabin else null

func quiet():
	beat().store=""
	beat().records={"solo":0,"duo":0}

## Presses real arrow keys when an arrow crosses the plate.
func _process(_dt:float) -> bool:
	var b=beat()
	if not bot or b==null: return false
	var game:Dictionary=b.playing()
	if game.is_empty(): return false
	var row:Array=b.charts[game.uid]
	var mine:Dictionary=game.crew[session.me()].seen
	for i in row.size():
		if row[i][0]>b.beat(game)+.04: break
		if mine.has(i) or tried.has([game.seed,i]): continue
		tried[[game.seed,i]]=true
		key(b.KEYS[row[i][1]],true)
		key(b.KEYS[row[i][1]],false)
	return false

func tap(code:Key):
	key(code,true)
	key(code,false)

func view() -> Dictionary:
	var b=beat()
	if b==null: return {}
	var game:Dictionary=b.games.get(LEFT,{})
	var d:={"on":not game.is_empty(),"mine":not b.playing().is_empty(),"result":b.last_result.duplicate(),"records":b.records.duplicate(),"file":FileAccess.file_exists(FILE),"arcade":flight().social.arcade,"seat":flight().boarding.seat_uid}
	if game: d.merge({"score":game.score,"combo":game.combo,"top":game.top,"beat":b.beat(game),"seed":game.seed,"chart":hash(b.charts[LEFT]),"duo":game.duo,"tally":{}})
	if game:
		for peer in game.crew: d.tally[peer]=game.crew[peer].tally.duplicate()
	return d

func same(mine:Dictionary,theirs) -> bool:
	return theirs is Dictionary and ["on","score","combo","top","seed","chart","duo","tally"].all(func(k): return mine.get(k)==theirs.get(k))

func client_command(command:String,args:Array):
	match command:
		"quiet":
			if beat()==null: return false
			quiet()
			return true
		"view": return view()
		"enter": tap(KEY_ENTER)
		"bot": bot=args[0]
		"seat": flight().net.request_seat(args[0])
		"again": come_back.call_deferred()
		_: return super.client_command(command,args)
	return true

func come_back():
	came_back=true
	session.leave("",false)
	await seconds(1.)
	check(session.join("127.0.0.1:%d"%port)==OK,"Joining again")
	await until(func(): return session.online() and beat()!=null,30)
	came_back=false

func client_run():
	check(session.join("127.0.0.1:%d"%port)==OK,"Joining")
	await until(func(): return hall()!=null and hall().net!=null,60)
	while session.online() or came_back: await process_frame
	check(expecting_exit,"The host closed the game: "+session.last_message)
	finish()

func game_on(peer:int,crew:int) -> bool:
	return await until(func(): return beat().games.has(LEFT) and beat().games[LEFT].crew.size()==crew,6)

func host_run():
	session.nick="Hosty"
	check(workshop.decode(FileAccess.get_file_as_string("res://data/kryos_express.json")) and workshop.valid(),"Kryos Express")
	check(session.host(port)==OK,"Host opens UDP %d"%port)
	session.start()
	check(await until(func(): return hall()!=null and session.players.size()==2,60),"Alfa joined")
	var a:=peer_named("Alfa")
	await seconds(1.)
	nav.go(nav.PAD)
	await until(func(): return beat()!=null and flight().net!=null and flight().net.ready_peers.has(a),60)
	var f=flight()
	var b=beat()
	quiet()
	check(await ask(a,"quiet"),"Guest is on the pad")
	await ask(a,"seat",[LEFT])
	check(await until(func(): return f.net.seats.get(LEFT)==a,5),"Guest sits in Horizon")
	await seconds(.5)

	# The guest opens a game; the capsule pilot has nothing to do with it.
	tap(KEY_ENTER)
	await seconds(.3)
	check(b.games.is_empty(),"Enter does nothing in the capsule")
	await ask(a,"bot",[true])
	await ask(a,"enter")
	check(await game_on(a,1),"Guest starts a game")
	tap(KEY_ENTER)
	tap(KEY_LEFT)
	await seconds(.3)
	var v:=view()
	check(v.on and not v.mine and not v.arcade and b.zoom==0. and b.games[LEFT].crew.keys()==[a],"Pilot keeps the flight view and the keys")
	await until(func(): return b.beat(b.games[LEFT])>10,20)
	check(b.games[LEFT].score>0,"Guest scores alone: %d"%b.games[LEFT].score)

	# The host joins the guest's game late.
	f.net.request_seat(RIGHT)
	await seconds(.3)
	bot=true
	tap(KEY_ENTER)
	check(await game_on(a,2),"Host joins mid-song")
	var skipped:int=b.games[LEFT].crew[1].seen.values().count(-1)
	check(skipped>0 and b.games[LEFT].crew[1].tally[0]==0,"Arrows before joining are not mistakes (%d skipped)"%skipped)
	await until(func(): return not b.games.has(LEFT) or b.beat(b.games[LEFT])>40,30)
	var both:=0
	for i in b.games[LEFT].log:
		var row:Dictionary=b.games[LEFT].log[i]
		both+=int(row.size()==2 and not row.values().has(0))
	check(both>3,"Both hit the same arrow %d times"%both)
	check(await until(func(): return b.games.is_empty(),60),"The song ends")
	await seconds(.6)
	v=view()
	var g:Dictionary=await ask(a,"view")
	print("host ",v.result,"\nguest ",g.result)
	check(not v.result.is_empty() and not g.result.is_empty() and v.result.score==g.result.score and v.result.combo==g.result.combo,"Same score and combo on both computers")
	check(v.result.kind=="duo" and g.result.kind=="duo","A shared song counts as duo")
	var reported:=func(r:Dictionary): return r.tally[0]+r.tally[1]+r.tally[2]
	check(reported.call(g.result)==b.charts[LEFT].size() and reported.call(v.result)==b.charts[LEFT].size()-skipped,"Every arrow is judged: %d and %d of %d"%[reported.call(g.result),reported.call(v.result),b.charts[LEFT].size()])
	check(v.records.duo==v.result.score and g.records.duo==g.result.score and v.records.solo==0,"Each computer keeps the record")
	check(not v.file and not g.file,"Nothing written with an empty store")

	# The other way round, with exact points for the shared arrow.
	bot=false
	await ask(a,"bot",[false])
	tap(KEY_ENTER)
	check(await game_on(a,1),"Host starts a game")
	await ask(a,"enter")
	check(await game_on(a,2),"Guest joins the host")
	var game:Dictionary=b.games[LEFT]
	var end:int=b.charts[LEFT].size()-1
	b.count(1,end-3,2)
	check(game.score==100,"One perfect arrow is 100")
	b.count(a,end-3,2)
	check(game.score==300 and game.combo==2,"The same arrow together: 100 + 100")
	b.count(a,end-3,2)
	check(game.score==300,"An arrow counts once per player")
	b.count(1,end-4,1)
	b.count(a,end-4,0)
	check(game.score==350 and game.combo==0,"No bonus when one misses, combo gone")
	await seconds(.5)
	v=view()
	g=await ask(a,"view")
	check(same(v,g),"Same game on both computers")
	if not same(v,g): print(v,"\n",g)
	bot=true
	await ask(a,"bot",[true])
	await until(func(): return b.beat(game)>8,20)

	# One leaves and comes back.
	await ask(a,"enter")
	check(await game_on(a,1) and game.crew.has(1),"Guest leaves, host plays on")
	g=await ask(a,"view")
	check(g.on and not g.mine and g.result.is_empty(),"Guest watches, no result")
	var score:int=game.score
	await until(func(): return b.beat(game)>16,20)
	check(game.score>score,"Host keeps scoring")
	await ask(a,"enter")
	check(await game_on(a,2),"Guest joins again")
	await until(func(): return b.beat(game)>24,20)

	# The guest's connection drops, then the guest is back on the pad mid-song.
	probe.rpc_id(a,"run","again",[])
	check(await until(func(): return game.crew.keys()==[1],25),"Lost player leaves the game")
	score=game.score
	await until(func(): return peer_named("Alfa") not in [0,a] and f.net.ready_peers.has(peer_named("Alfa")),40)
	a=peer_named("Alfa")
	check(b.games.has(LEFT) and game.score>score,"Song goes on without the lost player")
	await ask(a,"quiet")
	await ask(a,"seat",[LEFT])
	await seconds(.7)
	v=view()
	g=await ask(a,"view")
	check(g.on and g.chart==v.chart and absf(g.beat-v.beat)<1.2,"A pad opened mid-song shows the game: beat %.1f and %.1f"%[g.get("beat",-1),v.beat])
	if v.beat<b.LENGTH-20:
		await ask(a,"enter")
		check(await game_on(a,2),"Back in the game")
	else: check(false,"Too late to join again, beat %.0f"%v.beat)
	await until(func(): return b.games.is_empty(),60)
	await seconds(.6)
	v=view()
	g=await ask(a,"view")
	print("host ",v.result,"\nguest ",g.result)
	check(not g.result.is_empty() and v.result.score==g.result.score and v.result.combo==g.result.combo,"Same result after coming back")
	await host_leaves([a],"Buddy Beat")
	finish()
