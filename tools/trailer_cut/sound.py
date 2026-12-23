import numpy as np,subprocess,sys
from scipy.signal import butter,sosfilt,fftconvolve
sys.path.insert(0,'/tmp/cut')
from plan import *
SR=48000; N=int((72*B+.4)*SR); rng=np.random.default_rng(4)
A='/root/chubz/assets/'
def load(p,ss=0,t=None):
    c=f'ffmpeg -v error -ss {ss} -i {A}{p} '+(f'-t {t} ' if t else '')+'-ac 2 -ar 48000 -f f32le -'
    return np.frombuffer(subprocess.run(c,shell=True,capture_output=True).stdout,np.float32).reshape(-1,2).astype(np.float64)
def filt(x,lo=None,hi=None,o=2):
    if lo: x=sosfilt(butter(o,lo,'hp',fs=SR,output='sos'),x,axis=0)
    if hi: x=sosfilt(butter(o,hi,'lp',fs=SR,output='sos'),x,axis=0)
    return x
mix=dict(music=np.zeros((N,2)),drum=np.zeros((N,2)),fx=np.zeros((N,2)))
def put(bus,x,t,g=1.,pan=0.):
    if x.ndim==1: x=np.stack([x,x],1)
    i=int(t*SR); 
    if i<0: x=x[-i:]; i=0
    n=min(len(x),N-i)
    if n>0: mix[bus][i:i+n]+=x[:n]*g*np.array([1-max(0,pan),1+min(0,pan)])
T=lambda b:b*B
tt=lambda d:np.arange(int(d*SR))/SR
env=lambda n,a,r:np.minimum(1,np.arange(n)/max(1,a*SR))*np.minimum(1,(n-np.arange(n))/max(1,r*SR))
def boom(d=1.6,f0=95,f1=34,k=3.2):
    t=tt(d); f=f1+(f0-f1)*np.exp(-t*14); p=2*np.pi*np.cumsum(f)/SR
    x=np.sin(p)*np.exp(-t*k)+.25*np.sin(2*p)*np.exp(-t*7)
    c=filt(rng.standard_normal(len(t)),120,2600)*np.exp(-t*34)*.9
    return np.tanh(1.5*(x+c))
def tom(f=92,d=.55):
    t=tt(d); p=2*np.pi*np.cumsum(f*(1+.7*np.exp(-t*30)))/SR
    return np.tanh(1.3*(np.sin(p)*np.exp(-t*9)+.35*filt(rng.standard_normal(len(t)),300,5000)*np.exp(-t*55)))
def tick(d=.07):
    t=tt(d); return filt(rng.standard_normal(len(t)),5200)*np.exp(-t*75)
def clap(d=.35):
    t=tt(d); e=sum(np.exp(-np.maximum(0,t-s)*42)*(t>=s) for s in (0,.011,.023)); return filt(rng.standard_normal(len(t)),700,6500)*e*.35
def riser(d,lo=250,hi=7500):
    n=int(d*SR); x=rng.standard_normal((n,2)); out=np.zeros((n,2)); k=48
    for j in range(k):                       # sweep in slices
        a,b=int(j*n/k),int((j+1)*n/k); u=(j+.5)/k; f=lo*(hi/lo)**(u**1.4)
        s=max(0,a-2400); seg=filt(x[s:b],f*.6,min(f*1.7,20000)); w=np.minimum(1,np.arange(b-s)/2400)[:,None] if s else 1
        if s: out[s:a]*=(1-w[:a-s]); out[s:a]+=seg[:a-s]*w[:a-s]; out[a:b]=seg[a-s:]
        else: out[a:b]=seg[a-s:]
    u=np.linspace(0,1,n)[:,None]; return out*u**2.2
def whoosh(d=.55,f=1500):
    n=int(d*SR); t=np.linspace(-1,1,n); x=rng.standard_normal((n,2)); e=np.exp(-(t*2.6)**2)
    l=filt(x,f*.4,f*1.6); h=filt(x,f*1.6,f*4); return (l*e[:,None]+.6*h*(np.exp(-(t*4-.3)**2))[:,None])
def verb(x,d=2.2,g=.35,hi=5200):
    n=int(d*SR); ir=rng.standard_normal((n,2))*np.exp(-np.arange(n)/SR*(4.6/d))[:,None]; ir=filt(ir,180,hi); ir/=np.sqrt((ir**2).sum(0))
    if x.ndim==1: x=np.stack([x,x],1)
    return np.concatenate([x,np.zeros((n-1,2))])+g*np.stack([fftconvolve(x[:,c],ir[:,c]) for c in (0,1)],1)
