"""Clothes and gear of the station people (scripts/people/person.gd).

    python3 tools/build_people.py [name ...]        (needs bpy, numpy; then import)
They wear the Chubz rig, so only what is put on it is built here: assets/models/people/<id>.glb,
painted in the vertices like the stations (tools/site_kit.py). Everything is modelled on the
player's own proportions, feet on y = 0, face to +z; person.gd stretches the torso with the
clothes on it. Nodes: Torso and Cloth (sways) follow the barrel, Head the dome's joint, Shoulder,
Fore and Hand the arm. Those limb pieces are built around their joint, away from the figure.
"""
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np
import site_kit as kit                                           # brings bpy, and mathutils with it
from mathutils.bvhtree import BVHTree
from site_kit import Site, lin, ROOT

BODY = np.array([(.19, .33), (.23, .415), (.30, .478), (.40, .523), (.50, .543), (.60, .544), (.70, .533), (.80, .511), (.87, .492),
                 (.90, .50), (.93, .553), (.985, .53), (1.06, .531), (1.18, .528), (1.30, .487), (1.41, .408), (1.50, .285), (1.55, .15), (1.567, 0)])
NECK = (0, .975, 0)
STEEL, SILVER, BRASS, INK, LEATHER = "#66727c", "#c4cbd0", "#c39548", "#20262d", "#5d4433"
kit.FINISH.update({STEEL: (.4, .7), SILVER: (.36, .75), BRASS: (.34, .8), INK: (.7, 0), LEATHER: (.62, 0)})
LIMBS = {"Shoulder_L": -24, "Fore_L": -18, "Hand_L": -12, "Shoulder_R": 24, "Fore_R": 18, "Hand_R": 12}


def R(y):
    return float(np.interp(y, BODY[:, 0], BODY[:, 1]))


class Wear(Site):
    """Site with cloth, and with the body under the clothes throwing its shade on them."""
    def __init__(self, name):
        super().__init__(name)
        self.tree = None

    def occlude(self, V, N, trees, reach=.55, rays=22):
        if self.tree is None:
            P, F = [], []
            for g in self.groups.values():
                for sets in g["sets"].values():
                    for v, _, f, *_ in sets:
                        F.extend((f+len(P)).tolist()); P.extend(v.tolist())
            n = 32
            for y, r in BODY:
                P.extend([(math.sin(a)*r, y, math.cos(a)*r) for a in np.arange(n)*math.tau/n])
            base = len(P)-n*len(BODY)
            for j in range(len(BODY)-1):
                for i in range(n):
                    a, b = base+j*n+i, base+j*n+(i+1) % n
                    F.extend([(a, b, b+n), (a, b+n, a+n)])
            self.tree = BVHTree.FromPolygons(P, F, all_triangles=True)
        return np.clip(super().occlude(V, N, self.tree, reach, rays)*1.12, 0, 1)

    def lathe(self, at, profile, color, seg=28, *a, **k):
        super().lathe(at, profile, color, seg if seg <= 12 else max(12, round(seg*.62)), *a, **k)

    def ring(self, at, R, r, color, seg=36, n=8, **k):
        super().ring(at, R, r, color, max(10, round(seg*.62)), max(5, n-2), **k)

    def limb(self, name):
        """Shapes that follow go on an arm joint, around their own origin."""
        self.stack = [np.eye(4)]
        self.push((LIMBS[name], 3, 0))                         # off the ground, which would shade it
        self.part(name, (0, 0, 0))

    def body(self, name="Torso"):
        self.stack = [np.eye(4)]
        self.part(name, NECK if name == "Head" else (0, 0, 0))

    def sheet(self, f, nu, nv, color, thick=.014, ring=False, back=None, cuts=()):
        """Cloth with two sides and an edge. f(u, v) -> points; u around, v down, both 0..1 (outside is du x dv).
        color: hex or function (u, v) -> rgb rows. cuts: v where the colour changes, kept as sharp rows."""
        nu, nv = max(4, round(nu*.72)), max(2, round(nv*.72))
        cuts = [c+e for c in cuts for e in (-.002, .002)]
        down = np.array(sorted([w for w in np.linspace(0, 1, nv+1) if all(abs(w-c) > .02 for c in cuts) or w in (0, 1)]+cuts))
        nv = len(down)-1
        u, v = np.meshgrid(np.linspace(0, 1, nu+1), down, indexing="ij")
        P = f(u, v)
        e = 1e-3
        du = f(u+e, v)-f(u-e, v)
        dv = f(u, v+e)-f(u, v-e)
        N = np.cross(dv, du)
        N /= np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-9)
        C = np.tile(lin(color), (u.size, 1)) if isinstance(color, str) else color(u.ravel(), v.ravel())
        idx = np.arange(u.size).reshape(u.shape)
        q = [idx[:-1, :-1].ravel(), idx[1:, :-1].ravel(), idx[1:, 1:].ravel(), idx[:-1, 1:].ravel()]
        F = np.concatenate([np.stack([q[0], q[1], q[2]], 1), np.stack([q[0], q[2], q[3]], 1)])
        out, nrm = P.reshape(-1, 3), N.reshape(-1, 3)
        self.add(out, nrm, F, C)
        inner = out-nrm*thick
        # The inside is seldom seen: a third of the grid, the edge row kept.
        pick = [sorted({*range(0, k+1, 3), k}) for k in (nu, nv)]
        low = np.ix_(*pick)
        i2 = np.arange(len(pick[0])*len(pick[1])).reshape(len(pick[0]), -1)
        q = [i2[:-1, :-1].ravel(), i2[1:, :-1].ravel(), i2[1:, 1:].ravel(), i2[:-1, 1:].ravel()]
        take = idx[low].ravel()
        self.add(inner[take], -nrm[take], np.concatenate([np.stack([q[0], q[1], q[2]], 1), np.stack([q[0], q[2], q[3]], 1)]),
                 C[take]*.55 if back is None else np.tile(lin(back), (len(take), 1)))
        rims = [idx[:, -1], idx[:, 0]]+([] if ring else [idx[0, :], idx[-1, :]])
        for k, row in enumerate(rims):
            a = np.concatenate([out[row], inner[row]])
            side = (dv if k < 2 else du).reshape(-1, 3)[row]*(1 if k in (0, 3) else -1)
            side /= np.maximum(np.linalg.norm(side, axis=1, keepdims=True), 1e-9)
            n = len(row)
            i = np.arange(n-1)
            self.add(a, np.concatenate([side, side]), np.concatenate([np.stack([i, i+1, i+n+1], 1), np.stack([i, i+n+1, i+n], 1)]), np.concatenate([C[row], C[row]]))

    def drape(self, prof, t0, t1, color, nu=48, nv=12, fold=(0, 0), wide=(1, 1), hem=None, thick=.014, back=None, seed=0, edge=None, hump=0., cuts=()):
        """Cloth hanging around the barrel. prof: [(y, r)] from top to bottom, angles from the front in degrees.
        fold: count, depth at the hem. hem(angle) lifts the lower edge. edge(v) moves the two front edges, degrees."""
        P = np.array(prof, float)
        s = np.linspace(0, 1, len(P))
        g = np.random.default_rng(seed)
        ph = g.uniform(0, 6.28, 3)

        def f(u, v):
            a0, a1 = (t0, t1) if edge is None else (t0+edge(v), t1-edge(v))
            t = np.radians(a0+(a1-a0)*u)
            y, r = np.interp(v, s, P[:, 0]), np.interp(v, s, P[:, 1])
            if hem is not None: y = y+hem(np.degrees(t))*v**2
            k = fold[0]
            r = r+fold[1]*np.clip(v, 0, 1)**1.3*(np.sin(k*t+ph[0])+.45*np.sin(round(k*1.6)*t+ph[1])+.2*np.sin(round(k*.5)*t+ph[2]))
            r = r+hump*np.exp(-((np.degrees(t)-180)/42)**2)*np.exp(-((y-.66)/.22)**2)
            return np.stack([r*np.sin(t)*wide[0], y, r*np.cos(t)*wide[1]], -1)
        self.sheet(f, nu, nv, color, thick, abs(t1-t0) >= 359.9, back, cuts)

    def strap(self, pts, w, color, thick=.018, up=None):
        """Flat belt through points; lies on the barrel, its width along `up` (default: around the way it runs)."""
        P = np.array(pts, float)
        q = np.linspace(0, len(P)-1, (len(P)-1)*2+1)
        k = np.clip(q.astype(int), 0, len(P)-2)
        t = (q-k)[:, None]
        a, b, c, d = P[np.maximum(k-1, 0)], P[k], P[k+1], P[np.minimum(k+2, len(P)-1)]
        L = .5*((2*b)+(c-a)*t+(2*a-5*b+4*c-d)*t**2+(3*b-a-3*c+d)*t**3)
        T = np.gradient(L, axis=0)
        T /= np.linalg.norm(T, axis=1, keepdims=True)
        out = L*(1, 0, 1)
        out = out/np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)
        W = np.cross(out, T) if up is None else np.tile(np.array(up, float), (len(L), 1))
        W /= np.maximum(np.linalg.norm(W, axis=1, keepdims=True), 1e-9)
        O = np.cross(T, W)
        O *= np.sign((O*out).sum(1, keepdims=True)+1e-9)
        sq = [(-w/2, 0), (-w/2+.006, thick), (w/2-.006, thick), (w/2, 0)]
        n = len(L)
        for (x0, h0), (x1, h1) in zip(sq, sq[1:]):
            V = np.concatenate([L+W*x0+O*h0, L+W*x1+O*h1])
            m = O*(x1-x0)-W*(h1-h0)*1.0
            m /= np.linalg.norm(m, axis=1, keepdims=True)
            i = np.arange(n-1)
            self.add(V, np.concatenate([m, m]), np.concatenate([np.stack([i, i+1, i+n+1], 1), np.stack([i, i+n+1, i+n], 1)]), color)

    def around(self, y, t0, t1, w, color, lift=.03, r=None, thick=.018, n=10, dy=0):
        a = np.radians(np.linspace(t0, t1, n))
        self.strap([(math.sin(t)*((r or R(y))+lift), y+dy*math.sin(t), math.cos(t)*((r or R(y))+lift)) for t in a], w, color, thick, (0, 1, 0))

    def stud(self, t, y, r, size, color, depth=.014, seg=12):
        """Button or rivet on the round front: angle, height, distance from the axis."""
        a = math.radians(t)
        with self.push((math.sin(a)*r, y, math.cos(a)*r), yaw=t):
            self.lathe((0, 0, 0), [(size, 0), (size, depth*.6), (size*.7, depth), (0, depth)], color, seg, pitch=90)

    def tufts(self, spots, length, width, colors, seed=1, droop=.7):
        """Fur: bent wedges. spots: (point, outward normal, down direction, scale)."""
        g = np.random.default_rng(seed)
        V, N, F, C = [], [], [], []
        cols = [lin(c) for c in colors]
        for p, n, d, k in spots:
            p, n, d = (np.array(x, float) for x in (p, n, d))
            d = d+n*g.uniform(.15, .5)*(1-droop)*2+np.cross(n, d)*g.uniform(-.38, .38)
            d /= np.linalg.norm(d)
            w = np.cross(n, d); w /= np.linalg.norm(w)
            o = np.cross(d, w); o *= np.sign(o@n)
            L, W = length*k*g.uniform(.7, 1.3), width*k*g.uniform(.75, 1.25)
            c = cols[g.integers(len(cols))]*g.uniform(.94, 1.06)
            i = len(V)
            V.extend([p-w*W/2-o*.012, p+o*W*.30, p+w*W/2-o*.012, p+d*L+o*W*.10])
            N.extend([n-w*.5, n, n+w*.5, n+d*.3])
            F.extend([[i, i+1, i+3], [i+1, i+2, i+3]])
            C.extend([c*.82, c*.90, c*.82, c*1.12+.006])
        N = np.array(N); N /= np.linalg.norm(N, axis=1, keepdims=True)
        self.add(V, N, F, np.clip(np.array(C), 0, 1))

    def finish(self):
        print({k: sum(len(x[2]) for v in g['sets'].values() for x in v) for k, g in self.groups.items()})
        self.save()
        here, there = ROOT/"assets/models/sites"/(self.name+".glb"), ROOT/"assets/models/people"/(self.name[7:]+".glb")
        there.parent.mkdir(exist_ok=True)
        here.replace(there)
        (ROOT/"data/sites"/(self.name+".json")).unlink()


