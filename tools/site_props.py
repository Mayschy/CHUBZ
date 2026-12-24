"""Things every site is furnished with: doors, windows, lamps, tanks, vehicles, plants."""
import math
from site_kit import *


def window(s, at, w, h, yaw=0, frame=NAVY, sill=True, bars=1):
    with s.push(at, yaw):
        s.box((0, 0, .02), (w+.22, h+.22, .16), frame, .05)
        s.box((0, 0, .10), (w, h, .05), GLASS, .02, glow="BeaconWindow")
        for i in range(1, bars+1):
            s.box((w*(i/(bars+1)-.5), 0, .13), (.06, h, .05), frame, .015)
        if sill:
            s.box((0, -h/2-.14, .12), (w+.4, .09, .3), CREAM, .03)


def porthole(s, at, r, yaw=0, frame=ORANGE):
    with s.push(at, yaw):
        s.ring((0, 0, .05), r, .11, frame, 26, 8, pitch=90)
        s.cyl((0, 0, .02), r, .06, GLASS, pitch=90, b=.01, glow="BeaconWindow")
        for i in range(8):
            a = i*math.pi/4
            s.ball((math.cos(a)*r, math.sin(a)*r, .15), .035, SILVER, seg=8, rows=5)


def door(s, at, yaw=0, w=1.2, h=1.9, color=TEAL, lamp=True):
    with s.push(at, yaw):
        s.box((0, h/2+.05, .02), (w+.34, h+.24, .18), NAVY, .06)
        s.box((0, h/2, .1), (w, h, .1), color, .07)
        s.cyl((0, h*.68, .14), w*.23, .05, GLASS, pitch=90, b=.01, glow="BeaconWindow")
        s.ring((0, h*.68, .16), w*.24, .035, SILVER, 20, 6, pitch=90)
        s.box((w*.33, h*.42, .18), (.07, .26, .07), AMBER, .025)
        s.box((0, .05, .42), (w+.5, .12, .8), CONCRETE, .04)
        if lamp:
            s.box((0, h+.42, .22), (.5, .16, .28), NAVY, .05)
            s.box((0, h+.33, .24), (.4, .05, .2), AMBER, .015, glow="BeaconStrip")


def garage(s, at, w, h, yaw=0, color=TEAL, open_to=0.0, stripes=True):
    """Roller door; open_to lifts it and shows a lit bay."""
    with s.push(at, yaw):
        for x in (-1, 1):
            s.box((x*(w/2+.2), h/2, .1), (.4, h+.3, .5), NAVY, .08)
            if stripes:
                for i in range(4):
                    s.box((x*(w/2+.2), .3+i*.5, .36), (.34, .22, .05), AMBER, .02)
        s.box((0, h+.28, .12), (w+.95, .5, .62), NAVY, .1)
        s.box((0, h/2, .04), (w, h, .06), DARK, .01)
        n = int(h*(1-open_to)/.42)
        for i in range(n):
            s.box((0, h-.21-i*.42, .12), (w, .38, .16), color, .06)
        if open_to:
            s.box((0, h*open_to-.2, .1), (w, .2, .22), AMBER, .05)
            s.box((0, h*open_to*.5, .08), (w-.3, h*open_to-.3, .05), "#ffd9a0", .01, glow="BeaconWindow")
            for x in (-.3, .05, .33): s.box((w*x, h*open_to*.22, .16), (w*.2, h*open_to*.38, .12), NAVY, .05)


def railing(s, a, b, h=1.0, color=AMBER, gap=1.6, ends=True, first=True):
    """ends, first: False where another railing already has its post there."""
    a, b = np.array(a, float), np.array(b, float)
    n = max(1, int(np.linalg.norm(b-a)/gap))
    for i in range(n+1):
        if i in (0, n) and not ends or i == 0 and not first: continue
        p = a+(b-a)*i/n
        s.tube([p, p+(0, h, 0)], .035, STEEL, 6)
    for k in (.5, 1):
        s.tube([a+(0, h*k, 0), b+(0, h*k, 0)], .04, color, 6)
    if abs(a[1]-b[1]) < .1 and np.linalg.norm(b-a) > .3:
        s.solid((a+b)/2+(0, h/2, 0), (.12, h, float(np.linalg.norm(b-a))), yaw=math.degrees(math.atan2(b[0]-a[0], b[2]-a[2])))


