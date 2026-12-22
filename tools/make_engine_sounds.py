"""Engine sounds, all synthesised: python3 tools/make_engine_sounds.py [only,names]
Needs numpy, scipy and ffmpeg. Writes assets/sound/*.ogg and prints peak, RMS, loop seam.
Loops are periodic by construction: every partial fits the loop a whole number of
times and noise is shaped in the spectrum of the loop itself."""
import subprocess, sys
from pathlib import Path
import numpy as np
from scipy.signal import fftconvolve

RATE = 44100
OUT = Path(__file__).resolve().parents[1]/"assets/sound"
rng = np.random.default_rng(40)
TAU = 2*np.pi


def clock(seconds): return np.arange(int(seconds*RATE))/RATE


def noise(n, shape):
    """Circular noise: `shape` maps frequency to amplitude."""
    f = np.fft.rfftfreq(n, 1/RATE)
    s = shape(np.maximum(f, 1.))*np.exp(1j*rng.uniform(0, TAU, len(f)))
    s[0] = 0
    x = np.fft.irfft(s, n)
    return x/np.std(x)


def band(lo, hi, slope=2):
    return lambda f: 1/np.sqrt((1+(lo/f)**(2*slope))*(1+(f/hi)**(2*slope)))


def wobble(n, rate, depth):
    """Slow circular random curve around 1."""
    return 1+depth*noise(n, band(rate*.3, rate, 3))


def tone(t, hz, phase=0., bend=0.):
    """A partial moved to the nearest whole number of turns in the loop."""
    T = len(t)/RATE
    return np.sin(TAU*round(hz*T)/T*t+phase+bend)


def turns(t, hz):
    T = len(t)/RATE
    return round(hz*T)/T


def ring(x, kernel):
    """Circular convolution, so that tails run over the loop point."""
    k = np.zeros(len(x))
    k[:len(kernel)] = kernel[:len(x)]
    return np.fft.irfft(np.fft.rfft(x)*np.fft.rfft(k), len(x))


def crackle(n, per_second, lo, hi, tail, spread=1.1):
    """Pops of torn exhaust: random impulses with steep fronts."""
    x = np.zeros(n)
    count = int(per_second*n/RATE)
    np.add.at(x, rng.integers(0, n, count), rng.exponential(1., count)**spread*rng.choice([-1, 1], count, p=[.3, .7]))
    t = clock(tail*6)
    k = np.exp(-t/tail)*(1-np.exp(-t/.0002))
    y = np.fft.irfft(np.fft.rfft(ring(x, k))*band(lo, hi)(np.maximum(np.fft.rfftfreq(n, 1/RATE), 1.)), n)
    return y/np.std(y)


def soft(x, drive=1.): return np.tanh(x*drive)/np.tanh(drive)


def stereo(mid, side=None, width=.3):
    side = np.zeros_like(mid) if side is None else side
    return np.stack([mid+width*side, mid-width*side], 1)


# --- chemical engines -------------------------------------------------------------

def burn(seconds, low, high, pops, pop_level, throb, rasp):
    n = len(clock(seconds))
    t = clock(seconds)
    body = noise(n, lambda f: band(low, low*4.5, 2)(f)*(low/f)**.35)
    roar = noise(n, lambda f: band(low*3, high, 1.5)(f)*(low*3/f)**.6)
    air = noise(n, lambda f: band(high, 7500, 1.5)(f))
    surge = wobble(n, 5., .16)*wobble(n, 17., .12)
    chug = 1+throb*tone(t, 11.)*tone(t, 2.6, 1.)
    drone = tone(t, low*1.02)+.6*tone(t, low*1.51, .7)+.35*tone(t, low*2.03, 2.)
    x = (.62*body+.5*roar*wobble(n, 26., .22))*surge*chug+.055*air*surge+.2*drone*wobble(n, 3., .3)
    x = soft(x/np.std(x)*.4*rasp)/.4
    x += pop_level*crackle(n, pops, 180, 3600, .0035)*wobble(n, 7., .3)
    x = soft(x*.22)
    wide = noise(n, lambda f: band(low*4, high*2, 1.5)(f)*(low*4/f)**.5)
    return stereo(x, wide*np.std(x), .28)