def loop(x,d):
    k=int(d*SR); return np.tile(x,(k//len(x)+1,1))[:k]
def sect(x,a,b,g,fa=.06,fb=.12,bus='fx'):
    n=int((b-a)*SR); y=loop(x,b-a)[:n]*env(n,fa,fb)[:,None]; put(bus,y,a,g)
def noise(lo,hi,d): return filt(rng.standard_normal((int(d*SR),2)),lo,hi)
# ---- music
m=load('music/deep_major.ogg',143.104,40.26); m*=1.55
n=len(m); t=np.arange(n)/SR
g=np.interp(t,[0,.6,T(15.8),T(16),T(42.5),T(44),T(55),T(56),T(70),T(72)],[.6,1.35,1.5,1.0,1.0,1.45,1.6,1.05,1.05,.0])
put('music',m*g[:,None],0)
# a brighter layer of the owner's own ascent track would clash in tempo, so the lift comes from drums
# ---- drums
put('drum',verb(boom(2.4,70,30,2.),3.,.5),T(0)+.05,.45)
for b in (6,10,13): put('drum',verb(boom(1.8,80,32,2.6),2.6,.4),T(b),.55)
for k in range(12): put('drum',tom(70+4*k),T(13+k*.25),.10+.035*k,(-1)**k*.3)
put('fx',riser(T(4)),T(12),.42)
def groove(a,b,lvl=1.):
    k=0
    for i in range(int((b-a)*4)):
        q=a+i*.25; s=i%16
        if s in (0,): put('drum',boom(1.1,105,38,4.2),T(q),.85*lvl)
        elif s in (6,10): put('drum',boom(.8,95,42,6),T(q),.6*lvl)
        if s in (4,12): put('drum',verb(clap(),.9,.35),T(q),.62*lvl); put('drum',tom(120),T(q),.45*lvl)
        if s in (3,7,11,14,15): put('drum',tom([88,104,78,96,112][(3,7,11,14,15).index(s)]),T(q),.34*lvl,.35*(-1)**s)
        put('drum',tick(),T(q),(.13 if i%2 else .20)*lvl,.4*(-1)**i)
groove(16,42); groove(56,65)
for k in range(8): put('drum',tom(80+9*k),T(41+k*.25),.22+.03*k,(-1)**k*.4)
put('drum',verb(boom(3.,110,28,1.7),3.4,.55),T(16),1.15); put('drum',verb(boom(3.,110,28,1.7),3.4,.55),T(56),1.15)
put('fx',riser(T(3.5)),T(52.5),.40)
for b in (43,48,50.5): put('drum',verb(boom(2.,62,30,2.2),3.,.6),T(b),.42)
for b in (65,69): put('drum',verb(boom(2.2,85,32,2.2),3.,.5),T(b),.7)
for i in range(16): put('drum',tick(),T(65+i*.25),.12*(1-i/18),.4*(-1)**i)
put('drum',verb(boom(3.2,75,27,1.6),3.6,.6),T(71.6),.8)
# ---- picture sounds
heavy=load('sound/burn_heavy.ogg'); start=load('sound/burn_start.ogg'); stop=load('sound/burn_stop.ogg')
hum=load('sound/aurora_hum.ogg'); ion=pulse=filt(hum,900)
sect(noise(30,160,4),0,T(6),.10,1.2,.5)
for q,v in ((.42,.5),(.55,.35),(.70,.6)):   # lamps coming on
    c=filt(rng.standard_normal(int(.03*SR)),1800,7000)*np.exp(-tt(.03)*160); put('fx',verb(c,.5,.3),T(6)+q,v)
sect(noise(300,3200,4),T(10),T(13.1),.05,.2,.2)
put('fx',start,T(16)-.18,1.1); sect(heavy,T(16),T(24.6),1.05,.05,.3); sect(noise(24,95,6),T(16),T(24.6),1.0,.02,.4)
rattle=filt(np.repeat(rng.standard_normal(int(T(1.6)*46)+2),SR//46)[:int(T(1.5)*SR)]*rng.standard_normal(int(T(1.5)*SR)),900,4200); put('fx',rattle,T(20),.10)
sect(noise(28,240,6),T(24.5),T(31),.55,.15,.2)
bub=np.zeros(int(T(6.5)*SR))
for _ in range(34):
    q=rng.uniform(0,T(6.2)); f=rng.uniform(70,210); t2=tt(.16); x=np.sin(2*np.pi*f*(1+t2*3)*t2)*np.sin(np.pi*t2/.16); i=int(q*SR); bub[i:i+len(x)]+=x[:len(bub)-i]*rng.uniform(.2,.7)
put('fx',bub,T(24.5),.22)
sect(heavy,T(31),T(31)+.85,.7,.04,.05)
c=verb(np.concatenate([boom(.5,220,70,12)]),1.2,.5); put('fx',c,T(31)+.80,.9); put('fx',stop,T(31)+.82,.7)
sect(hum,T(34)+.60,T(37.05),1.0,.05,.2); sect(ion,T(34)+.60,T(37.05),.7,.05,.2); sect(pulse,T(34)+.60,T(37.05),.6)
for k,b in enumerate(np.arange(37,41,.5)):  # arcade blips
    t2=tt(.11); f=[523,659,784,1047,880,784,659,988][k%8]; put('fx',verb(np.sign(np.sin(2*np.pi*f*t2))*np.exp(-t2*26)*.35,.4,.25),T(b),.16,.3*(-1)**k)
sect(filt(hum,None,300),T(43),T(50.6),.30,.6,.8)
for q in (43.6,45.9,48.4):                  # breath inside the helmet
    t2=tt(1.0); put('fx',filt(rng.standard_normal(len(t2)),500,1800)*np.sin(np.pi*t2/1.0)**2,T(q),.075)
sect(pulse,T(50.5),T(54),.35,.6,.4); sect(ion,T(50.5),T(56),.30,.6,.3)
wind=noise(260,1500,8)*(1+.5*np.sin(np.arange(8*SR)/SR*2.1))[:,None]; sect(wind,T(54),T(62),.12,.3,.3); sect(wind,T(65),T(72),.13,.5,1.5)
sect(hum,T(54),T(56)+2.0,1.0,.1,.12); sect(ion,T(56),T(56)+2.0,.7,.02,.1); sect(noise(26,120,4),T(56),T(56)+2.1,.8,.02,.25)
put('fx',boom(.8,90,36,6),T(56)+2.0,.8)
for k in range(5):
    q=.10+k*.2167; x=filt(rng.standard_normal(int(.16*SR)),900,5200)*np.exp(-tt(.16)*24); put('fx',x,T(60)+q,.22,.2*(-1)**k)
sect(noise(180,2600,2),T(62),T(63),.40,.02,.05); sect(noise(30,140,2),T(62),T(63.1),.8,.02,.05)
hit=T(63)+.03
t2=tt(2.6); ex=np.tanh(2.2*(filt(rng.standard_normal((len(t2),2)),30,1500)*np.exp(-t2*2.6)[:,None]*1.7+np.sin(2*np.pi*np.cumsum(30+70*np.exp(-t2*9))/SR)[:,None]*np.exp(-t2*2.2)[:,None]))
put('fx',verb(ex,1.8,.3),hit,.95)
for k in range(7):
    q=hit+.25+k*.13+rng.uniform(0,.06); f=rng.uniform(420,1500); t3=tt(.4); put('fx',(np.sin(2*np.pi*f*t3)+.6*np.sin(2*np.pi*f*2.76*t3))*np.exp(-t3*13),q,.09,rng.uniform(-.7,.7))
for b,f in ((21.5,1500),(24.5,1300),(31,1700),(34,1200),(37,1900),(39.5,2200),(43,900),(54,1000)): put('fx',whoosh(.6,f),T(b)-.33,.34)
# ---- glue
duck=np.ones(N); lev=np.abs(filt(mix['drum'].mean(1),None,14)); duck=1-np.clip(lev*2.2,0,.28)
out=mix['music']*duck[:,None]*.95+mix['drum']*.52+mix['fx']*.42
out=filt(out,24); out=np.tanh(out*1.05)
f=int(1.0*SR); out[-f:]*=np.linspace(1,0,f)[:,None]**1.5
out/=np.abs(out).max()/.94
import scipy.io.wavfile as w
w.write('/tmp/cut/mix.wav',SR,(out*32767).astype(np.int16))
for k,v in mix.items(): print(k,'rms',[round(20*np.log10(np.sqrt((v[int(T(a)*SR):int(T(b)*SR)]**2).mean())+1e-6)) for a,b in ((0,6),(6,16),(16,24),(24,43),(43,56),(56,65),(65,72))])