def ladder(s, at, h, yaw=0):
    with s.push(at, yaw):
        for x in (-.26, .26):
            s.tube([(x, 0, 0), (x, h, 0)], .035, AMBER, 6)
        for i in range(int(h/.36)):
            s.tube([(-.26, .25+i*.36, 0), (.26, .25+i*.36, 0)], .025, SILVER, 5)


def vent(s, at, r=.35, h=.9, color=SILVER):
    with s.push(at):
        s.cyl((0, 0, 0), r*.7, h, color)
        s.lathe((0, h-.05, 0), [(r*.75, 0), (r*1.25, .05), (r*1.25, .14), (.02, .42)], ORANGE, 18)


def aircon(s, at, yaw=0):
    with s.push(at, yaw):
        s.box((0, .45, 0), (1.5, .9, 1.1), CREAM, .09)
        s.ring((0, .92, 0), .36, .05, NAVY, 20, 6)
        s.cyl((0, .88, 0), .34, .03, DARK, b=.005)
        for i in range(4):
            s.box((0, .22+i*.16, .56), (1.1, .07, .05), STEEL, .02)


def forklift(s, at, yaw=0, color=AMBER):
    with s.push(at, yaw):
        s.box((0, .8, -.3), (1.4, .9, 2.0), color, .16); s.box((0, 1.0, -1.15), (1.3, 1.0, .5), NAVY, .14)
        for x in (-.6, .6): s.tube([(x, 1.1, .5), (x, 2.5, .35), (x, 2.5, -.95), (x, 1.3, -1.1)], .05, NAVY, 6)
        s.box((0, 2.55, -.3), (1.4, .1, 1.6), NAVY, .04); s.box((0, 1.35, -.6), (.6, .12, .55), DARK, .05); s.box((0, 1.65, -.88), (.6, .55, .12), DARK, .05)
        s.tube([(0, 1.3, .25), (0, 1.75, .05)], .035, DARK, 6); s.ring((0, 1.78, .04), .19, .025, DARK, 18, 6, pitch=-25)
        for x in (-.35, .35): s.box((x, 1.6, .95), (.14, 3.0, .16), STEEL, .04); s.box((x, .55, 1.6), (.18, .08, 1.3), SILVER, .02)
        for x in (-.7, .7):
            for z in (-1, .45):
                with s.push((x, .38, z), roll=90): s.cyl((0, -.14, 0), .38, .28, RUBBER, seg=16, b=.07)
        s.solid((0, 1.2, .2), (1.6, 2.4, 3.4))


def antenna(s, at, h=4, arms=3):
    with s.push(at):
        s.cyl((0, 0, 0), .22, .3, NAVY)
        s.tube([(0, .2, 0), (0, h, 0)], .05, SILVER, 7)
        for i in range(arms):
            y = h*(.5+.16*i)
            s.tube([(-.6+.12*i, y, 0), (.6-.12*i, y, 0)], .025, SILVER, 5)
        s.ball((0, h+.1, 0), .13, RED, seg=12, rows=7, glow="BeaconAmber")


def dish(s, at, r, name, spin=1.2, tilt=38, base=1.6, color=CREAM):
    """Radio dish that turns about its post."""
    x, y, z = at
    s.cyl((x, y, z), r*.22, base, NAVY)
    keep = s.group
    s.part(name, (x, y+base, z), spin)
    with s.push((x, y+base, z)):
        s.box((0, .3*r*.5, 0), (r*.5, r*.34, r*.42), ORANGE, .08)
        with s.push((0, r*.42, 0), pitch=90-tilt):
            t = np.linspace(0, 1, 9)
            s.lathe((0, 0, 0), [(r*k, r*.34*k*k) for k in t]+[(r*.97, r*.37)]+[(r*k, r*.05+r*.34*k*k) for k in t[::-1]], color, 32, sharp=60)
            s.ring((0, r*.355, 0), r*.985, r*.035, TEAL, 36, 6)
            for a in (0, 120, 240):
                c = math.radians(a)
                s.tube([(math.sin(c)*r*.75, r*.2, math.cos(c)*r*.75), (0, r*.85, 0)], r*.018, SILVER, 5)
            s.cyl((0, r*.78, 0), r*.09, r*.14, ORANGE)
    s.group = keep


