extends SceneTree
## Buddy Beat: joining, judging, combo, record and leaving.
var failures:=0
func _initialize(): run.call_deferred()
func check(ok:bool,what:String):
	print("PASS " if ok else "FAIL ",what)
	failures+=int(not ok)
func key(code:int,down:=true):
	var e:=InputEventKey.new()
	e.physical_keycode=code
	e.pressed=down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func run():
	var w=root.get_node("Workshop")
	check(w.decode(FileAccess.get_file_as_string("res://data/kryos_express.json")),"Express")
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f=current_scene
	var beat=f.cabin.beat
	beat.store=""
	beat.records={"solo":0,"duo":0}
	for s in 30:
		var chart:Array=beat.chart(s)
		var ok:=chart.size()>90 and chart.size()<170
		for i in range(1,chart.size()): ok=ok and (chart[i][0]>chart[i-1][0]+.4 or chart[i][0]==chart[i-1][0] and chart[i][1]!=chart[i-1][1])
		if not ok: check(false,"Chart %d with %d arrows"%[s,chart.size()])
	key(KEY_ENTER)
	check(beat.games.is_empty(),"Nothing to play in the capsule")
	f.boarding.enter_seat(8,"passenger")
	for j in 4: await physics_frame
	f.cockpit.enable()
	key(KEY_ENTER)
	key(KEY_ENTER,false)
	await process_frame
	check(not beat.playing().is_empty(),"Enter starts a game")
	var game:Dictionary=beat.playing()
	var row:Array=beat.charts[game.uid]
	var wrong:=0
	var i:=0
	while beat.games.has(game.uid) and beat.beat(game)<150:
		# A bot that skips one early arrow and plays the rest.
		while i<row.size() and beat.beat(game)>=row[i][0]-.02:
			if i==10: wrong=1
			else:
				key(beat.KEYS[row[i][1]])
				key(beat.KEYS[row[i][1]],false)
			i+=1
		if i==40: check(f.social.moves.has(1) and f.social.moves[1][0]==14,"The Chubz dances along")
		await process_frame
	var r:Dictionary=beat.last_result
	check(not r.is_empty(),"The song ends by itself")
	check(r.tally[0]==1 and r.tally[1]+r.tally[2]==row.size()-1,"One arrow missed: "+str(r.tally)+" of "+str(row.size()))
	check(r.combo==row.size()-11,"Combo restarts after a miss: "+str(r.combo))
	check(r.rank in ["S","A"] and r.record and beat.records.solo==r.score,"Rank %s, score %d"%[r.rank,r.score])
	key(KEY_ENTER)
	await process_frame
	key(KEY_LEFT)
	check(beat.playing().crew[1].tally==[0,0,0],"Early presses cost nothing")
	key(KEY_ENTER)
	await process_frame
	check(beat.games.is_empty() and not beat.last_result.is_empty()==false,"Enter leaves, no result")
	key(KEY_ENTER)
	f.boarding.enter_seat(0,"pilot")
	for j in 3: await process_frame
	check(beat.games.is_empty(),"Changing seats ends the game")
	print("Failures: ",failures)
	quit(int(failures>0))
