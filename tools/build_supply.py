"""The supply corner of the assembly hall: the delivery tube, the parts counter and the contracts
terminal. `python tools/build_supply.py [supply_tube|parts_counter|contracts_terminal]`, then import.
Origins: the tube stands on the centre of the drop zone, the other two on their hall anchors and
face +z. Names of moving nodes are used by scripts/supply/*.gd and scripts/hall_contracts.gd."""
import sys
from site_props import *

WARM, NAVY, ORANGE, AMBER = "#e9e4d6", "#1c3344", "#e8742c", "#ffb03a"
PIPE, FLANGE, DEEP, FRAME, PAPER = "#a9b0b0", "#4a565e", "#1f272d", "#3a4850", "#f4f1e8"
FINISH.update({PIPE: (.46, .25), FLANGE: (.48, .45), DEEP: (.7, .1), FRAME: (.55, .3), WARM: (.5, .02), PAPER: (.9, 0)})

BORE, SKIN = 3.5, 3.72          # inner and outer radius of the pipe
HATCH = 11.8                    # petal hinges; the tallest part (8.6 m) stands clear below
WINDOW = (15.0, 18.2)
PLATE = .3                      # top of the receiving platform


def around(s, text, r, y, height, color, middle, depth=.05):
    """Raised letters one by one on the outside of a drum."""
    wide = {"I": .42, " ": .5, "/": .6, "1": .55}
    steps = [wide.get(c, .92)*height for c in text]
    a = middle-math.degrees(sum(steps)/r)/2
    for c, w in zip(text, steps):
        a += math.degrees(w/r)/2
        if c != " ":
            t = math.radians(a)
            s.text(c, (r*math.sin(t), y, r*math.cos(t)), height, color, yaw=a, depth=depth)
        a += math.degrees(w/r)/2


def bolts(s, r, y, n, size=.09, color=SILVER, h=.09):
    for i in range(n):
        t = 2*math.pi*(i+.5)/n
        s.cyl((r*math.sin(t), y, r*math.cos(t)), size, h, color, seg=6, b=.02)


def beam(s, a, b, w, color, deep=None):
    """Rolled section from a to b (rounded box)."""
    a, b = np.array(a, float), np.array(b, float)
    d = b-a; n = np.linalg.norm(d)
    yaw = math.degrees(math.atan2(d[0], d[2])); pitch = -math.degrees(math.asin(d[1]/n))
    s.box((a+b)/2, (w, deep or w, n), color, .04, yaw=yaw, pitch=pitch, grid=6)


