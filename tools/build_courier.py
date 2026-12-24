"""Writes data/courier.json, the Courier: two stages, four solid boosters, a port on the nose.
python3 tools/build_courier.py [dock|fairing|chute]"""
import json,math,os,sys
NOSE=sys.argv[1] if len(sys.argv)>1 else "dock"
nh={"dock":.6,"fairing":1.2,"chute":.42}[NOSE]
P=[];u=[0]
def add(id,x,y,z,turn=0.,stage=0,stop=-1):
    u[0]+=1; P.append([id,round(x,5),round(y,5),round(z,5),float(turn),u[0],100,stage,stop])
y=0
def st(id,h,**k):
    global y
    add(id,0,round(y+h/2,4),0,**k); y=round(y+h,4)
NL=3
st("heavy",1.5,stop=2)
for i in range(NL): st("wide",2.4)
low=y
st("wide_ring",.26,stage=2); e0=y
st("heavy",1.5,stage=2); 
st("wide",2.4); top=y; st("adapter",1.4); st("cargo",1.7); cg=y; st("capsule",1.24); st(NOSE,nh)
def ring(id,r,yy,turns,**k):
    for t in turns:
        a=t*math.pi/2; add(id,r*math.cos(a),yy,-r*math.sin(a),turn=t,**k)
# boosters
ring("ejector",1.05+.14,2.6,(0,1,2,3),stage=1)
ring("booster",1.05+.28+.66,2.9,(0,1,2,3))
ring("leg",1.31,e0+1.545,(0,1,2,3))
for yy in (e0+2.5,): ring("crew_rail",1.05+.085,yy,(.5,2.5))
for k in range(3): ring("ladder",1.135,e0+1.6+.95*k,(3.5,))
ring("side_chute",.93,cg-.85,(.5,2.5))
for k in range(3): ring("ladder",.775,top+1.4+.48+.95*k,(3.5,))
json.dump({"bottom_first":True,"version":2,"stages":3,"parts":P},open(os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","data","courier.json"),"w",newline="\n"),separators=(",",":"))
