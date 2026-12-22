"""Original 16-beat loop for the Buddy Bop dance (126 BPM). numpy + ffmpeg."""
import subprocess
from pathlib import Path
import numpy as np
from scipy.signal import butter, sosfilt
SR = 44100
BEAT = 60/126
N = int(round(16*BEAT*SR))
out = np.zeros((N*2, 2))
rng = np.random.default_rng(34)
hz = lambda m: 440*2**((m-69)/12)


def put(at, sig, gain, pan=0.):
    i = int(at*BEAT*SR)
    s = np.stack([sig*gain*(1-max(0, pan)), sig*gain*(1+min(0, pan))], 1)
    out[i:i+len(s)] += s[:len(out)-i]


def t(sec):
    return np.arange(int(sec*SR))/SR


def lp(x, f, kind="low"):
    return sosfilt(butter(2, f, kind, fs=SR, output="sos"), x)


def kick():
    x = t(.28)
    return np.sin(2*np.pi*(48*x+22*(1-np.exp(-x*26))*.9))*np.exp(-x*13)


def clap():
    x = t(.22)
    e = sum(np.exp(-np.clip(x-d, 0, 9)*70)*(x >= d) for d in (0, .011, .023))+.6*np.exp(-x*22)
    return lp(rng.normal(size=len(x)), [900, 5200], "band")*e


def hat(d):
    x = t(d)
    return lp(rng.normal(size=len(x)), 7500, "high")*np.exp(-x*(5/d))


def bass(m, d):
    x = t(d)
    f = hz(m)
    saw = sum(np.sin(2*np.pi*f*k*x)/k*np.exp(-x*(2+k*2.2)) for k in range(1, 12))
    return np.tanh(saw*1.5)*np.minimum(1, x*300)*np.minimum(1, (d-x)*90)


def pluck(m, d):
    # Rubber-band lead: a square with a quick pitch bounce.
    x = t(d)
    f = hz(m)*(1+.035*np.exp(-x*28)*np.sin(x*90))
    ph = 2*np.pi*np.cumsum(f)/SR
    return (np.sin(ph)+.38*np.sin(3*ph)*np.exp(-x*14)+.16*np.sin(5*ph)*np.exp(-x*24))*np.exp(-x*7)*np.minimum(1, x*400)


for b in range(16):
    if b < 15:
        put(b, kick(), .85)
    if b % 2:
        put(b, clap(), .34)
    for k in (.5,):
        put(b+k, hat(.09), .16, .25)
    for k in (.25, .75):
        put(b+k, hat(.03), .08, -.3)
line = [(0, 38), (.75, 38), (1.5, 41), (2, 43), (2.75, 45), (3.5, 43)]
for bar, shift in enumerate((0, 0, -4, -2)):
    for b, m in line:
        put(bar*4+b, bass(m+shift, .30), .30)
hook = [(0, 74), (.5, 77), (1, 79), (1.75, 77), (2.5, 74), (3, 72), (3.5, 74),
        (4, 74), (4.5, 77), (5, 81), (5.75, 79), (6.5, 77), (7, 79), (7.5, 77)]
for b, m in hook:
    put(b, pluck(m, .32), .22, .15)
for i in range(16):       # windmill: a rising ripple
    put(8+i*.25, pluck([70, 74, 77, 82][i % 4]+(i//8)*2, .20), .16, .5*np.sin(i*.8))
for i, m in enumerate((72, 69, 65)):
    for k in (0, .5):
        put(12+i+k, pluck(m, .22), .24)
for i in range(8):
    put(15+i*.09, pluck(65+i*3, .18), .17)
put(15.72, kick(), .8)
loop = out[:N]+out[N:]
loop = np.tanh(loop*1.05)
loop *= .5/np.abs(loop).max()
path = Path(__file__).resolve().parents[1]/"assets/music/buddy_bop.ogg"
p = subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", "-", "-c:a", "libvorbis", "-q:a", "5", str(path)], input=loop.astype(np.float32).tobytes())
print(path.stat().st_size, N/SR)
