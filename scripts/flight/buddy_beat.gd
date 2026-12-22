extends Node
## Buddy Beat, the arrow arcade in C-08 Horizon. Solo for a record, or both
## crew mates on one shared combo. Every player judges their own presses against
## the tune they hear; the host counts points and tells the cabin.
const Kit=preload("res://scripts/social/kit.gd")
const Moves=preload("res://scripts/chubz/moves.gd")
const BEAT:=Moves.BEAT
const LEAD:=8              # beats of get-ready before the first arrow
const LENGTH:=96           # beats of dancing
const TAIL:=4              # beats left to read the result
const PERFECT:=.065
const GOOD:=.14
const DOUBLE:=100          # both on the same arrow
const SCREEN:=Vector2i(832,512)
const KEYS:=[KEY_LEFT,KEY_DOWN,KEY_UP,KEY_RIGHT]
const ARROWS:=[PI,PI/2,-PI/2,0.]
const INKS:=[Color("ff5fa8"),Color("4fd8ff"),Color("ffc23d"),Color("7dff7a")]
const RANKS:=[[.93,"S"],[.82,"A"],[.66,"B"],[.45,"C"],[0.,"D"]]
const CHEERS:=["NICE!","SMOOTH!","WOBBLE!","WHAT A CHUBZ!","UNSTOPPABLE!","COSMIC!"]
var store:="user://buddy_beat.cfg"
var records:={"solo":0,"duo":0}
var flight
var cabin                  # horizon.gd
var games:={}              # cabin uid -> game
var charts:={}
var told:={}               # host: peers whose pad already has the games
var clock:=0.
var zoom:=0.               # camera glide towards the screen
var veiled:=0.
var view:SubViewport
var face:Control
var glass:MeshInstance3D
var tune:=AudioStreamPlayer.new()
var pops:=[]               # [text, colour, born] on the local screen
var flash:=[-9.,-9.,-9.,-9.]
var last_result:={}
var font:Font=SetDressing.font()
var caps:Font=SetDressing.font("caps")

func _ready():
	name="BuddyBeat"
	cabin=get_parent()
	flight=cabin.flight
	var file:=ConfigFile.new()
	if file.load(store)==OK:
		for key in records: records[key]=int(file.get_value("record",key,0))
	view=SubViewport.new()
	view.size=SCREEN
	view.disable_3d=true
	view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(view)
	face=Control.new()
	face.size=SCREEN
	view.add_child(face)
	face.draw.connect(paint)
	tune.stream=preload("res://assets/music/buddy_bop.ogg")
	tune.stream.loop=true
	add_child(tune)

static func chart(level_seed:int) -> Array:
	## [[beat, lane] ...]: easy quarters first, then off-beats and pairs.
	var rng:=RandomNumberGenerator.new()
	rng.seed=level_seed
	var notes:=[]
	var last:=-1
	for bar in LENGTH/4:
		var part:=bar/6
		var steps:Array=[[[0,2],[0,1,2]],[[0,1,2,3],[0,1,2]],[[0,1,2,2.5,3],[0,.5,1,2,3],[0,1,1.5,2,3]],[[0,.5,1,2,2.5,3],[0,1,1.5,2,2.5,3],[0,.5,1,1.5,2,3]]][part]
		if bar==LENGTH/4-1: steps=[[0,1,2]]
		var row:Array=steps[rng.randi()%steps.size()]
		for s in row:
			var lane:=rng.randi()%4
			if lane==last and rng.randf()<.75: lane=(lane+1+rng.randi()%3)%4
			last=lane
			notes.append([bar*4.+s,lane])
			if part>0 and s==0 and bar%2==0: notes.append([bar*4.+s,3-lane])
	return notes

func home(peer:int) -> int:
	var uid:int=cabin.seat_id(peer)
	return -1 if cabin.module(uid).is_empty() else uid & ~RocketStack.OPPOSITE

func playing(peer:int=Session.me()) -> Dictionary:
	for game in games.values():
		if game.crew.has(peer): return game
	return {}

func beat(game:Dictionary) -> float:
	return (clock-game.born)/BEAT-LEAD