def flood(s, at, h=7, yaw=0, heads=3):
    """Flood light mast, lamps looking along +z of the yawed frame."""
    with s.push(at, yaw):
        s.box((0, .25, 0), (1.1, .5, 1.1), CONCRETE, .08, hit=True)
        s.cyl((0, .4, 0), .2, h-.4, ORANGE, r2=.13, seg=14)
        for i in range(3):
            s.cyl((0, 1.2+i*.5, 0), .215-.006*i, .2, CREAM, seg=14, b=.02)
        s.box((0, h, 0), (heads*.72+.2, .2, .24), NAVY, .06)
        for i in range(heads):
            x = (i-(heads-1)/2)*.72
            with s.push((x, h+.32, .06), pitch=24):
                s.box((0, 0, 0), (.6, .5, .34), NAVY, .08)
                s.box((0, 0, .18), (.48, .38, .05), "#fff1cd", .03, glow="BeaconStrip")
        s.lamp((0, h-.6, 1.5), "#ffe6c0", 24, 10.)


def lampost(s, at, yaw=0, h=4.2):
    with s.push(at, yaw):
        s.cyl((0, 0, 0), .2, .35, NAVY, seg=12)
        s.tube([(0, .3, 0), (0, h-.5, 0), (0, h-.1, .25), (0, h, .7)], .065, TEAL, 7)
        s.lathe((0, h-.28, .95), [(.02, .34), (.3, .22), (.36, 0)], ORANGE, 16)
        s.ball((0, h-.27, .95), .22, "#fff1cd", (1, .6, 1), 14, "BeaconStrip", 7)


def crate(s, at, size=1.0, color=WOOD, yaw=0, hit=True):
    with s.push(at, yaw):
        k = size
        s.box((0, k/2, 0), (k, k, k), color, .05*k, grid=.3*k)
        for z in (-1, 1):
            for y in (.12, .88):
                s.box((0, k*y, z*k*.5), (k*1.04, k*.13, k*.06), NAVY if color != WOOD else "#7b5130", .02*k)
            for x in (-.44, .44):
                s.box((k*x, k*.5, z*k*.5), (k*.13, k*.985, k*.05-.004), NAVY if color != WOOD else "#7b5130", .02*k)
        if hit: s.solid((0, k/2, 0), (k, k, k))


def barrel(s, at, color=TEAL, tipped=0):
    with s.push(at, tipped):
        if tipped:
            with s.push((0, .34, 0), pitch=90): _barrel(s, color)
        else: _barrel(s, color)


def _barrel(s, color):
    s.lathe((0, 0, 0), [(0, 0), (.31, 0), (.34, .04), (.34, .30), (.36, .33), (.34, .36), (.34, .62), (.36, .65), (.34, .68), (.34, .94), (.31, .98), (.28, .95), (0, .95)], color, 18)
    s.cyl((0, .4, 0), .352, .18, CREAM, seg=18, b=.01)


def cone(s, at):
    s.soft = True
    s.box((at[0], at[1]+.03, at[2]), (.46, .06, .46), NAVY, .02)
    s.lathe(at, [(.19, .05), (.13, .3), (.09, .5), (.05, .66), (0, .68)], ORANGE, 14, bands=[ORANGE, CREAM, ORANGE, ORANGE])
    s.soft = False


def pipe(s, pts, r=.12, color=SILVER, joints=True):
    s.tube(pts, r, color, 9)
    if joints:
        for p, q in zip(pts[:-1], pts[1:]):
            p, q = np.array(p, float), np.array(q, float)
            n = int(np.linalg.norm(q-p)/3.2)
            for i in range(n+1):
                m = p+(q-p)*(i+.5)/(n+1)
                d = (q-p)/np.linalg.norm(q-p)
                s.tube([m-d*.07, m+d*.07], r*1.45, NAVY, 9)


def sphere_tank(s, at, r, band=ORANGE, legs=6, label=None, yaw=0):
    with s.push(at, yaw):
        y = r*1.35
        s.ball((0, y, 0), r, CREAM, seg=36, rows=18)
        s.lathe((0, y, 0), [(r*1.005, -.22*r), (r*1.02, -.2*r), (r*1.02, .2*r), (r*1.005, .22*r)], band, 36)
        for i in range(legs):
            a = 2*math.pi*(i+.5)/legs
            c, n = math.sin(a), math.cos(a)
            s.tube([(c*r*.98, 0, n*r*.98), (c*r*.93, y, n*r*.93)], r*.055, STEEL, 8)
            s.cyl((c*r*.98, 0, n*r*.98), r*.12, .16, CONCRETE, seg=10)
            b = 2*math.pi*(i+1.5)/legs
            s.tube([(c*r*.97, .3, n*r*.97), (math.sin(b)*r*.95, y*.8, math.cos(b)*r*.95)], r*.022, SILVER, 5)
        s.cyl((0, y+r*.97, 0), r*.2, r*.13, NAVY, seg=16)
        vent(s, (0, y+r*1.05, 0), .16*r**.5, .4)
        ladder(s, (0, 0, r*1.06), y+r*.55)
        s.ring((0, y+r*.86, 0), r*.55, .03, AMBER, 26, 5)
        s.drum((0, 0, 0), r, y+r)
        if label: s.text(label, (0, y, r*1.04), r*.24, NAVY)


