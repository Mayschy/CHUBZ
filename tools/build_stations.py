"""One station per region. Local frame of scripts/flight/station_site.gd: the 80 m pad is centred on
the origin, pump on the west edge at x = -36, beacon on the north-east corner. These builders own the
buildings, the pad surface and the scenery; pump, beacon light and sign text stay in the script."""
from site_props import *

HALF = 40.0


def slab(s, color, edge=CONCRETE, mark=CREAM, ring=AMBER, grid=5):
    """The landing square: flat, 1 cm above the collision surface, with its markings."""
    s.part("Pad")
    s.box((0, -.14, 0), (HALF*2, .3, HALF*2), color, .03, grid=grid)
    for q in (-1, 1):
        s.box((0, -.13, q*(HALF+.8)), (HALF*2+3.2, .30, 1.6), edge, .06, grid=grid)
        s.box((q*(HALF+.8), -.13, 0), (1.6, .30, HALF*2), edge, .06, grid=grid)
        s.box((0, .024, q*(HALF-1.4)), (HALF*2-3, .012, .4), mark, .003, grid=20)
        s.box((q*(HALF-1.4), .025, 0), (.4, .012, HALF*2-3), mark, .003, grid=20)
    s.lathe((0, .018, 0), [(15.2, 0), (15.2, .012), (13.9, .012), (13.9, 0)], ring, 80)
    s.lathe((0, .018, 0), [(7.0, 0), (7.0, .012), (6.5, .012), (6.5, 0)], mark, 60)
    for x in (-3.4, 3.4): s.box((x, .035, 0), (1.3, .014, 7.6), mark, .003)
    s.box((0, .035, 0), (5.6, .014, 1.3), mark, .003)
    for i in range(7): s.box((-29.6-.95*i, .026, 0), (.5, .012, 5.4), AMBER if i % 2 else NAVY, .003, yaw=26)


def ribbon(s, pts, width, color, y=.02, glow=None, seed=1):
    """A crack: a flat strip with an uneven width."""
    g = np.random.default_rng(seed)
    P = np.array(pts, float); n = len(P); V, F = [], []
    for i in range(n):
        d = P[min(i+1, n-1)]-P[max(i-1, 0)]; d = d/np.linalg.norm(d); a = np.array([d[2], 0, -d[0]])
        w = width*(.15 if i in (0, n-1) else g.uniform(.6, 1.3))
        V += [P[i]*(1, 0, 1)+a*w+(0, y, 0), P[i]*(1, 0, 1)-a*w+(0, y, 0)]
    for i in range(n-1): F += [(2*i, 2*i+1, 2*i+2), (2*i+1, 2*i+3, 2*i+2)]
    V = np.array(V)
    if np.cross(V[1]-V[0], V[2]-V[0])[1] < 0: F = [(a, c, b) for a, b, c in F]
    s.add(V, np.tile((0, 1., 0), (len(V), 1)), F, color, glow)


def wander(g, x, z, n, step):
    out = [(x, 0, z)]; a = g.uniform(0, 2*math.pi)
    for _ in range(n):
        a += g.uniform(-.8, .8); out.append((out[-1][0]+math.sin(a)*step, 0, out[-1][2]+math.cos(a)*step))
    return out