func _input(e):
	if not e is InputEventKey or e.echo or Navigation.page!="" or flight.chart.visible: return
	var code:int=e.physical_keycode if e.physical_keycode else e.keycode
	var me:=Session.me()
	var game:=playing()
	if code in [KEY_ENTER,KEY_KP_ENTER] and home(me)>=0:
		if e.pressed: ask("leave" if game else "join")
	elif code in KEYS and game:
		if e.pressed: press(KEYS.find(code))
	else: return
	get_viewport().set_input_as_handled()

func press(lane:int):
	var game:=playing()
	if game.is_empty(): return
	flash[lane]=clock
	var now:=beat(game)
	var row:Array=charts[game.uid]
	var mine:Dictionary=game.crew[Session.me()].seen
	for i in row.size():
		var late:float=(now-row[i][0])*BEAT
		if late< -GOOD: break
		if late>GOOD or row[i][1]!=lane or mine.has(i): continue
		judge(game,i,2 if absf(late)<=PERFECT else 1)
		return

func judge(game:Dictionary,index:int,grade:int):
	game.crew[Session.me()].seen[index]=grade
	if grade<2: pops=[["OOPS" if grade==0 else "GOOD",Color("ff7d6b") if grade==0 else Color("bfe9ff"),clock]]
	else: pops=[["PERFECT",Color("fff2a0"),clock]]
	if Session.is_client(): Session.send(rpc_id.bind(1,"hit",index,grade),8,self)
	else: count(Session.me(),index,grade)

func ask(what:String):
	if Session.is_client(): Session.send(rpc_id.bind(1,"door",what),8,self)
	else: enter(Session.me(),what)

@rpc("any_peer","call_remote","reliable")
func door(what:String):
	if Session.is_host(): enter(multiplayer.get_remote_sender_id(),what)

@rpc("any_peer","call_remote","reliable")
func hit(index:int,grade:int):
	if Session.is_host(): count(multiplayer.get_remote_sender_id(),index,clampi(grade,0,2))

func enter(peer:int,what:String):
	var game:=playing(peer)
	if what=="leave":
		if game: tell(["leave",game.uid,peer])
		return
	var uid:=home(peer)
	if uid<0 or game: return
	if not games.has(uid): tell(["start",uid,randi()])
	elif beat(games[uid])>LENGTH-16: return
	tell(["join",uid,peer])
	sway(games[uid],peer)

## Dance along: the same Buddy Bop, on the beat of the game.
func sway(game:Dictionary,peer:int):
	var t:=maxf(0,beat(game))*BEAT
	if flight.social and beat(game)>=-.5: flight.social.publish(["move",peer,Kit.DANCE,fmod(t,Kit.DANCE_TIME)])

func count(peer:int,index:int,grade:int):
	var game:=playing(peer)
	if game.is_empty() or index<0 or index>=charts[game.uid].size(): return
	var log_row:Dictionary=game.log.get(index,{})
	if log_row.has(peer): return
	log_row[peer]=grade
	game.log[index]=log_row
	var combo:int=game.combo+1 if grade else 0
	var points:int=[0,50,100][grade]*(1+mini(combo/10,4))
	var together:bool=log_row.size()>1 and not log_row.values().has(0)
	tell(["hit",game.uid,peer,index,grade,game.score+points+(DOUBLE if together else 0),combo,together])

func tell(event:Array):
	for peer in told: Session.send(rpc_id.bind(peer,"news",event),32,self)
	news(event)

## Only pads that are up get news; one that opens mid-song gets the whole game.
func greet():
	for peer in told.keys():
		if not Session.players.has(peer): told.erase(peer)
	for peer in flight.net.ready_peers:
		if told.has(peer) or not Session.players.has(peer): continue
		told[peer]=true
		for game in games.values():
			var copy:Dictionary=game.duplicate(true)
			copy.erase("log")
			copy.erase("born")
			Session.send(rpc_id.bind(peer,"news",["game",game.uid,copy,clock-game.born]),2048,self)

