extends SceneTree
## Buddy Beat screens without a flight: -- <out dir>
func _initialize(): run.call_deferred()
func script_of(source:String) -> Node:
	var g:=GDScript.new()
	g.source_code=source
	g.reload()
	return g.new()
func run():
	var flight:=script_of("extends Node\nvar cockpit={'active':false,'kind':''}\nvar social=null\nvar chart={'visible':false}\n")
	var cabin:=script_of("extends Node\nvar flight\nfunc seat_id(_p): return 8\nfunc module(_u): return {'id':'horizon'}\n")
	cabin.flight=flight
	root.add_child(flight)
	flight.add_child(cabin)
	var beat=load("res://scripts/flight/buddy_beat.gd").new()
	beat.store=""
	cabin.add_child(beat)
	beat.records={"solo":18450,"duo":32100}
	beat.set_process(false)
	var out:String=OS.get_cmdline_user_args()[0]
	var sheet:=Image.create_empty(832*2,1024,false,Image.FORMAT_RGBA8)
	for i in 4:
		beat.clock=30.
		if i==1 or i==2:
			beat.news(["start",8,77])
			beat.news(["join",8,1])
			if i==2: beat.news(["join",8,5])
			var game:Dictionary=beat.games[8]
			game.born=beat.clock-(8.+(41.7 if i==1 else 66.2))*beat.BEAT
			for p in game.crew:
				for n in beat.charts[8].size():
					if beat.charts[8][n][0]<beat.beat(game)-.1: game.crew[p].seen[n]=2
			game.score=12350
			game.combo=37
			beat.flash[1]=29.97
			beat.pops=[["PERFECT",Color("fff2a0"),29.9]]+([["TOGETHER! +100",Color("7dffea"),29.85]] if i==2 else [])
		if i==3: beat.last_result={"score":18450,"rank":"A","combo":88,"record":true,"kind":"solo","at":28.,"tally":[3,21,97]}
		beat.view.render_target_update_mode=SubViewport.UPDATE_ONCE
		beat.face.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		var shot:Image=beat.view.get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(shot,Rect2i(0,0,832,512),Vector2i(i%2*832,i/2*512))
		beat.games.clear()
	sheet.save_png(out+"/arcade.png")
	print("shot arcade")
	quit()
