"""compose.py FRAMES_DIR OUT.mp4 [--logo] [--stills b,b,..]  : cuts, transitions, grade, letterbox, sound."""
import cv2,numpy as np,glob,sys,subprocess,os
sys.path.insert(0,'/tmp/cut')
from plan import *
D,OUT=sys.argv[1],sys.argv[2]; LOGO='--logo' in sys.argv
STILL=[int(x) for x in sys.argv[sys.argv.index('--stills')+1].split(',')] if '--stills' in sys.argv else None
W,H=1920,816
files={n:sorted(glob.glob(f'{D}/{n}/*.jpg')) for n,*_ in PLAN}
clip={n:(fr(a),fr(b),o,ex,sa) for n,a,b,o,ex,sa in PLAN}; order=[p[0] for p in PLAN]
cache={}
yy,xx=np.mgrid[0:H,0:W].astype(np.float32); rad=np.sqrt(((xx-W/2)/(W/2))**2*.75+((yy-H/2)/(H/2))**2*.42)
VIG=np.clip(1.0-.34*np.clip(rad-.45,0,None)**1.6,0,1)[:,:,None]
rng=np.random.default_rng(1); GRAIN=[cv2.GaussianBlur(rng.normal(0,1,(H,W)).astype(np.float32),(0,0),.8)[:,:,None]*4.2 for _ in range(6)]
SM=lambda a,b,x: (lambda t:t*t*(3-2*t))(min(1,max(0,(x-a)/(b-a))))
def raw(n,f):
    fs=files[n]; i=min(max(f-clip[n][0]+clip[n][2],FIRST.get(n,0)),len(fs)-1)
    k=(n,i)
    if k not in cache:
        if len(cache)>8: cache.pop(next(iter(cache)))
        im=cv2.imread(fs[i])
        if im.shape[:2]!=(H,W): im=cv2.resize(im,(W,H),interpolation=cv2.INTER_AREA)
        cache[k]=im
    return cache[k]
def cam(im,z=1.,x=0.,y=0.,rot=0.,cx=.5,cy=.5):
    if z==1. and not x and not y and not rot: return im
    M=cv2.getRotationMatrix2D((cx*W,cy*H),rot,z); M[0,2]+=x+(.5-cx)*W*(1-1/z)*0; M[1,2]+=y
    return cv2.warpAffine(im,M,(W,H),flags=cv2.INTER_LINEAR,borderMode=cv2.BORDER_REFLECT_101)
