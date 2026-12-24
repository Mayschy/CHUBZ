"""The orbital station, after the owner's drawings, and its light twin for distances over 4 km.

    cd tools && python3 build_orbital.py [orbital] [orbital_far]

Flight metres. The origin is the centre of the docking face, the port looks towards -y and the
station grows towards +y. The drawings look along +y: their right is +x, their top is +z, so
s.push(yaw=a) gives a frame with z outwards, x along the ring and y along the axis.
HOOKS and WINDOW stand in scripts/flight/orbital_model.gd too, tools/check_dock_parts.gd compares them.
"""
import sys
import site_kit
from site_kit import *

HULL, PALE, GREY, MID, DARK, BLACK = "#a9aeaf", "#cfcfc9", "#868e93", "#5e686f", "#323b42", "#15191e"
AMBER, ORANGE, CELL, WIRE = "#e8992c", "#e2692a", "#17254a", "#7f8aa3"
site_kit.FINISH.update({HULL: (.48, .12), PALE: (.42, .05), GREY: (.45, .3), MID: (.45, .4), DARK: (.55, .35), BLACK: (.7, .1),
                        AMBER: (.4, .1), ORANGE: (.42, .05), CELL: (.22, .35), WIRE: (.4, .5)})
WIN, STRIP, LED = "BeaconWindow", "BeaconStrip", "BeaconAmber"
HOOK_R, HOOK_Y = 5.75, .72
HOOKS = [(math.sin(math.radians(a))*HOOK_R, HOOK_Y, math.cos(math.radians(a))*HOOK_R) for a in (45, 135, 225, 315)]
WINDOW = (0, .5, -4.3)
RING_Y, WING_Y = 9.5, 76.0
TILT = 24                        # the arrays are turned towards the sun, so that they show from the side too
ARRAYS = (41.3, 44.7, 49.6, 53.0)


class Orbit(Site):
    """No ground in space, and shade reaches further on things this large."""
    def occlude(self, V, N, trees, reach=4.5, rays=20):
        k = np.arange(rays)+.5
        z = np.sqrt(1-k/rays*.96)
        a = math.pi*(1+5**.5)*k
        D = np.stack([np.sqrt(1-z*z)*np.cos(a), np.sqrt(1-z*z)*np.sin(a), z], 1)
        key = np.round(np.concatenate([V*100, N*8], 1)).astype(np.int64)
        _, first, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
        out = np.empty(len(first))
        for q, i in enumerate(first):
            n = N[i]
            t = np.cross(n, (0, 1, 0) if abs(n[1]) < .9 else (1, 0, 0))
            t /= np.linalg.norm(t)
            o = V[i]+n*.02
            total = 0.
            for d in D@np.stack([t, np.cross(n, t), n]):
                hit = trees.ray_cast(o, d, reach)
                if hit[0] is not None: total += 1-hit[3]/reach
            out[q] = 1-total/rays
            if out[q] < .14: out[q] = .62
        return out[back.ravel()]

    # ---- cheap shapes
    def block(self, at, size, color, yaw=0, pitch=0, roll=0, glow=None):
        """Plain box, twelve triangles."""
        V, N, F = [], [], []
        for ax in range(3):
            for sg in (-1, 1):
                u, v = [(1, 2), (2, 0), (0, 1)][ax]
                k = len(V)
                for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    p = np.zeros(3); p[ax], p[u], p[v] = sg, a, b
                    n = np.zeros(3); n[ax] = sg
                    V.append(p*np.array(size)/2); N.append(n)
                F += [(k, k+1, k+2), (k, k+2, k+3)]
        self.add(V, N, F, color, glow, mat(at, yaw, pitch, roll))

    def beam(self, a, b, r=.16, color=PALE, n=4):
        self.tube([a, b], r, color, n)

    def skin(self, profile, colors, n=72, seam=.05, seed=1, tint=.09, inward=False, holes=()):
        """Turned hull made of panels: every one a shade of its own, thin dark seams between them.
        profile [(r, y)] from bottom to top, a colour per band; None leaves a band out. inward: written
        the other way, from the rim down to the middle. holes: (band, panel) left open."""
        g = np.random.default_rng(seed)
        P = np.array(profile, float)
        for k, color in enumerate(colors):
            if color is None: continue
            d = P[k+1]-P[k]
            m = np.array([d[1], -d[0]])/np.linalg.norm(d)*(-1 if inward else 1)
            V, N, F, C = [], [], [], []
            for i in range(n):
                shade = lin(color)*(1+g.uniform(-tint, tint)*(2 if g.random() < .2 else 1))
                if (k, i) in holes: continue
                for lo, hi, c in ((0, 1-seam, shade), (1-seam, 1, lin(color)*.35)):
                    if hi-lo < 1e-4: continue
                    s = len(V)
                    for t, (r, y) in ((lo, P[k]), (hi, P[k]), (hi, P[k+1]), (lo, P[k+1])):
                        a = (i+t)*2*math.pi/n
                        V.append((r*math.sin(a), y, r*math.cos(a))); N.append((m[0]*math.sin(a), m[1], m[0]*math.cos(a))); C.append(c)
                    F += [(s, s+1, s+2), (s, s+2, s+3)]
            before = len(self.groups.get(self.group, {"sets": {}})["sets"].get("Paint", []))
            self.add(V, N, F, np.array(C))
            row = self.groups[self.group]["sets"]["Paint"]
            v, nn, f, c, _, soft = row[before]
            row[before] = (v, nn, f, c, np.tile(site_kit.FINISH.get(color, (.5, .05)), (len(v), 1)), soft)

    def truss(self, a, b, w, d, bays, r=.13, color=PALE, x=False, chord=None):
        """Box girder from a to b along one axis: w and d across it, in the order of the other axes."""
        a, b = np.array(a, float), np.array(b, float)
        ax = int(np.argmax(abs(b-a)))
        u, v = [k for k in range(3) if k != ax]
        def at(t, i):
            p = a+(b-a)*t
            p[u] += [-1, 1, 1, -1][i]*w/2; p[v] += [-1, -1, 1, 1][i]*d/2
            return p
        for i in range(4): self.beam(at(0, i), at(1, i), chord or r*1.4, color)
        for k in range(bays+1):
            for i in range(4): self.beam(at(k/bays, i), at(k/bays, (i+1) % 4), r, color)
        for k in range(bays):
            for i in range(4):
                p, q = (i, (i+1) % 4) if (k+i) % 2 else ((i+1) % 4, i)
                self.beam(at(k/bays, p), at((k+1)/bays, q), r*.8, color)
                if x: self.beam(at(k/bays, q), at((k+1)/bays, p), r*.8, color)