def burn_light(): return burn(5., 62, 1150, 60, .42, .06, 1.)
def burn_heavy(): return burn(6., 34, 760, 36, .5, .1, 1.05)
def burn_solid(): return burn(5., 44, 1500, 90, .75, .05, 1.35)


def burn_start():
    t = clock(1.7)
    n = len(t)
    hiss = noise(n, band(900, 5200))*np.clip(t/.05, 0, 1)*np.exp(-np.maximum(t-.1, 0)*9)*.16
    hit = np.maximum(t-.11, 0)
    on = (t > .11)
    thump = np.sin(TAU*(38*hit+26*(1-np.exp(-hit*9))/9*1.6))*np.exp(-3.6*hit)*(1-np.exp(-hit*55))*on
    blast = noise(n, lambda f: band(45, 900, 1.5)(f)*(60/f)**.4)*np.exp(-2.8*hit)*(1-np.exp(-hit*30))*on
    pops = crackle(n, 80, 200, 3000, .004)*np.exp(-3.5*hit)*on
    x = soft(.62*thump+.42*blast+.1*pops+hiss, 1.1)
    return stereo(x*np.clip((1.7-t)/.35, 0, 1), blast*np.clip((1.7-t)/.35, 0, 1), .1)


def burn_stop():
    t = clock(1.5)
    n = len(t)
    low = noise(n, lambda f: band(35, 420, 1.5)(f)*(50/f)**.4)*np.exp(-4.2*t)
    puff = noise(n, band(300, 2400))*np.exp(-9*np.abs(t-.1))*.18
    flutter = crackle(n, 34, 90, 1400, .009)*np.exp(-3.4*t)*.2
    x = soft(.5*low+puff+flutter)*np.clip(t/.05, 0, 1)*np.clip((1.5-t)/.4, 0, 1)
    return stereo(x, low, .1)


# --- E-40 Aurora ------------------------------------------------------------------

def clack(t, at, pitch=1., weight=1.):
    """A relay: contact tick, armature ring, then the housing."""
    s = np.maximum(t-at, 0)
    on = t >= at
    x = .5*noise(len(t), band(1800, 8000))*np.exp(-s*520)
    for hz, level, fall in [(2310, .42, 95), (3480, .24, 130), (1290, .36, 70), (640, .3, 48), (172, .7*weight, 34)]:
        x = x+level*np.sin(TAU*hz*pitch*s)*np.exp(-s*fall)
    return x*on*(1-np.exp(-s*6000))


SNAP = .42      # exhaust.gd fires its flash at the same moment


def aurora_start():
    t = clock(2.)
    n = len(t)
    x = 1.05*clack(t, .004)+.55*clack(t, .078, 1.31, .4)
    # Capacitors: a whine that climbs, with its octave and a wavering fifth.
    u = np.clip((t-.06)/(SNAP-.06), 0, 1)
    hz = 190*(2300/190)**(u**1.25)
    turn = TAU*np.cumsum(hz)/RATE
    env = u**1.3*np.exp(-np.maximum(t-SNAP, 0)*26)
    whine = (np.sin(turn+.9*np.sin(turn*2.))+.45*np.sin(turn*1.5+.8*np.sin(TAU*31*t))+.22*np.sin(turn*3.01))*env
    x += .17*whine
    s = np.maximum(t-SNAP, 0)
    on = t >= SNAP
    zap = noise(n, band(1500, 9000))*np.exp(-s*48)+.5*noise(n, band(400, 5000))*np.exp(-s*15)*(.5+.5*np.sign(np.sin(TAU*(140*s-60*s*s))))
    laser = np.sin(TAU*(3600*(1-np.exp(-s*24))/24+110*s))*np.exp(-s*11)
    boom = np.sin(TAU*(48*s+55*(1-np.exp(-s*20))/20))*np.exp(-s*4.6)*(1-np.exp(-s*400))
    halo = sum(np.sin(TAU*f*s+p)*np.exp(-s*d) for f, p, d in [(523, 0, 4.2), (787, 1, 4.8), (1181, 2, 5.6), (1773, .5, 6.8)])
    x += on*(.42*zap+.3*laser+.62*boom+.055*halo)
    side = on*noise(n, band(1200, 7000))*np.exp(-s*9)*.12+.05*np.sin(turn*1.007)*env
    fade = np.clip((2.-t)/.3, 0, 1)
    return stereo(soft(x*fade, 1.1), side*fade, 1.)


