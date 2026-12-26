extends Control
## Canvas-space illustrations keep the same proportions at any game resolution.
const Kit=preload("res://scripts/social/kit.gd")
const WHITE=Color("f1fbff")
const TEAL=Color("78f5dc")
const AMBER=Color("ffb448")
const INK=Color("112938")
const LENS=Color("385970")
var font=SetDressing.font()
var caps=SetDressing.font("caps")
var small=SetDressing.surface(Color("04182497"),15,Color("d4f5ff50"),1)
var focus=SetDressing.surface(Color("063a42bd"),15,TEAL,2)
var pill=SetDressing.surface(Color("03131eb5"),18)
var digit=SetDressing.surface(Color("031622a0"),7)
var growth:=0.

func text_at(at:Vector2,s:String,px:int,ink:=WHITE,spaced:=false):
	var face:Font=caps if spaced else font
	var start:=at+Vector2(-face.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x*.5,(face.get_ascent(px)-face.get_descent(px))*.5)
	draw_string_outline(face,start,s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,3,Color("06162485"))
	draw_string(face,start,s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

func dot(x:float,y:float,r:float,c:Color):
	draw_circle(Vector2(x,y),r,c,true,-1,true)

func stroke(a:float,b:float,x:float,y:float,width:float,c:Color):
	draw_line(Vector2(a,b),Vector2(x,y),c,width,true)
	dot(a,b,width*.5,c)
	dot(x,y,width*.5,c)

func arc_at(x:float,y:float,r:float,start:float,stop:float,w:float,c:Color):
	draw_arc(Vector2(x,y),r,start,stop,24,c,w,true)

func hand(at:Vector2,angle:float,k:float,thumb:=false):
	draw_set_transform(at,angle,Vector2.ONE*k)
	for edge in [true,false]:
		var color:=INK if edge else WHITE
		var extra:=4 if edge else 0
		stroke(-7,10,7,10,16+extra,color)
		if thumb:
			for i in 3: stroke(2,-5+i*7,15-i*1.6,-5+i*7,8+extra,color)
			stroke(-5,5,0,-12,11+extra,color)
			stroke(0,-12,0,-18,9+extra,color)
		else:
			dot(0,0,13+extra*.5,color)
			for i in 3: stroke(-9+9*i,-3,-12+12*i,-14-4*(i%2),8+extra,color)
			stroke(-9,6,-18,-2,9+extra,color)
	stroke(-7,15,7,15,5,AMBER)
	draw_set_transform(Vector2.ZERO)

func head(at:Vector2,id:int,k:float):
	draw_set_transform(at,0,Vector2.ONE*k)
	# Dome, jelly, two aerials and the orange collar, as on the model.
	for side in [-1,1]:
		stroke(side*31,8,side*34,-24,3,INK)
		dot(side*34,-26,7,INK)
		dot(side*34,-26,5,WHITE)
		dot(side*34,-26,2.4,AMBER)
	dot(0,0,32,INK)
	dot(0,0,29.5,Color("cdeef5"))
	dot(0,0,28,LENS)
	dot(0,4,23,Color("f2891c"))
	dot(0,2,22.5,Color("ffc02e"))
	draw_rect(Rect2(-30,20,60,14),INK)
	stroke(-28,24,28,24,12,INK)
	stroke(-28,24,28,24,7,Color("ee6a2b"))
	arc_at(0,0,25,3.7,4.5,3,Color("e9ffff"))
	var tilted:=id in [2,4,8,9]
	for side in [-1,1]:
		var x:int=side*11
		dot(side*16,8,3.6,Color("ff5fb8"))
		if id==1:
			stroke(x+side*4,-4,x-side*3,0,3,INK)
			stroke(x-side*3,0,x+side*4,4,3,INK)
		elif id in [3,5,7,11,Kit.DANCE]:
			arc_at(x,3,5,PI+.15,TAU-.15,3,INK)
		else:
			dot(x,1,4,INK)
			dot(x-1.2,-.6,1.3,WHITE)
		if tilted:
			var tilt:int=3 if id==4 else -3
			stroke(x-side*4,-8+tilt,x+side*4,-8-tilt,2.6,INK)
	if id in [2,8,9]:
		arc_at(0,15,5,3.76,5.67,3,INK)
		if id==2: dot(12,8,3.2,Color("54bfff"))
	elif id in [1,3,Kit.DANCE]:
		dot(0,9,6,INK)
		dot(0,12,3,Color("ff6b76"))
		stroke(-3.6,5.6,3.6,5.6,2.6,WHITE)
	elif id in [4,10]:
		stroke(-4,11,4,11,6,INK)
		stroke(-3,11,3,11,3,WHITE)
	else: arc_at(0,5,5,.5,PI-.5,2.6,INK)
	if id in [3,Kit.DANCE]:
		for x in [-1,1]:
			stroke(43*x,-15,43*x,-3,3,AMBER)
			stroke(37*x,-9,49*x,-9,3,AMBER)
	if id==Kit.DANCE:
		for x in [-1,1]:
			var y:int=6*x
			stroke(41*x,20+y,41*x,6+y,3,TEAL)
			stroke(41*x,6+y,48*x,9+y,3,TEAL)
			dot(39*x,20+y,4,TEAL)
	draw_set_transform(Vector2.ZERO)
	match id:
		5,6,7,8,9:
			var p:Vector2=[Vector2(31,-4),Vector2(21,-13),Vector2(25,11),Vector2(25,11),Vector2(3,4)][id-5]
			hand(at+p*k,[.38,-1.12,-.16,PI,.36][id-5],k*.88,id==7 or id==8)
			if id==5: arc_at(at.x+29*k,at.y-6*k,24*k,-.85,.13,3*k,TEAL)
		10,11:
			for side in [-1,1]:
				hand(at+Vector2(side*(24 if id==10 else 14),11 if id==10 else 2)*k,side*(.21 if id==10 else -.58),.8*k)
			if id==11: stroke(at.x,at.y-35*k,at.x,at.y-25*k,4*k,AMBER)

func item(at:Vector2,id:int):
	if id==0:
		hand(at,-.34,.9)
		return
	draw_set_transform(at,0,Vector2.ONE)
	match id:
		1:
			stroke(-13,13,9,-9,10,WHITE)
			stroke(-11,11,-3,3,5,AMBER)
			arc_at(10,-10,9,-.08,4.73,6,WHITE)
		2:
			stroke(-12,18,-12,-18,3.5,WHITE)
			draw_colored_polygon(PackedVector2Array([Vector2(-10,-16),Vector2(3,-18),Vector2(18,-12),Vector2(18,6),Vector2(3,0),Vector2(-10,2)]),AMBER)
			dot(3,-8,4,WHITE)
		3:
			dot(0,1,16,Color("96cae5"))
			dot(-2,-2,14,WHITE)
			for pt in [Vector2(16,-12),Vector2(-16,14),Vector2(7,-18)]: draw_circle(pt,2,TEAL)
		4:
			stroke(-16,10,12,-5,9,WHITE)
			stroke(-4,4,12,-5,14,AMBER)
			stroke(9,-12,17,2,6,TEAL)
		5:
			dot(-11,9,9,Color("ff6c5a"))
			stroke(-4,5,7,-4,6,WHITE)
			draw_colored_polygon(PackedVector2Array([Vector2(0,3),Vector2(6,-18),Vector2(19,3)]),AMBER)
			stroke(6,-18,19,3,4,WHITE)
		6:
			stroke(-3,-6,-3,11,17,Color("ff5b4a"))
			stroke(-3,2,-3,7,14,WHITE)
			stroke(-3,-19,-3,-15,7,INK)
			stroke(-9,-20,5,-22,4,AMBER)
			stroke(1,-17,16,-14,4,WHITE)
			stroke(14,-14,18,-13,8,INK)
		7:
			for x in [-7,7]:
				stroke(x,18,x,-14,7,INK)
				stroke(x,18,x,-14,4.5,AMBER)
				stroke(x,-14,x+4,-20,5,AMBER)
				stroke(x-3,3,x+3,3,5,WHITE)
		_:
			stroke(-8,0,8,0,2,Color("cbe8eea0"))
			stroke(0,-8,0,8,2,Color("cbe8eea0"))
	draw_set_transform(Vector2.ZERO)

func radial(mid:Vector2,hover:int,seated:bool):
	var n:=Kit.MOVES.size()
	var active:=hover>=0 and not (hover==9 and seated)
	draw_circle(mid,290,Color("03131b56"))
	for i in n:
		var theta:float=-PI/2+TAU*i/n
		var d:=Vector2.from_angle(theta)
		var half:=PI/n-.009
		var lit:=i==hover
		var accent:=TEAL if not (i==9 and seated) else AMBER
		var radius:=276.+(growth*11 if lit else 0.)
		var points:=PackedVector2Array()
		for j in 17: points.append(mid+Vector2.from_angle(theta+half*(j/8.-1.))*radius)
		for j in 17: points.append(mid+Vector2.from_angle(theta+half*(1.-j/8.))*128)
		draw_colored_polygon(points,Color("0c777cc9") if lit else Color("071e2cac"))
		draw_arc(mid,radius,theta-half,theta+half,24,accent if lit else Color("d5ffff6a"),5 if lit else 1.6,true)
		var pos:Vector2=mid+d*(208+growth*5 if lit else 206)
		head(pos-Vector2(0,9),Kit.move_id(i),1.05 if lit else .85)
		text_at(pos+Vector2(0,34),Kit.MOVES[i] if i!=9 or not seated else "On foot",16,WHITE if lit else Color("ddedf4"))
	draw_circle(mid,118,Color("041b29d5"))
	draw_arc(mid,119,0,TAU,100,Color("9ceee488"),1.8,true)
	if hover>=0:
		head(mid-Vector2(0,42),Kit.move_id(hover),1.13)
		text_at(mid+Vector2(0,22),Kit.MOVES[hover],24)
		text_at(mid+Vector2(0,55),"RELEASE B" if active else "ON FOOT",14,TEAL if active else AMBER,true)
	else:
		text_at(mid-Vector2(0,10),"Gestures",27)
		text_at(mid+Vector2(0,25),"MOVE MOUSE",13,TEAL,true)

## The bead that follows the mouse around the hub.
func pointer(on:CanvasItem,mid:Vector2,mouse:Vector2):
	if mouse.length()<=36: return
	var at:=mid+mouse.normalized()*122
	on.draw_circle(at,8,INK)
	on.draw_circle(at,5,AMBER)

func hotbar(base:Vector2,row:Dictionary,tip:String):
	for i in row.bag.size():
		var lit:bool=i==row.slot
		var id:int=row.bag[i]
		var point:=base+Vector2((i-(row.bag.size()-1)*.5)*106+(-6 if i<4 else 6),-5 if lit else 0)
		var rect:=Rect2(point-Vector2(49,39),Vector2(98,78))
		draw_style_box(focus if lit else small,rect)
		draw_style_box(digit,Rect2(rect.position+Vector2(6,5),Vector2(20,21)))
		text_at(rect.position+Vector2(16,15),str(i+1),14,TEAL if lit else WHITE)
		item(point+Vector2(4,-9),id if i==0 or id else -1)
		text_at(point+Vector2(0,22),Kit.ITEMS[id] if i==0 or id else "Free",15 if id==6 else 16,WHITE if i==0 or id else Color("bcd7df"))
		if lit: stroke(point.x-15,point.y+39,point.x+15,point.y+39,4,TEAL)
	var w:=font.get_string_size(tip,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x+42
	draw_style_box(pill,Rect2(base-Vector2(w*.5,86),Vector2(w,34)))
	text_at(base-Vector2(0,69),tip,17)