def chubz(s, at, r, yaw=0, mood="happy", dome=True, collar=True):
    """The mascot: a jelly head under a glass dome on an orange collar."""
    with s.push(at, yaw):
        if collar:
            s.lathe((0, 0, 0), [(r*1.18, -.30*r), (r*1.26, -.24*r), (r*1.26, -.08*r), (r*1.14, 0), (r*.9, .02*r)], ORANGE, 40)
            for i in range(12):
                a = i*math.pi/6
                s.ball((math.sin(a)*r*1.265, -.16*r, math.cos(a)*r*1.265), r*.04, SILVER, seg=8, rows=5)
        s.ball((0, .32*r, 0), r*.9, "#ffbf2e", (1, .94, 1), 40, rows=20)
        for x in (-1, 1):
            with s.push((0, .32*r, 0), yaw=x*20, pitch=-4):
                s.ball((0, 0, r*.87), r*.135, NAVY, (.72, 1.05, .35), 18, rows=10)
                s.ball((r*.03, r*.05, r*.915), r*.045, "#ffffff", (1, 1, .4), 10, rows=6)
            with s.push((0, .32*r, 0), yaw=x*37, pitch=9):
                s.ball((0, 0, r*.86), r*.12, PINK, (1, .72, .3), 16, rows=8)
        pts = [(math.sin(math.radians(a))*r*.17, -math.cos(math.radians(a))*r*.13) for a in np.linspace(-72, 72, 9)]
        s.tube([(x, .27*r+y, math.sqrt(max(0, .81*r*r-x*x-(y-.05*r)**2))) for x, y in pts], r*.028, NAVY, 7)
        if dome:
            for x in (-1, 1):
                s.tube([(x*r*1.1, -.02*r, 0), (x*r*1.16, r*1.05, -.1*r)], r*.03, SILVER, 7)
                s.ball((x*r*1.165, r*1.12, -.1*r), r*.1, AMBER, seg=14, rows=8, glow="BeaconAmber")
            s.ring((0, .02*r, 0), r*1.12, r*.05, NAVY, 40, 8)


def truck(s, at, yaw=0, cab=ORANGE, load="tank"):
    with s.push(at, yaw):
        s.box((0, .62, 0), (1.7, .28, 4.8), NAVY, .06)
        s.box((0, 1.35, 1.75), (1.75, 1.35, 1.35), cab, .22)
        s.box((0, 1.62, 2.4), (1.4, .6, .14), GLASS, .06, glow="BeaconWindow")
        for x in (-1, 1):
            s.box((x*.88, 1.62, 1.75), (.05, .5, .85), GLASS, .03, glow="BeaconWindow")
            s.ball((x*.6, .98, 2.44), .14, "#fff1cd", seg=12, rows=7, glow="BeaconStrip")
            for z in (1.6, -.7, -1.7):
                with s.push((x*.78, .42, z), roll=90):
                    s.cyl((0, -.17, 0), .42, .34, RUBBER, seg=18, b=.08)
                    s.cyl((0, -.19, 0), .2, .38, SILVER, seg=12)
        if load == "tank":
            with s.push((0, 1.5, -.75), pitch=90):
                s.lathe((0, -1.6, 0), [(0, 0), (.5, .04), (.74, .2), (.78, .4), (.78, 2.6), (.74, 2.8), (.5, 2.96), (0, 3)], CREAM, 24)
                for y in (-.9, .3): s.cyl((0, y, 0), .795, .18, TEAL, seg=24, b=.02)
        elif load == "crates":
            s.box((0, .82, -.75), (1.75, .12, 3.2), WOOD, .03)
            crate(s, (-.35, .88, -.1), .85, TEAL, 6, False)
            crate(s, (.35, .88, -1.2), .95, WOOD, -8, False)
            crate(s, (-.45, .88, -1.65), .7, AMBER, 12, False)
        s.solid((0, 1.1, 0), (1.8, 2.2, 5))