def aurora_hum():
    """Transformer-deep: near-unison pairs beat against each other."""
    t = clock(8.)
    n = len(t)
    x = np.zeros(n)
    for hz, level, split in [(49, .8, .5), (98, .55, .75), (147, .28, 1.), (196, .22, 1.25), (294, .12, 1.75), (392, .07, 2.5)]:
        x += level*(tone(t, hz)+.8*tone(t, hz+split, rng.uniform(0, TAU)))*.55
    growl = np.sin(TAU*turns(t, 98)*t+1.6*tone(t, 49.)+.7*tone(t, .5))
    x += .22*growl+.13*noise(n, lambda f: band(60, 380)(f)*(80/f)**.5)*wobble(n, 4., .3)
    y = .1*(tone(t, 196.5, 1.)-tone(t, 293.25, 2.))
    return stereo(soft(x*.75), y, .8)


def aurora_ion():
    """Shimmer: glassy inharmonic partials that drift in and out, over charged air."""
    t = clock(8.)
    n = len(t)
    x = np.zeros((n, 2))
    base = 311.
    for i, ratio in enumerate([1, 1.502, 2.004, 2.76, 3.51, 4.24, 5.43, 6.79, 8.21, 10.3]):
        for c in range(2):
            slow = np.clip(.5+.5*tone(t, .125*rng.integers(1, 8), rng.uniform(0, TAU)), 0, 1)**1.5
            fast = 1+.35*tone(t, 6.5+i*.875, rng.uniform(0, TAU))
            bend = (.8+.25*i)*tone(t, 3.25+.5*i, rng.uniform(0, TAU))*.5
            x[:, c] += .5/(1+i*.55)*slow*fast*tone(t, base*ratio+c*.625, rng.uniform(0, TAU), bend)
    # Neutron ticks: tiny pitched grains.
    for c in range(2):
        grains = np.zeros(n)
        np.add.at(grains, rng.integers(0, n, 210), rng.uniform(.2, 1., 210))
        s = clock(.05)
        x[:, c] += .42*ring(grains, np.sin(TAU*(3900*s-9000*s*s))*np.exp(-s*120))
        x[:, c] += .085*noise(n, band(3200, 9500))*(.65+.35*tone(t, 13., c*1.2))
    return np.stack([soft(x[:, c]*.8) for c in range(2)], 1)


def aurora_pulse():
    """The discharge itself: eight soft strokes a second, each with a falling zip."""
    T = 4.
    t = clock(T)
    n = len(t)
    hits = np.zeros(n)
    for i in range(32):
        hits[int(i*n/32)] = 1 if i%4 == 0 else .78 if i%2 == 0 else .62
    s = clock(.3)
    rise = 1-np.exp(-s*160)
    stroke = rise*(np.sin(TAU*(74*s+34*(1-np.exp(-s*22))/22))*np.exp(-s*13)
        +.3*np.sin(TAU*(330*s+900*(1-np.exp(-s*30))/30))*np.exp(-s*24))
    x = ring(hits, stroke)
    gate = ring(hits, rise*np.exp(-s*17))
    x += .3*gate*noise(n, band(500, 3400))
    x += .16*gate*(tone(t, 147.)+.5*tone(t, 441., 1.))
    side = .16*gate*noise(n, band(900, 6000))
    return stereo(soft(x*.8), side, 1.)