def mix(a, b, m):
    m = np.clip(m, 0, 1)[:, None]
    return lin(a)*(1-m)+lin(b)*m


def sleeve(s, side, color, cuff=None, top=.175, low=.168, fat=0):
    """Two halves, over the shoulder ball and over the cuff; the telescope slides between them."""
    s.limb("Shoulder_"+side)
    s.lathe((0, 0, 0), [(low-.012, -.20), (low, -.205), (low+.004, -.19), (top, -.06), (top-.008, .04), (.135, .112), (.07, .152), (0, .162)], color, 28, sharp=60)
    s.lathe((0, 0, 0), [(low-.03, -.15), (low-.012, -.20)], INK, 24)
    s.limb("Fore_"+side)
    s.lathe((0, 0, 0), [(.128+fat, -.012), (.146+fat, -.016), (.152+fat, 0), (.158+fat*.6, .12), (.150, .236), (.138, .244), (.12, .236)], color, 28, sharp=60)
    if cuff: s.lathe((0, 0, 0), [(.146+fat, -.03), (.170+fat, -.032), (.176+fat, -.02), (.176+fat, .05), (.168+fat, .06), (.150+fat, .058)], cuff, 28, sharp=50)


# ---------------------------------------------------------------- the five


def crumb():
    """Kettle Flats: an apron, a cloth cap and a ladle."""
    s = Wear("person_kettle")
    LINEN, STRIPE, BRICK = "#e4d8bf", "#7c3b2c", "#a65238"
    s.body("Cloth")
    def cloth(u, v):
        return mix(LINEN, STRIPE, ((np.abs(v-.90) < .017) | (np.abs(v-.945) < .008)).astype(float))
    s.drape([(.70, .600), (.60, .622), (.48, .630), (.34, .632), (.20, .655), (.085, .70)], -98, 98, cloth, 64, 12, (9, .016), seed=3, cuts=(.883, .917, .937, .953))
    s.drape([(.895, .575), (.84, .575), (.76, .600), (.69, .612)], -31, 31, LINEN, 20, 6)
    # Big pocket, one cloth in it.
    s.drape([(.53, .652), (.50, .656), (.36, .656), (.33, .646)], -30, 30, "#d6c8ab", 20, 4, thick=.022)
    s.around(.525, -30, 30, .024, STRIPE, 0, .660, .006)
    with s.push((.20, .50, .632), yaw=18):
        s.box((0, .05, 0), (.13, .16, .035), "#4c7a78", .014, roll=-5); s.box((.02, -.06, .022), (.11, .22, .022), "#4c7a78", .01, roll=3)
        for y in (-.13, -.10): s.box((.022, y, .024), (.112, .010, .024), LINEN, .003, roll=3)
    s.body("Torso")
    s.strap([(math.sin(t)*k, .695, math.cos(t)*k) for t in np.radians(np.linspace(-180, 180, 25)) for k in [.556+.062*np.clip(.6+math.cos(t), 0, 1)]], .062, STRIPE, .014, (0, 1, 0))
    for q in (-1, 1):                                              # neck band, bow at the back
        s.strap([(q*.27, .87, .505), (q*.36, .955, .455), (q*.50, 1.0, .28), (q*.585, .99, .0), (q*.44, .99, -.40), (q*.02, .98, -.60)], .05, STRIPE, .014)
        a = np.linspace(0, math.pi, 12)
        s.strap([(q*(.02+.20*math.sin(t)), .695+.075*math.cos(t)*1.0-.02*math.sin(t), -.585-.06*math.sin(t)) for t in a], .055, STRIPE, .012, (0, 0, 1))
        s.strap([(q*.02, .69, -.60), (q*.09, .56, -.635), (q*.12, .40, -.60), (q*.17, .30, -.585)], .055, STRIPE, .012)
    s.ball((0, .695, -.60), .045, STRIPE, (1, 1, .8), 12, rows=8)
    for x, m in ((-.10, WOOD), (-.055, SILVER)):                    # spoon and whisk in the belt
        s.tube([(x-.30, .50, .575), (x-.31, .84, .60)], .012, m, 7)
    s.ball((-.412, .89, .60), .045, WOOD, (.9, 1.3, .45), 14, rows=8)
    for k in range(4):
        with s.push((-.366, .83, .60), yaw=k*45):
            s.tube([(.0, 0, 0), (.035, .05, 0), (.032, .10, 0), (0, .125, 0), (-.032, .10, 0), (-.035, .05, 0), (0, 0, 0)], .004, SILVER, 5)
    s.around(.700, -44, -24, .05, LEATHER, .0, .632, .02, 5)
    # Neckerchief.
    s.drape([(1.005, .56), (.975, .615), (.925, .615), (.90, .56)], 0, 360, "#4c7a78", 48, 5, (17, .006), thick=.012)
    s.sheet(lambda u, v: np.stack([(u-.5)*.26*(1-v)+.015*v, .955-.17*v, .612+.02*np.sin(3*v)+.0*u], -1)*1.0, 8, 6, "#4c7a78", .012)
    s.ball((0, .95, .625), .034, "#3d6664", seg=12, rows=8)
    s.body("Head")
    with s.push((0, .975+.385, -.02), pitch=-9, roll=5):          # soft cap, thrown to one side
        s.drape([(.115, .462), (.10, .478), (.0, .500), (-.012, .488)], 0, 360, LINEN, 48, 4, thick=.02)
        s.lathe((0, 0, 0), [(.507, .024), (.511, .03), (.506, .052), (.500, .056)], STRIPE, 48)
        g = np.random.default_rng(4)
        ph = g.uniform(0, 6.28, 4)
        def puff(u, v):
            t = -u*2*math.pi
            prof_r = np.interp(v, [0, .12, .3, .5, .72, 1], [.470, .545, .600, .570, .40, .0])
            prof_y = np.interp(v, [0, .12, .3, .5, .72, 1], [.095, .120, .195, .275, .325, .315])
            w = np.sin(v*math.pi)
            prof_r = prof_r+w*(.018*np.sin(11*t+ph[0])+.012*np.sin(7*t+ph[1]))
            prof_y = prof_y+w*.016*np.sin(5*t+ph[2])+.065*np.sin(t)*w
            return np.stack([prof_r*np.sin(t)+.07*v, prof_y, prof_r*np.cos(t)-.05*v], -1)
        s.sheet(puff, 56, 14, LINEN, .01, True)
    for side in "LR":
        s.limb("Fore_"+side)                                      # rolled sleeves
        s.lathe((0, 0, 0), [(.146, .085), (.168, .09), (.176, .11), (.170, .135), (.178, .155), (.172, .185), (.150, .19)], LINEN, 28, sharp=70)
    s.limb("Hand_R")                                              # ladle
    s.tube([(0, -.36, 0), (0, .34, 0), (0, .40, -.02), (0, .43, -.07), (0, .405, -.115)], .017, STEEL, 9)
    s.tube([(0, -.16, 0), (0, .12, 0)], .027, WOOD, 10)
    with s.push((0, -.42, .055), pitch=12):
        s.lathe((0, 0, 0), [(0, -.075), (.06, -.066), (.105, -.03), (.122, .02), (.126, .045), (.114, .045), (.108, .02), (.09, -.02), (.05, -.05), (0, -.058)], STEEL, 24, sharp=60)
        s.lathe((0, .012, 0), [(.108, 0), (0, .002)], "#7a4a2a", 20)
    s.finish()