def buggy(s, at, yaw=0, color=TEAL):
    with s.push(at, yaw):
        s.box((0, .42, 0), (1.1, .22, 1.9), color, .09)
        s.box((0, .62, .62), (1.05, .3, .5), color, .12)
        for x in (-.27, .27):
            s.box((x, .62, -.2), (.42, .14, .42), NAVY, .05)
            s.box((x, .85, -.42), (.42, .5, .12), NAVY, .05, pitch=-10)
        for x in (-1, 1):
            s.tube([(x*.5, .5, .5), (x*.5, 1.4, .25), (x*.5, 1.4, -.6), (x*.5, .5, -.85)], .035, AMBER, 6)
            for z in (-.62, .62):
                with s.push((x*.62, .3, z), roll=90):
                    s.cyl((0, -.13, 0), .3, .26, RUBBER, seg=16, b=.07)
                    s.cyl((0, -.15, 0), .13, .3, AMBER, seg=10)
        s.box((0, 1.42, -.17), (1.1, .06, .95), CREAM, .03)
        s.solid((0, .6, 0), (1.3, 1.2, 2))


def plant(s, at, h=.7, pot=ORANGE, seed=0):
    r = np.random.default_rng(seed)
    s.soft = True
    with s.push(at):
        s.lathe((0, 0, 0), [(0, 0), (.2, 0), (.27, .34), (.3, .36), (.3, .42), (.24, .42), (.22, .36), (0, .36)], pot, 16)
        for i in range(7):
            a = i*51+r.uniform(-12, 12)
            with s.push((0, .36, 0), yaw=a, pitch=r.uniform(12, 52)):
                s.ball((0, h*.48, 0), h*.5, LEAF if i % 2 else "#74b957", (.26, 1, .1), 10, rows=7)
    s.soft = False


def rock(s, at, r, color=STONE, seed=0, flat=.7):
    g = np.random.default_rng(seed)
    with s.push(at, g.uniform(0, 360)):
        for i in range(3):
            q = r*g.uniform(.5, .95)
            s.box((g.uniform(-.4, .4)*r, q*flat*.45, g.uniform(-.4, .4)*r), (q*1.5, q*flat*1.5, q*1.3), color, q*.34, g.uniform(0, 90), g.uniform(-14, 14), g.uniform(-14, 14))


def drift(s, at, r, h, color=SNOW, yaw=0, long=1.6):
    """A bank of snow or sand."""
    s.soft = True
    s.ball((at[0], at[1]-h*.35, at[2]), 1, color, (r*long, h*1.35, r), 22, rows=9, yaw=yaw, cut=0)
    s.soft = False


def icicles(s, a, b, n, most=.9, seed=1):
    g = np.random.default_rng(seed)
    a, b = np.array(a, float), np.array(b, float)
    for i in range(n):
        p = a+(b-a)*(i+g.uniform(.2, .8))/n
        L = most*g.uniform(.25, 1)
        s.lathe((p[0], p[1]-L, p[2]), [(0, 0), (.03, L*.35), (.075, L)], "#bfe3f2", 6, sharp=80)


def steps(s, at, n, w=1.6, yaw=0, rise=.2, run=.34, color=CONCRETE):
    with s.push(at, yaw):
        for i in range(n):
            s.box((0, rise*(i+.5), -run*i), (w, rise, run+.04), color, .025)
        s.data.setdefault("ramps", []).append([[round(float(v), 3) for v in s.world(p)] for p in ((0, 0, run*.8), (0, rise*n, -run*(n-1)))]+[w, .2])


def bunting(s, a, b, n=9, sag=.7):
    a, b = np.array(a, float), np.array(b, float)
    pts = [a+(b-a)*t-(0, sag*4*t*(1-t), 0) for t in np.linspace(0, 1, 13)]
    s.tube(pts, .02, NAVY, 4)
    yaw = math.degrees(math.atan2(-(b-a)[2], (b-a)[0]))
    for i in range(n):
        t = (i+.5)/n
        p = a+(b-a)*t-(0, sag*4*t*(1-t), 0)
        s.prism(p, [(-.2, -.02), (0, -.46), (.2, -.02)], .015, [TEAL, ORANGE, AMBER, PINK][i % 4], yaw=yaw)
