"""J-1 crew rail (the rocket part) and the crew chair that runs on it (scripts/parts/crew_chair.gd).

    cd tools && python3 build_crew_chair.py [crew_rail] [crew_chair]

Metres of a rocket: a flying Chubz is .87 m tall. +x out from the hull, +y along the rocket.
The chair's pieces stand apart from each other, so nothing is baked into their shading.
The numbers in capitals stand in crew_chair.gd too, tools/check_crew_rail.gd compares them.
"""
import json
import math
import struct
import sys
import numpy as np
import site_kit
from site_kit import Site, lin

NAVY, SLATE, ORANGE, AMBER, WHITE = "#1c3344", "#33444f", "#e2692a", "#f2a531", "#e6e1d3"
STEEL, EDGE, ROD, RUBBER, TILE, QUILT, WEB, RED = "#8e9ba2", "#3a464e", "#d3dade", "#22272c", "#2f3237", "#7d6f60", "#b9482a", "#c5382a"
site_kit.FINISH.update({NAVY: (.45, .12), SLATE: (.5, .2), ORANGE: (.42, .05), AMBER: (.45, 0), WHITE: (.38, .02), STEEL: (.38, .6), EDGE: (.5, .45),
                        ROD: (.16, .9), RUBBER: (.88, 0), TILE: (.82, 0), QUILT: (.9, 0), WEB: (.8, 0), RED: (.35, .05)})
LIFT = 3.0                       # everything stands this high above its own origin while it is shaded
LENGTH, PITCH, STOP = 1.9, .1, .03
SHELL, SIDE, NEST, GORES, GORE = .59, .585, .011, 6, 50.0
CENTRE = .38                     # shell centre above the sitter's soles
BOOM_Y, SOLE_Y = -.42, -.12      # curved boom and soles of the sitter, from the chair's origin
BOOM = .30                       # boom centre line out from the track


class Small(Site):
    """Site for things of a metre: occlusion over .35 m and no ground below."""
    reach = .35

    def occlude(self, V, N, trees, reach=None, rays=26):
        reach = self.reach
        k = np.arange(rays)+.5
        z = np.sqrt(1-k/rays*.96)
        a = math.pi*(1+5**.5)*k
        D = np.stack([np.sqrt(1-z*z)*np.cos(a), np.sqrt(1-z*z)*np.sin(a), z], 1)
        out = np.empty(len(V))
        seen = {}
        for i in range(len(V)):
            key = (*np.round(V[i]*1500).astype(int), *np.round(N[i]*8).astype(int))
            if key not in seen:
                n = N[i]
                t = np.cross(n, (0, 1, 0) if abs(n[1]) < .9 else (1, 0, 0))
                t /= np.linalg.norm(t)
                b = np.cross(n, t)
                o = V[i]+n*.003
                total = 0.
                for d in D@np.stack([t, b, n]):
                    hit = trees.ray_cast(o.tolist(), d.tolist(), reach)
                    if hit[0] is not None: total += 1-hit[3]/reach
                shade = 1-total/rays
                seen[key] = .62 if shade < .14 else shade
            out[i] = seen[key]
        return out

    def save(self):
        super().save()
        (site_kit.ROOT/"data/sites"/(self.name+".json")).unlink()            # no colliders, lamps or spinners here
        path = site_kit.ROOT/"assets/models/sites"/(self.name+".glb")
        raw = path.read_bytes()
        size = struct.unpack("<I", raw[12:16])[0]
        doc = json.loads(raw[20:20+size])
        for node in doc["nodes"]: node["translation"] = [0, 0, 0]
        j = json.dumps(doc, separators=(",", ":")).encode()
        j += b" "*(-len(j) % 4)
        rest = raw[20+size:]
        path.write_bytes(struct.pack("<III", 0x46546C67, 2, 20+len(j)+len(rest))+struct.pack("<II", len(j), 0x4E4F534A)+j+rest)

    def loose(self, name):
        self.slot = getattr(self, "slot", -1)+1
        self.part(name, (self.slot*6, LIFT, 0))
        return self.push((self.slot*6, LIFT, 0))