def haggle():
    """Dune Sea: layers of sand cloth, a hood, a satchel and a pair of scales."""
    s = Wear("person_dune")
    SANDY, RUST, DUSK, PALE = "#c9a870", "#8c4a30", "#3e4a60", "#e2cfa4"
    s.body("Cloth")
    hem = lambda a: .035*np.sin(np.radians(a*2+30))
    def long(u, v): return mix(RUST, PALE, ((np.abs(v-.93) < .012) | (np.abs(v-.965) < .006)).astype(float))
    s.drape([(.90, .525), (.70, .580), (.45, .590), (.22, .655), (.03, .735)], 26, 334, long, 88, 16, (13, .022), hem=hem, back=DUSK, seed=1, hump=.03, cuts=(.918, .942, .959, .971), edge=lambda v: 9*v)
    def mid(u, v): return mix(SANDY, RUST, (np.abs(v-.90) < .025).astype(float))
    s.drape([(.90, .56), (.74, .622), (.52, .640), (.30, .70)], 60, 300, mid, 72, 11, (11, .02), hem=lambda a: .10*np.cos(np.radians(a)), seed=2, cuts=(.875, .925))
    s.drape([(.99, .575), (.93, .665), (.84, .735), (.72, .775), (.585, .80)], 0, 360, mid, 84, 11, (12, .017), (1.0, .86),
            hem=lambda a: -.17*np.exp(-(np.minimum(a % 360, 360-a % 360)/34)**2)-.10*np.exp(-((a % 360-180)/45)**2), seed=5, cuts=(.875, .925))
    s.drape([(.62, .575), (.42, .598), (.16, .64)], -15, 15, lambda u, v: mix(DUSK, PALE, ((np.abs(u-.5) > .43) | (v > .95)).astype(float)), 10, 10, (5, .006))
    s.body("Torso")
    # Scarf: three turns that do not quite agree.
    for k, (y, r, c, roll) in enumerate(((1.035, .605, PALE, 4), (.985, .645, SANDY, -5), (.94, .655, RUST, 3))):
        with s.push((0, y, 0), roll=roll, pitch=3): s.ring((0, 0, 0), r-.055, .062, c, 40, 9)
    s.sheet(lambda u, v: np.stack([-.33+(u-.5)*.17+.05*v, .98-.40*v, .585+.075*np.sin(v*2.2)+.012*np.sin(u*9)], -1), 9, 9, lambda u, v: mix(PALE, RUST, (np.abs(v-.88) < .04).astype(float)), .012)
    # Satchel on a long strap, left hip; a coin purse in front.
    s.strap([(.40, .985, .44), (.18, .86, .665), (-.12, .66, .645), (-.42, .47, .50), (-.62, .40, .22)], .06, LEATHER, .016)
    s.strap([(.40, .985, .44), (.42, 1.02, .0), (.12, .90, -.60), (-.30, .62, -.62), (-.62, .40, -.12)], .06, LEATHER, .016)
    with s.push((-.735, .28, .04), yaw=-90, roll=0, pitch=-6):
        s.box((0, 0, 0), (.38, .27, .13), LEATHER, .04); s.box((0, .06, .062), (.395, .19, .035), "#74563f", .016)
        for x in (-.11, .11): s.box((x, -.02, .086), (.035, .15, .012), INK, .004); s.box((x, -.075, .094), (.05, .035, .014), BRASS, .005)
        s.tube([(-.10, .16, -.02), (.13, .185, -.02)], .034, PALE, 10); s.tube([(-.05, .165, .035), (.16, .16, .035)], .026, SANDY, 10)
    s.ball((.30, .40, .60), .062, "#74563f", (1, 1.1, .8), 14, rows=9); s.tube([(.30, .46, .60), (.29, .50, .60)], [.024, .04], "#74563f", 9)
    s.body("Head")
    def hood(u, v):                                              # u across the arch, v from the rim to the tail
        p = np.radians(142-284*u)
        a = np.radians(112-112*np.clip(v, 0, 1.01))
        r = .655+.035*np.exp(-(v/.06)**2)
        low = np.clip((np.abs(p)-1.75)/.7, 0, 1)                    # the sides fall inwards onto the scarf
        x = r*np.sin(a)*np.sin(p)*(1-.07*low)
        y = 1.10+(r-.07)*np.sin(a)*np.cos(p)
        z = -r*np.cos(a)*.93+.04
        w = np.clip((v-.42)/.58, 0, 1)**2
        z = z-.40*w-.05*np.sin(p*3)*np.sin(a)*v
        y = y-.26*w+.03*np.sin(a)*np.cos(p*2)*v
        fold = .013*np.sin(p*9+v*5)*np.sin(np.pi*np.clip(v, 0, 1))
        return np.stack([x*(1+fold), y*(1+fold*.6), z], -1)
    s.sheet(hood, 52, 20, lambda u, v: mix(SANDY, RUST, (np.abs(v-.035) < .025).astype(float)), .022, False, DUSK, (.01, .06))
    for side in "LR": sleeve(s, side, DUSK, RUST, .16, .158)
    for side, k in (("L", 3), ("R", 2)):
        s.limb("Fore_"+side)
        for i in range(k): s.ring((0, -.05-.024*i, 0), .118-.004*i, .011, BRASS, 24, 7)
    s.limb("Hand_R")                                              # pocket scales
    s.ring((0, -.02, 0), .034, .008, BRASS, 16, 6, pitch=90); s.tube([(0, -.05, 0), (0, -.17, 0)], .009, BRASS, 7)
    s.tube([(-.21, -.150, 0), (-.10, -.172, 0), (0, -.166, 0), (.10, -.188, 0), (.21, -.205, 0)], .012, BRASS, 7); s.ball((0, -.166, 0), .026, BRASS, seg=12, rows=7)
    s.prism((0, -.115, 0), [(-.012, 0), (.012, 0), (0, .08)], .008, RUST)
    for x, y, c in ((-.21, -.150, None), (.21, -.205, 1)):
        for k in range(3):
            a = k*2.094+.5; s.tube([(x, y, 0), (x+.10*math.sin(a), y-.20, .10*math.cos(a))], .0035, BRASS, 4)
        s.lathe((x, y-.225, 0), [(0, 0), (.07, .006), (.108, .026), (.104, .032), (.065, .014), (0, .008)], BRASS, 24, sharp=60)
        if c: s.box((x, y-.185, 0), (.075, .05, .055), "#7a8c94", .012, yaw=24); s.ball((x+.045, y-.20, .035), .018, "#c4602f", seg=9, rows=6)
        else: [s.cyl((x-.02+.03*k, y-.218+.012*k, .01*k), .033, .012, "#d8b25a", seg=14, b=.002) for k in range(3)]
    s.finish()