def service(s, body, trim, roof, sign=(18, 0, 47), title="", board=NAVY, tank="round"):
    """What every station has: free fuel, a beacon tower and a board with the name. The script adds
    the live parts on top: pump screen and lamp (x = -35.61), strobe on the tower at 16.45 m."""
    s.part("Fuel")
    with s.push((-36, 0, 0), yaw=90):                     # local +z looks at the pad
        s.box((0, .075, 0), (2.4, .15, 2.4), CONCRETE, .05, hit=True)
        s.box((0, .92, 0), (1.12, 1.55, .7), body, .13, hit=True)
        s.box((0, .28, .01), (1.18, .24, .77), NAVY, .05); s.box((0, 1.64, .0), (1.2, .2, .76), trim, .07)
        s.box((0, 1.12, .345), (.78, .52, .04), DARK, .02)
        s.ball((0, 1.76, 0), .14, NAVY, (1, .5, 1), 14, rows=6)
        for x in (-.95, .95): s.tube([(x, .1, -.6), (x, 2.75, -.6)], .07, STEEL, 8); s.solid((x, 1.4, -.6), (.12, 2.7, .12))
        s.ring((-.72, .72, .12), .27, .045, RUBBER, 22, 7, roll=90); s.ring((-.72, .72, .02), .27, .045, RUBBER, 22, 7, roll=90)
        s.box((-.3, 1.0, .40), (.16, .3, .12), trim, .03); s.cyl((-.62, .52, .12), .05, .5, SILVER, roll=-90, seg=10)
        if roof == "tea":
            s.lathe((0, 2.7, 0), [(1.75, -.12), (1.75, 0), (1.3, .34), (.6, .55), (.16, .6), (.14, .72), (.26, .86), (.2, 1.02), (0, 1.08)], trim, 30)
        elif roof == "snow":
            s.box((0, 2.78, -.1), (2.7, .14, 2.2), body, .05, roll=4); drift(s, (0, 2.88, -.1), .95, .42, SNOW)
            icicles(s, (-1.3, 2.72, 1.0), (1.3, 2.8, 1.0), 14, .55, 2)
        elif roof == "straw":
            s.lathe((0, 2.62, 0), [(1.9, 0), (1.75, .12), (.9, .72), (.12, 1.15), (0, 1.15)], "#c9a052", 14, sharp=20)
            s.lathe((0, 2.98, 0), [(1.32, .02), (1.36, .1), (1.1, .3)], trim, 14)
        elif roof == "slate":
            s.box((0, 2.95, .42), (2.9, .12, 1.5), BASALT, .03, pitch=26); s.box((0, 2.95, -.62), (2.9, .12, 1.5), BASALT, .03, pitch=-26); s.box((0, 3.27, -.1), (3.0, .14, .22), trim, .04)
        else:
            for i in range(5): s.box((-1.12+.56*i, 2.8+.1*(i % 2), 0), (.6, .1, 2.3), [trim, STEEL][i % 2], .03)
        s.text("FREE FUEL", (0, 2.32, -.52), .29, CREAM, depth=.06); s.box((0, 2.32, -.58), (1.9, .46, .06), NAVY, .02)
    with s.push((-49, 0, 0)):
        for z in (-2.6, 2.6): s.box((0, .45, z), (2.6, .9, .6), CONCRETE, .08, hit=True)
        if tank == "round":
            for z in (-2.4, 2.4): s.ball((0, 2.5, z), 2.1, body, seg=32, rows=18); s.ring((0, 2.5, z), 2.1, .1, trim, 32, 6); s.drum((0, .5, z), 1.9, 4.0)
            s.tube([(0, 4.6, -2.4), (0, 5.0, -2.0), (0, 5.0, 2.0), (0, 4.6, 2.4)], .12, SILVER, 9)
        else:
            s.lathe((0, 2.3, -4.6), [(0, 0), (.9, .1), (1.4, .5), (1.6, 1.1), (1.6, 8.1), (1.4, 8.7), (.9, 9.1), (0, 9.2)], body, 32, pitch=90, sharp=45)
            for z in (-2.6, 0, 2.6): s.ring((0, 2.3, z), 1.62, .08, trim, 32, 6, pitch=90)
            s.solid((0, 2.3, 0), (2.8, 3.0, 9.0))
        if tank == "round": s.box((1.76, 2.5, 0), (.14, 1.15, 2.7), NAVY, .05); s.text("FUEL", (1.85, 2.5, 0), .7, CREAM, yaw=90, depth=.08)
        else: s.text("FUEL", (1.62, 2.4, 0), .75, CREAM if sum(lin(body)) < .9 else NAVY, yaw=90, depth=.3)
        s.tube([(1.2, .3, 0), (12.0, .3, 0)], .11, STEEL, 8)
        for x in (3, 6, 9): s.box((x, .15, 0), (.3, .3, .36), CONCRETE, .03)
    s.part("Beacon")
    with s.push((46, 0, -46)):
        s.lathe((0, 0, 0), [(2.4, 0), (2.4, .4), (1.9, .7), (1.7, .7)], CONCRETE, 26)
        for k in range(6):
            r = 1.55-.15*k; s.lathe((0, .6+2.2*k, 0), [(r, 0), (r-.15, 2.2)], trim if k % 2 == 0 else CREAM, 26)
        s.lathe((0, 13.6, 0), [(.65, 0), (1.5, .5), (1.5, .75), (.8, .8)], NAVY, 26)
        for i in range(10):
            a = i*.628; s.tube([(math.sin(a)*1.4, 14.35, math.cos(a)*1.4), (math.sin(a)*1.4, 15.1, math.cos(a)*1.4)], .035, SILVER, 5)
        s.ring((0, 15.1, 0), 1.4, .05, SILVER, 26, 6); s.cyl((0, 14.4, 0), .55, 1.3, SILVER, seg=18)
        door(s, (0, .55, -1.5), 180, .9, 1.7, body, False)
        for y in (5, 9.4): porthole(s, (0, y, -(1.55-.068*y+.05)), .28, 180, NAVY)
        s.drum((0, 0, 0), 1.5, 14)
    s.part("Sign")
    with s.push(sign):
        for x in (-3.7, 3.7): s.tube([(x, 0, 0), (x, 4.9, 0)], .15, WOOD, 9); s.ball((x, 5.0, 0), .24, trim, seg=12, rows=7); s.solid((x, 2.4, 0), (.3, 4.8, .3))
        s.box((0, 3.35, 0), (8.0, 2.3, .22), board, .09, hit=True); s.box((0, 4.52, 0), (8.3, .2, .34), trim, .06); s.box((0, 2.18, 0), (8.3, .2, .34), trim, .06)
        for yaw in (0, 180): s.text(title, (0, 3.72, .13*(1 if yaw == 0 else -1)), .78, CREAM, yaw=yaw, depth=.08)
        for x in (-2.4, 2.4): s.tube([(x, 4.6, 0), (x, 5.0, -.5), (x, 4.9, -.85)], .04, NAVY, 6); s.cyl((x, 4.72, -.9), .22, .16, NAVY, r2=.1, seg=12)
        s.lamp((0, 4.6, -1.8), "#ffd9a0", 12, 5.)
    s.lamp((-34, 3.4, 0), "#ffd9a0", 14, 5.)
    s.part("Pad")
    s.text(title, (0, .036, 24), 2.2, CREAM, yaw=180, pitch=-90, depth=.012); s.text("FUEL", (-22, .036, -6), 1.3, AMBER, yaw=180, pitch=-90, depth=.012)