def supply_tube():
    s = Site("supply_tube")
    s.part("Base")
    # receiving platform: a ramped collar with an amber edge, the sprung plate sits inside
    s.lathe((0, 0, 0), [(4.62, 0), (4.6, .03), (4.02, .285), (3.98, PLATE), (3.84, PLATE), (3.82, .02)], FLANGE, 72, sharp=20)
    for i in range(24):
        if i % 2: continue
        a, b = math.radians(i*15), math.radians(i*15+15)
        V, F = [], []
        for k in range(5):
            t = a+(b-a)*k/4
            for r, y in ((4.56, .062), (4.08, .274)): V.append((r*math.sin(t), y, r*math.cos(t)))
        for k in range(4): F += [(2*k, 2*k+1, 2*k+2), (2*k+1, 2*k+3, 2*k+2)]
        V = np.array(V)
        s.add(V, np.tile((0, .93, 0), (len(V), 1))+V*(.09, 0, .09), F, AMBER)
    s.cyl((0, 0, 0), 3.9, .06, DEEP, seg=48)
    s.drum((0, 0, 0), 3.9, PLATE)
    # pipe: riveted segments between bolted flanges
    s.part("Pipe")
    s.lathe((0, 0, 0), [(BORE+.02, HATCH+.25), (4.12, HATCH+.25), (4.2, HATCH+.33), (4.2, HATCH+.95), (4.05, HATCH+1.1),
                        (SKIN+.02, HATCH+1.25)], NAVY, 64, sharp=20)
    s.lathe((0, 0, 0), [(4.215, HATCH+.46), (4.24, HATCH+.49), (4.24, HATCH+.62), (4.215, HATCH+.65)], ORANGE, 64)
    s.lathe((0, 0, 0), [(SKIN, HATCH+1.2), (SKIN, WINDOW[0]-.35)], PIPE, 64)
    top = WINDOW[1]+.35
    while top < 69.5:
        end = min(top+(20-top if top < 19 else 6), 70)
        n = max(1, int((end-top)/2))
        s.lathe((0, 0, 0), [(SKIN, top+(end-top)*i/n) for i in range(n+1)], PIPE, 64)
        # one seam per segment, turned each time
        t = math.radians(40+end*37)
        s.box((SKIN*math.sin(t), (top+end)/2, SKIN*math.cos(t)), (.16, end-top-.5, .05), FLANGE, .02, yaw=math.degrees(t), grid=8)
        s.lathe((0, end, 0), [(SKIN, -.2), (4.02, -.18), (4.05, -.15), (4.05, -.03), (4.0, 0), (4.05, .03), (4.05, .15), (4.02, .18), (SKIN, .2)], FLANGE, 64, sharp=20)
        if end < 45: bolts(s, 3.9, end+.17, 24); bolts(s, 3.9, end-.26, 24)
        top = end
    # inside: what shows through the window and the open hatch
    s.lathe((0, 0, 0), [(BORE, 29), (BORE, 24), (BORE, 20), (BORE, WINDOW[1])], DEEP, 48)
    s.lathe((0, 0, 0), [(BORE, WINDOW[0]), (BORE, 13.4), (BORE, HATCH+.25)], DEEP, 48)
    for y in (12.7, 13.7, 14.6): s.lathe((0, y, 0), [(BORE, .12), (BORE-.1, .09), (BORE-.1, -.09), (BORE, -.12)], FLANGE, 48, sharp=20)
    s.lathe((0, 29, 0), [(BORE, 0), (0, .01)], DEEP, 32)
    # window ring
    for y in WINDOW:
        q = 1 if y == WINDOW[1] else -1
        s.lathe((0, y, 0), [(BORE, -.12), (3.98, -.12), (4.02, -.08), (4.02, .3 if q > 0 else .08), (3.98, .34 if q > 0 else .12), (BORE, .34 if q > 0 else .12)]
                if q > 0 else [(BORE, -.34), (3.98, -.34), (4.02, -.3), (4.02, .08), (3.98, .12), (BORE, .12)], NAVY, 64, sharp=20)
        s.lathe((0, y-q*.16, 0), [(BORE-.03, .05), (BORE-.09, .04), (BORE-.09, -.04), (BORE-.03, -.05)], WARM, 48, glow="BeaconStrip")
    for i in range(12):
        t = math.radians(i*30+15)
        s.box((3.74*math.sin(t), sum(WINDOW)/2, 3.74*math.cos(t)), (.22, WINDOW[1]-WINDOW[0], .3), NAVY, .04, yaw=math.degrees(t), grid=4)
    s.lathe((0, 0, 0), [(3.66, WINDOW[0]+.1), (3.66, WINDOW[1]-.1)], "#8fd0dc", 48, glow="Glass")
    around(s, "SUPPLY 02", SKIN+.02, 13.83, .74, NAVY, 54)
    # manifold under the roof
    s.lathe((0, 70, 0), [(SKIN, .2), (SKIN, .5), (3.2, 1.3), (2.5, 1.7), (2.5, 2.0), (0, 2.02)], FLANGE, 48)
    for k in range(3):
        t = math.radians(k*120+30); d = np.array([math.sin(t), 0, math.cos(t)])
        s.tube([(0, 71.2, 0)+d*1.4, (0, 71.9, 0)+d*2.6, (0, 72.4, 0)+d*3.6, (0, 73.2, 0)+d*4.1, (0, 74.4, 0)+d*4.2], .8, PIPE, 18)
        s.lathe((0, 73.0, 0)+d*4.05, [(.8, -.12), (1.0, -.12), (1.0, .12), (.8, .12)], FLANGE, 20)
    s.drum((0, HATCH+.25, 0), SKIN, 58)
    # frame: two columns on the wall side, clamps round the pipe, two trusses to the wall
    s.part("Frame")
    for z in (-3.5, 3.5):
        s.box((-5.2, .09, z), (1.5, .18, 1.5), FLANGE, .04); s.solid((-5.2, .3, z), (1.5, .6, 1.5))
        s.box((-5.2, .42, z), (1.0, .5, 1.0), FRAME, .06, taper=.75)
        for q in (-.27, .27): s.box((-5.2+q, 22.7, z), (.1, 45, .62), FRAME, .025, grid=6)
        s.box((-5.2, 22.7, z), (.5, 45, .12), FRAME, .02, grid=6)
        s.solid((-5.2, 22.5, z), (.66, 45, .66))
        for a in (-.55, .55):
            for b in (-.55, .55): s.cyl((-5.2+a, .16, z+b), .07, .12, SILVER, seg=6, b=.02)
        s.box((-5.2, 1.3, z), (.68, 1.1, .68), AMBER, .03)
        for i in range(3): s.box((-5.2, 1.0+i*.36, z), (.70, .14, .70), NAVY, .02)
    ends = [5, 14, 20, 26, 32, 38, 45]
    for i, y in enumerate(ends):
        s.box((-5.2, y, 0), (.42, .5, 7), FRAME, .05, grid=4)
        if i: 
            a, b = ends[i-1], y
            q = 1 if i % 2 else -1
            s.tube([(-5.2, a+.2, -3.3*q), (-5.2, b-.2, 3.3*q)], .13, FRAME, 10)
    for y in (13.6, 23, 29, 35, 41):
        s.lathe((0, y, 0), [(SKIN+.01, -.34), (4.0, -.34), (4.04, -.3), (4.04, .3), (4.0, .34), (SKIN+.01, .34)], FRAME, 56, sharp=20) if y > 14 else None
        if y > 14:
            for z in (-3.5, 3.5): s.box((-3.9, y, z*.86), (2.9, .42, .5), FRAME, .05)
    for z in (-3.5, 3.5): beam(s, (-5.2, HATCH+.8, z), (-2.9, HATCH+.8, z*.86), .46, FRAME, .5)
    for y in (23, 41):
        for z in (-3.5, 3.5):
            s.tube([(-5.4, y+1.1, z), (-19.9, y+1.1, z)], .16, FRAME, 10)
            s.tube([(-5.4, y-1.1, z), (-19.9, y-1.1, z)], .16, FRAME, 10)
            for k in range(6):
                x0, x1 = -5.4-14.5*k/6, -5.4-14.5*(k+1)/6
                q = 1.1 if k % 2 else -1.1
                s.tube([(x0, y+q, z), (x1, y-q, z)], .09, FRAME, 8)
            s.box((-19.88, y, z), (.25, 3.2, 1.2), FLANGE, .05)
        for x in (-10, -14.5): s.tube([(x, y+1.1, -3.5), (x, y+1.1, 3.5)], .1, FRAME, 8)
    # air line down the column, valve cabinet
    s.tube([(-4.6, 45, 4.1), (-4.6, 13.2, 4.1), (-4.4, 12.7, 3.6), (-3.2, 12.5, 2.7)], .16, SILVER, 10)
    for y in range(4, 45, 6): s.box((-4.75, y+12 if y+12 < 45 else 44, 4.0), (.5, .16, .5), FLANGE, .03)
    with s.push((-3.9, 0, 5.3), yaw=35):
        s.box((0, 1.05, 0), (1.5, 2.1, .75), WARM, .07, hit=True); s.box((0, .1, 0), (1.56, .2, .8), NAVY, .04)
        s.box((0, 1.18, .385), (1.24, 1.55, .03), "#dcd7c8", .012); s.box((.48, 1.15, .42), (.06, .3, .05), DEEP, .02)
        s.lathe((-.3, 1.62, .41), [(.17, -.02), (.17, .02), (.13, .03), (0, .03)], WARM, 24, pitch=90)
        s.box((-.3, 1.66, .445), (.02, .11, .01), ORANGE, .003, roll=-35)
        s.text("AIR  8 BAR", (-.02, 1.02, .405), .11, NAVY, depth=.02); s.text("PLEASE DO NOT WHISTLE BACK", (-.02, .84, .405), .05, NAVY, depth=.02)
        s.tube([(-.4, 2.05, 0), (-.4, 2.7, 0), (-.4, 3.0, -.3), (-.4, 3.0, -1.0)], .09, SILVER, 10)
    # signal post between the counter and the platform
    with s.push((4.75, 0, 3.05), yaw=48):
        s.cyl((0, 0, 0), .26, .1, FLANGE); s.tube([(0, .05, 0), (0, 2.55, 0)], .065, FRAME, 12)
        s.box((0, 1.72, .08), (.92, .6, .05), NAVY, .02); s.box((0, 1.72, .1), (.86, .54, .03), AMBER, .012)
        s.text("KEEP CLEAR", (0, 1.82, .12), .1, NAVY, depth=.015); s.text("PARTS ARRIVE FROM ABOVE", (0, 1.64, .12), .036, NAVY, depth=.015)
        s.solid((0, 1.25, 0), (.2, 2.5, .2)); s.cyl((0, 2.52, 0), .15, .08, NAVY, seg=20)
        s.part("BeaconPost")
        s.lathe((0, 2.6, 0), [(.12, 0), (.12, .2), (.09, .27), (0, .3)], AMBER, 20, glow="BeaconAmber")
    s.part("BeaconRing")
    s.lathe((0, HATCH+.8, 0), [(4.2, -.09), (4.27, -.06), (4.27, .06), (4.2, .09)], AMBER, 64, glow="BeaconAmber")
    # sprung plate
    s.part("Plate", (0, PLATE, 0))
    s.lathe((0, PLATE, 0), [(3.78, -.22), (3.78, -.02), (3.76, 0), (0, .001)], "#59646a", 64, sharp=20)
    for r in (3.5, 2.6, 1.7, .8): s.lathe((0, PLATE, 0), [(r, .002), (r, .012), (r-.07, .012), (r-.07, .002)], DEEP, 56)
    for k in range(12):
        t = math.radians(k*30)
        s.box((2.15*math.sin(t), PLATE+.006, 2.15*math.cos(t)), (.09, .014, 2.6), DEEP, .003, yaw=k*30)
    s.lathe((0, PLATE, 0), [(3.74, .004), (3.74, .014), (3.6, .014), (3.6, .004)], AMBER, 64)
    # hatch: eight petals, hinges on the rim
    for k in range(8):
        a = k*45
        with s.push((0, 0, 0), yaw=a):
            s.part("Pipe")
            for x in (-.75, .75): s.box((x, HATCH+.13, 3.86), (.24, .3, .36), FLANGE, .04)
            s.part("Petal%d" % k, (0, HATCH, 3.66), 0)
            R = 3.66; w = R*math.tan(math.radians(22.5))-.025
            with s.push((0, HATCH, R), pitch=-98):
                s.prism((0, .0, 0), [(-w, 0), (w, 0), (.03, R*1.008-.05), (-.03, R*1.008-.05)], .1, WARM)
                s.prism((0, .16, -.07), [(-w*.76, .1), (w*.76, .1), (.12, R*.76), (-.12, R*.76)], .07, FLANGE)
                s.prism((0, .16, -.075), [(-w*.76, .1), (w*.76, .1), (w*.70, .32), (-w*.70, .32)], .09, AMBER)
                s.box((0, 1.45, -.13), (.16, 2.3, .14), NAVY, .03)
                s.box((0, 1.4, .07), (w*.9, 1.3, .06), FLANGE, .02)
            s.tube([(-w*.8, HATCH, 3.7), (w*.8, HATCH, 3.7)], .09, SILVER, 10)
    # telescope with the suction pad, parked inside the pipe
    for k, r in enumerate((.46, .39, .32, .25, .18)):
        s.part("Mast%d" % k, (0, 19.2, 0), 0)
        s.cyl((0, 19.2, 0), r, 4.2, SILVER if k % 2 else WARM, seg=24)
        s.lathe((0, 19.2, 0), [(r, 0), (r+.05, .02), (r+.05, .2), (r, .22)], NAVY if k < 4 else ORANGE, 24, sharp=20)
    s.part("Pad", (0, 19.2, 0), 0)
    with s.push((0, 19.2, 0)):
        s.lathe((0, 0, 0), [(.0, .06), (.7, .06), (.92, 0), (.98, .02), (.8, .16), (.72, .18), (.8, .24), (.8, .28), (.66, .32), (.74, .38), (.74, .42), (.55, .48), (.5, .5)], RUBBER, 36, sharp=20)
        s.lathe((0, 0, 0), [(.62, .48), (.66, .5), (.66, .66), (.6, .72), (.3, .86), (.24, 1.0), (0, 1.0)], ORANGE, 32, sharp=20)
        for k in range(3):
            with s.push(yaw=k*120): s.box((0, .59, .67), (.2, .1, .05), AMBER, .02, glow="BeaconStrip"); s.tube([(.2, .78, .3), (.3, 1.05, .42), (.12, 1.2, .3), (.1, 1.4, .16)], .035, RUBBER, 8)
    s.save()