def lens():
    """Ash Ridge: a head made of lenses, a long coat, charts of one moon."""
    s = Wear("person_ridge")
    COAT, WINE, SLATE = "#252f41", "#6b3a46", "#3a475c"
    s.body("Cloth")
    def edge(u, v): return mix(COAT, SLATE, ((v > .955) | (u < .014) | (u > .986)).astype(float))
    s.drape([(.93, .585), (.84, .560), (.70, .578), (.56, .582), (.44, .590), (.28, .640), (.07, .735)], 27, 333, edge, 84, 18, (10, .018), back=WINE, seed=4, hump=.055, edge=lambda v: -3+13*np.clip(v-.45, 0, 1), thick=.02)
    s.body("Torso")
    for q in (-1, 1):                                              # lapels, buttons, pockets
        def lapel(u, v, q=q):
            t = np.radians(q*(27-1.5+u*(9+17*np.sin(np.pi*np.clip(v*1.05, 0, 1)**.8))))
            y = .945-.36*v
            r = np.interp(y, BODY[:, 0], BODY[:, 1])+.055+.012*u
            return np.stack([r*np.sin(t), y, r*np.cos(t)], -1)
        s.sheet(lapel if q > 0 else lambda u, v: lapel(1-u, v), 8, 12, SLATE, .012)
        for y in (.56, .45, .34): s.stud(q*36, y, R(y)+.055+.02*(y < .4), .024, BRASS, .016)
        s.drape([(.40, .632), (.385, .640), (.335, .652), (.32, .650)], q*78-17, q*78+17, SLATE, 10, 3, thick=.02)
    s.strap([(math.sin(t)*k, .585, math.cos(t)*k) for t in np.radians(np.linspace(118, 242, 11)) for k in [R(.585)+.045+.05*math.exp(-((math.degrees(t)-180)/42)**2)]], .07, SLATE, .014, (0, 1, 0)); [s.stud(t, .585, R(.585)+.065, .024, BRASS) for t in (124, 236)]
    s.drape([(1.125, .635), (1.06, .625), (.98, .600), (.925, .572)], 38, 322, COAT, 56, 6, back=WINE, thick=.028, edge=lambda v: -14*v)
    s.strap([(.10, .335, .575), (.20, .30, .60), (.31, .36, .575)], .012, BRASS, .008, (0, 1, 0))
    # Chart tube across the back, with a spare rolled sheet.
    s.strap([(.42, .98, .42), (.16, .85, .60), (-.16, .73, .60), (-.42, .60, .43), (-.56, .52, .12), (-.40, .50, -.45)], .055, LEATHER, .014)
    with s.push((.0, .78, -.745), roll=38):
        s.cyl((0, -.62, 0), .098, 1.24, "#7b5a3c", seg=24, b=.01)
        for y in (-.64, .56): s.cyl((0, y, 0), .108, .09, BRASS, seg=24, b=.012)
        for y in (-.30, .26): s.cyl((0, y, 0), .104, .06, LEATHER, seg=24, b=.008)
        s.cyl((0, .64, 0), .072, .10, "#e6dcc0", seg=20, b=.004); s.cyl((0, .735, 0), .045, .012, INK, seg=16, b=.002)
        s.cyl((.165, -.40, .0), .042, .92, "#e6dcc0", seg=16, b=.004); s.cyl((.165, -.02, 0), .047, .05, WINE, seg=16, b=.004)
        s.box((.08, -.27, .045), (.26, .055, .05), LEATHER, .012); s.box((.08, .29, .045), (.26, .055, .05), LEATHER, .012)
    s.body("Head")
    c = 1.235
    with s.push((0, c, 0), pitch=90):                              # local +y looks out of the face
        s.lathe((0, 0, 0), [(0, -.60), (.10, -.60), (.13, -.585), (.13, -.55), (.20, -.54), (.34, -.50), (.45, -.40), (.497, -.27), (.50, -.10), (.485, -.09)], COAT, 48, sharp=35)
        s.lathe((0, 0, 0), [(.40, -.10), (.485, -.09)], INK, 48)
        def hoop(y0, y1, r, w, col=BRASS):
            b = .012
            s.lathe((0, 0, 0), [(r-w, y0+b), (r-w+b, y0), (r-b, y0), (r, y0+b), (r, y1-b), (r-b, y1), (r-w+b, y1), (r-w, y1-b), (r-w, y0+b)], col, 56, sharp=50)
        hoop(-.13, -.05, .525, .06); hoop(.235, .345, .545, .10); hoop(.375, .455, .475, .085); hoop(.485, .575, .40, .055)
        s.lathe((0, 0, 0), [(.46, .34), (.46, .38)], INK, 48); s.lathe((0, 0, 0), [(.388, .45), (.388, .49)], INK, 48)
        for k in range(6):                                         # ribs of the glass drum
            with s.push(yaw=k*60+30): s.box((0, .09, .492), (.032, .30, .022), BRASS, .006)
        for k in range(16):
            a = k*math.tau/16+.2; s.lathe((math.sin(a)*.545, .29, math.cos(a)*.545), [(.012, -.02), (.012, .02), (0, .02)], INK, 8)
        s.lathe((0, 0, 0), [(.478, -.07), (.478, .25)], "#ffffff", 56, glow="Lens")
        s.lathe((0, 0, 0), [(.352*math.cos(a), .515+.075*math.sin(a)) for a in np.radians(np.linspace(0, 90, 9))], "#ffffff", 48, glow="Lens", sharp=60)
        s.cyl((0, -.66, 0), .085, .07, BRASS, seg=24, b=.01)
    s.box((.0, c+.565, .29), (.10, .06, .09), BRASS, .015)           # spare lenses on a hinge, folded up
    for x, y, z, r, p, col in ((.0, c+.78, .235, .185, 68, "Lens"), (.0, c+.745, .345, .135, 80, "Amber")):
        s.tube([(x, c+.57, .29), (x, y-r+.0, z)], .015, STEEL, 7)
        s.ring((x, y, z), r, .019, BRASS, 32, 8, pitch=p)
        with s.push((x, y, z), pitch=p): s.lathe((0, 0, 0), [(r-.005, -.004), (r*.7, .010), (0, .018)], "#ffffff", 28, glow="Lens" if col == "Lens" else "LensAmber", sharp=70)
    for side in "LR": sleeve(s, side, COAT, SLATE, .172, .166, .004)
    for side in "LR":
        s.limb("Fore_"+side); s.lathe((0, .012, .178), [(.016, 0), (.016, .008), (0, .012)], BRASS, 10, pitch=90)
    s.finish()