def spot(s, at, r=.22, blink=None):
    """Position lamp on a small foot. Blinking ones live in a node of their own."""
    s.block(at, (r*2.6, r*1.6, r*2.6), DARK)
    was = s.group
    if blink: s.group = blink
    s.ball(at, r*1.05, AMBER, (1, 1.35, 1), 8, rows=6, glow=LED)
    s.group = was


def fitting(s, at, size=1.0, up=1):
    """A little machine on the skin: a foot, a drum and an amber cap."""
    x, y, z = at
    s.block((x, y, z), (.7*size, .7*size, .5*size), MID)
    s.block((x, y, z+up*.5*size), (.32*size, .32*size, .6*size), GREY)
    s.block((x, y, z+up*.86*size), (1.1*size, .26*size, .2*size), AMBER)


def ring(s):
    """Everything that turns: the wheel, its four spokes, end capsules, stays, arm and mast."""
    s.part("Ring", (0, -6, 0), .12)
    y = RING_Y
    # front trench with the windows, belts on the rim, a lighter inner wall
    s.skin([(35.6, y-2.0), (36.0, y-2.6), (37.0, y-2.6), (37.0, y-2.3), (38.55, y-2.3), (38.55, y-3.0), (39.5, y-3.0), (40.0, y-2.4), (40.0, y-1.1),
            (39.6, y-1.0), (39.6, y+1.0), (40.0, y+1.1), (40.0, y+2.4), (39.5, y+3.0), (38.55, y+3.0), (38.55, y+2.3), (37.0, y+2.3), (37.0, y+2.6), (36.0, y+2.6), (35.6, y+2.0), (35.6, y-2.0)],
           [GREY, HULL, HULL, DARK, HULL, GREY, GREY, HULL, DARK, DARK, DARK, HULL, GREY, GREY, HULL, DARK, HULL, HULL, GREY, HULL], 96, .045, 3)
    for q in (-1, 1):                                                # conduit along the inside
        s.ring((0, y+q*1.2, 0), 35.45, .16, MID, 96, 5)
    for i in range(96):
        a = (i+.5)*3.75
        with s.push((0, y, 0), yaw=a):
            if min(abs((a+45) % 90-45), 90) > 5.6:
                for q in (-1, 1):
                    s.block((0, q*2.36, 37.78), (1.62, .24, .98), GREY)
                    for x in (-.37, .37): s.block((x, q*2.5, 37.78), (.6, .1, .66), GLASS, glow=WIN)
            if i % 4 == 1:
                s.block((0, 0, 39.66), (1.7, 1.1, .3), GREY); s.block((0, 0, 39.83), (1.3, .7, .1), GLASS, glow=WIN)
            elif i % 2 == 0:
                s.block((0, 0, 39.7), (.5, 1.5, .4), MID)
            if i % 8 == 3: fitting(s, (0, (-1.6, 1.6)[i//8 % 2], 40.1), 1.0)
            if i % 6 == 2: s.block((0, 0, 35.5), (1.6, 1.6, .5), PALE); s.block((0, 0, 35.22), (1.0, .4, .1), GLASS, glow=STRIP)
    for q in range(4):                                               # radiators and stores inside the wheel
        for a in (33, 57):
            with s.push((0, y, 0), yaw=q*90+a):
                s.box((0, 0, 34.5), (8.4, 3.6, 1.9), HULL, .25, grid=9)
                s.box((0, 0, 33.3), (6.6, 4.4, 1.5), GREY, .3, grid=9)
                s.box((-3.7, 0, 33.5), (1.2, 4.7, 1.9), PALE, .15, grid=9); s.box((3.7, 0, 33.5), (1.2, 4.7, 1.9), PALE, .15, grid=9)
                for k in range(9): s.block((-2.4+.6*k, 0, 32.5), (.22, 3.7, .7), BLACK)
                for w in (-1, 1):
                    s.block((0, w*2.26, 33.3), (4.4, .14, .9), DARK)
                    s.block((-3.6, w*2.42, 33.5), (.5, .12, .5), GLASS, glow=WIN)
                s.block((3.6, 0, 32.5), (.5, 1.6, .14), AMBER)
        with s.push((0, y, 0), yaw=q*90+45):
            s.box((0, 0, 35.0), (2.4, 2.6, 1.1), PALE, .2, grid=9); s.block((0, 0, 34.4), (1.5, .5, .1), GLASS, glow=STRIP)
    for q in range(4): spoke(s, y, q*90, q % 2 == 0)
    # the slip collar around the shaft and the braces back to the drum
    s.skin([(6.7, y-2.4), (9.0, y-2.4), (9.5, y-1.9), (9.5, y+1.9), (9.0, y+2.4), (6.7, y+2.4)], [GREY, GREY, HULL, GREY, GREY], 24, .05, 5)
    s.skin([(8.95, 23.2), (9.5, 23.2), (9.7, 23.5), (9.7, 24.5), (9.5, 24.8), (8.95, 24.8)], [GREY, HULL, HULL, HULL, GREY], 32, .05, 6)
    for q in range(4):
        with s.push(yaw=q*90):
            for x in (-1.7, 1.7):
                s.tube([(x, y+2.2, 18.6), (x*.8, 24.0, 9.6)], .26, PALE, 8)
                s.block((x, y+2.35, 18.6), (.9, .5, 1.1), MID); s.block((x*.8, 24.0, 9.8), (.8, .9, .5), MID)
    arm(s, y); mast(s, y)


def spoke(s, y, yaw, tall):
    """Tall ones carry the lifts and end soon after the wheel; the side booms are slimmer and longer."""
    w = 6.4 if tall else 5.0
    end = 45.5 if tall else 53.0
    with s.push((0, y, 0), yaw=yaw):
        n = 5
        for k in range(n):                                           # stacked hull sections, light on dark
            z0, z1 = 9.2+k*5.3, 9.2+(k+1)*5.3-.28
            q = (w if tall else w*(1-.05*k))
            s.box((0, 0, (z0+z1)/2), (q*.62, 4.3, z1-z0), HULL if k % 2 else GREY, .22, grid=9)
            s.box((0, 0, (z0+z1)/2), (q*.9, 3.2, z1-z0-.5), MID, .15, grid=9)
            for x in (-1, 1): s.box((x*q*.47, 0, (z0+z1)/2), (q*.09, 3.7, z1-z0), PALE, .1, grid=9)
            for v in (-1, 1):
                if k % 2: s.block((0, v*2.17, z0+1.2), (q*.36, .1, 1.3), DARK); s.block((0, v*2.17, z1-1.1), (q*.36, .1, .9), PALE)
                else:
                    s.block((-q*.17, v*2.17, (z0+z1)/2), (.1, .08, z1-z0-.8), DARK); s.block((q*.17, v*2.17, (z0+z1)/2), (.1, .08, z1-z0-.8), DARK)
                    s.block((0, v*2.17, z0+1.0), (.9, .1, .45), GLASS, glow=WIN)
                for x in (-1, 1):
                    s.block((x*q*.37, v*1.65, z0+1.5), (.3, .12, .5), AMBER)
                    s.block((x*q*.37, v*1.65, z1-1.5), (.42, .14, 1.1), DARK)
            for x in (-1, 1): s.block((x*q*.53, 0, (z0+z1)/2), (.3, .9, .9), GREY)
        s.box((0, 0, 9.2+n*5.3-.14), (w*.7, 3.4, .5), DARK, .05, grid=9)
        for v in (-1, 1):                                            # lit sill where the spoke meets the wheel
            s.block((0, v*2.75, 36.4), (w*.72, .5, 2.6), HULL); s.block((0, v*3.04, 35.9), (2.4, .1, .6), GLASS, glow=STRIP)
            s.block((0, v*2.95, 38.9), (w*.72, .5, 2.4), GREY)
        s.box((0, 0, 40.6), (w*1.02, 5.2, 1.6), GREY, .3, grid=9)
        for x in (-1, 1):
            s.box((x*(w*.5+.8), 0, 35.0), (1.8, 3.0, 1.6), HULL, .2, grid=9)
            for z in (34, 41.6): fitting(s, (x*(w*.5+.9), 0, z), .8, 1 if z > 40 else -1)
        if tall:
            s.box((0, 0, 43.4), (w*.84, 4.6, 4.2), HULL, .3, grid=9)
            for x in (-1, 1): s.box((x*w*.44, 0, 43.2), (.7, 3.4, 3.4), MID, .1, grid=9)
        else:
            s.truss((0, 0, 41.2), (0, 0, end), 3.7, 3.7, 6, .13, PALE, chord=.2)
            s.box((0, 0, 47), (2.0, 2.0, 11.6), MID, .2, grid=9)
            for k in range(4): s.box((0, 0, 42.8+2.9*k), (2.7, 2.7, 1.5), (HULL, GREY)[k % 2], .2, grid=9)
        capsule(s, (0, 0, end), 2.75 if tall else 2.1, 1.0 if tall else .92, "RingBlink", pitch=90)
        # stays: from a bracket on the spoke to the wheel, two on each side
        for x in (-1, 1):
            s.block((x*(w*.5+.35), 0, 18.4), (1.0, 1.4, .9), MID); spot(s, (x*(w*.5+1.0), 0, 18.4), .16)
            for v in (-.55, .55): s.beam((x*(w*.5+.6), v, 18.6), (x*(w*.5+2.3+abs(v)*1.6), v*2, 35.7), .055, DARK)
            for v in (-1, 1): s.block((x*(w*.5+2.3+.88), v*1.1, 35.4), (.5, .5, .5), AMBER)


def capsule(s, at, r, k, blink, pitch=0):
    """End capsule: a drum, a tapered shoulder, a dark nose and a lamp on a mast. Grows along local y."""
    with s.push(at, pitch=pitch):
        s.skin([(0, 0), (r, 0), (r, 2.6*k), (r*1.02, 2.6*k), (r*1.02, 2.9*k), (r, 2.9*k), (r, 5.0*k), (r*.72, 7.4*k), (r*.78, 7.4*k), (r*.74, 7.8*k), (r*.5, 8.5*k), (0, 8.6*k)],
               [DARK, HULL, DARK, MID, DARK, PALE, HULL, GREY, MID, "#31414f", GREY], 16, .05, 9)
        for i in range(8):
            with s.push(yaw=i*45+11.25):
                if i % 2: s.block((0, 3.9*k, r*.985), (.62, .8, .16), GLASS, glow=WIN)
                else: s.block((0, 1.3*k, r*.99), (.8, 1.2, .18), GREY)
        s.cyl((0, 8.5*k, 0), .5, .5, GREY, seg=12); s.cyl((0, 8.95*k, 0), .9, .22, MID, seg=12); s.cyl((0, 9.1*k, 0), .16, 1.0, PALE, seg=8)
        spot(s, (0, 9.1*k+1.0, 0), .26, blink)


def arm(s, y):
    """Robot arm that has been reaching for something since launch."""
    with s.push((0, y, 0), yaw=28):
        s.cyl((0, 0, 40.0), 1.0, 1.1, GREY, pitch=90, seg=16); s.ball((0, 0, 41.6), .85, PALE, seg=16, rows=10)
        s.ring((0, 0, 41.2), .95, .12, AMBER, 18, 6, pitch=90)
        a, b = np.array((0, 0, 41.6)), np.array((-1.2, .8, 48.8))
        for t0, t1, c in ((.08, .5, PALE), (.5, .54, AMBER), (.54, .95, PALE)): s.tube([a+(b-a)*t0, a+(b-a)*t1], .42 if c == PALE else .5, c, 12)
        s.ball(b, .75, GREY, seg=14, rows=8); s.ring(b, .72, .1, AMBER, 16, 6, pitch=90)
        with s.push(b, yaw=35):
            s.truss((0, 0, -8), (0, 0, 8), 1.0, 1.0, 9, .07, PALE, chord=.12)
            s.block((0, 0, 0), (.66, .66, 15.4), DARK)
            for z in (-8, 8): s.block((0, 0, z), (1.35, 1.35, .3), AMBER)
            for z in (-5, 0, 5): s.block((0, 0, z), (1.3, 1.3, .8), GREY)


def mast(s, y):
    """Dish, whip aerials and a tank on a stalk."""
    with s.push((0, y, 0), yaw=55):
        s.box((0, 0, 40.5), (1.6, 1.8, 1.4), GREY, .15); s.tube([(0, 0, 41), (0, 0, 46.8)], .24, PALE, 8)
        with s.push((0, 0, 44.2), yaw=-55):
            s.tube([(-2.6, 0, 0), (3.2, 0, 0)], .16, PALE, 8); s.tube([(0, 0, -.5), (0, 0, 8.0)], .1, PALE, 6)
            for x in (-2.6, -1.4): s.tube([(x, 0, -.8), (x, 0, 2.6)], .05, MID, 5); s.block((x, 0, 0), (.4, .5, .5), AMBER)
            s.cyl((1.6, 0, -2.6), .5, 2.2, GREY, pitch=90, seg=12); s.block((1.6, 0, -.2), (.3, .3, .5), MID)
            s.tube([(2.6, 0, 0), (2.6, 0, 2.2)], .12, PALE, 6)
            s.lathe((2.6, 0, 2.6), [(0, -.32), (.55, -.24), (1.0, 0), (1.3, .36), (1.36, .36), (1.02, -.08), (.55, -.33), (0, -.42)], PALE, 20, pitch=125, sharp=50)
            s.tube([(2.6, 0, 2.6), (2.6, -.75, 3.1)], .05, DARK, 5)
            spot(s, (0, 0, 8.1), .2, "RingBlink"); spot(s, (-3.0, 0, 0), .16)


def hub(s):
    """The part a pilot sees last: a round face with the port, four tank ends and the frame that holds them."""
    s.part("Base")
    # face: steps down from the rim to the port, with two lit rings
    s.skin([(6.6, 6.7), (7.0, 6.2), (7.0, 4.6), (7.6, 4.4), (7.6, 2.2), (7.2, 1.7), (6.55, 1.7), (6.55, 1.95), (6.25, 1.95), (6.25, 1.25), (6.0, 1.0), (4.9, 1.0), (4.9, 1.45), (4.45, 1.45), (4.45, 1.05), (3.5, 1.05), (3.3, .8), (2.55, .8), (2.3, 1.05), (2.3, 2.6), (1.0, 2.6)],
           [DARK, MID, DARK, HULL, GREY, HULL, DARK, DARK, DARK, GREY, HULL, DARK, BLACK, DARK, GREY, PALE, HULL, GREY, BLACK, BLACK], 48, .05, 11, inward=True,
           holes=[(k, i) for k in (11, 12, 13) for i in range(22, 26)])             # the resident's cabin stands in the trench
    for r, y, w, yaw, arc in ((6.4, 1.93, .11, 0, 360), (4.675, 1.44, .12, 195, 330)): s.lathe((0, y, 0), [(r-w, .0), (r-w, -.09), (r+w, -.09), (r+w, 0)], GLASS, 64, glow=STRIP, yaw=yaw, arc=arc)
    s.lathe((0, 1.9, 0), [(2.29, -.16), (2.29, .16), (2.17, .16), (2.17, -.16)], GLASS, 48, glow=STRIP)
    for i in range(24):
        with s.push(yaw=i*15+7.5):
            if i not in (2, 3, 8, 9, 11, 12, 14, 15, 20, 21): s.block((0, 1.02, 5.45), (.62, .1, .5), DARK if i % 3 else AMBER)
            if i % 2: s.block((0, 3.4, 7.6), (1.0, 1.1, .3), GREY); s.block((0, 3.4, 7.78), (.62, .55, .08), GLASS, glow=WIN)
            else: s.block((0, 3.3, 7.62), (.5, 1.9, .26), MID)
            if i not in (11, 12): s.block((0, 1.02, 3.95), (.34, .1, .3), BLACK)
    port(s)
    # frame: a cross of four truss bays with a tank end in each
    s.skin([(7.0, 5.6), (12.6, 5.6), (12.6, 6.7), (0, 6.7)], [DARK, MID, DARK], 8, 0, 12)
    R = [(-5.4, 6.2), (-5.4, 15.2), (-2.7, 18.8), (2.7, 18.8), (5.4, 15.2), (5.4, 6.2)]
    for q in range(4):
        with s.push(yaw=q*90):
            for y0 in (2.6, 6.2):
                P = [(x, y0, z) for x, z in R]
                for a, b in zip(P, P[1:]): s.beam(a, b, .32 if y0 < 3 else .26, PALE, 6)
            for i, (x, z) in enumerate(R):
                s.beam((x, 2.6, z), (x, 6.2, z), .22, PALE)
                if i < 5: u, v = R[i+1]; s.beam((x, 2.6, z), (u, 6.2, v), .13, HULL); s.beam((u, 2.6, v), (x, 6.2, z), .13, HULL)
                if 0 < i < 5: s.block((x, 2.55, z), (.95, .95, .95), GREY); s.block((x, 2.02, z), (.4, .14, .4), AMBER)
            for x in (-1, 1):                                        # web between the frame and the tank
                for a, b in (((5.4, 9.0), (3.6, 10)), ((5.4, 12.6), (3.6, 12.6)), ((4.2, 16.9), (2.6, 14.9)), ((1.2, 18.8), (1.6, 15.7))): s.beam((x*a[0], 2.7, a[1]), (x*b[0], 3.2, b[1]), .13, PALE)
                s.block((x*4.6, 4.8, 8.2), (1.2, 1.6, 2.0), DARK)
            with s.push((0, 0, 11.7)):
                s.skin([(4.15, 6.4), (4.15, 2.3), (3.95, 1.95), (3.2, 1.7), (1.6, 1.5), (.35, 1.42), (.35, 1.3), (0, 1.3)], [GREY, MID, HULL, HULL, HULL, DARK, GREY], 16, .022, 20+q, .035, True)
                s.drum((0, 1.5, 0), 4.2, 5.0)
            s.box((0, 4.2, 17.2), (3.2, 3.0, 2.0), MID, .2); s.block((0, 2.66, 17.2), (1.6, .12, .7), GLASS, glow=WIN)
            s.solid((0, 4.4, 17.2), (6, 3.8, 3.2))
        with s.push(yaw=q*90+45):                                    # the corners: girder, boxes and lamps
            c = 6.93
            for y0 in (2.9, 6.0): s.beam((-c, y0, 14.57), (c, y0, 14.57), .24, PALE, 6)
            for k in range(6):
                x0, x1 = -c+k*c/3, -c+(k+1)*c/3
                s.beam((x0, 2.9, 14.57), (x1, 6.0, 14.57), .11, PALE); s.beam((x1, 2.9, 14.57), (x0, 6.0, 14.57), .11, PALE)
            for x in (-1, 1): s.beam((x*3.4, 2.9, 14.57), (x*1.3, 2.9, 8.0), .18, PALE); s.beam((x*3.4, 2.9, 14.57), (0, 2.9, 10.8), .12, PALE)
            s.box((0, 4.7, 11.4), (2.6, 1.6, 3.6), MID, .15); s.block((0, 3.85, 12.2), (1.5, .1, .7), GLASS, glow=WIN); s.block((0, 3.85, 10.6), (1.9, .12, 1.2), BLACK)
            for x in (-2.9, 2.9): s.box((x, 5.0, 12.7), (1.5, 1.2, 1.7), GREY, .12); s.block((x, 4.36, 12.7), (.6, .1, .4), AMBER)
            spot(s, (0, 2.6, 14.57), .24)
    s.skin([(6.5, 5.6), (6.5, 13.0)], [MID], 24, .05, 13)            # shaft through the slip collar
    s.drum((0, 1.2, 0), 7.6, 5.4); s.drum((0, 6.6, 0), 6.6, 6.0); s.drum((0, .14, 0), .8, 1.2)
    for i, a in enumerate((45, 135, 225, 315)):                      # where a friend hooks the cable
        with s.push(yaw=a):
            s.box((0, 1.0, HOOK_R), (1.5, .3, .8), DARK, .06)
            for x in (-.42, .42): s.box((x, .84, HOOK_R), (.2, .3, .4), GREY, .04)
            with s.push((0, HOOK_Y, HOOK_R), pitch=90): s.ring((0, 0, 0), .34, .075, ORANGE, 26, 8, pitch=90, roll=0)
            for x in (-.6, .6): s.block((x, .83, HOOK_R), (.16, .05, .7), AMBER)


def port(s):
    """The collar a ship latches on: a face at y = 0, three guide petals set back between the ship's own."""
    s.skin([(1.0, 2.7), (1.0, .95), (.92, .85), (.92, .22), (.86, .12), (.66, .12), (.62, 0), (.48, 0), (.48, .5), (.0, .5)],
           [DARK, HULL, GREY, ORANGE, HULL, GREY, PALE, DARK, MID], 24, .06, 15, .04, True)
    s.lathe((0, .16, 0), [(.80, 0), (.80, -.055), (.70, -.055), (.70, 0)], GLASS, 40, glow=STRIP)
    for i in range(12):
        with s.push(yaw=i*30+15): s.block((0, .55, .93), (.16, .42, .1), DARK if i % 3 else AMBER)
    for i in range(3):
        with s.push(yaw=i*120+60):
            s.block((0, .22, .435), (.30, .36, .06), PALE); s.block((0, .09, .40), (.2, .1, .05), ORANGE)
            s.tube([(0, 2.4, 1.6), (0, 1.0, .98)], .07, PALE, 6)
    s.ring((0, .48, 0), .3, .03, STEEL, 20, 6)
    for a, t, h in ((0, "NOSE FIRST", .30), (0, "GENTLY", .17)):
        s.text(t, (0, .79, 3.02 if h > .2 else 2.74), h, DARK, pitch=90, depth=.03)


def cupola(s):
    """The resident's cabin: a lit box with an open side towards the docked nose. The resident is orbital_model.gd's."""
    wood, wall = "#6b5140", "#8c7d6a"
    for q in (-1, 1): s.block((q*1.17, 1.36, -4.66), (.26, .7, .62), DARK)
    s.solid((0, .65, -4.72), (2.2, 1.3, 1.5))
    with s.push(WINDOW, pitch=35):                                   # local z looks out, y is up for a docked crew
        W, H, D = 1.76, 1.2, .95
        for q in (-1, 1):
            s.box((q*(W/2+.10), 0, -D/2), (.2, H+.4, D+.2), HULL, .05); s.box((0, q*(H/2+.10), -D/2), (W+.02, .2, D+.2), HULL, .05)
            s.block((q*(W/2-.012), 0, -D/2-.03), (.024, H, D-.1), wall); s.block((0, q*(H/2-.012), -D/2-.03), (W-.05, .024, D-.1), wood if q < 0 else wall)
            s.box((q*(W/2+.06), 0, .09), (.2, H+.32, .14), PALE, .04); s.box((0, q*(H/2+.06), .09), (W-.09, .2, .14), PALE, .04)
            for v in (-1, 1): s.cyl((q*(W/2+.06), v*(H/2+.06), .15), .035, .03, GREY, seg=8, b=.01, pitch=90)
        s.block((0, 0, -D-.02), (W+.02, H+.02, .1), wall)
        for x, c in ((-.62, TEAL), (.60, ORANGE)): s.box((x, .28, -D+.10), (.34, .22, .10), c, .02)     # lockers, a shelf, a clock
        s.box((.60, .06, -D+.11), (.42, .03, .14), wood, .008)
        for k, c in enumerate((AMBER, "#7d3a2c", "#3e5f74", PALE)): s.block((.46+.075*k, .145+.01*(k % 2), -D+.10), (.055, .13+.02*(k % 2), .09), c)
        s.cyl((-.62, .02, -D+.05), .10, .03, PALE, seg=16, b=.008, pitch=90); s.block((-.62, .05, -D+.09), (.012, .06, .01), BLACK)
        s.block((0, H/2-.05, -.50), (1.2, .03, .10), GLASS, glow=STRIP)
        s.box((0, -H/2+.10, -.13), (W-.03, .16, .24), MID, .02)        # desk along the glass
        for k in range(5): s.block((-.42+.085*k, -H/2+.186, -.10), (.05, .014, .05), (AMBER, PALE, ORANGE, PALE, TEAL)[k])
        s.cyl((.52, -H/2+.18, -.12), .05, .115, ORANGE, seg=14, b=.01); s.ring((.585, -H/2+.24, -.12), .032, .01, ORANGE, 12, 5, pitch=90)
        s.block((0, 0, .03), (W+.02, H+.02, .012), GLASS, glow="Glass")
        s.box((0, -H/2-.09, .175), (1.5, .14, .03), NAVY, .008); s.text("RESIDENT. KNOCK SOFTLY.", (0, -H/2-.09, .193), .07, CREAM, depth=.008)
        s.lamp((0, .42, -.30), "#ffc07a", 1.7, .55)


def trunk(s):
    s.part("Base")
    rows, cols = [(6.6, 12.6), (8.2, 12.6), (8.6, 13.0)], [GREY, GREY]
    y = 13.0
    for k in range(5):                                               # ribbed drum
        rows += [(8.6, y+1.6), (8.3, y+1.7), (8.3, y+1.95), (8.6, y+2.05)]; cols += [HULL if k % 2 else GREY, DARK, DARK, DARK]; y += 2.05
    rows += [(8.6, 23.0), (8.6, 25.2), (8.9, 25.4), (8.9, 27.2), (6.0, 27.6)]; cols += [None, MID, GREY, HULL, GREY]
    s.skin(rows, cols, 32, .05, 21)
    s.drum((0, 12.6, 0), 8.8, 14.6)
    for i in range(32):
        with s.push(yaw=(i+.5)*11.25):
            if i % 8 != 4: s.block((0, 26.3, 8.9), (.9, 1.1, .16), GREY); s.block((0, 26.3, 9.0), (.6, .8, .06), GLASS, glow=WIN)
            if i % 4 == 0: s.block((0, 16.6, 8.7), (.8, 6.0, .4), MID); s.block((0, 14.2, 8.95), (.4, .8, .14), AMBER)
    s.skin([(6.0, 27.4), (6.0, 32.4), (2.4, 32.4), (2.4, 104), (0, 104)], [DARK, DARK, MID, DARK], 16, .04, 22)
    s.drum((0, 27, 0), 6, 5.4)
    for q in range(4):
        with s.push(yaw=q*90): cylinder(s, q)
        with s.push(yaw=q*90+45):
            s.box((0, 29.6, 7.2), (2.4, 3.2, 2.2), MID, .15)
            for h in (40, 58, 94): s.beam((-3.4, h, 7.3), (3.4, h, 7.3), .2, GREY); s.block((0, h, 6.4), (2.2, 1.2, 1.9), DARK)
    # tail
    s.skin([(0, 106.6), (6.4, 106.6), (6.4, 107.4), (0, 107.4)], [DARK, HULL, GREY], 8, 0, 23)
    s.truss((0, 107.4, 0), (0, 116.4, 0), 7.4, 7.4, 3, .2, PALE, True, .3)
    s.box((0, 111.9, 0), (3.2, 9.0, 3.2), MID, .3, grid=9)
    for k in range(3): s.box((0, 109.2+2.7*k, 0), (4.4, 1.6, 4.4), (GREY, HULL)[k % 2], .2, grid=9)
    for a in range(4):
        with s.push(yaw=a*90): s.block((0, 111.9, 2.25), (1.2, .7, .1), GLASS, glow=WIN); fitting(s, (3.7, 116.2, 3.9), .9)
    s.skin([(0, 116.4), (4.6, 116.4), (4.6, 117.2), (0, 117.2)], [MID, HULL, GREY], 8, 0, 24)
    capsule(s, (0, 117.2, 0), 2.9, 1.05, "Blink")
    s.solid((0, 112, 0), (7.6, 9.6, 7.6)); s.drum((0, 117, 0), 2.9, 9)


def cylinder(s, q):
    """One of the four long stores in its white cage, 32 to 106 m."""
    z, r, y0, y1, h = 8.0, 3.35, 33.0, 105.6, 3.62
    s.drum((0, 27.4, z), 3.8, 78.6)
    with s.push((0, 0, z)):
        s.skin([(0, 27.8), (3.9, 27.8), (4.1, 28.1), (4.1, 31.2), (3.8, 31.5), (2.9, 31.5), (2.9, y0), (3.0, y0)], [GREY, GREY, HULL, GREY, DARK, DARK, DARK], 16, .05, 30+q)
        for i in range(8):
            with s.push(yaw=i*45+22.5): s.block((0, 29.6, 4.1), (.9, 1.5, .24), MID); s.block((0, 30.7, 4.16), (.5, .3, .16), AMBER)
        n = 11
        rows, cols = [(3.0, y0), (r, y0+.35)], [DARK]
        for k in range(n):
            a = y0+.35+(y1-y0-.7)*k/n; b = y0+.35+(y1-y0-.7)*(k+1)/n
            rows += [(r, b-.35), (r-.1, b-.3), (r-.1, b-.05), (r, b)]; cols += [(MID, GREY)[(k+q) % 2], DARK, DARK, DARK]
        rows += [(3.0, y1), (2.6, y1), (2.6, 106.6)]; cols += [HULL, HULL, DARK]
        s.skin(rows, cols, 16, .03, 40+q, .06)
        s.truss((0, y0+.2, 0), (0, y1-.2, 0), h*2, h*2, n, .13, PALE, True, .24)
        for k in range(n):
            y = y0+(y1-y0)*(k+.5)/n
            for i, a in enumerate((0, 90, 270)):
                if (k*3+i*2+q) % 4 == 0 and abs(y-WING_Y) > 5:
                    with s.push(yaw=a): s.block((0, y-1.5, r+.02), (1.5, .8, .2), DARK); s.block((-.36, y-1.5, r+.13), (.5, .5, .08), GLASS, glow=WIN); s.block((.36, y-1.5, r+.13), (.5, .5, .08), GLASS, glow=WIN)
        for y in (39, 98): fitting(s, (0, y, h+.35), 1.0); s.block((0, y, h), (2.4, .5, .3), GREY)


def wing(s):
    """The cross boom that carries the solar arrays. Seen from the front it hides behind the side booms."""
    s.part("Base")
    s.box((0, WING_Y, 0), (25.4, 3.6, 2.6), MID, .3, grid=9)
    for q in (-1, 1):
        with s.push((0, WING_Y, 0)):
            s.box((q*13.4, 0, 0), (2.4, 5.4, 5.4), GREY, .4, grid=9); s.block((q*14.7, 0, 0), (.2, 3.0, 3.0), AMBER)
            s.box((q*26, 0, 0), (23, 1.7, 1.7), GREY, .2, grid=9)
            s.truss((q*14.6, 0, 0), (q*56.4, 0, 0), 3.4, 3.4, 15, .12, PALE, chord=.2)
            s.block((q*56.6, 0, 0), (.4, 3.9, 3.9), GREY); spot(s, (q*57.1, 0, 0), .26, "Blink")
            s.solid((q*35, 0, 0), (43, 3.6, 3.6))
            for pair in (0, 2):
                m = q*(ARRAYS[pair]+ARRAYS[pair+1])/2
                s.box((m, 0, 0), (4.2, 2.9, 4.4), HULL, .3, grid=9)
                s.block((m, -1.5, 0), (1.4, .12, 1.0), GLASS, glow=STRIP); s.block((m, 1.5, 0), (1.4, .12, 1.0), GLASS, glow=STRIP)
                for v in (-1, 1):
                    s.truss((m, 0, v*2.2), (m, 0, v*7.0), 2.0, 1.6, 3, .1, PALE, True, .16)
                    s.block((m, 0, v*7.1), (6.6, .5, .5), GREY)
                    s.solid((m, 0, v*32), (6.6, 1.3, 50))
            for x in ARRAYS:
                with s.push((q*x, 0, 0), roll=TILT):
                    for v in (-1, 1): array(s, q, v, int(x*10)+(1 if v > 0 else 2)+(4 if q > 0 else 0))


def array(s, q, v, seed):
    """One blanket: cells and wires share one sheet, so nothing lies on top of anything."""
    z0, z1, w = 7.5, 56.0, 2.75
    n, gap = 44, .09
    across = [0, .06, .06+(w-.24)/3, .12+(w-.24)/3, .12+(w-.24)*2/3, .18+(w-.24)*2/3, w-.06, w]
    along = [z0+.35]
    step = (z1-z0-.7)/n
    for k in range(n): along += [along[0]+step*(k+1)-gap, along[0]+step*(k+1)]
    g = np.random.default_rng(seed)
    for side in (-1, 1):
        cols = across if side < 0 else [0, .06, w-.06, w]
        V, N, F, C = [], [], [], []
        for j in range(len(along)-1):
            for i in range(len(cols)-1):
                wire = j % 2 or i % 2 == 0
                c = lin(WIRE)*.8 if wire else lin(CELL)*g.uniform(.85, 1.25)
                k = len(V)
                for a, b in ((i, j), (i+1, j), (i+1, j+1), (i, j+1)): V.append((cols[a]-w/2, side*.05, v*along[b])); N.append((0, side, 0)); C.append(c)
                F += [(k, k+1, k+2), (k, k+2, k+3)]
        s.add(V, N, F, np.array(C))
        row = s.groups[s.group]["sets"]["Paint"]
        a, b, f, c, _, soft = row[-1]; row[-1] = (a, b, f, c, np.tile((.3, .3), (len(a), 1)), soft)
    for e in (-1, 1): s.block((e*(w/2+.045), 0, v*(z0+z1)/2), (.09, .2, z1-z0-.6), GREY)
    for z in (z0+.17, z1-.17): s.block((0, 0, v*z), (w+.35, .42, .36), AMBER if z > 20 else GREY)
    s.block((0, 0, v*(z0-.05)), (.5, .6, .5), GREY)
    s.block((0, 0, v*(z1+.2)), (.3, .3, .5), GREY); s.ball((0, 0, v*(z1+.65)), .2, AMBER, seg=8, rows=6, glow=LED)
    for t in (.36, .68): s.block(((w/2+.21)*q, 0, v*(z0+(z1-z0)*t)), (.3, .5, .7), AMBER)


def orbital():
    s = Orbit("orbital")
    hub(s); cupola(s); trunk(s); wing(s); ring(s)
    s.data["hooks"] = [[round(float(x), 3) for x in p] for p in HOOKS]
    s.data["window"] = list(WINDOW)
    s.save()


def orbital_far():
    """The silhouette and the lit rings, nothing else."""
    s = Orbit("orbital_far")
    y = RING_Y
    s.skin([(35.6, y-2.6), (37.0, y-2.6), (38.55, y-2.6), (40, y-2.4), (40, y+2.4), (38.55, y+2.6), (37.0, y+2.6), (35.6, y+2.6), (35.6, y-2.6)], [HULL, DARK, HULL, GREY, HULL, DARK, HULL, HULL], 40, 0, 1)
    for q in (-1, 1): s.lathe((0, y+q*2.64, 0), [(37.5, 0), (38.0, 0)] if q > 0 else [(38.0, 0), (37.5, 0)], GLASS, 40, glow=WIN)
    for q in range(4):
        with s.push((0, y, 0), yaw=q*90):
            w, e = (5.8, 46) if q % 2 == 0 else (4.4, 53)
            s.block((0, 0, 22.5), (w, 4.3, 27), HULL); s.block((0, 0, (40+e)/2), (w*.8, 4.0, e-40), GREY)
            s.lathe((0, 0, e), [(w*.44, 0), (w*.44, 5), (w*.2, 8.5), (0, 8.6)], HULL, 8, pitch=90)
            for a in (33, 57):
                with s.push(yaw=a): s.block((0, 0, 33.9), (8, 4.4, 3), MID)
            s.block((0, -5.6, 11.7), (8.6, 3.6, 12), GREY)
    s.lathe((0, 0, 0), [(0, .5), (.9, .1), (1.0, 1.0), (7.2, 1.7), (7.6, 2.2), (7.6, 6.6)], HULL, 20)
    s.lathe((0, 0, 0), [(4.5, 1.2), (4.9, 1.25)][::-1], GLASS, 20, glow=STRIP)
    s.lathe((0, 0, 0), [(6.6, 6.6), (6.6, 12.6), (8.6, 12.8), (8.8, 27.2), (3, 27.6)], GREY, 16)
    for q in range(4):
        with s.push(yaw=q*90):
            s.lathe((0, 0, 8), [(0, 27.8), (4.1, 28), (4.1, 31.4), (3.5, 33), (3.5, 105.6), (0, 106)], PALE, 10)
    s.block((0, 111.9, 0), (5.6, 10.6, 5.6), GREY); s.lathe((0, 117.2, 0), [(2.9, 0), (2.9, 5.2), (1.4, 8.8), (0, 9)], HULL, 10)
    s.block((0, WING_Y, 0), (113, 2.6, 2.6), PALE)
    for q in (-1, 1):
        for x in ARRAYS:
            for v in (-1, 1): s.block((q*x, WING_Y, v*31.7), (2.8, .3, 48.8), CELL, roll=TILT)
        s.ball((q*57.1, WING_Y, 0), .9, AMBER, seg=6, rows=4, glow=LED)
    s.save()


if __name__ == "__main__":
    for name in sys.argv[1:] or ["orbital", "orbital_far"]: {"orbital": orbital, "orbital_far": orbital_far}[name]()