def parts_counter():
    s = Site("parts_counter")
    s.part("Counter")
    # base, worktop
    s.box((0, .09, .02), (3.5, .18, 1.2), DEEP, .03)
    s.box((0, .6, 0), (3.6, .9, 1.3), NAVY, .06)
    for i in range(3): s.box((-1.18+i*1.18, .62, .655), (1.1, .74, .05), WARM, .025)
    s.box((0, 1.0, .67), (3.5, .05, .04), ORANGE, .012)
    s.box((0, 1.1, .03), (3.74, .1, 1.5), SILVER, .04); s.solid((0, .57, .02), (3.7, 1.14, 1.46))
    s.text("PARTS", (-1.18, .64, .684), .2, NAVY, depth=.02)
    s.text("ONE THING AT A TIME", (-1.18, .44, .684), .045, NAVY, depth=.02)
    # the drawer: slightly open, small stock inside
    s.box((1.18, .8, .72), (1.0, .28, .16), WARM, .02); s.box((1.18, .8, .81), (1.0, .3, .03), "#d9d4c5", .012)
    s.box((1.18, .83, .85), (.42, .035, .05), FLANGE, .012)
    s.box((1.18, .946, .73), (.92, .006, .12), DEEP, .002)
    g = np.random.default_rng(4)
    for i in range(9): s.cyl((.78+i*.1, .93, .73+g.uniform(-.03, .03)), .03, .035, (SILVER, ORANGE, FLANGE)[i % 3], seg=6, b=.01)
    s.text("FASTENERS", (1.18, .74, .828), .05, NAVY, depth=.01)
    # back wall: frame, screen housing, bins
    s.box((0, 1.6, -.62), (3.6, 3.1, .12), FRAME, .04); s.solid((0, 1.6, -.5), (3.6, 3.1, .4))
    for x in (-1.76, 1.76): s.box((x, 1.62, -.5), (.14, 3.2, .42), NAVY, .04)
    s.box((0, 3.14, -.46), (3.66, .5, .5), NAVY, .06)
    s.box((0, 3.42, -.46), (3.7, .07, .54), ORANGE, .025); s.text("PARTS COUNTER", (-.3, 3.15, -.2), .22, WARM, depth=.03); s.text("02", (1.42, 3.15, -.2), .22, ORANGE, depth=.03)
    s.box((0, 2.86, -.34), (3.3, .04, .1), WARM, .012, glow="BeaconStrip")
    s.box((-.55, 2.03, -.47), (2.3, 1.42, .2), DEEP, .05); s.box((-.55, 2.03, -.375), (2.16, 1.27, .03), NAVY, .012)
    for r in range(5):                                   # stock bins
        y = 1.36+r*.29
        s.box((1.15, y-.02, -.38), (1.06, .03, .4), FLANGE, .01)
        for c in range(3):
            tint = ORANGE if (r, c) in ((1, 2), (3, 0)) else WARM if (r*2+c) % 3 else "#8f9a9e"
            s.box((.8+c*.35, y+.09, -.35), (.31, .17, .32), tint, .03, taper=.94)
            s.box((.8+c*.35, y+.09, -.182), (.17, .06, .01), PAPER, .003)
    # worktop: scanner in its cradle with a coiled lead, label printer, scales, mug
    with s.push((.62, 1.15, .32), yaw=-24):
        s.box((0, .04, 0), (.26, .08, .3), DEEP, .03); s.box((0, .13, -.07), (.1, .16, .1), DEEP, .03)
        s.box((0, .23, .02), (.13, .11, .3), ORANGE, .04, pitch=12); s.box((0, .13, -.05), (.09, .24, .1), NAVY, .035, pitch=-14)
        s.box((0, .205, .175), (.1, .06, .02), "#40d8c0", .008, pitch=12, glow="BeaconStrip")
    coil = [(.62-.12+.05*math.cos(t)-.012*t, 1.2+.05*math.sin(t), .12-.012*t) for t in np.linspace(0, 8*math.pi, 60)]
    s.tube(coil, .012, RUBBER, 6)
    s.box((1.36, 1.29, .1), (.5, .3, .46), WARM, .06); s.box((1.36, 1.3, .335), (.34, .03, .02), DEEP, .006)
    s.box((1.36, 1.22, .39), (.28, .008, .16), PAPER, .002, pitch=22); s.cyl((1.53, 1.43, .24), .025, .02, "#40d8c0", seg=10, glow="BeaconStrip")
    s.box((-1.3, 1.18, .25), (.62, .07, .5), FLANGE, .03); s.box((-1.3, 1.235, .25), (.56, .03, .44), SILVER, .012)
    s.box((-1.3, 1.2, .535), (.26, .07, .05), DEEP, .015)
    s.cyl((-.52, 1.15, .42), .075, .16, ORANGE, seg=18); s.cyl((-.52, 1.305, .42), .062, .008, "#3a2a20", seg=16, b=.002); s.ring((-.43, 1.23, .42), .045, .014, ORANGE, 14, 6, pitch=90)
    s.box((-.06, 1.156, .38), (.42, .012, .3), PAPER, .003, yaw=8); s.box((-.02, 1.166, .37), (.40, .01, .28), "#dfe7e6", .003, yaw=-3)
    s.lamp((0, 2.7, .6), "#fff0d8", 7, 1.6)
    s.save(False)