def nobody():
    """Nobody v2. Joint space, colour and shading use the station rig."""
    s = Wear("person_polar")
    hide, cap, edge, wool = "#603d34", "#402b29", "#976343", "#efd2a8"
    red, sea, rust, lens = "#ba341f", "#247a7b", "#e36b23", "#1564b1"
    kit.FINISH.update({lens:(.11,.36), wool:(.93,0), hide:(.68,0), cap:(.59,0)})
    s.body("Cloth")
    prof = [(.964,.566),(.82,.594),(.64,.619),(.46,.625),(.235,.619)]
    s.drape(prof,23,337,hide,56,8,thick=.03)
    def coat(a,h,d=0):
        r = np.interp(h,*np.array(prof[::-1]).T)+d
        return (r*np.sin(a),h,r*np.cos(a))
    for k in (-1,1):
        s.tube([coat(k*.402,h) for h,_ in prof],.012,edge,5)
    s.tube([coat(t,.262) for t in np.linspace(.402,math.tau-.402,41)],.011,edge,5)
    for h in (.38,.568,.76):
        s.lathe(coat(-.529,h),[(.04,-.012),(.041,.015),(.03,.022),(0,.023)],BRASS,9,pitch=90,yaw=-30)
    def sew(u,v,d):
        return coat(.842+u*.175+v*.028,.449+v*.095-u*.009,d)
    s.sheet(lambda u,v:np.stack(sew(2*u-1,1-2*v,.009),-1),9,4,"#b35b34",.014)
    for k in (-1,1):
        for j in np.linspace(-.8,.8,5):
            for side in [0,1]:
                def stitch(t,d):
                    return sew(k*t,j+.09*(t-1),d) if side else sew(j+.09*(t-1),k*t,d)
                s.tube([stitch(t,d) for t,d in [(.78,.005),(.84,.013),(1,.013),(1.21,-.008)]],.0045,wool,4)
    s.body()
    s.ring((0,.909,0),.568,.066,red,48,9)
    for j in range(2):
        def scarf(u,v):
            x=-.23-u*(.81-.107*j)
            return np.stack((x,.91+.045*np.sin(u*7)+(.1-j*.151)*u+.109*(.5-v),.502-u*.32+.024*np.sin(8*u+v)),-1)
        s.sheet(scarf,16,5,red,.018)
    s.box((0,.712,-.659),(.535,.344,.22),sea,.039)
    s.box((0,.712,-.772),(.459,.266,.033),BRASS,.014)
    s.box((0,.712,-.793),(.422,.228,.023),INK,.01)
    for i in range(-2,3): s.box((.08,.712+.034*i,-.809),(.197-.014*i*i,.012,.014),SILVER,0)
    for h,c in [(.656,rust),(.77,SILVER)]:
        s.lathe((-.111,h,-.818),[(0,-.013),(.04,-.013),(.04,.023),(0,.023)],c,10,pitch=-90)
    s.tube([(.19,.85,-.705),(.19,1.08,-.709),(.277,1.25,-.711)],.009,INK,6)
    s.ball((.277,1.25,-.711),.028,wool,seg=8,rows=4)
    s.lathe((0,.407,-.678),[(0,-.324),(.103,-.324),(.127,-.308),(.127,.308),(.103,.324),(0,.324)],wool,22,roll=90)
    for k in [-1,1]:
        s.lathe((k*.21,.407,-.678),[(.125,-.033),(.134,-.031),(.134,.031),(.125,.033)],cap,22,roll=90)
        s.box((k*.21,.407,-.811),(.072,.046,.017),BRASS,0)
    for k in (-1,1):
        s.tube([(k*.215,.814,-.684),(k*.27,.901,-.53),(k*.43,.9,-.31)],.024,edge,6)
    s.body("Head")
    s.ring((0,.993,0),.567,.086,wool,58,11)
    spots=[]
    for j in range(3):
        for t in (np.arange(90)+.5*j)*math.tau/90:
            r=.649-.012*abs(j-1)
            spots.append(((r*math.sin(t),1.045-.043*j,r*math.cos(t)),(math.sin(t),.1,math.cos(t)),(0,-1,0),1))
    s.tufts(spots,.054,.045,["#ddbc96","#efd6b1","#e4c69e"],3,.97)
    s.lathe((0,0,0),[(.45,1.332),(.555,1.342),(.572,1.406),(.555,1.509),(.503,1.594),(.414,1.654),(.24,1.7),(0,1.716)],cap,56,sharp=69)
    s.drape([(1.45,.565),(1.22,.565),(1,.55)],76,284,cap,26,6,thick=.018)
    s.lathe((0,0,0),[(.555,1.4),(.584,1.41),(.58,1.478),(.552,1.49)],edge,49)
    s.tube([(.551*math.sin(t),1.37,.551*math.cos(t)) for t in np.linspace(-1,1,25)],.065,wool,9)
    for k in [-1,1]:
        s.ball((k*.512,1.209,.057),.16,wool,(.88,1.56,1.96),seg=18,rows=9,roll=k*11)
        s.ball((k*.551,1.217,.028),.158,cap,(.84,1.51,1.858),seg=18,rows=9,roll=k*11)
        s.lathe((k*.679,1.18,.06),[(.06,-.022),(.065,.012),(.05,.024),(0,.024)],BRASS,15,roll=-90*k)
        s.lathe((k*.705,1.18,.06),[(.046,-.005),(.042,.012),(0,.012)],sea,13,roll=-90*k)
    # Continuous snow visor, wrapped to the hat with a raised bridge.
    def glass(t,r,d):
        x=.457*r*math.cos(t)
        y=.131*r*math.sin(t)+.093*r*max(0,-math.sin(t))*math.exp(-(x/.104)**2)
        return (x,1.499+y-.22*x*x,.649-.954*x*x-1.6*y*y+d)
    ts=np.linspace(0,math.tau,41)
    for r,d,w,c in [(1.025,-.03,.047,INK),(1,0,.026,SILVER)]:
        # A continuous radial frame avoids flips at vertical tangents.
        ps=[]; ns=[]; fs=[]
        for i,t in enumerate(ts):
            p=np.array(glass(t,r,d))
            normal=np.array((1.91*p[0],3.2*(p[1]-1.499+.22*p[0]**2),1))
            normal/=np.linalg.norm(normal)
            tangent=np.subtract(glass(t+.001,r,d),glass(t-.001,r,d))
            axis=np.cross(normal,tangent)
            axis/=np.linalg.norm(axis)
            for k in range(8):
                n=normal*math.cos(k*math.pi/4)+axis*math.sin(k*math.pi/4)
                ps.append(p+w*n); ns.append(n)
                if i:
                    a=i*8+k; b=i*8+(k+1)%8
                    fs.extend([[a-8,b-8,b],[a-8,b,a]])
        s.add(ps,ns,fs,c)
    for i in range(40):
        for j in range(4):
            def point(a,h): return glass(ts[a],h*.25,0)
            p=np.array([point(i,j),point(i,j+1),point(i+1,j+1),point(i+1,j)])
            n=np.array([(1.91*x,3.2*(y-1.499+.22*x*x),1) for x,y,z in p])
            n/=np.linalg.norm(n,axis=1)[:,None]
            s.add(p,n,np.array([[0,1,2],[0,2,3]] if j else [[0,1,2]]),lens)
    for side in "LR":
        sleeve(s,side,hide,sea,.182,.172,.003)
        s.lathe((0,0,0),[(.151,.06),(.17,.064),(.17,.105),(.154,.109)],rust,22)

    s.limb("Hand_R")                                              # storm lantern
    a = np.linspace(-.1, math.pi+.1, 11)
    s.tube([(math.cos(t)*.105, -.14+math.sin(t)*.14, 0) for t in a], .008, STEEL, 6)
    s.lathe((0, -.175, 0), [(.02, .05), (.045, .05), (.06, .02), (.10, 0), (.105, -.02), (.085, -.03)], "#9c4536", 24, sharp=40)
    s.lathe((0, -.205, 0), [(.082, 0), (.098, -.06), (.098, -.13), (.080, -.18)], "#ffffff", 24, glow="Lens")
    s.lathe((0, -.33, 0), [(.022, -.04), (.036, .01), (.024, .06), (0, .095)], "#ffb45a", 14, glow="Flame", sharp=70)
    s.lathe((0, -.385, 0), [(.085, 0), (.108, -.01), (.115, -.05), (.115, -.085), (.095, -.10), (0, -.10)], "#9c4536", 24, sharp=40)
    for k in range(4):
        t = k*math.pi/2+.78; s.tube([(math.sin(t)*.096, -.19, math.cos(t)*.096), (math.sin(t)*.112, -.28, math.cos(t)*.112), (math.sin(t)*.100, -.40, math.cos(t)*.100)], .006, STEEL, 5)
    s.finish()