def kettle():
    """Kettle Flats: a tea shop shaped like what it sells."""
    s = Site("kettle")
    slab(s, "#59615f")
    s.part("Kettle")
    with s.push((-15, 0, 58)):
        s.lathe((0, 0, 0), [(0, 0), (8.4, 0), (8.6, .3), (8.6, .9), (8.2, 1.1)], STONE, 48)
        s.lathe((0, 1.0, 0), [(6.6, 0), (7.6, 1.2), (8.0, 3.0), (7.7, 5.0), (6.6, 7.0), (4.6, 8.5), (3.3, 8.9), (3.3, 9.3), (3.6, 9.4)], "#e2603c", 56, sharp=50)
        s.lathe((0, 1.0, 0), [(7.72, 1.3), (7.86, 1.4), (8.04, 2.0), (8.06, 2.6), (7.96, 2.7)], CREAM, 56)
        s.lathe((0, 10.35, 0), [(3.7, 0), (3.7, .3), (3.2, .9), (1.6, 1.5), (.5, 1.7), (.35, 2.0), (.75, 2.3), (.85, 2.7), (.6, 3.1), (0, 3.2)], NAVY, 40, sharp=45)
        s.tube([(math.cos(a)*7.4, 6.0+math.sin(a)*7.6, 0) for a in np.radians(np.linspace(8, 172, 19))], .42, NAVY, 12)
        s.tube([(math.cos(a)*7.4, 6.0+math.sin(a)*7.6, 0) for a in np.radians(np.linspace(62, 118, 9))], .62, WOOD, 12)
        q = np.linspace(0, 1, 11)                               # spout
        s.tube([(6.4+5.2*t, 3.2+5.8*t**1.7, 0) for t in q], [1.5-.9*t for t in q], "#e2603c", 20)
        s.lathe((11.6, 8.9, 0), [(.55, 0), (.8, .25), (.72, .3), (.5, .1)], CREAM, 20, roll=-38)
        s.smoke((12.4, 9.9, 0), "steam", 1.7)
        door(s, (0, 1.0, -8.05), 180, 1.7, 2.6, TEAL)
        steps(s, (0, 0, -8.9), 5, 3.0, 180)
        for a in (-62, -34, 34, 62):
            with s.push((0, 4.3, 0), yaw=180+a): porthole(s, (0, 0, 8.02), .85, 0, CREAM)
        for a in (100, 140, -100, -140, 180): 
            with s.push((0, 4.3, 0), yaw=180+a): porthole(s, (0, 0, 8.02), .7, 0, CREAM)
        with s.push((0, 7.6, 0), yaw=180): s.text("TEA & FUEL", (0, 0, 6.8), .95, CREAM, pitch=-28, depth=.3)
        for i in range(6): lampost(s, (-6+2.4*i, 0, -13.6), 180, 3.6) if i in (0, 5) else None
        s.drum((0, 0, 0), 8.0, 9); s.lamp((0, 4, -10), "#ffcf8a", 20, 9.)
    s.part("Garden")
    for i, (x, z, c) in enumerate(((-3.5, 47.5, TEAL), (1.5, 50.5, AMBER), (2.8, 45.8, PINK), (-27.5, 47, SKY))):
        s.lathe((x, 0, z), [(0, 0), (.9, 0), (1.5, .75), (1.62, 1.2), (1.5, 1.2), (1.3, .7), (0, .7)], c, 26)         # teacup tubs
        s.ring((x+1.75, .75, z), .36, .1, c, 18, 7, pitch=90)
        s.lathe((x, 1.04, z), [(1.45, 0), (0, .04)], "#7a4a2a", 24)
        s.lathe((x, 0, z), [(1.7, .02), (2.2, .1), (2.2, .16), (.9, .1)], CREAM, 28)
        s.solid((x, .6, z), (2.4, 1.2, 2.4))
        s.smoke((x, 1.3, z), "steam", .5)
    for i in range(9):                                            # sugar cubes for seats
        a = i*2.1
        s.box((-3+math.sin(a)*5.2, .32, 48.6+math.cos(a)*3.4), (.62, .62, .62), "#fbf8f0", .07, yaw=i*31)
    s.box((9.5, .5, 55), (.3, 1.0, 12), WOOD, .06); s.box((9.5, 1.0, 55), (.5, .12, 12.4), CREAM, .04)
    bunting(s, (-24, 5.2, 48), (-6, 5.2, 48), 15, 1.0)
    for x in (-24, -6): s.tube([(x, 0, 48), (x, 5.4, 48)], .1, WOOD, 7)
    with s.push((33, 0, 53)):                                    # barrel shed
        s.box((0, .15, 0), (9, .3, 7), CONCRETE, .06)
        for i in range(3): s.prism((0, .3, -2+2*i), [(math.cos(a)*3.6, max(0, math.sin(a)*3.4+.3)) for a in np.radians(np.linspace(0, 180, 13))], 2.0, WOOD if i % 2 else "#b07d4e")
        for z in (-3.1, 0, 3.1): s.prism((0, .3, z), [(math.cos(a)*3.72, max(0, math.sin(a)*3.5+.32)) for a in np.radians(np.linspace(0, 180, 13))], .22, NAVY)
        door(s, (0, .3, -3.15), 180, 1.4, 2.1, ORANGE)
        s.solid((0, 1.8, 0), (7, 3.6, 6.2))
        for i in range(4): barrel(s, (-3.6-.8*(i % 2), .3, -3.6+.8*(i//2)), [TEAL, AMBER, ORANGE, TEAL][i])
    buggy(s, (26.5, 0, 46), 200, TEAL)
    service(s, TEAL, "#e2603c", "tea", title="KETTLE FLATS")
    for i, p in enumerate(((-46, 46), (-49, 41), (47, 30), (50, 12), (-47, 24))): plant(s, (p[0], 0, p[1]), 1.6, WOOD, i)
    dish(s, (46.5, 0, 20), 2.4, "Dish", 1.4)
    s.close_gaps(); s.save()


def polar():
    """Polar Cap: an automatic storm station. The crew left; something still answers the radio."""
    s = Site("polar")
    slab(s, "#6e7d88", "#8fa3ae", "#c7d6de", "#c98a3c")
    g = np.random.default_rng(3)
    for i in range(30):                                           # cracks filled with ice, drifts over the markings
        x, z = g.uniform(-38, 38, 2)
        ribbon(s, wander(g, x, z, 6, 2.2), .13, "#4f86a8", .036, None, i)
    for i in range(30):                                           # banks blown against the kerb
        t = g.uniform(-40, 40); q = g.integers(4); e = g.uniform(39.5, 43)
        x, z = [(t, e), (t, -e), (e, t), (-e, t)][q]
        if x < -26 and abs(z) < 9: continue
        drift(s, (x, 0, z), g.uniform(1.0, 2.2), g.uniform(.35, .9), SNOW, (0 if q < 2 else 90)+g.uniform(-12, 12), 2.6)
    s.part("Hull")
    with s.push((-14, 0, 60)):
        def module(x, z, yaw, L, tilt=0, sink=0, dead=False, color="#c65a3a"):
            with s.push((x, 3.2-sink, z), yaw, roll=tilt):
                for q in (-L*.36, L*.36):
                    for w in (-1.7, 1.7): s.tube([(q, -1.5, w), (q*1.05, -4.4, w*1.35)], .2, STEEL, 8)
                with s.push((0, 0, 0), roll=90):
                    s.lathe((0, -L/2, 0), [(0, 0), (1.5, .05), (2.25, .5), (2.4, 1.2), (2.4, L-1.2), (2.25, L-.5), (1.5, L-.05), (0, L)], color, 30, sharp=40)
                for q in np.linspace(-L/2+1.8, L/2-1.8, max(2, int(L/2.6))):
                    with s.push((q, 0, 0), roll=90): s.cyl((0, -.14, 0), 2.47, .28, "#dfe6e8" if not dead else STEEL, seg=30, b=.04)
                for q in np.linspace(-L/2+3, L/2-3, max(2, int(L/3.4))):
                    s.box((q, .35, -2.32), (1.25, 1.0, .3), NAVY, .12); s.box((q, .35, -2.46), (1.0, .76, .08), "#bcd8e4" if dead else GLASS, .05, glow=None if dead else "BeaconWindow")
                    if dead: s.box((q, .35, -2.54), (1.35, .16, .06), WOOD, .02, roll=g.uniform(-22, 22)); s.box((q, .35, -2.56), (1.35, .16, .06), WOOD, .02, roll=g.uniform(20, 50))
                s.ball((0, 1.72, 0), 1, SNOW, (L*.48, 1.05, 2.25), 26, rows=9, cut=0)
                icicles(s, (-L*.45, -.6, -2.2), (L*.45, -.6, -2.2), int(L*2.2), 1.3, int(L*7))
                s.solid((0, 0, 0), (L, 4.6, 4.6))
        module(0, 0, 4, 15)
        module(12.5, 4.0, -38, 11, tilt=-9, sink=1.4, dead=True, color="#a9493a")
        module(-13, 3.4, 30, 12, sink=.4, color="#c65a3a")
        s.ball((-6.2, 3.4, 1.6), 2.5, "#dfe6e8", seg=26, rows=14)                      # joints
        s.ball((6.6, 2.9, 1.6), 2.4, "#dfe6e8", seg=26, rows=14)
        with s.push((-1, 0, -3.3), yaw=180):
            steps(s, (0, .2, 1.8), 6, 2.0, 0, .3, .42, STEEL)
            door(s, (0, 1.9, -.7), 0, 1.4, 2.2, ORANGE)
        drift(s, (4.6, 0, -2.4), 2.4, 1.7, SNOW, 12, 1.7); drift(s, (16, 0, 4.5), 4.0, 3.0, SNOW, -30, 1.7); drift(s, (-16, 0, 1.6), 3.2, 2.0, SNOW, 25, 1.7); drift(s, (0, 0, 4.4), 3.4, 3.8, SNOW, 0, 2.6)
        s.lamp((0, 3.4, -5), "#ffb46a", 15, 8.)
        with s.push((-4.8, 0, -7.4), yaw=172, roll=-5):               # the last shift left a note
            for x in (-1.5, 1.5): s.tube([(x, -.3, 0), (x, 2.3, 0)], .09, WOOD, 7)
            s.box((0, 1.75, .06), (3.9, 1.3, .12), WOOD, .04); s.text("STAFF: 0", (0, 1.98, .14), .46, CREAM, depth=.05); s.text("BACK IN SPRING", (0, 1.44, .14), .25, CREAM, depth=.05)
            s.ball((0, 2.36, .06), 1, SNOW, (2.0, .24, .22), 16, rows=6, cut=0)
    s.part("Mast")                                                # snapped radio mast, frozen where it fell
    with s.push((17, 0, 55)):
        for x, z in ((-1.1, -1.1), (1.1, -1.1), (1.1, 1.1), (-1.1, 1.1)): s.tube([(x, 0, z), (x*.62, 10, z*.62)], .13, RED, 7)
        for k in range(5):
            y = 1+2*k; r = 1.1-.042*y
            for a, b in (((-r, -r), (r, -r)), ((r, -r), (r, r)), ((r, r), (-r, r)), ((-r, r), (-r, -r))): s.tube([(a[0], y, a[1]), (b[0], y+1.8, b[1])], .05, "#dfe6e8", 5)
        with s.push((0, 10, 0), yaw=30, roll=-112):
            for x, z in ((-.66, -.66), (.66, -.66), (.66, .66), (-.66, .66)): s.tube([(x, 0, z), (x*.4, 11.5, z*.4)], .1, "#dfe6e8", 6)
            for k in range(5): s.tube([(-.6+.05*k, 1+2*k, -.6), (.6-.05*k, 2.6+2*k, -.6)], .045, RED, 5); s.tube([(-.6+.05*k, 1+2*k, .6), (.6-.05*k, 2.6+2*k, .6)], .045, RED, 5)
            icicles(s, (0, 1, 0), (.1, 1, 0), 1)
        with s.push((9.0, .5, 4.6), yaw=70, pitch=58):
            t = np.linspace(0, 1, 9)
            s.lathe((0, 0, 0), [(3.4*k, 1.2*k*k) for k in t]+[(3.4*k, .16+1.2*k*k) for k in t[::-1]], "#cfd9dd", 34, sharp=60)
            s.ball((0, .5, 0), 1, SNOW, (2.6, .7, 2.3), 20, rows=7, cut=0)
        s.drum((0, 0, 0), 1.3, 10); drift(s, (.5, 0, -.5), 2.6, 1.3)
        icicles(s, (-.7, 10, -.7), (.7, 10, -.7), 7, 1.1, 5)
    s.part("Wind")                                                # wind turbine still turning, slowly
    s.cyl((-38, 0, 58), .42, 13, "#dfe6e8", r2=.26, seg=16, hit=True); drift(s, (-38, 0, 58), 2.4, 1.2)
    s.box((-38, 13.1, 57.6), (.9, .9, 2.2), ORANGE, .2)
    s.part("Rotor", (-38, 13.1, 56.3), 5)
    for k in range(3):
        with s.push((-38, 13.1, 56.3), roll=k*120+12):
            s.box((0, 2.9, 0), (.55, 5.2, .12), "#dfe6e8", .05, taper=.45)
            s.box((.12, 2.6, -.05), (.5, 3.4, .1), "#bfe3f2", .04)
    s.ball((-38, 13.1, 56.1), .5, ORANGE, seg=16, rows=9)
    s.part("Hull")
    service(s, "#c65a3a", RED, "snow", (30, 0, 46), "POLAR CAP", "#3d5566", "long")
    s.part("Hull")
    drift(s, (-50.5, 0, 0), 3.0, 1.5, SNOW, 90, 2.0); s.ball((-49, 3.7, 0), 1, SNOW, (1.3, .4, 4.2), 20, rows=7, cut=0); drift(s, (26.5, 0, 47), 1.8, 1.0); drift(s, (33.8, 0, 46), 1.5, .8); drift(s, (47, 0, -45), 3.2, 1.6)
    for x, z, h in ((40, 48, 2.2), (-30, 47, 1.7), (47, 34, 2.6), (47, -8, 3.4), (-47, -26, 3.0), (12, -48, 2.6), (-18, -47, 3.1)): drift(s, (x, 0, z), h*2.2, h, SNOW, g.uniform(-40, 40), 1.9)
    for i in range(16):                                           # ice blades
        a = g.uniform(0, 2*math.pi); r = g.uniform(50, 60)
        x, z = math.sin(a)*r, math.cos(a)*r
        if (z > 44 and abs(x) < 34) or max(abs(x), abs(z)) < 45 or (x < -40 and abs(z) < 13): continue
        for k in range(4):
            with s.push((x+g.uniform(-1.4, 1.4), -.4, z+g.uniform(-1.4, 1.4)), yaw=g.uniform(0, 360), pitch=g.uniform(-24, 24)):
                h = g.uniform(1.4, 4.6)
                s.lathe((0, 0, 0), [(.5*h/3, 0), (.42*h/3, h*.7), (0, h)], "#a9dcf2", 5, sharp=5)
    with s.push((3.5, 0, 46), yaw=-25, roll=6):                    # snowed-in buggy
        buggy(s, (0, -.1, 0), 0, "#c65a3a"); drift(s, (0, .25, .3), 1.5, .9)
    crate(s, (7.5, -.2, 49), 1.2, WOOD, 20); crate(s, (9.1, -.5, 49.6), 1.3, STEEL, -14); drift(s, (8.2, 0, 50.2), 1.8, 1.0)
    s.close_gaps(); s.save()


def dune():
    """Dune Sea: adobe domes, sails for shade, a well that gives sand."""
    DUST = "#c4713f"                                               # the sand of this region is red
    s = Site("dune")
    slab(s, "#b98a62", "#cf9a6c", "#f4e7cc", "#2a9d95")
    g = np.random.default_rng(5)
    for i in range(9):
        for k in range(9):
            if (i+k) % 2: s.box((-35.5+8.9*i, .012, -35.5+8.9*k), (8.6, .012, 8.6), "#a87a54", .003, grid=20)
    for i in range(18):
        a = g.uniform(0, 2*math.pi); r = g.uniform(32, 47)
        x, z = max(-41, min(41, math.sin(a)*r)), max(-41, min(41, math.cos(a)*r))
        if x < -26 and abs(z) < 9: continue
        t = g.uniform(-40, 40); q = i % 4; e = g.uniform(40, 43)
        x, z = [(t, e), (t, -e), (e, t), (-e, t)][q]
        if x < -26 and abs(z) < 9: continue
        drift(s, (x, 0, z), g.uniform(1.0, 2.0), g.uniform(.25, .6), DUST, (0 if q < 2 else 90)+g.uniform(-14, 14), 3.0)
    MUD, CLAY = "#e2b98a", "#c98f5c"
    s.part("Domes")
    with s.push((-12, 0, 60)):
        def dome(x, z, r, h, tall=0):
            with s.push((x, 0, z)):
                s.lathe((0, 0, 0), [(r*1.08, 0), (r*1.05, .5), (r, .9), (r, tall+.6)]+[(r*math.cos(a), tall+.6+h*math.sin(a)) for a in np.radians(np.linspace(8, 90, 10))], MUD, 40, sharp=50)
                s.lathe((0, tall+.25, 0), [(r*1.0, 0), (r*1.05, .12), (r*1.05, .4), (r*1.0, .5)], TEAL, 40)
                for i in range(10): 
                    with s.push((0, tall+.6+h*.55, 0), yaw=i*36): s.tube([(0, 0, r*.72), (0, .06, r*1.02)], .09, WOOD, 6)
                s.cyl((0, tall+.5+h, 0), .5, .7, CLAY, seg=16); s.ball((0, tall+1.5+h, 0), .34, AMBER, seg=14, rows=8)
                s.drum((0, 0, 0), r, tall+h)
        dome(0, 0, 5.6, 4.6, 1.4); dome(-9.5, 1.5, 4.0, 3.4, .6); dome(8.8, 2.4, 4.4, 3.6, 2.6); dome(3.4, 8, 3.4, 2.8)
        with s.push((0, 0, -5.5)):                                 # arched porch
            s.prism((0, 0, 0), [(-2.0, 0), (2.0, 0)]+[(math.cos(a)*2.0, 2.2+math.sin(a)*1.7) for a in np.radians(np.linspace(0, 180, 13))], 2.2, CLAY)
            s.prism((0, 0, -1.02), [(-1.2, 0), (1.2, 0)]+[(math.cos(a)*1.2, 1.9+math.sin(a)*1.1) for a in np.radians(np.linspace(0, 180, 11))], .3, NAVY)
            s.prism((0, .1, -1.14), [(-1.0, 0), (1.0, 0)]+[(math.cos(a)*1.0, 1.8+math.sin(a)*.95) for a in np.radians(np.linspace(0, 180, 11))], .2, TEAL)
        for a in (-50, 50): 
            with s.push((0, 2.5, 0), yaw=180+a): porthole(s, (0, 0, 5.6), .7, 0, TEAL)
        with s.push((8.8, 3.4, 2.4), yaw=180): porthole(s, (0, 0, 4.4), .7, 0, ORANGE)
        with s.push((-9.5, 2.0, 1.5), yaw=195): porthole(s, (0, 0, 4.0), .6, 0, ORANGE)
        for x, z, h in ((-4.6, 6.4, 11), (11.6, 8.2, 9)):          # wind towers
            s.box((x, h/2, z), (2.4, h, 2.4), MUD, .2, hit=True, taper=.9)
            for y in (h*.72, h*.86):
                for yaw in (0, 90, 180, 270):
                    with s.push((x, y, z), yaw):
                        for q in (-.5, 0, .5): s.box((q, 0, 1.12), (.26, 1.1, .16), NAVY, .04)
            s.box((x, h+.15, z), (2.7, .4, 2.7), TEAL, .1)
            for q in (-1, 1): s.tube([(x-1.6, h*.5, z+q*.6), (x+1.6, h*.5, z+q*.6)], .09, WOOD, 6)
        s.text("DUNE SEA", (0, 4.5, -5.75), .8, NAVY, yaw=180, pitch=-16, depth=.24)
        s.lamp((0, 3, -9), "#ffc27a", 18, 9.)
    s.part("Sails")
    poles = [(-28, 47, 5.2), (-16, 45, 3.4), (-20, 53, 6.0), (2, 46, 5.4), (12, 51, 3.6), (8, 43.5, 4.8), (-6, 43.6, 3.2)]
    for x, z, h in poles: s.tube([(x, 0, z), (x, h+.3, z)], .11, WOOD, 7); s.ball((x, h+.35, z), .16, AMBER, seg=10, rows=6)
    def sail(a, b, c, color):
        P = [np.array((poles[i][0], poles[i][2], poles[i][1])) for i in (a, b, c)]
        n = 9; V, F = [], []
        idx = {}
        for i in range(n+1):
            for j in range(n+1-i):
                u, v = i/n, j/n; w = 1-u-v
                p = P[0]*u+P[1]*v+P[2]*w
                p = p-(0, 3.4*(u*v+v*w+w*u)*.8, 0)
                pull = 1-.32*(1-max(u, v, w))*1.2
                p = p*pull+(P[0]+P[1]+P[2])/3*(1-pull)
                idx[i, j] = len(V); V.append(p)
        for i in range(n):
            for j in range(n-i):
                F.append((idx[i, j], idx[i+1, j], idx[i, j+1]))
                if j < n-i-1: F.append((idx[i+1, j], idx[i+1, j+1], idx[i, j+1]))
        V = np.array(V); nrm = np.cross(P[1]-P[0], P[2]-P[0]); nrm = nrm/np.linalg.norm(nrm)
        if nrm[1] < 0: nrm = -nrm
        s.add(V, np.tile(nrm, (len(V), 1)), F, color); s.add(V-nrm*.03, np.tile(-nrm, (len(V), 1)), F, color)
    sail(0, 1, 2, "#e8663a"); sail(3, 4, 5, TEAL); sail(5, 6, 3, AMBER)
    for i, (x, z) in enumerate(((-21, 47.6), (6.8, 46.8))):
        s.box((x, .25, z), (3.6, .12, 2.4), ["#a83c3c", "#3c6fa8"][i], .03)
        for q in range(4): s.ball((x-1.2+.8*q, .5, z+.5*(-1)**q), .42, [AMBER, ORANGE, PINK, TEAL][q], (1, .5, 1), 14, rows=7)
    s.part("Yard")
    with s.push((24, 0, 52)):                                      # the well
        s.lathe((0, 0, 0), [(1.9, 0), (1.9, 1.1), (1.75, 1.2), (1.4, 1.2), (1.35, .6), (0, .6)], CLAY, 26); s.cyl((0, .5, 0), 1.35, .3, DUST, seg=22)
        for x in (-1.6, 1.6): s.tube([(x, 1.0, 0), (x, 3.4, 0)], .12, WOOD, 7)
        s.tube([(-1.8, 3.0, 0), (1.8, 3.0, 0)], .1, WOOD, 7); s.lathe((0, 3.3, 0), [(2.3, 0), (0, 1.2)], TEAL, 4, yaw=45, sharp=5)
        s.tube([(0, 3, 0), (0, 1.7, 0)], .025, RUBBER, 4); s.lathe((0, 1.2, 0), [(.2, 0), (.3, .5)], SILVER, 12)
        s.drum((0, 0, 0), 1.9, 1.2)
    for i in range(6):                                              # half buried mirrors
        with s.push((44+3.2*(i % 2), 0, -26+6.4*i), yaw=-70+3*i):
            s.tube([(0, 0, 0), (0, 1.9, 0)], .14, STEEL, 7)
            s.box((0, 2.1, 0), (4.6, .12, 2.8), "#1f4f86", .03, pitch=34); s.box((0, 2.04, 0), (4.8, .1, 3.0), CREAM, .03, pitch=34)
            drift(s, (.4, 0, 1.2), 1.6, .9, DUST)
    def palm(x, z, h, lean):
        with s.push((x, 0, z), yaw=lean*50):
            pts = [(lean*1.4*(t**2), h*t, 0) for t in np.linspace(0, 1, 7)]
            for p, q in zip(pts[:-1], pts[1:]): s.tube([p, q], .2, "#9a7048", 8); s.tube([q, (q[0], q[1]+.12, 0)], .27, "#7e5a38", 8)
            for i in range(9):
                with s.push(pts[-1], yaw=i*40):
                    q = np.linspace(0, 1, 6); ribs = [(0, .1+.9*t-2.6*t*t, 3.4*t) for t in q]
                    for a, b, w in zip(ribs[:-1], ribs[1:], (.5, .74, .72, .56, .3)):
                        d = math.hypot(b[1]-a[1], b[2]-a[2]); s.box((0, (a[1]+b[1])/2, (a[2]+b[2])/2), (w, .07, d*1.12), LEAF if i % 2 else "#74a94e", .025, pitch=-math.degrees(math.atan2(b[1]-a[1], b[2]-a[2])))
            for i in range(4): s.ball((pts[-1][0]+.3*math.sin(i*1.6), h-.25, .3*math.cos(i*1.6)), .2, "#7a4a2a", seg=10, rows=6)
            s.drum((0, 0, 0), .3, h)
    for x, z, h, l in ((-31, 52, 6.4, 1), (-34, 57, 5.2, -1), (20, 57, 6.8, -1), (28.5, 57, 5.0, 1), (30, 47, 6.0, 1)): palm(x, z, h, l)
    for i, p in enumerate(((-3, 50), (-1.6, 50.6), (-2.4, 51.6))):  # jars
        s.lathe((p[0], 0, p[1]), [(.28, 0), (.55, .5), (.5, .95), (.26, 1.2), (.34, 1.35), (.24, 1.35)], [CLAY, TEAL, CLAY][i], 18)
    for i in range(7):                                              # ribs of something large
        a = math.radians(-60+20*i)
        with s.push((50, 0, 40-3.0*i), yaw=8):
            for q in (-1, 1): s.tube([(q*2.2*math.sin(t)*(.75+.25*math.cos(a)), 3.6*(1-math.cos(t))*.55*(.6+.4*math.cos(a)), 0) for t in np.linspace(.2, 2.6, 9)], .2, "#f2ead6", 8)
    buggy(s, (30, 0, 45), 160, AMBER); crate(s, (33, 0, 46.5), 1.1, WOOD, 12); crate(s, (34.4, 0, 46), 1.0, TEAL, -20)
    service(s, MUD, TEAL, "straw", (19, 0, 45.5), "DUNE SEA", "#7a3f2a")
    dish(s, (-44, 0, 44), 2.2, "Dish", 1.1, color="#f2ead6")
    s.close_gaps(); s.save()


def ridge():
    """Ash Ridge: an observatory on basalt columns with a cable car nobody trusts."""
    s = Site("ridge")
    slab(s, "#4c4c52", BASALT, "#e8e2d2", ORANGE)
    g = np.random.default_rng(8)
    s.part("Rock")
    def columns(cx, cz, r, h, n, seed=0):
        q = np.random.default_rng(seed)
        for i in range(-8, 9):
            for k in range(-8, 9):
                x, z = i*1.5+(k % 2)*.75, k*1.3
                d = math.hypot(x, z)/r
                if d > 1: continue
                y = h*(1-d**2.2*.8)*q.uniform(.86, 1.1)
                s.cyl((cx+x, -.6, cz+z), .86, y+.6, BASALT if q.random() < .7 else "#4a4850", seg=6, b=.06, yaw=q.uniform(-4, 4))
        s.data["drums"].append([[cx, h*.42, cz], r*.86, h*.84])
    columns(-14, 62, 9.0, 4.6, 0, 1); columns(19, 58, 5.0, 3.0, 0, 2); columns(-37, 60, 4.4, 5.6, 0, 3); columns(48, 30, 3.6, 4.4, 0, 4); columns(-49, 30, 3.2, 3.4, 0, 5); columns(50, -14, 4.0, 5.2, 0, 6); columns(-50, -30, 4.2, 4.0, 0, 7)
    s.part("Observatory")
    s.lathe((-14, 1.4, 62), [(6.6, 0), (6.3, .3), (6.3, 3.1)], STONE, 40)
    with s.push((-14, 4.5, 62)):
        s.lathe((0, 0, 0), [(6.6, 0), (6.6, .4), (6.2, .7), (6.0, .8), (5.8, 4.4), (6.1, 4.6), (6.1, 5.0), (5.6, 5.1)], CREAM, 48)
        for i in range(10):
            with s.push(yaw=i*36+18): s.box((0, 2.6, 5.95), (.7, 4.0, .5), STONE, .12); 
        for i in (3, 4, 6, 7):
            with s.push((0, 2.7, 0), yaw=i*36): window(s, (0, 0, 5.85), 1.5, 1.6, bars=1)
    s.part("Observatory")
    with s.push((-14, 9.6, 62), yaw=196):
        t = np.radians(np.linspace(2, 90, 14))
        s.lathe((0, 0, 0), [(5.6*math.cos(a), 5.4*math.sin(a)) for a in t], ORANGE, 44, arc=316, yaw=22, sharp=60)
        s.lathe((0, 0, 0), [(5.4*math.cos(a), 5.2*math.sin(a)) for a in t[::-1]], NAVY, 44, arc=316, yaw=22, sharp=60)
        for a in (22, -22):
            c = math.radians(a)
            s.tube([(math.sin(c)*5.55*math.cos(q), 5.35*math.sin(q), math.cos(c)*5.55*math.cos(q)) for q in np.radians(np.linspace(0, 80, 12))], .2, CREAM, 7)
        s.ring((0, 0, 0), 5.7, .22, NAVY, 48, 8)
        with s.push((0, 1.2, 0), pitch=42):                 # telescope
            s.cyl((0, -1.5, 0), 1.0, 7.6, CREAM, r2=1.25, seg=30); s.cyl((0, 5.9, 0), 1.42, .7, TEAL, seg=30); s.cyl((0, 6.5, 0), 1.2, .15, GLASS, seg=26, glow="BeaconWindow")
            s.cyl((0, 1.4, 0), 1.24, .5, NAVY, seg=30)
    s.part("Observatory")
    with s.push((-14, 4.5, 55.8), yaw=180):
        door(s, (0, .1, 0), 0, 1.4, 2.3, TEAL)
        steps(s, (0, -4.5, 7.4), 16, 2.6, 0, .29, .44, STONE)
        [s.solid((0, -4.5+.29*(i+.5), 7.4-.44*i), (2.6, .29, .5)) for i in range(16)]
        for x in (-1.5, 1.5): s.tube([(x, .9, .4), (x, -3.6, 7.4)], .06, AMBER, 6); [s.tube([(x, .9-4.5*k/4-1.0, .4+7*k/4), (x, .9-4.5*k/4, .4+7*k/4)], .05, STEEL, 5) for k in range(5)]
        s.lamp((0, 2.8, 2), "#ffc27a", 18, 9.)
    s.text("ASH RIDGE", (-14, 8.35, 55.85), .8, ORANGE, yaw=180, depth=.24)
    s.part("Cable")                                                  # cable car to the peak that is not there
    with s.push((19, 2.6, 58), yaw=74):
        s.box((0, 1.6, 0), (5.2, 3.2, 5.0), WOOD, .16, hit=True)
        s.prism((0, 3.2, 0), [(-3.2, 0), (3.2, 0), (0, 2.6)], 6.0, "#8a3f2c"); s.box((0, 1.7, 2.55), (2.6, 2.4, .2), NAVY, .06)
        window(s, (-2.65, 1.9, 0), 1.6, 1.1, -90); window(s, (2.65, 1.9, 0), 1.6, 1.1, 90)
        s.lathe((0, 3.9, 3.2), [(1.1, 0), (1.25, .08), (1.1, .16)], AMBER, 26, pitch=0)
        s.text("UP", (0, 3.35, 3.05), .7, CREAM, depth=.1)
        for x in (-1.1, 1.1): s.tube([(x, 4.0, 3.2), (x*1.2, 8.8, 23), (x*1.3, 16.5, 44)], .05, RUBBER, 5)
        with s.push((1.1, 5.0, 11)):
            s.tube([(0, 0, 0), (0, 1.35, 0)], .07, STEEL, 6); s.box((0, -1.1, 0), (1.9, 2.1, 2.5), RED, .3); s.box((0, -.8, 0), (1.96, .9, 2.1), GLASS, .1, glow="BeaconWindow"); s.box((0, -1.8, 0), (2.0, .3, 2.6), CREAM, .08)
        s.tube([(-1.8, -2.6, 23), (0, 8.8, 23), (1.8, -2.6, 23)], .2, STEEL, 8); s.box((0, 8.9, 23), (4.4, .4, .6), ORANGE, .1)
    service(s, CREAM, ORANGE, "slate", (18, 0, 46), "ASH RIDGE", NAVY, "long")
    s.part("Yard")
    for i, (x, z, r) in enumerate(((36, 50, 3.0), (44, 44, 2.2), (31, 56, 1.8))): dish(s, (x, 0, z), r, "Dish%d" % i, [.8, -1.3, 1.8][i], 50)
    with s.push((-28.5, 0, 50.5), roll=17, yaw=20):                 # the antenna the storm took
        antenna(s, (0, 0, 0), 7, 3)
    s.box((-30, .3, 47.4), (2.2, .6, .1), AMBER, .03, roll=-6); s.text("SORRY, WIND", (-30, .32, 47.32), .22, NAVY, yaw=180, roll=6, depth=.03)
    for i in range(16):
        a = g.uniform(0, 2*math.pi); r = g.uniform(47, 58); x, z = math.sin(a)*r, math.cos(a)*r
        if (z > 42 and x < 40) or max(abs(x), abs(z)) < 45 or (x < -40 and abs(z) < 13): continue
        rock(s, (x, 0, z), g.uniform(1.0, 2.8), BASALT, i)
    for i, p in enumerate(((3, 47.5), (4.6, 48.3), (3.4, 49.5))): crate(s, (p[0], 0, p[1]), 1.2-.1*i, [WOOD, TEAL, ORANGE][i], 14*i)
    buggy(s, (-22, 0, 45.5), 170, RED)
    with s.push((9, 0, 50)):                                         # fire pit with log seats
        for i in range(8): rock(s, (math.sin(i*.785)*.9, 0, math.cos(i*.785)*.9), .32, STONE, 40+i)
        s.ball((0, .1, 0), .5, "#ff8a3a", (1, .5, 1), 12, "BeaconAmber", 6)
        for a in (30, 140, 250): s.box((math.sin(math.radians(a))*2.3, .3, math.cos(math.radians(a))*2.3), (1.7, .5, .55), WOOD, .2, yaw=a)
        s.smoke((0, .6, 0), "ash", .7); s.lamp((0, 1.2, 0), "#ff9a4a", 9, 6.)
    s.close_gaps(); s.save()


def volcano():
    """Caldera: a lab on stilts over warm ground. Tea water is free."""
    s = Site("volcano")
    slab(s, "#3f3f45", STEEL, "#e8c79a", "#ff7a2a")
    g = np.random.default_rng(12)
    for i in range(10):
        for k in range(10):
            if g.random() < .5: s.box((-36+8*i, .012, -36+8*k), (7.7, .012, 7.7), "#4a4a51", .003, grid=20)
    s.part("Cracks")
    for i in range(26):                                             # glowing seams around the pad
        a = g.uniform(0, 2*math.pi); r = g.uniform(44, 56)
        pts = wander(g, math.sin(a)*r, math.cos(a)*r, 7, 1.7)
        if any(abs(q[0]) < 42.5 and abs(q[2]) < 42.5 for q in pts): continue
        ribbon(s, pts, .42, "#1d181a", .0, None, i); ribbon(s, pts, .17, "#ff6a1e", .02, "BeaconAmber", i)
    s.part("Lab")
    with s.push((-13, 0, 60)):
        for x in (-8, 8):
            for z in (-4.5, 4.5):
                s.box((x, .3, z), (2.0, .7, 2.0), BASALT, .12); s.cyl((x, .4, z), .5, 4.0, STEEL, seg=16, hit=True); s.cyl((x, 2.0, z), .62, .5, AMBER, seg=16)
                s.tube([(x, 1.2, z), (x*.45, 4.2, z*.45)], .16, STEEL, 7)
        s.box((0, 4.4, 0), (22, .7, 14), STEEL, .14, hit=True)
        for a, b in (((-10.8, 4.7, -6.8), (10.8, 4.7, -6.8)), ((-10.8, 4.7, 6.8), (10.8, 4.7, 6.8)), ((-10.8, 4.7, -6.8), (-10.8, 4.7, 6.8)), ((10.8, 4.7, -6.8), (10.8, 4.7, 6.8))): railing(s, a, b, 1.1, AMBER, 2.4)
        s.box((-2.4, 7.0, .8), (13, 4.6, 8.6), CREAM, .7, hit=True)
        s.lathe((-2.4, 9.2, .8), [(0, 0), (4.0, 0), (4.0, .8), (3.4, 1.5), (0, 1.9)], ORANGE, 40)
        for i in range(12):                                          # heat shield skirt
            with s.push((-2.4, 4.0, .8), yaw=i*30): s.box((0, -.3, 4.5), (2.3, .2, 1.8), "#5b4a3d", .06, pitch=14)
        for x in (-6.8, -3.4, 2.4): window(s, (x, 7.4, -3.55), 2.2, 1.6, 180, NAVY, True, 1)
        door(s, (-.6, 4.75, -3.55), 180, 1.4, 2.3, TEAL)
        for z in (-1.6, 2.6): porthole(s, (-8.95, 7.2, z), .8, -90)
        with s.push((7.4, 4.7, 1.2)):                                # sample tank with a slice of glow
            s.cyl((0, 0, 0), 2.2, .6, NAVY, seg=30); s.cyl((0, .5, 0), 1.9, 3.8, "#ff8a3a", seg=28, glow="BeaconAmber"); s.cyl((0, 4.2, 0), 2.2, .7, NAVY, seg=30)
            for i in range(6): s.tube([(math.sin(i*1.047)*2.05, .5, math.cos(i*1.047)*2.05), (math.sin(i*1.047)*2.05, 4.3, math.cos(i*1.047)*2.05)], .12, SILVER, 7)
            vent(s, (0, 4.8, 0), .5, 1.2)
        s.text("CALDERA", (-2.4, 9.0, -3.75), .8, ORANGE, yaw=180, depth=.2)
        with s.push((9.6, 0, -7.6), yaw=180): 
            for i in range(15): s.box((0, .3*(i+.5), .36*(14-i)-0), (2.0, .16, .42), STEEL, .03)
            s.solid((0, 2.0, 2.6), (2.0, .3, 6.2))
        antenna(s, (-7.6, 9.3, 3.6), 5); s.lamp((0, 3.2, -3), "#ff9a4a", 22, 10.); s.lamp((-1, 8.5, -7), "#ffd299", 16, 7.)
        for i, x in enumerate((-9.6, -8.5)): barrel(s, (x, 4.75, -5.2), [ORANGE, TEAL][i])
    s.part("Pipes")
    for i, (x, z, h) in enumerate(((18, 52, 3.0), (25, 57, 4.2), (32, 51, 3.4), (-36, 53, 4.4), (-43, 47, 3.0))):   # steam wells
        s.lathe((x, 0, z), [(1.9, 0), (1.9, .5), (1.2, .8), (.9, h*.5), (.9, h), (1.25, h+.2), (1.25, h+.6), (.8, h+.7), (.7, h+.2)], [STEEL, ORANGE, STEEL, ORANGE, STEEL][i], 24)
        s.ring((x, h*.55, z), .95, .13, AMBER, 24, 7); s.smoke((x, h+1.0, z), "steam", 1.7); s.drum((x, 0, z), 1.2, h)
        s.ring((x, h*.3, z+1.25), .42, .07, RED, 18, 6, pitch=90); s.tube([(x, h*.3, z+.9), (x, h*.3, z+1.25)], .07, SILVER, 6)
    for k, c in enumerate((SILVER, ORANGE)):
        pipe(s, [(18, .9+.5*k, 50.4), (18, .9+.5*k, 47.6-.6*k), (32, .9+.5*k, 47.6-.6*k), (32, .9+.5*k, 49.4)], .2, c)
        pipe(s, [(17, .9+.5*k, 52), (4.6, .9+.5*k, 52), (4.6, .9+.5*k, 57+k), (-3.6, .9+.5*k, 57+k), (-3.6, 4.4, 57+k)], .2, c)
    s.part("Yard")
    for i in range(34):
        a = g.uniform(0, 2*math.pi); r = g.uniform(46, 60); x, z = math.sin(a)*r, math.cos(a)*r
        if (z > 42 and abs(x) < 46) or max(abs(x), abs(z)) < 45.5 or (x < -40 and abs(z) < 13): continue
        rock(s, (x, 0, z), g.uniform(1.0, 3.2), BASALT if g.random() < .8 else "#5a3a34", i, .9)
        if g.random() < .3: s.smoke((x, .4, z), "ash", 1.2)
    with s.push((8, 0, 47)):                                          # drill rig
        for a in (0, 120, 240):
            c = math.radians(a); s.tube([(math.sin(c)*2.4, 0, math.cos(c)*2.4), (0, 7, 0)], .16, AMBER, 7)
        s.cyl((0, 0, 0), .3, 7.4, SILVER, seg=12); s.box((0, 5.0, 0), (1.3, 1.5, 1.3), ORANGE, .2); s.cyl((0, .02, 0), 1.1, .3, "#ff8a3a", seg=20, glow="BeaconAmber"); s.drum((0, 0, 0), .8, 7)
    with s.push((44, 0, 22)):                                          # seismograph on its own slab
        s.box((0, .3, 0), (3.6, .6, 3.0), CONCRETE, .1, hit=True); s.box((0, 1.5, .5), (2.6, 1.9, 1.2), TEAL, .2); s.cyl((-.7, 1.5, -.25), .5, 1.5, CREAM, roll=-90, seg=20)
        s.tube([(-.6, 1.52, -.77), (-.3, 1.75, -.72), (0, 1.3, -.77), (.3, 1.8, -.72), (.6, 1.5, -.77)], .03, RED, 5); s.text("STILL ANGRY", (0, 2.62, .5), .3, NAVY, yaw=180, depth=.05)
    service(s, "#54545c", "#ff7a2a", "heat", (37.5, 0, 45), "CALDERA", "#2c2626", "long")
    s.part("Yard")
    truck(s, (-28, 0, 46.5), 80, ORANGE, "crates"); buggy(s, (28, 0, 45.6), 210, AMBER)
    dish(s, (45, 0, -20), 2.4, "Dish", 1.0)
    s.close_gaps(); s.save()


ALL = {"kettle": kettle, "polar": polar, "dune": dune, "ridge": ridge, "volcano": volcano}