def aurora_stop():
    t = clock(1.7)
    n = len(t)
    u = np.clip(t/1.15, 0, 1)
    hz = 1500*(58/1500)**(u**.75)
    turn = TAU*np.cumsum(hz)/RATE
    env = (1-np.exp(-t*60))*(1-u)**.9
    x = .3*(np.sin(turn+.8*np.sin(turn*2))+.4*np.sin(turn*.5)+.25*np.sin(turn*2.51))*env*(1+.25*np.sin(TAU*(17*t-5*t*t)))
    x += .26*np.sin(TAU*(98*t-24*t*t))*np.exp(-t*3.4)*(1-np.exp(-t*60))
    x += .05*noise(n, band(1800, 7000))*np.exp(-t*7)
    s = np.maximum(t-1.12, 0)
    on = t >= 1.12
    clunk = np.sin(TAU*(62*s+44*(1-np.exp(-s*38))/38))*np.exp(-s*15)+.3*np.sin(TAU*418*s)*np.exp(-s*34)+.2*noise(n, band(300, 2600))*np.exp(-s*70)
    x += on*.62*clunk*(1-np.exp(-s*900))+.16*clack(t, 1.2, .8, .6)
    side = .06*np.sin(turn*1.01)*env
    return stereo(soft(x*np.clip((1.7-t)/.15, 0, 1)), side, 1.)


SOUNDS = {name: globals()[name] for name in ["burn_light", "burn_heavy", "burn_solid", "burn_start", "burn_stop",
    "aurora_start", "aurora_hum", "aurora_ion", "aurora_pulse", "aurora_stop"]}
LOOPS = ["burn_light", "burn_heavy", "burn_solid", "aurora_hum", "aurora_ion", "aurora_pulse"]


def encode(x, path):
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "f32le", "-ar", str(RATE), "-ac", "2", "-i", "-",
        "-fflags", "+bitexact", "-c:a", "libvorbis", "-q:a", "5", str(path)], input=x.astype("<f4").tobytes(), check=True)
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", str(path), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").reshape(-1, 2)


def seam(y):
    """The jump over the loop point beyond where both sides were heading, in typical steps."""
    ahead = np.abs(y[0]-(2*y[-1]-y[-2])).max()+np.abs(y[-1]-(2*y[0]-y[1])).max()
    return ahead/2/np.sqrt((np.diff(y, axis=0)**2).mean())


def main():
    only = sys.argv[1].split(",") if len(sys.argv) > 1 else list(SOUNDS)
    OUT.mkdir(parents=True, exist_ok=True)
    for name in only:
        x = SOUNDS[name]()
        x = x-x.mean(0)
        # Loops share one loudness, one-shots one peak: the mix is set in scripts/audio.gd.
        gain = min(10**(-17/20)/np.sqrt((x**2).mean()), .8/np.abs(x).max()) if name in LOOPS else .8/np.abs(x).max()
        x = x*gain
        path = OUT/(name+".ogg")
        y = encode(x, path)
        if name in LOOPS:
            # The codec does not know that the ends meet: start the loop where it errs least.
            shifts = rng.integers(0, len(x), 12)
            best = min(shifts, key=lambda k: seam(encode(np.roll(x, -k, 0), path)))
            y = encode(np.roll(x, -best, 0), path)
        m = y.mean(1)
        db = lambda v: 20*np.log10(max(v, 1e-9))
        edge = seam(y) if name in LOOPS else 0
        s = np.abs(np.fft.rfft(m))**2
        f = np.fft.rfftfreq(len(m), 1/RATE)
        share = [s[(f >= a)&(f < b)].sum()/s.sum() for a, b in [(0, 60), (60, 150), (150, 600), (600, 2400), (2400, 20000)]]
        print(f"{name:13s} {len(y)/RATE:5.2f} s ({len(y)-len(x):+d}) peak {db(np.abs(y).max()):6.1f} dB  RMS {db(np.sqrt((y**2).mean())):6.1f} dB  kurt {((m-m.mean())**4).mean()/m.var()**2:4.1f}  "
            f"seam {edge:4.2f}x  <60 {share[0]:.2f}  <150 {share[1]:.2f}  <600 {share[2]:.2f}  <2400 {share[3]:.2f}  up {share[4]:.3f}  {path.stat().st_size//1024} kB")


if __name__ == "__main__":
    main()