@rpc("authority","call_remote","reliable")
func news(event:Array):
	var uid:int=event[1]
	if event[0]=="start":
		games[uid]={"uid":uid,"seed":event[2],"born":clock,"crew":{},"log":{},"score":0,"combo":0,"top":0,"duo":false,"bars":0}
		charts[uid]=chart(event[2])
		return
	if event[0]=="game":
		games[uid]=event[2].merged({"born":clock-event[3],"log":{}})
		charts[uid]=chart(event[2].seed)
		return
	if not games.has(uid): return
	var game:Dictionary=games[uid]
	var me:=Session.me()
	match event[0]:
		"join":
			# Arrows that flew by before joining are nobody's mistake.
			var seen:={}
			for i in charts[uid].size():
				if charts[uid][i][0]<beat(game)+1.: seen[i]=-1
			game.crew[event[2]]={"seen":seen,"tally":[0,0,0]}
			game.duo=game.duo or game.crew.size()>1
			if event[2]==me:
				last_result={}
				pops=[]
		"leave":
			game.crew.erase(event[2])
			if game.crew.is_empty(): games.erase(uid)
		"hit":
			game.score=event[5]
			game.combo=event[6]
			game.top=maxi(game.top,event[6])
			if game.crew.has(event[2]):
				var row:Dictionary=game.crew[event[2]]
				row.seen[event[3]]=event[4]
				row.tally[event[4]]+=1
			if game.crew.has(me):
				if event[7]: pops.append(["TOGETHER! +%d"%DOUBLE,Color("7dffea"),clock])
				elif event[6]>0 and event[6]%20==0: pops.append([CHEERS[(event[6]/20-1)%CHEERS.size()],Color("ff9ae0"),clock])
		"end":
			finish(game)

func finish(game:Dictionary):
	var me:=Session.me()
	if game.crew.has(me):
		var tally:Array=game.crew[me].tally
		var total:=maxi(1,tally[0]+tally[1]+tally[2])
		var share:float=(tally[2]+tally[1]*.5)/total
		var rank:String=RANKS.filter(func(r): return share>=r[0])[0][1]
		var kind:="duo" if game.duo else "solo"
		var record:bool=game.score>records[kind]
		if record:
			records[kind]=game.score
			var file:=ConfigFile.new()
			for key in records: file.set_value("record",key,records[key])
			if store: file.save(store)
		last_result={"score":game.score,"rank":rank,"combo":game.top,"record":record,"kind":kind,"at":clock,"tally":tally}
	games.erase(game.uid)

## A computer that stuttered is behind: its last arrows still count.
func danced(game:Dictionary) -> bool:
	var last:Dictionary=game.log.get(charts[game.uid].size()-1,{})
	return last.has_all(game.crew.keys())

func _process(dt):
	clock+=dt/maxf(1.,Engine.time_scale)
	if flight.net and Session.is_host(): greet()
	var me:=Session.me()
	for game in games.values():
		var now:=beat(game)
		if game.crew.has(me):
			var row:Array=charts[game.uid]
			for i in row.size():
				if (now-row[i][0])*BEAT<=GOOD: break
				if not game.crew[me].seen.has(i): judge(game,i,0)
		if Session.is_client(): continue
		for peer in game.crew.keys():
			if home(peer)!=game.uid: tell(["leave",game.uid,peer])
		if not games.has(game.uid): continue
		if game.crew.is_empty():
			games.erase(game.uid)
			continue
		var loops:=floori(now/32.)+1
		if loops>game.bars and now<LENGTH-1:
			game.bars=loops
			for peer in game.crew: sway(game,peer)
		if now>LENGTH+1 and (danced(game) or now>LENGTH+8): tell(["end",game.uid])
	var mine:=playing()
	zoom=move_toward(zoom,1. if mine and flight.cockpit.active and flight.cockpit.kind=="horizon" else 0.,dt*2.2)
	clear_view()
	music(home(me))
	screen(home(me))

## The instruments step aside for the dancer, the portrait stays.
func clear_view():
	if zoom==veiled: return
	veiled=zoom
	for node in [flight.hud,flight.badge.face,flight.boarding.label,flight.social.overlay if flight.social else null]:
		if node: node.modulate.a=1.-zoom