def shot(n,f):
    """One graded picture, float 0..255 BGR."""
    a,b,o,ex,sa=clip[n]; im=raw(n,f); k=f-a; left=b-f
    z,x,y,rot=1.,0.,0.,0.
    if n in('liftoff','touchdown','crash','inferno') and k<9 and n!='crash': q=(1-k/9)**2; z=1+.07*q; x=rng.normal(0,16)*q; y=rng.normal(0,12)*q
    if n=='crash': q=np.exp(-max(0,k-1)/7); z=1.42+.10*q; x=rng.normal(0,26)*q; y=rng.normal(0,20)*q
    if n in('dance','arcade','cockpit','steps','lava') and k<6: z=1+.055*(1-k/6)**2       # beat punch
    if n=='vista' and left<=15: q=SM(0,1,1-(left-1)/15); z=1+2.4*q**2; 
    im=cam(im,z,x,y,rot,*((.0,.457) if n=='vista' and left<=15 else (.58,.62) if n=='crash' else (.5,.5)))
    v=im.astype(np.float32)
    # bloom
    s=cv2.resize(im,(W//4,H//4),interpolation=cv2.INTER_AREA); hi=cv2.subtract(s,(176,176,176,0)); hi=cv2.GaussianBlur(hi,(0,0),9); v+=cv2.resize(hi,(W,H)).astype(np.float32)*.55
    v*=ex*VIG
    if n=='wake':
        t=k/FPS; lamp=.13+.87*max(SM(.40,.44,t)*(1-SM(.47,.50,t))*.6,SM(.55,.60,t)*(1-SM(.62,.65,t))*.75,SM(.70,.78,t)); v*=np.array([1-.0*(1-lamp),lamp**.94,lamp**1.08],np.float32)*(lamp if lamp<1 else 1)**.12 if lamp<1 else 1
        if lamp<1: v[:,:,0]*=lamp**.72
    if n=='inferno': v*=np.array([.62,.86,1.12],np.float32)*(1+.07*np.sin(f*2.4))
    g=v@np.array([.114,.587,.299],np.float32); v=g[:,:,None]+(v-g[:,:,None])*sa
    # soft S curve, cool shadows, warm lights
    u=np.clip(v/255,0,1.25); u=np.where(u<1,u*u*(3-2*u)*.30+u*.70,1.); lum=np.clip(g/255,0,1)[:,:,None]
    u+=np.array([.020,.004,-.012],np.float32)*(1-lum)**2*.8+np.array([-.016,.002,.016],np.float32)*lum**2
    return u*255
def whip(n1,n2,f,c,d=1,half=5,vert=False):
    """Fast pan between two shots around frame c."""
    u=(f-(c-half)+.5)/(2*half); e=SM(0,1,u); v=shot(n1,f) if u<.5 else shot(n2,f)
    L=(H if vert else W); off=int(L*(e if u<.5 else e-1)*d*1.0); spd=abs(6*u*(1-u))/1.5
    v=np.roll(v,-off,axis=0 if vert else 1); k=max(1,int(L*.17*spd)); return cv2.blur(v,(1,k) if vert else (k,1))
def zoomcut(n1,n2,f,c,half=5):
    u=(f-(c-half)+.5)/(2*half); a=u<.5; v=shot(n1 if a else n2,f); q=(u*2)**2 if a else (2-2*u)**2
    z=1+.9*q if a else 1+.45*q; acc=np.zeros_like(v); m=6
    for j in range(m): acc+=cam(v,z*(1+.05*q*j))
    return acc/m
TR={}   # frame -> function
def add(c,half,fn):
    for f in range(c-half,c+half): TR[f]=(fn,c,half)
C=lambda n:clip[n][0]
def dissolve(n1,n2,glow=0.):
    def fn(f,c,h): u=SM(0,1,(f-(c-h)+.5)/(2*h)); return shot(n1,f)*(1-u)+shot(n2,f)*u+glow*255*np.sin(np.pi*u)
    return fn
add(C('climb'),5,lambda f,c,h:whip('cockpit','climb',f,c,1,h))
add(C('volcano'),6,lambda f,c,h:whip('climb','volcano',f,c,1,h,True))
add(C('stage'),5,lambda f,c,h:whip('lava','stage',f,c,-1,h))
add(C('aurora'),5,lambda f,c,h:zoomcut('stage','aurora',f,c,h))
add(C('dance'),5,lambda f,c,h:whip('aurora','dance',f,c,1,h))
add(C('tether'),4,dissolve('vista','tether'))
add(C('orbiting'),7,dissolve('tether','orbiting'))
add(C('fog'),9,dissolve('orbiting','fog'))
add(C('ice'),6,lambda f,c,h:whip('fog','ice',f,c,1,h,True))
add(C('finale'),7,dissolve('crash','finale',.55))
FLASH={C('liftoff'):(1.,.96,.86,10,1.0),C('lava'):(1.,.62,.25,7,.45),C('touchdown'):(.80,.95,1.,10,.95),C('aurora')+16:(.55,.95,1.,9,.25),C('crash')+1:(1.,.85,.55,8,.85),C('arcade'):(1.,.6,.9,4,.22),C('steps'):(.9,.97,1.,5,.25)}
logo=cv2.imread('/root/chubz/assets/brand/logo.png',cv2.IMREAD_UNCHANGED)
def picture(f):
    n=next(p for p in order if clip[p][0]<=f<clip[p][1])
    v=TR[f][0](f,TR[f][1],TR[f][2]) if f in TR else shot(n,f)
    for c,(r,g,b,d,k) in FLASH.items():
        if 0<=f-c<d: q=(1-(f-c)/d)**1.8*k; v=v*(1-q)+np.array([b,g,r],np.float32)*255*q
    v=v*SM(0,26,f+1)
    if f>TOTAL-34: v=v*(1-SM(TOTAL-34,TOTAL-4,f))
    v=v+GRAIN[f%6]*(.35+.65*np.clip(v.mean(2,keepdims=True)/90,0,1))
    out=np.zeros((1080,1920,3),np.uint8); out[132:948]=np.clip(v,0,255).astype(np.uint8); return out
def endcard(k,n):
    out=np.zeros((1080,1920,3),np.float32); h=330; w=int(logo.shape[1]*h/logo.shape[0]); s=1+.03*k/n; L=cv2.resize(logo,(int(w*s),int(h*s)),interpolation=cv2.INTER_AREA).astype(np.float32)
    y,x=(1080-L.shape[0])//2,(1920-L.shape[1])//2; a=(L[:,:,3:]/255 if L.shape[2]==4 else 1)*SM(0,14,k)*(1-SM(n-14,n-1,k)); out[y:y+L.shape[0],x:x+L.shape[1]]=L[:,:,:3]*a
    return out.astype(np.uint8)
if STILL is not None:
    for f in STILL: cv2.imwrite(f'/tmp/cut/still_{f:04d}.jpg',cv2.resize(picture(f),(960,540),interpolation=cv2.INTER_AREA))
    sys.exit()
tmp=OUT+'.part.mp4'
p=subprocess.Popen(f'ffmpeg -y -v error -f rawvideo -pix_fmt bgr24 -s 1920x1080 -r {FPS} -i - -i /tmp/cut/mix.wav -map 0:v -map 1:a -c:v libx264 -preset medium -crf 17 -pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:a aac -b:a 256k -movflags +faststart {tmp}',shell=True,stdin=subprocess.PIPE)
for f in range(TOTAL): p.stdin.write(picture(f).tobytes())
if LOGO:
    for k in range(66): p.stdin.write(endcard(k,66).tobytes())
p.stdin.close(); assert p.wait()==0; os.replace(tmp,OUT); print('ok',OUT)