def bolt(s, at, r=.009, h=.006, face="x", color=ROD):
    turn = {"x": dict(roll=-90), "-x": dict(roll=90), "z": dict(pitch=90), "-z": dict(pitch=-90), "y": {}}[face]
    s.cyl(at, r, h, color, seg=6, b=.0015, **turn)


def rod(s, a, b, r, color=ROD, n=12):
    s.tube([a, b], r, color, n)


def rail():
    s = Small("crew_rail")
    s.part("Track", (0, LIFT, 0))
    with s.push((0, LIFT, 0)):
        L = LENGTH
        s.box((-.030, 0, 0), (.030, L, .126), NAVY, .006, grid=.5)
        for y in (-.76, -.255, .255, .76):                               # feet on the hull
            s.box((-.066, y, 0), (.040, .13, .19), RUBBER, .010)
            s.box((-.040, y, 0), (.022, .10, .205), STEEL, .007)
            for z in (-.086, .086):
                for d in (-.028, .028): bolt(s, (-.030, y+d, z))
        for z in (-1, 1):                                                # T-section guides
            s.box((.004, 0, z*.063), (.044, L, .013), STEEL, .003, grid=.5)
            s.box((.031, 0, z*.063), (.013, L, .042), ROD, .004, grid=.5)
        for i in range(19):                                              # rack, joins the next section's
            y = -L/2+PITCH*(i+.5)
            s.prism((.004, y, 0), [(-.021, -.034), (.024, -.017), (.024, .017), (-.021, .034)], .082, AMBER)
        for z in (-1, 1):                                                # small print on both flanks
            s.box((.003, .5, z*.0715), (.038, .50, .004), WHITE, .0015, grid=.5)
            with s.push((.003, .5, z*.0737), yaw=0 if z > 0 else 180, roll=90):
                s.text("FRIENDS TRAVEL FREE", (0, 0, 0), .017, NAVY, depth=.0016)
            s.box((.003, -.5, z*.0715), (.038, .34, .004), ORANGE, .0015, grid=.5)
            with s.push((.003, -.5, z*.0737), yaw=0 if z > 0 else 180, roll=90):
                s.text("NOT A LADDER", (0, 0, 0), .017, WHITE, depth=.0016)
    for name, k in (("StopTop", 1), ("StopBottom", -1)):                 # hidden where the next section joins on
        s.part(name, (0, LIFT, 0))
        with s.push((0, LIFT, 0)):
            s.box((.020, k*(LENGTH/2-STOP/2), 0), (.125, STOP, .176), ORANGE, .008)
            for z in (-.055, .055): s.cyl((.055, k*(LENGTH/2-STOP)-(.02 if k > 0 else 0), z), .017, .02, RUBBER, seg=12, b=.004)
    s.save()