func music(uid:int):
	var game:Dictionary=games.get(uid,{})
	if flight.social: flight.social.arcade=not game.is_empty()
	var at:=beat(game)*BEAT if game else -1.
	if at<0 or at>LENGTH*BEAT+.4:
		if tune.playing: tune.stop()
		return
	tune.volume_linear=.62*Navigation.sound.effects*.01*(1.-smoothstep(LENGTH*BEAT-.3,LENGTH*BEAT+.4,at))
	var loop:float=tune.stream.get_length()
	if Navigation.sound.muted_driver: return
	if not tune.playing: tune.play(fmod(at,loop))
	else:
		# The arrows follow what is heard, not the frame clock.
		var drift:=wrapf(tune.get_playback_position()+AudioServer.get_time_since_last_mix()-AudioServer.get_output_latency()-fmod(at,loop),-loop*.5,loop*.5)
		if absf(drift)>.25: tune.seek(fmod(at,loop))
		elif game.crew.has(Session.me()): game.born-=clampf(drift,-.02,.02)*.05

func screen(uid:int):
	var cockpit=flight.cockpit
	var here:bool=uid>=0 and cockpit.active and cockpit.kind=="horizon" and is_instance_valid(cockpit.interior)
	if here and not is_instance_valid(glass):
		glass=MeshInstance3D.new()
		var quad:=QuadMesh.new()
		quad.size=Vector2(.975,.60)
		glass.mesh=quad
		var ink:=StandardMaterial3D.new()
		ink.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		ink.albedo_texture=view.get_texture()
		quad.material=ink
		glass.position=Vector3(1.232,-.045,0)
		glass.rotation.y=-PI/2
		cockpit.interior.add_child(glass)
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS if here else SubViewport.UPDATE_DISABLED
	if here: face.queue_redraw()

## Where the camera stands while playing, in cabin space.
static func stand() -> Transform3D:
	return Transform3D(Basis(Vector3.UP,-PI/2),Vector3(.60,-.035,0))