def contracts_terminal():
    s = Site("contracts_terminal")
    s.part("Console")
    s.box((0, .05, 0), (2.0, .1, .95), FLANGE, .03); s.box((0, .12, 0), (1.86, .06, .82), DEEP, .02)
    for x in (-.62, .62):
        s.box((x, .66, -.1), (.2, 1.1, .34), NAVY, .05); s.box((x, .56, .085), (.08, .8, .03), ORANGE, .01)
    s.box((0, .5, -.12), (1.1, .5, .16), FRAME, .04)
    s.tube([(-.3, .1, -.2), (-.3, .9, -.24), (-.18, 1.3, -.25)], .035, RUBBER, 8); s.tube([(-.2, .1, -.2), (-.2, .9, -.24), (-.08, 1.3, -.25)], .035, RUBBER, 8)
    # ledge: keypad, two keys, printer
    s.box((0, 1.12, .24), (2.44, .12, .5), WARM, .045, pitch=9)
    s.box((0, 1.05, .1), (2.3, .16, .3), NAVY, .05)
    with s.push((0, 1.185, .25), pitch=9):
        s.box((-.55, .0, .02), (.66, .02, .26), DEEP, .008)
        for r in range(3):
            for c in range(8): s.box((-.82+c*.077, .016, -.055+r*.075), (.058, .02, .052), "#cfd4d2" if (r, c) != (2, 7) else ORANGE, .008)
        s.cyl((.02, -.005, .02), .05, .035, "#1f8f8a", seg=18, b=.01); s.cyl((.18, -.005, .02), .05, .035, FLANGE, seg=18, b=.01)
        s.box((.78, .045, .0), (.6, .12, .34), NAVY, .03); s.box((.74, .108, .03), (.40, .01, .035), DEEP, .003)
    # screen housing, tilted back
    with s.push((0, 1.98, -.06), pitch=-9):
        s.box((0, 0, -.05), (2.62, 1.6, .16), NAVY, .07); s.box((0, 0, .035), (2.5, 1.48, .03), DEEP, .012)
        s.box((0, 0, -.17), (1.7, 1.0, .14), FRAME, .06)
        for i in range(6): s.box((-.5+i*.2, .3, -.245), (.1, .3, .02), DEEP, .006)
        s.box((0, .86, -.05), (2.62, .16, .2), WARM, .05); s.box((0, .965, -.05), (2.66, .06, .24), ORANGE, .02); s.text("CONTRACTS", (-.86, .862, .055), .085, NAVY, depth=.015)
        s.text("FLIGHT OFFICE  /  03", (.86, .862, .055), .05, NAVY, depth=.015)
        s.solid((0, 0, -.05), (2.62, 1.7, .3))
    s.solid((0, .6, .1), (2.3, 1.2, .72))
    s.part("Slip", (.74, 1.30, .27), 0)
    s.box((.74, 1.41, .25), (.34, .26, .008), PAPER, .003, pitch=-14)
    for i, w in enumerate((.24, .28, .2, .26)): s.box((.74-(.28-w)/2, 1.49-i*.045, .234+i*.011), (w, .012, .012), NAVY if i else ORANGE, .002, pitch=-14)
    s.part("SlipLamp")
    s.cyl((1.0, 1.29, .235), .035, .03, AMBER, seg=14, glow="BeaconAmber")
    s.save(False)


ALL = [supply_tube, parts_counter, contracts_terminal]
for build in ALL:
    if len(sys.argv) < 2 or build.__name__ in sys.argv[1:]: build()
