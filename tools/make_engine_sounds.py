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


def aurora_hum():
    """One steady ionic drone: a transformer chord with charged air on top. No attacks,
    no beats and no drifting partials, so it can run for minutes."""
    t = clock(8.)
    n = len(t)
    low = np.zeros(n)
    for hz, level in [(49, .8), (98, .62), (147, .26), (196, .24), (294, .13), (392, .08)]:
        low += level*tone(t, hz, rng.uniform(0, TAU))
    low += .16*np.sin(TAU*turns(t, 98)*t+1.6*tone(t, 49.))+.08*noise(n, lambda f: band(60, 380)(f)*(80/f)**.5)
    x = np.zeros((n, 2))
    for c in range(2):
        for i, ratio in enumerate([1, 1.502, 2.004, 2.76, 3.51, 5.43, 8.21]):
            x[:, c] += .11/(1+i*.6)*tone(t, 311.*ratio, rng.uniform(0, TAU))
        x[:, c] += .075*noise(n, band(2600, 8200))
        x[:, c] = soft((low+x[:, c])*.75)
    return x


# --- H-3 Puffin ---------------------------------------------------------------------

def fan_whirr():
    """Seven wide blades in a cage: the blade beat, a purr of the hub and air torn by both.
    Played at half to one and a half times this speed."""
    t = clock(4.)
    n = len(t)
    spin = 21.
    beat = spin*7
    x = np.zeros(n)
    for k, level in [(1, .55), (2, .34), (3, .2), (4, .1), (6, .05)]:
        x += level*tone(t, beat*k, rng.uniform(0, TAU), .35*tone(t, spin, k))
    x += .3*tone(t, spin*2, .4)+.16*tone(t, spin*3, 1.1)
    chop = .62+.38*np.clip(tone(t, beat, .5), -1, 1)*(.8+.2*tone(t, spin, 2.))
    air = noise(n, lambda f: band(220, 1900, 1.5)(f)*(300/f)**.5)*chop*wobble(n, 5., .1)
    low = noise(n, band(50, 190))*wobble(n, 7., .15)
    x = soft((.75*x+.42*air+.3*low)*.6)
    return stereo(x, noise(n, band(700, 3200))*.12*chop, .5)


def skirt_hiss():
    """Air leaving under a rubber hem that flutters over snow."""
    t = clock(4.)
    n = len(t)
    air = noise(n, lambda f: band(900, 6200, 1.5)(f)*(1200/f)**.4)*wobble(n, 9., .22)
    rush = noise(n, band(170, 800, 1.5))*wobble(n, 4., .25)
    flap = crackle(n, 26, 90, 700, .012)
    x = soft((.5*air+.4*rush+.16*flap)*.6)
    return stereo(x, noise(n, band(1500, 7000))*.4, .4)


SOUNDS = {name: globals()[name] for name in ["burn_light", "burn_heavy", "burn_solid", "burn_start", "burn_stop", "aurora_hum", "fan_whirr", "skirt_hiss"]}
LOOPS = ["burn_light", "burn_heavy", "burn_solid", "aurora_hum", "fan_whirr", "skirt_hiss"]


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