def rivet():
    """Caldera: foundry silver, wide shoulders, a wrench for something enormous."""
    s = Wear("person_volcano")
    FOIL, SEAM, ORANGE = "#b9c0c4", "#7f898f", "#d9682c"
    kit.FINISH[FOIL] = (.40, .62); kit.FINISH[SEAM] = (.45, .55)
    def foil(u, v):
        g = .90+.10*np.sin(u*41+np.sin(v*17)*2.2)*np.sin(v*29+u*13)
        return lin(FOIL)[None, :]*g[:, None]
    def crinkle(prof, t0, t1, nu, nv, seed, **k): s.drape(prof, t0, t1, foil, nu, nv, (15, .006), seed=seed, back="#4a3a30", thick=.024, **k)
    s.body("Cloth")
    crinkle([(.80, .60), (.66, .628), (.48, .640), (.30, .660), (.10, .735)], -58, 58, 40, 14, 1)
    crinkle([(.86, .56), (.66, .60), (.44, .615), (.28, .655), (.16, .70)], 112, 248, 44, 12, 2, hump=.06)
    s.body("Torso")
    crinkle([(.895, .575), (.84, .590), (.79, .612)], -38, 38, 24, 4, 3)
    for q in (-1, 1):
        s.around(.62, q*52, q*120, .07, LEATHER, .05, None, .02, 8); s.box((q*.545, .62, .285), (.05, .10, .06), BRASS, .012, yaw=q*62)
        s.strap([(q*.33, .87, .50), (q*.42, .975, .44), (q*.46, 1.0, .0), (q*.33, .93, -.50)], .10, LEATHER, .022)
        s.stud(q*34, .855, .605, .03, BRASS, .022)
        for y in (.74, .60, .46, .32, .19): s.stud(q*53, y, np.interp(y, [.10, .30, .48, .66, .80], [.735, .66, .64, .628, .60])+.004, .017, STEEL, .013, 10)
    s.around(.60, -50, 50, .095, LEATHER, .095, .545, .022, 14); s.box((0, .60, .672), (.15, .125, .03), BRASS, .014); s.box((0, .60, .686), (.085, .062, .02), INK, .008)
    with s.push((.0, .33, .672), pitch=-6):                         # scorched patch, big print
        s.text("BIGGER", (0, .06, .0), .075, ORANGE, depth=.022); s.box((.16, -.10, .01), (.16, .13, .012), SEAM, .004, roll=8)
        for x, y in ((.10, -.05), (.22, -.04), (.10, -.15), (.22, -.14)): s.ball((x, y, .016), .009, STEEL, seg=8, rows=5)
    for t, L, c in ((62, .23, ORANGE), (74, .20, STEEL), (86, .25, "#2f6f6a")):  # chisels and a torch at the belt
        a = math.radians(t)
        s.tube([(math.sin(a)*.655, .64, math.cos(a)*.655), (math.sin(a)*.685, .64-L, math.cos(a)*.685)], [.022, .017], c, 9)
    s.body("Head")
    # Cowl: a skirt over the shoulders, a stiff drum with a window, a lid.
    crinkle([(1.09, .625), (1.0, .650), (.94, .70), (.885, .73)], 0, 360, 72, 6, 4, wide=(1, .97))
    crinkle([(1.52, .575), (1.40, .605), (1.20, .620), (1.07, .632)], 47, 313, 60, 8, 5)
    s.lathe((0, 0, 0), [(.590, 1.485), (.612, 1.49), (.612, 1.545), (.590, 1.56), (.575, 1.575), (.52, 1.655), (.40, 1.715), (.20, 1.745), (0, 1.75)], FOIL, 56, sharp=40)
    s.lathe((0, 0, 0), [(.616, 1.497), (.622, 1.503), (.622, 1.53), (.616, 1.536)], SEAM, 56)
    s.box((0, 1.735, 0), (.09, .06, .84), SEAM, .02)
    for q in (-1, 1):
        a = math.radians(q*47)
        s.tube([(math.sin(a)*.622, 1.50, math.cos(a)*.622), (math.sin(a)*.632, 1.25, math.cos(a)*.632), (math.sin(a)*.645, 1.06, math.cos(a)*.645)], .026, SEAM, 9)
        for y in (1.13, 1.26, 1.39): s.stud(q*55, y, .628, .018, STEEL, .014, 10)
        s.lathe((q*.61, 1.50, .12), [(.075, -.03), (.075, .035), (.055, .05), (0, .05)], ORANGE, 20, roll=-q*90)
    s.tube([(math.sin(a)*.645, 1.055, math.cos(a)*.645) for a in np.radians(np.linspace(-47, 47, 13))], .028, SEAM, 9)
    # Gold visor, thrown up over the brow.
    def visor(u, v):
        t = np.radians(-50+100*u)
        r = .665
        y, z = (.5-v)*.36, r*np.cos(t)-.12
        k = math.radians(-58)
        return np.stack([r*np.sin(t), 1.60+y*math.cos(k)-z*math.sin(k)*.62, .16+y*math.sin(k)+z*math.cos(k)*.95], -1)
    s.sheet(visor, 26, 6, "#c98a2c", .018, False, "#8a5a1c")
    for row in (0, 1): s.tube([tuple(visor(np.array(u), np.array(float(row)))) for u in np.linspace(0, 1, 14)], .018, SEAM, 7)
    for u in (0, 1): s.tube([tuple(visor(np.array(float(u)), np.array(v))) for v in np.linspace(0, 1, 4)], .018, SEAM, 7)
    for side in "LR":
        q = -1 if side == "L" else 1
        sleeve(s, side, "#4a4f55", None, .175, .165)
        s.limb("Shoulder_"+side)                                  # pauldron
        s.lathe((0, 0, 0), [(.225, -.115), (.245, -.12), (.252, -.10), (.250, .0), (.225, .10), (.165, .175), (.08, .212), (0, .22)], FOIL, 36, sharp=45)
        s.lathe((0, 0, 0), [(.250, -.085), (.262, -.075), (.262, -.045), (.250, -.035)], ORANGE, 36)
        s.lathe((0, 0, 0), [(.16, -.10), (.225, -.115)], "#4a3a30", 28)
        for k in range(8):
            a = k*math.tau/8; s.ball((math.sin(a)*.232, .085, math.cos(a)*.232), .018, STEEL, seg=6, rows=3)
        s.limb("Fore_"+side)                                      # gauntlet
        s.lathe((0, 0, 0), [(.142, -.035), (.158, -.035), (.166, -.02), (.175, .10), (.205, .235), (.212, .25), (.200, .252), (.160, .20)], FOIL, 32, sharp=45)
        s.lathe((0, 0, 0), [(.166, .015), (.176, .02), (.180, .05), (.172, .055)], LEATHER, 32)
    s.limb("Hand_R")                                              # the wrench: foot on the ground, jaws over the hood
    s.box((0, .05, 0), (.085, 1.24, .05), STEEL, .018, grid=.4); s.box((0, .05, 0), (.045, 1.10, .062), "#4e5860", .006, grid=.4)
    s.box((0, -.02, 0), (.10, .34, .072), ORANGE, .022); [s.box((0, y, 0), (.106, .022, .078), INK, .006) for y in (-.14, -.06, .02, .10)]
    jaw = [(-.075, 0), (.085, 0), (.18, .09), (.215, .20), (.205, .33), (.155, .375), (.095, .36), (.085, .20), (-.055, .20), (-.055, .40), (-.105, .43), (-.165, .36), (-.185, .22), (-.155, .08)]
    def cap(poly, z0, col, z=0):                                   # the jaw is not star shaped: three convex pieces
        s.prism((0, .62, z), poly, z0, col, sharp=30)
    cap([(-.075, 0), (.085, 0), (.18, .09), (.205, .20), (-.18, .20), (-.155, .08)], .085, STEEL)
    cap([(.075, .19), (.207, .19), (.215, .25), (.200, .33), (.150, .375), (.085, .36)], .085, STEEL)
    cap([(-.185, .19), (-.055, .19), (-.055, .40), (-.105, .43), (-.165, .37)], .085, STEEL)
    s.lathe((.0, .72, -.055), [(.05, 0), (.05, .11), (0, .11)], BRASS, 18, pitch=90); s.lathe((0, .72, -.055), [(0, -.001), (.05, 0)], BRASS, 18, pitch=90)
    s.box((0, -.60, 0), (.15, .10, .075), STEEL, .025); s.ring((0, -.70, 0), .055, .022, STEEL, 22, 8, pitch=90)
    s.finish()