def gore(s, k):
    """One leaf of the heat shell: a slice of an ellipsoid between two meridians, hinged at the poles (z)."""
    r = SHELL-NEST*k
    q = SIDE-NEST*k
    half = math.radians(GORE/2)
    top = math.radians(80)
    slit = k == 4
    def point(a, b, d=0.):
        """a: angle around z from the middle of the leaf, b: latitude towards the pole."""
        n = np.array((-math.cos(b)*math.cos(a)/r, math.cos(b)*math.sin(a)/r, math.sin(b)/q))
        n /= np.linalg.norm(n)
        return np.array((-math.cos(b)*math.cos(a)*r, math.cos(b)*math.sin(a)*r, math.sin(b)*q))+n*d, n
    def patch(a0, a1, b0, b1, d, color, na=2, nb=2, flip=False, glow=None):
        V, N, F = [], [], []
        for i in range(na+1):
            for j in range(nb+1):
                p, n = point(a0+(a1-a0)*i/na, b0+(b1-b0)*j/nb, d)
                V.append(p); N.append(-n if flip else n)
        for i in range(na):
            for j in range(nb):
                o = i*(nb+1)+j
                F += [(o, o+1, o+nb+2), (o, o+nb+2, o+nb+1)]
        rm = site_kit.FINISH.get(color, (.5, .05))
        c = np.tile(lin(color), (len(V), 1))*(shade if glow is None else 1)
        s._tinted(V, N, F, np.clip(c, 0, 1), rm, glow, np.eye(4))
    shade = 1.
    rows, cols = 4, 11
    da, db = 2*half/rows, 2*top/cols
    window = lambda i, j: slit and i in (1, 2) and 3 <= j <= 7
    for i in range(rows):
        for j in range(cols):
            a0, b0 = -half+da*i, -top+db*j
            if window(i, j):
                if i == 1:                                               # the slit: thin glass, a little lower than two tiles
                    patch(a0+da*.45, a0+da*1.55, b0, b0+db, -.003, "#28556b", 2, 2, glow="Glass")
                    for u, v in ((0, .45), (1.55, 2.)):
                        shade = 1.
                        patch(a0+da*u, a0+da*v, b0, b0+db, 0, EDGE, 1, 2); patch(a0+da*u, a0+da*v, b0, b0+db, -.006, EDGE, 1, 2, True)
                continue
            shade = .4
            patch(a0, a0+da, b0, b0+db, 0, TILE)
            shade = s.rng.uniform(.82, 1.3)
            g, h = da*.035, db*.03
            patch(a0+g, a0+da-g, b0+h, b0+db-h, .0025, TILE)
            shade = s.rng.uniform(.93, 1.05)
            patch(a0, a0+da, b0, b0+db, -.006, QUILT, 2, 2, True)
    if slit:
        a0 = -half+da*1.45
        for a in (a0, a0+da*1.1):
            s.tube([point(a, -top+db*(3+5*i/10))[0] for i in range(11)], .0065, AMBER, 6)
    for a in (-half, half):                                              # rims
        s.tube([point(a, top*(2*i/24-1), -.002)[0] for i in range(25)], .0052, AMBER if a < 0 else STEEL, 6)
    for z in (-1, 1):                                                    # hinge eyes at the poles
        p = point(0, z*top)[0]
        s.box((p[0]*.5, 0, z*(q-.006)), (abs(p[0])+.05, .075, .005), STEEL, .002)


def wrench(s):
    """Far too large on purpose. Hangs along y, centred."""
    s.box((0, 0, 0), (.040, .27, .018), ROD, .006)
    s.box((0, 0, .0), (.020, .20, .022), STEEL, .004)
    for y, k in ((.155, 1), (-.155, -1)):
        for a in (-62, 62):
            with s.push((0, y, 0), roll=a if k > 0 else 180+a): s.box((0, .036, 0), (.040, .058, .021), ROD, .006)
        s.cyl((0, y-k*.014, -.0105), .034, .021, ROD, seg=18, b=.003, pitch=90)
    s.box((0, 0, 0), (.043, .10, .024), ORANGE, .006)


def bottle(s):
    s.cyl((0, -.13, 0), .055, .23, RED, seg=26, b=.018)
    s.lathe((0, .095, 0), [(.040, 0), (.034, .012), (.018, .022), (.018, .038), (0, .038)], RED, 22)
    s.cyl((0, .128, 0), .022, .022, EDGE, seg=12, b=.004)
    s.box((-.022, .163, 0), (.086, .010, .020), EDGE, .003, roll=-14)
    s.box((-.020, .148, 0), (.070, .008, .018), STEEL, .003)
    s.tube([(.015, .140, 0), (.052, .135, .006), (.069, .10, .010), (.066, .03, .012), (.062, -.03, .010)], .008, RUBBER, 8)
    s.lathe((.062, -.075, .010), [(0, 0), (.019, 0), (.010, .05), (0, .05)], RUBBER, 12)
    s.lathe((0, -.055, 0), [(.0555, 0), (.0565, .002), (.0565, .085), (.0555, .087)], WHITE, 26)