# -------------------------------------------------------------- the picture
func say(at:Vector2,s:String,px:int,ink:Color,face_font:Font=null):
	var f:Font=face_font if face_font else font
	var start:=at+Vector2(-f.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x*.5,(f.get_ascent(px)-f.get_descent(px))*.5)
	face.draw_string_outline(f,start,s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,maxi(4,px/6),Color("0b0620"))
	face.draw_string(f,start,s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

func arrow(at:Vector2,lane:int,size:float,fill:Color,edge:Color):
	var shape:=PackedVector2Array([Vector2(1,0),Vector2(.12,.88),Vector2(.12,.36),Vector2(-.92,.36),Vector2(-.92,-.36),Vector2(.12,-.36),Vector2(.12,-.88)])
	var turn:=Transform2D(ARROWS[lane],at)
	var outer:=PackedVector2Array()
	var inner:=PackedVector2Array()
	for p in shape:
		outer.append(turn*(p*size))
		inner.append(turn*((p-Vector2(.02,0))*size*.72))
	face.draw_colored_polygon(outer,edge)
	face.draw_colored_polygon(inner,fill)

func chubz(at:Vector2,size:float,suit:Color,t:float,happy:bool):
	var hop:=absf(sin(t*PI))
	var lean:=sin(t*PI*.5)*.16
	var p:=at+Vector2(sin(t*PI*.5)*size*.18,-hop*size*.22)
	for s in [-1,1]:
		var lift:=maxf(0,sin(t*PI*.5)*s)
		face.draw_line(p+Vector2(s*size*.3,size*.5),at+Vector2(s*size*.36,size*(1.05-lift*.3)),Color("22303c"),size*.24,true)
		var hand:=p+Vector2(s*size*1.0,-size*(.1+.75*maxf(0,-sin(t*PI*.5)*s)))
		face.draw_line(p+Vector2(s*size*.55,0),hand,suit.darkened(.25),size*.2,true)
		face.draw_circle(hand,size*.18,Color("ff7a33"),true,-1,true)
	face.draw_circle(p+Vector2(0,size*.12),size*.66,suit,true,-1,true)
	face.draw_circle(p+Vector2(lean*size,-size*.55),size*.6,suit.darkened(.2),true,-1,true)
	face.draw_circle(p+Vector2(lean*size,-size*.55),size*.48,Color("ffb63d"),true,-1,true)
	for s in [-1,1]:
		var eye:=p+Vector2(lean*size+s*size*.18,-size*.58)
		if happy: face.draw_arc(eye,size*.08,PI,TAU,10,Color("2a1a10"),size*.05,true)
		else: face.draw_circle(eye,size*.065,Color("2a1a10"),true,-1,true)
	face.draw_arc(p+Vector2(lean*size,-size*.47),size*.09,.2,PI-.2,10,Color("2a1a10"),size*.05,true)

func paint():
	var w:=float(SCREEN.x)
	var h:=float(SCREEN.y)
	var me:=Session.me()
	var game:Dictionary=games.get(home(me),{})
	var now:=beat(game) if game else clock/BEAT
	var pulse:=pow(1.-fposmod(now,1.),2.)
	face.draw_rect(Rect2(0,0,w,h),Color("160c33"))
	for i in 9:
		var r:=fposmod(i*.125+now*.03,1.)
		face.draw_arc(Vector2(w*.5,h*.62),r*w*.72,0,TAU,48,Color.from_hsv(fposmod(.78+r*.25,1.),.7,.75,.32*(1.-r)+.10*pulse),3+9*r,true)
	for i in 26:
		var star:=Vector2(fposmod(i*197.3,w),fposmod(i*71.9+now*(3+i%4),h))
		face.draw_circle(star,1.6+i%3,Color(1,1,1,.25+.3*pulse*(i%2)))
	if game.is_empty():
		idle(w,h,now,pulse)
		return
	var others:Array=game.crew.keys().filter(func(p): return p!=me)
	var lanes:=[]
	if game.crew.has(me): lanes.append(me)
	lanes.append_array(others)
	for i in lanes.size():
		var x:=w*.5 if lanes.size()==1 else w*(.25+.5*i)
		field(game,lanes[i],x,h,now,pulse)
	if lanes.size()==1:
		var who:Color=tint(lanes[0])
		chubz(Vector2(w*.13,h*.66),58,who,now,game.combo>4)
		chubz(Vector2(w*.87,h*.66),58,Color("8b6cff"),now+1,game.combo>4)
	# Score plate.
	face.draw_rect(Rect2(0,0,w,46),Color("08041acc"))
	say(Vector2(110,23),"%06d"%game.score,30,Color("fff2a0"),caps)
	say(Vector2(w-120,23),"BEST %06d"%records.duo if game.duo else "BEST %06d"%records.solo,20,Color("c9b8ff"))
	face.draw_rect(Rect2(w*.5-130,18,260,10),Color("ffffff22"))
	face.draw_rect(Rect2(w*.5-130,18,260*clampf(now/LENGTH,0,1),10),Color("5ff2ff"))
	if now<0:
		var left:=ceili(-now/2.)
		say(Vector2(w*.5,h*.46),"GET READY" if left>3 else str(left),54+int(26*pulse),Color("fff2a0"),caps)
		if not game.duo: say(Vector2(w*.5,h*.90),"A friend can join:  ENTER",22,Color("bfe9ff"))
	elif game.combo>=5:
		var side:=Vector2(w*.17 if lanes.size()==1 else w*.5,h*.30)
		say(side,str(game.combo),44+int(14*pulse),Color("fff2a0"),caps)
		say(side+Vector2(0,38),"COMBO",18,Color("ffd9f2"))
	var row:=0
	for i in range(pops.size()-1,-1,-1):
		var age:float=clock-pops[i][2]
		if age>.8: continue
		var ink:Color=pops[i][1]
		ink.a=1.-smoothstep(.45,.8,age)
		# Beside the lanes: nothing may cover an arrow.
		say(Vector2(w*(.83 if lanes.size()==1 else .5),h*(.32 if lanes.size()==1 else .58)-age*24+row*38),pops[i][0],25+int(10*maxf(0,1.-age*8)),ink,caps)
		row+=1

func tint(peer:int) -> Color:
	return Session.player_color(peer) if Session.online() else Color("2bb0a4")

func field(game:Dictionary,peer:int,x:float,h:float,now:float,pulse:float):
	var row:Array=charts[game.uid]
	var seen:Dictionary=game.crew[peer].seen
	var mine:=peer==Session.me()
	var top:=96.
	var gap:=70.
	var plate:=Rect2(x-gap*2,52,gap*4,h-52)
	face.draw_rect(plate,Color("05021499"))
	face.draw_rect(plate,Color(tint(peer),.7),false,3)
	for lane in 4:
		var at:=Vector2(x+(lane-1.5)*gap,top)
		var hot:float=clampf(1.-(clock-flash[lane])*6.,0,1) if mine else 0.
		face.draw_rect(Rect2(at.x-gap*.5+3,plate.position.y,gap-6,plate.size.y),Color(INKS[lane],.05+.16*hot))
		arrow(at,lane,31+4*pulse-5*hot,Color("1c1240").lerp(INKS[lane],hot),Color("d9ccff"))
	for i in row.size():
		var ahead:float=row[i][0]-now
		if ahead>5.2: break
		var got:int=seen.get(i,9)
		if ahead< -1.2 or got==-1: continue
		var at:=Vector2(x+(row[i][1]-1.5)*gap,top+ahead*82)
		if got in [1,2]:
			if ahead< -.45: continue
			var k:=clampf(-ahead*2.2,0,1)
			face.draw_arc(Vector2(at.x,top),30+44*k,0,TAU,28,Color(INKS[row[i][1]],1.-k),5,true)
			continue
		if at.y>h+30: continue
		var c:Color=INKS[row[i][1]]
		if got==0: c=c.darkened(.55)
		arrow(at,row[i][1],30,c,Color.WHITE if fposmod(row[i][0],1.)==0 else Color("ffe08a"))
	if Session.online():
		say(Vector2(x,h-20),"YOU" if mine else str(Session.players[peer].name) if Session.players.has(peer) and Session.players[peer] is Dictionary and Session.players[peer].has("name") else "FRIEND",20,tint(peer).lightened(.35))

func idle(w:float,h:float,now:float,pulse:float):
	if last_result and clock-last_result.at<9.:
		var r:Dictionary=last_result
		say(Vector2(w*.5,60),"NEW RECORD!" if r.record else "NICE MOVES",44+int(6*pulse),Color("fff2a0"),caps)
		say(Vector2(w*.5,190),r.rank,170,Color("ff5fa8"),caps)
		say(Vector2(w*.5,310),"%06d"%r.score,54,Color("ffffff"),caps)
		say(Vector2(w*.5,365),"Perfect %d    Good %d    Oops %d    Combo %d"%[r.tally[2],r.tally[1],r.tally[0],r.combo],24,Color("cfe9ff"))
		chubz(Vector2(w*.14,h*.55),64,tint(Session.me()),now,true)
		chubz(Vector2(w*.86,h*.55),64,Color("8b6cff"),now+1,true)
	else:
		for i in 10:
			var word:="BUDDY BEAT"
			if word[i]!=" ": say(Vector2(w*.5+(i-4.5)*66,110+sin(now*PI*.5+i*.7)*9),word[i],82,Color.from_hsv(fposmod(.86+i*.035,1.),.55,1.),caps)
		chubz(Vector2(w*.29,h*.58),76,Color("2bb0a4"),now,false)
		chubz(Vector2(w*.71,h*.58),76,Color("ff7a33"),now+1,false)
		for lane in 4: arrow(Vector2(w*.5+(lane-1.5)*34,h*.56+sin(now*PI+lane)*6),lane,14,INKS[lane],Color.WHITE)
		say(Vector2(w*.5,h*.83),"SOLO %06d      DUO %06d"%[records.solo,records.duo],22,Color("c9b8ff"))
	if fposmod(now,2.)<1.5: say(Vector2(w*.5,h*.92),"PRESS  ENTER",32,Color("fff2a0"),caps)