def latch():
    """Halfway Station: a docking officer. Peaked cap, headset, clipboard, a vest with few opinions."""
    s = Wear("person_halfway")
    NAVY, SLATE, BAND, SIGNAL, WHITE = "#26364a", "#3d4d60", "#c9cfc8", "#c97a2c", "#e6e2d6"
    s.body("Cloth")
    def vest(u, v):                                               # two pale bands with a thin signal edge
        return mix(NAVY, BAND, ((np.abs(v-.52) < .055) | (np.abs(v-.80) < .055)).astype(float))
    s.drape([(.905, .560), (.80, .608), (.66, .640), (.50, .656), (.34, .662), (.225, .664)], 5, 355, vest, 72, 14, (9, .006), seed=2, back=SLATE, cuts=(.465, .575, .745, .855), thick=.02, hump=.035, edge=lambda v: -2+3*v)
    s.body("Torso")
    for q in (-1, 1):
        s.strap([(q*.035, .90, .575), (q*.042, .80, .612), (q*.050, .66, .645), (q*.060, .50, .660), (q*.068, .34, .666), (q*.072, .235, .668)], .022, SIGNAL, .012, (1, 0, 0))
        s.strap([(q*.40, .885, .44), (q*.46, .99, .34), (q*.50, 1.015, .0), (q*.42, .97, -.38)], .13, NAVY, .02)     # shoulder boards
        for k in range(3): s.box((q*(.487+.004*k), 1.034, .13-.055*k), (.125, .012, .020), BRASS, .004, roll=-q*18)
    s.tube([(0, .28+.13*k, .668-.016*k*k*.6) for k in range(5)], .008, STEEL, 6); s.box((0, .80, .622), (.022, .055, .018), STEEL, .005)
    s.drape([(1.03, .555), (.99, .595), (.94, .590), (.915, .560)], 24, 336, SLATE, 48, 4, thick=.02)      # collar
    with s.push((-.29, .705, .578), yaw=-26, pitch=-10):            # name plate
        s.box((0, 0, 0), (.22, .075, .02), WHITE, .006); s.text("LATCH", (0, 0, .013), .042, NAVY, depth=.006)
    with s.push((.30, .67, .588), yaw=27, pitch=-9):               # pocket with three pens, one missing
        s.box((0, -.03, 0), (.20, .17, .03), SLATE, .012); s.box((0, .055, .010), (.215, .045, .026), NAVY, .008)
        for x, c in ((-.055, SIGNAL), (-.015, WHITE)): s.tube([(x, .06, .008), (x+.004, .135, .004)], .012, c, 8)
    s.around(.205, -180, 180, .06, LEATHER, .13, .545, .018, 30); s.box((0, .205, .695), (.10, .075, .03), BRASS, .012)
    a = math.radians(62)
    with s.push((math.sin(a)*.725, .20, math.cos(a)*.725), yaw=62):  # radio, its cord goes up to the headset
        s.box((0, .0, 0), (.15, .24, .075), INK, .02); s.box((0, .035, .038), (.10, .06, .012), "#7a8c94", .004)
        for x in (-.03, 0, .03): s.box((x, -.045, .038), (.018, .03, .012), SIGNAL if x == 0 else STEEL, .004)
        s.tube([(.045, .10, 0), (.05, .27, -.01)], .012, INK, 7)
    s.tube([(.69, .46, .335), (.655, .55, .25), (.62, .74, .24), (.62, .93, .18), (.63, 1.10, .10)], .010, INK, 7)
    s.body("Head")
    c = 1.235
    for q in (-1, 1):                                              # headset on the dome
        with s.push((q*.535, c, .0), roll=-q*90):
            s.lathe((0, 0, 0), [(.135, -.045), (.150, -.03), (.150, .02), (.125, .045), (.06, .055), (0, .055)], INK, 28, sharp=50)
            s.lathe((0, 0, 0), [(.095, .047), (.100, .056), (.075, .062), (0, .062)], SIGNAL if q < 0 else STEEL, 24)
    s.tube([(math.sin(t)*.545, c+.08+math.cos(t)*.45*1.0, -.17) for t in np.radians(np.linspace(-84, 84, 17))], .022, INK, 8)
    s.tube([(-.555, c-.06, .06), (-.54, c-.20, .26), (-.40, c-.265, .47), (-.21, c-.265, .575)], .014, STEEL, 8)   # microphone
    s.ball((-.18, c-.262, .585), .038, INK, (1.25, 1, 1), 14, rows=8)
    with s.push((0, 1.475, -.015), pitch=5):                       # peaked cap
        s.lathe((0, 0, 0), [(.395, -.05), (.425, -.05), (.428, .055), (.415, .065)], INK, 48)
        s.lathe((0, 0, 0), [(.430, .008), (.434, .014), (.434, .034), (.430, .040)], SIGNAL, 48)
        s.lathe((0, .055, 0), [(.415, 0), (.455, .035), (.500, .080), (.503, .096), (.485, .110), (.30, .128), (0, .134)], NAVY, 48, sharp=40)
        def peak(u, v):
            t = np.radians(-58+116*u)
            r = .420+.165*v*np.clip(np.cos(t*1.45), 0, 1)**.6
            return np.stack([r*np.sin(t), -.035-.085*np.clip(v, 0, 2)**1.3+.02*np.cos(t*1.5)*(1-v), r*np.cos(t)], -1)
        s.sheet(peak, 26, 6, INK, .016)
        with s.push((0, .072, .452), pitch=-38):                   # badge: a ring with a cross in it
            s.ring((0, .012, 0), .042, .010, BRASS, 22, 7, pitch=90)
            for r in (0, 90): s.box((0, .012, 0), (.125, .012, .014), BRASS, .004, roll=r)
    for side in "LR":
        sleeve(s, side, SLATE, None, .172, .166)
        s.limb("Fore_"+side)
        for y in (.10, .15): s.lathe((0, 0, 0), [(.150, y-.012), (.163, y-.010), (.163, y+.010), (.150, y+.012)], BRASS if y < .12 else BAND, 28)
    s.limb("Hand_R")                                               # clipboard, its back to the visitor
    with s.push((-.10, .23, .080)):
        s.box((0, 0, 0), (.42, .54, .022), "#7b5c3e", .010, grid=.4)
        s.box((0, -.015, -.018), (.37, .47, .012), WHITE, .003, grid=.4); s.box((.006, -.02, -.026), (.37, .465, .006), "#d9d4c4", .002, grid=.4, roll=1.2)
        for k in range(9): s.box((-.03 if k % 3 else 0, .15-.042*k, -.031), (.24 if k % 3 else .30, .010, .004), "#7a8088", .001)
        s.box((0, .255, -.022), (.17, .055, .034), STEEL, .010); s.tube([(-.05, .285, -.02), (.05, .285, -.02)], .014, STEEL, 8)
        s.box((0, .04, .0125), (.30, .20, .005), WHITE, .003); s.box((0, .115, .016), (.30, .05, .005), SIGNAL, .002)
        s.text("KNOCKING", (0, .060, .017), .034, NAVY, depth=.004); s.text("MAX 0.3 M/S", (0, -.005, .017), .036, NAVY, depth=.004)
        s.tube([(.17, .25, .02), (.215, .14, .03), (.20, .02, .025)], .004, INK, 5); s.tube([(.20, .02, .025), (.185, -.12, .022)], .011, SIGNAL, 8)
    s.finish()


WOOD = kit.WOOD
ALL = {"kettle": crumb, "dune": haggle, "ridge": lens, "polar": nobody, "volcano": rivet, "halfway": latch}
if __name__ == "__main__":
    for name in sys.argv[1:] or ALL: ALL[name]()