def chair():
    s = Small("crew_chair")
    with s.loose("Carriage"):
        for z in (-1, 1):
            # Cheek with a claw behind the guide, running down to the boom clamp.
            s.prism((0, 0, z*.108), [(-.012, -.30), (.10, -.36), (.20, -.52), (.40, -.52), (.40, -.32), (.23, -.24), (.185, -.10), (.185, .27), (.14, .33), (-.012, .33)], .022, NAVY)
            for y in (-.24, .27):
                s.box((.003, y, z*.094), (.020, .10, .030), STEEL, .005)
                s.cyl((.072, y, z*.063-.019), .033, .038, RUBBER, seg=20, b=.006, pitch=90)
                s.cyl((.072, y, z*(.119)-.004), .021, .012, ROD, seg=18, b=.003, pitch=90)
            for x, y in ((.02, .10), (.02, -.10), (.165, .24), (.35, -.36), (.35, -.48), (.24, -.48)): bolt(s, (x, y, z*.119), .010, .007, "z" if z > 0 else "-z")
            s.box((.10, .02, z*.121), (.080, .13, .006), AMBER, .002)
            with s.push((.10, .02, z*.1245), yaw=0 if z > 0 else 180):
                s.text("MAX", (0, .037, 0), .016, NAVY, depth=.002); s.text("1", (0, .002, 0), .034, NAVY, depth=.002); s.text("FRIEND", (0, -.037, 0), .013, NAVY, depth=.002)
        for y in (.31, -.27): s.box((.10, y, 0), (.12, .035, .20), EDGE, .006)
        with s.push((.255, .10, 0)):                                       # cowl with the motor behind it
            s.box((-.02, .02, 0), (.15, .36, .25), WHITE, .035)
            s.box((.056, .10, 0), (.010, .13, .19), NAVY, .004)
            with s.push((.062, .10, 0), yaw=90): s.text("J-1", (0, 0, 0), .075, WHITE, depth=.004)
            for i in range(4): s.box((.056, -.02-.024*i, 0), (.008, .010, .17), EDGE, .003)
            s.cyl((-.03, -.06, .10), .074, .12, ORANGE, seg=28, b=.012, pitch=90)
            for i in range(3): s.ring((-.03, -.06, .145+i*.022), .074, .005, EDGE, 26, 6, pitch=90)
            s.cyl((-.03, -.06, .215), .030, .014, ROD, seg=16, b=.004, pitch=90)
            s.box((-.03, -.06, -.150), (.10, .10, .06), EDGE, .012)
            s.cyl((-.02, .195, 0), .036, .016, EDGE, seg=20, b=.004)       # lamp socket
        s.box((.30, BOOM_Y, 0), (.215, .260, .20), EDGE, .020)              # clamp around the boom's first stage
        for z in (-.107, .107): s.box((.30, BOOM_Y, z), (.235, .28, .022), ORANGE, .008)
        s.tube([(.27, .02, -.15), (.30, -.10, -.165), (.30, -.24, -.15), (.29, -.31, -.13)], .012, RUBBER, 8)
        s.tube([(.24, .02, -.155), (.255, -.12, -.170), (.25, -.24, -.155), (.25, -.31, -.13)], .009, ORANGE, 8)
    with s.loose("Lamp"):
        s.lathe((.235, .311, 0), [(.027, 0), (.027, .018), (.022, .034), (.012, .043), (0, .046)], AMBER, 20, glow="BeaconAmber")
    for name in ("PinionA", "PinionB"):
        with s.loose(name):                                               # six teeth on the .1 m rack
            s.cyl((0, 0, -.035), .070, .07, STEEL, seg=24, b=.005, pitch=90)
            for i in range(6):
                with s.push((0, 0, 0), roll=i*60): s.prism((0, .078, 0), [(-.027, -.016), (.027, -.016), (.011, .028), (-.011, .028)], .066, STEEL)
            s.cyl((0, 0, -.098), .017, .196, ROD, seg=14, b=.003, pitch=90)
    with s.loose("Head"):                                                 # end of the boom, sleeve of the radial strut
        s.box((0, 0, 0), (.150, .165, .150), ORANGE, .016)
        for z in (-.077, .077): s.box((0, 0, z), (.105, .125, .010), EDGE, .004)
        s.cyl((.07, 0, 0), .052, .125, EDGE, seg=26, b=.006, roll=-90)
        s.cyl((.178, 0, 0), .060, .026, ROD, seg=26, b=.006, roll=-90)
        for a in range(0, 360, 60): bolt(s, (.204, .050*math.cos(math.radians(a)), .050*math.sin(math.radians(a))), .006, .004)
    with s.loose("Strut"):                                                # 1 m of polished tube, scaled in x
        rod(s, (0, 0, 0), (1, 0, 0), .040, ROD, 20)
    base = -SOLE_Y+BOOM_Y                                                 # the strut's height in the sitter's frame (-.30)
    with s.loose("Yoke"):
        s.cyl((-.20, base, 0), .062, .20, EDGE, seg=26, b=.008, roll=-90)
        s.cyl((0, base-.075, 0), .078, .13, ORANGE, seg=28, b=.014)
        s.cyl((0, base+.05, 0), .058, .075, ROD, seg=24, b=.004)
        bottom = CENTRE-SHELL                                             # -.18
        R = SIDE+.055
        # The fork: flat steel bent under the shell and up to both hubs.
        path = []
        for a in np.radians(np.linspace(-90, 0, 9)): path.append((CENTRE+R*math.sin(a) if a < -.01 else CENTRE, R*math.cos(a)))
        for z in (-1, 1):
            V, N, F = [], [], []
            for i in range(len(path)-1):
                (y0, z0), (y1, z1) = path[i], path[i+1]
                m = ((y0+y1)/2, z*(z0+z1)/2)
                w = .085+.03*(1-i/7)
                with s.push((0, m[0], m[1]), pitch=-z*math.degrees(math.atan2(y1-y0, z1-z0))):
                    s.box((0, 0, 0), (w, .026, math.hypot(y1-y0, z1-z0)+.006), WHITE, .006)
            s.cyl((0, CENTRE, z*(SIDE+.010)-(.03 if z < 0 else 0)), .032, .03, ROD, seg=18, b=.003, pitch=90)
            hub = z*(R+.012)-(.030 if z < 0 else 0)
            s.cyl((0, CENTRE, hub), .088, .030, NAVY, seg=32, b=.008, pitch=90)
            s.ring((0, CENTRE, z*(R+.041)), .070, .006, AMBER, 32, 8, pitch=90)
            with s.push((0, CENTRE, z*(R+.043)), yaw=0 if z > 0 else 180): s.text("1", (0, 0, 0), .070, WHITE, depth=.004)
        zt = R+.075                                                       # tool racks: wrench at the right hand, bottle at the left
        s.box((0, .10, -(R+.030)), (.10, .20, .022), EDGE, .008)
        for y in (.045, .155):
            s.box((0, y, -zt+.012), (.074, .020, .040), EDGE, .005); s.box((0, y, -zt-.018), (.074, .020, .008), WEB, .003)
        s.box((0, .08, R+.030), (.09, .20, .022), EDGE, .008)
        for z in (-1, 1):                                                  # stand-offs from the bent arms
            for y, d in ((.02, .15), (.15, .10)): s.box((0, y, z*(R+.028-d/2)), (.05, .035, d), STEEL, .006)
        for y in (.02, .13): s.ring((0, y, zt+.035), .059, .006, STEEL, 26, 7)
        s.box((0, -.072, zt+.02), (.10, .012, .12), EDGE, .004)
    with s.loose("Wrench"): wrench(s)                                     # they hang at WRENCH_AT and BOTTLE_AT
    with s.loose("Bottle"): bottle(s)
    with s.loose("Seat"):
        s.cyl((0, CENTRE-SHELL-.005, 0), .110, .03, EDGE, seg=28, b=.006)
        # Fixed belly of the shell: tiles below, a grating on top of it.
        r = SHELL-NEST*(GORES+.5)
        q = SIDE-NEST*(GORES+.5)
        for side in (0, 1):
            V, N, F = [], [], []
            for i in range(9):
                a = math.radians(222+96*i/8)
                for j in range(15):
                    b = math.radians(-66+132*j/14)
                    n = np.array((-math.cos(b)*math.cos(a)/r, math.cos(b)*math.sin(a)/r, math.sin(b)/q)); n /= np.linalg.norm(n)
                    V.append(np.array((-math.cos(b)*math.cos(a)*r, CENTRE+math.cos(b)*math.sin(a)*r, math.sin(b)*q))-n*.007*side); N.append(n if side == 0 else -n)
            for i in range(8):
                for j in range(14):
                    o = i*15+j; F += [(o, o+1, o+16), (o, o+16, o+15)]
            rm = site_kit.FINISH[TILE if side == 0 else EDGE]
            s._tinted(V, N, F, np.tile(lin(TILE if side == 0 else EDGE), (len(V), 1)), rm, None, np.eye(4))
        s.box((.03, -.070, 0), (.30, .11, .26), EDGE, .02)                    # pedestal
        s.box((.05, .012, 0), (.38, .055, .42), WHITE, .025)                 # pan
        s.box((.05, .055, 0), (.36, .055, .40), RUBBER, .025)
        for z in (-1, 1): s.box((.06, .095, z*.205), (.33, .11, .055), RUBBER, .024, roll=-5)
        with s.push((.318, .02, 0), roll=-3):                                # back rest
            s.box((.045, .275, 0), (.040, .55, .40), WHITE, .018)
            for y in (.095, .245, .395): s.box((.008, y, 0), (.052, .14, .35), RUBBER, .022)
            s.box((-.002, .525, 0), (.075, .075, .27), ORANGE, .028)
            for z in (-1, 1): s.box((-.014, .25, z*.185), (.085, .36, .036), RUBBER, .016)
            s.box((.067, .39, 0), (.006, .12, .29), NAVY, .002)
            with s.push((.071, .39, 0), yaw=90):
                s.text("ECONOMY", (0, .018, 0), .040, WHITE, depth=.003); s.text("ALSO FIRST CLASS", (0, -.028, 0), .015, AMBER, depth=.003)
            for y in (.08, .22): s.box((.068, y, 0), (.010, .03, .34), EDGE, .004)
        # Foot rest under two raised toes: two treads on arms, heel bar, a stern word.
        for z in (-1, 1):
            s.tube([(-.10, -.02, z*.115), (-.17, -.055, z*.115), (-.24, -.045, z*.115), (-.33, .045, z*.115)], .012, STEEL, 8)
            with s.push((-.265, -.005, z*.115), roll=-43):
                s.box((0, 0, 0), (.20, .016, .165), EDGE, .006)
                for i in range(6): s.box((-.075+.03*i, .010, 0), (.010, .008, .145), RUBBER, .003)
                s.box((-.102, .012, 0), (.014, .036, .165), AMBER, .005)
        s.box((-.165, -.045, 0), (.030, .030, .42), ORANGE, .010)
        # Grab bar over the toes with a plate the sitter reads all flight long.
        for z in (-1, 1): s.tube([(-.20, -.045, z*.205), (-.30, .03, z*.215), (-.385, .16, z*.215), (-.405, .27, z*.205), (-.405, .325, z*.165)], .012, STEEL, 9)
        s.tube([(-.405, .325, -.165), (-.405, .335, -.12), (-.405, .335, .12), (-.405, .325, .165)], .012, STEEL, 9)
        for z in (-1, 1): s.tube([(-.4045, .331, z*.155), (-.405, .335, z*.118), (-.405, .335, z*.078)], .0185, ORANGE, 12)
        with s.push((-.405, .335, 0), yaw=90, pitch=-38):
            s.box((0, 0, .008), (.135, .078, .020), NAVY, .006)
            s.text("REMAIN SEATED", (0, .021, .0185), .0112, WHITE, depth=.0016)
            s.text("THERE IS NO OTHER SEAT", (0, .001, .0185), .0072, AMBER, depth=.0014)
            for i, c in enumerate((RED, AMBER, STEEL)): s.cyl((-.035+.035*i, -.022, .017), .0085, .006, c, seg=14, b=.002, pitch=90)
    with s.loose("Straps"):                                               # around the round suit, see BODY
        BODY = [(.08, .19), (.10, .216), (.15, .252), (.20, .287), (.25, .300), (.30, .300), (.35, .299), (.40, .295), (.45, .284), (.50, .280), (.54, .272)]
        def belt(keys, w, color, off=.007, n=26):
            """keys: [(azimuth from straight ahead, height)]; a ribbon lying on the suit."""
            K = np.array(keys, float); t = np.linspace(0, 1, len(K))
            P, M = [], []
            for u in np.linspace(0, 1, n):
                az, y = math.radians(np.interp(u, t, K[:, 0])), np.interp(u, t, K[:, 1])
                rr = np.interp(y, [b[0] for b in BODY], [b[1] for b in BODY])+off
                P.append((-rr*math.cos(az), y, rr*math.sin(az))); M.append((-math.cos(az), 0, math.sin(az)))
            P, M = np.array(P), np.array(M)
            for _ in range(3): P[1:-1] = (P[:-2]+2*P[1:-1]+P[2:])/4
            D = np.gradient(P, axis=0); D /= np.linalg.norm(D, axis=1, keepdims=True)
            S = np.cross(D, M); S /= np.linalg.norm(S, axis=1, keepdims=True)
            U = np.cross(S, D)
            U *= np.sign((U*M).sum(1))[:, None]
            V, N, F = [], [], []
            for layer, (h, sg) in enumerate(((.004, 1), (-.002, -1))):
                for i in range(n):
                    for e in (-1, 1): V.append(P[i]+S[i]*e*w/2+U[i]*h); N.append(U[i]*sg)
                o = layer*2*n
                for i in range(n-1): F += [(o+2*i, o+2*i+1, o+2*i+3), (o+2*i, o+2*i+3, o+2*i+2)]
            s._tinted(V, N, F, np.tile(lin(color), (len(V), 1)), site_kit.FINISH[color], None, np.eye(4))
            for e in (-1, 1): s.tube([P[i]+S[i]*e*w/2+U[i]*.002 for i in range(n)], .0032, color, 5)
        for z in (-1, 1):
            belt([(z*158, .53), (z*125, .525), (z*90, .515), (z*62, .48), (z*42, .40), (z*30, .30), (z*20, .20), (z*6, .135)], .040, WEB)
            belt([(z*112, .10), (z*70, .118), (z*35, .125), (z*6, .125)], .040, WEB)
        with s.push((-.252, .130, 0), roll=62):
            s.cyl((0, 0, 0), .040, .018, EDGE, seg=24, b=.004); s.cyl((0, .016, 0), .025, .008, ORANGE, seg=20, b=.003)
    for k in range(GORES):
        with s.loose("Gore%d" % k): gore(s, k)
    s.save()


if __name__ == "__main__":
    for name in sys.argv[1:] or ["crew_rail", "crew_chair"]: {"crew_rail": rail, "crew_chair": chair}[name]()
