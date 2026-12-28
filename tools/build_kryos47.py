"""The base on Kryos (v0.0.47): the inflated dome with its rooms, the power mast, both as they travel.

    python3 tools/build_kryos47.py [base_dome] [base_mast] [base_dome_box] [base_mast_box] [--bake]
Metres of the game, origin on the ground. Blender +Y is -Z of the game; the door of the dome looks to -Y. No lettering anywhere.
"""
import math
import random
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
from mathutils import Matrix, Vector
import bake_parts as bp
import build_parts42 as b42
import build_chubz as bc
from build_chubz import move
from build_parts42 import RX, box, raised, export
from build_parts43 import lathe, tube, to, bolt, stud, coil
from build_polar43 import heap, sheet, lump
from build_kryos45 import WHITE, TEAL, ORANGE, GUN, STEEL, GOLD, RUBBER, SNOW, STRAP, PALE, GLASS, LAMP, GREEN, AMBER, CELL, hang

CREAM, CTEAL, CORANGE, PAD, DARK, WOOD, ROPE, MATT = "Canvas cream", "Canvas teal", "Canvas orange", "Pad cream", "Pad charcoal", "Timber", "Rope", "Tread mat"
RY = Matrix.Rotation(math.pi/2, 3, "Y")
rad = math.radians
FLOOR = .42                                           # the deck stands clear of the snow
R, H = 4.55, 3.75                                     # shell: radius at the deck, height above it
GORES, TIERS = 14, (0., .27, .50, .70, .87, 1.)
DOOR = 270.
WINDOW, PORTS = (207., .30, 1.22), ((338., .30, .40), (60., .34, .40), (118., .34, .40))      # degrees, share of the way up, radius
LAMP_Z = FLOOR+2.92
# Drawn at the size of people; a Chubz stands .9 m tall on a planet, so everything shrinks on its way out.
DOME, POWER, PACK = .64, .72, .50


def out_at(name, k, parts):
    for o in parts:
        o.data.transform(Matrix.Scale(k, 4))
    export(name, parts)


def doorway(o, wide=1.0):
    """Nobody wants a sill to trip over."""
    import bmesh
    b = bmesh.new()
    b.from_mesh(o.data)
    for x in (-wide, wide):
        bmesh.ops.bisect_plane(b, geom=b.verts[:]+b.edges[:]+b.faces[:], plane_co=(x, 0, 0), plane_no=(1, 0, 0))
    bmesh.ops.delete(b, geom=[f for f in b.faces if abs(f.calc_center_median().x) < wide and f.calc_center_median().y < 0], context="FACES")
    b.to_mesh(o.data)
    b.free()
    return o


def at(r, deg, z=0.):
    return Vector((r*math.cos(rad(deg)), r*math.sin(rad(deg)), z))


def turned(objects, r, deg, z=0.):
    """Things built looking to -Y, stood at `deg` with their backs to the wall."""
    return hang(objects, m=Matrix.Translation(at(r, deg, z)) @ Matrix.Rotation(rad(deg-90), 4, "Z"))


# ------------------------------------------------------------------ the shell
def bare(deg, t, r=R, h=H):
    """The curve under the cushions: upright at the deck, flat on top."""
    a = t*math.pi/2
    c, s = max(0., math.cos(a))**.82, math.sin(a)**.94
    return at(r*c, deg, FLOOR+.10+h*s)


def normal(deg, t):
    a, b = bare(deg, min(.999, t+.004)), bare(deg, max(0, t-.004))
    up = (a-b).normalized()
    side = at(1, deg+90)
    return side.cross(up).normalized()


def cushion(deg, t, puff):
    g = (deg/360*GORES+.5) % 1.
    k = max(i for i in range(len(TIERS)-1) if TIERS[i] <= min(t, .9999))
    v = (t-TIERS[k])/(TIERS[k+1]-TIERS[k])
    swell = (max(0., math.sin(math.pi*g))*max(0., math.sin(math.pi*min(1, v))))**.42
    small = max(.25, math.cos(t*math.pi/2))
    # Creases that run from the seams.
    fold = .012*math.sin(g*31+k*2)*math.exp(-9*min(v, 1-v))+.010*math.sin(v*23+k)*math.exp(-9*min(g, 1-g))
    return puff*swell*(.45+.55*small)+fold*small


def opening(deg, t):
    """Inside a window, a porthole or the tunnel?"""
    p = bare(deg, t)
    for d, u, r in (WINDOW,)+PORTS:
        c = bare(d, u)
        if (p-c).length < r*.97:
            return True
    q = Matrix.Rotation(rad(-90-DOOR+180), 3, "Z") @ p
    return p.y < 0 and abs(p.x) < 1.02 and p.z < FLOOR+2.12


def shell(puff, off, colours, nu, nv, inward=False):
    """All cushions of one skin, holes left open."""
    out = {}
    V, F = [], {}
    rows = []
    for j in range(nv+1):
        t = min(.995, j/nv)
        rows.append(t)
        for i in range(nu):
            d = 360*i/nu
            V.append(bare(d, t)+normal(d, t)*(off+cushion(d, t, puff)))
    gone, kept = set(), set()
    for j in range(nv):
        for i in range(nu):
            d, t = 360*(i+.5)/nu, (rows[j]+rows[j+1])/2
            q = (j*nu+i, j*nu+(i+1) % nu, (j+1)*nu+(i+1) % nu, (j+1)*nu+i)
            (gone if opening(d, t) else kept).update(q)
    # What borders on a hole moves onto its edge.
    for k in gone & kept:
        for d, u, r in (WINDOW,)+PORTS:
            c, n = bare(d, u)+normal(d, u)*off, normal(d, u)
            a = V[k]-c
            a -= n*a.dot(n)
            if a.length < r*1.5:
                V[k] = V[k]+a.normalized()*(r-a.length)
                break
        else:
            v = V[k]
            if v.z > FLOOR+1.95:
                v.z = FLOOR+2.12
            else:
                v.x = math.copysign(1.02, v.x)
    for j in range(nv):
        for i in range(nu):
            d, t = 360*(i+.5)/nu, (rows[j]+rows[j+1])/2
            if opening(d, t):
                continue
            q = (j*nu+i, j*nu+(i+1) % nu, (j+1)*nu+(i+1) % nu, (j+1)*nu+i)
            F.setdefault(colours(d, t), []).append(q[::-1] if inward else q)
    for m, f in F.items():
        used = sorted({k for q in f for k in q})
        new = {k: n for n, k in enumerate(used)}
        out[m] = bc.mesh("Skin", [V[k] for k in used], [tuple(new[k] for k in q) for q in f], m)
    return list(out.values())


def outer(d, t):
    g = int((d/360*GORES+.5) % GORES)
    return CTEAL if t < TIERS[1] else CORANGE if TIERS[4] < t or (g % 7 == 3 and t < TIERS[2]) else CREAM


def seams():
    """Webbing over the seams, buckles where it crosses."""
    out = []
    for g in range(GORES):
        d = (g-.5)*360/GORES
        run = []
        for k in range(27):
            t = .97*k/26
            run.append(None if any((bare(d, t)-bare(w, u)).length < r+.10 for w, u, r in (WINDOW,)+PORTS) or (abs(bare(d, t).x) < 1.2 and bare(d, t).y < 0 and bare(d, t).z < FLOOR+2.3) else (bare(d, t), normal(d, t)))
        side = at(1, d+90)
        for a, b in zip(run, run[1:]):
            if a and b:
                v = []
                for p, n in (a, b):
                    v += [p+n*.052-side*.042, p+n*.052+side*.042, p+n*.005+side*.042, p+n*.005-side*.042]
                out.append(bc.mesh("Web", v, [(0, 1, 5, 4), (1, 2, 6, 5), (3, 0, 4, 7)], STRAP, False))
        for t in TIERS[1:4]:
            p, n = bare(d, t), normal(d, t)
            if opening(d, t) or any((p-bare(w, u)).length < r+.15 for w, u, r in (WINDOW,)+PORTS) or (p.y < 0 and abs(p.x) < 1.3 and p.z < FLOOR+2.4):
                continue
            out += [to(raised(.15, .13, .02, .030, STEEL, .008), p+n*.050, n), to(raised(.085, .065, .012, .046, ORANGE, .006), p+n*.050, n)]
    return out


def framed(d, u, r, glass_name, deep=.30, bolts=16):
    """Round window: two rings through both skins and a bubble of glass."""
    p, n = bare(d, u), normal(d, u)
    deep = -(.31+r*r/(2*R)*1.2)       # the wall comes towards the room beside the ring
    out = [to(lathe("Ring", [(deep, r-.03), (deep, r+.10), (deep+.03, r+.13), (.06, r+.13), (.16, r+.10), (.19, r+.03), (.17, r-.03), (.02, r-.06), (deep, r-.05)], ORANGE, 56, turn=RX), p, n),
           to(lathe("Lip", [(.165, r+.035), (.205, r+.02), (.205, r-.03), (.165, r-.045)], STEEL, 56, turn=RX), p, n)]
    x, y = at(1, d+90), n.cross(at(1, d+90))
    for k in range(bolts):
        a = math.tau*k/bolts
        out.append(bolt(p+n*.158+(x*math.cos(a)+y*math.sin(a))*(r+.078), n, .021, .018))
    b = .34*r
    pane = to(lathe("Pane", [(.10+b*(1-s*s), (r-.03)*s) for s in (1, .96, .88, .76, .60, .40, .2, 0)], GLASS, 40, turn=RX), p, n)
    return out, pane


def foundation():
    """A ring of fourteen boxes on screw feet; the deck lies in it."""
    out = [doorway(lathe("Sill", [(FLOOR-.22, R-.32), (FLOOR-.22, R+.10), (FLOOR-.16, R+.16), (FLOOR+.10, R+.16), (FLOOR+.16, R+.10), (FLOOR+.16, R-.12), (FLOOR, R-.14)], WHITE, 84))]
    for g in range(GORES):
        d = g*360/GORES
        if abs((d-DOOR+180) % 360-180) < 14:
            continue
        mid = (g+.5)*360/GORES
        out += turned([box(.20, .13, .42, GUN, .02, (0, -.10, 0)), box(.12, .06, .26, ORANGE, .015, (0, -.18, .0)), bolt((0, -.21, .07), (0, -1, 0), .024, .02), bolt((0, -.21, -.07), (0, -1, 0), .024, .02)], R+.09, mid+0, FLOOR-.02) if False else hang(
            [box(.13, .20, .42, GUN, .02, (.10, 0, 0)), box(.06, .12, .26, ORANGE, .015, (.18, 0, 0)), bolt((.21, 0, .07), (1, 0, 0), .024, .02), bolt((.21, 0, -.07), (1, 0, 0), .024, .02)], m=Matrix.Translation(at(R+.09, mid, FLOOR-.02)) @ Matrix.Rotation(rad(mid), 4, "Z"))
        p = at(R+.02, d)
        out += [tube([(p.x, p.y, FLOOR-.16), (p.x, p.y, .06)], .055, STEEL, 12), move(lathe("Nut", [(-.05, .09), (.05, .09), (.05, 0)], ORANGE, 8), p.x, p.y, FLOOR-.24), move(lathe("Foot", [(0, .26), (.03, .27), (.07, .20), (.10, .08), (.15, .07)], GUN, 22), p.x, p.y, 0)]
        # Guy rope to a peg, taut.
        if g % 2:
            a, b = bare(d+12.8, TIERS[2])+normal(d+12.8, TIERS[2])*.06, at(R+2.25, d+12.8, .06)
            if abs((d+12.8-DOOR+180) % 360-180) > 24 and abs((d+12.8-WINDOW[0]+180) % 360-180) > 20:
                out += [tube([a, b], .013, ROPE, 6), tube([a.lerp(b, .80), a.lerp(b, .88)], .034, ORANGE, 9), tube([(b.x, b.y, -.1), tuple(at(R+2.31, d+12.8, .26))], .026, STEEL, 8), heap((b.x, b.y, 0), .30, .26, .11, g+20, SNOW, 12, 4)]
    for g in range(9):
        d = [15, 48, 84, 121, 158, 186, 236, 306, 338][g]
        p = at(R+.18, d)
        out.append(hang([heap((0, 0, 0), .65+.35*(g % 3)/2, 1.15+.3*(g % 2), .34+.10*(g % 3), g+31, SNOW, 22, 6)], m=Matrix.Translation((p.x, p.y, 0)) @ Matrix.Rotation(rad(d), 4, "Z"))[0])
    return out


def section(k, n=36):
    """Rounded square of the tunnel, k metres larger than its inside."""
    out = []
    for i in range(n):
        a = math.tau*i/n
        c, s = math.cos(a), math.sin(a)
        out.append((math.copysign(abs(c)**.52, c)*(1.0+k), math.copysign(abs(s)**.52, s)*(1.12+k)+FLOOR+1.06))
    return out


def loft(rows, material, n=36, name="Loft", inward=False):
    v = [(x, y, z) for y, k in rows for x, z in section(k, n)]
    f = [(j*n+i, j*n+(i+1) % n, (j+1)*n+(i+1) % n, (j+1)*n+i) for j in range(len(rows)-1) for i in range(n)]
    return bc.mesh(name, v, [q[::-1] for q in f] if inward else f, material)


Y0, Y1 = -R+.84, -R-2.05                              # the tunnel from the room to the hatch


def tunnel():
    out = []
    # Five fat rolls, a strap in each valley.
    rows, n = [], 45
    for i in range(n+1):
        u = i/n
        rows.append((-R+.10+(Y1+.25+R-.10)*u, .10+.17*abs(math.sin(math.pi*5*u))**.6))
    out.append(loft(rows, CREAM))
    for i in range(1, 5):
        y = -R+.10+(Y1+.25+R-.10)*i/5
        out.append(loft([(y+.035, .10), (y+.035, .145), (y-.035, .145), (y-.035, .10)], CORANGE))
    out.append(loft([(Y0, .02), (Y1+.1, .02)], PALE, inward=True, name="Inside"))
    # The end frame.
    out.append(loft([(Y1+.34, .10), (Y1+.34, .25), (Y1+.28, .30), (Y1+.04, .30), (Y1-.02, .25), (Y1-.02, -.06), (Y1+.05, -.09), (Y1+.34, -.02)], WHITE))
    out.append(loft([(Y1+.02, .26), (Y1-.035, .22), (Y1-.035, .13), (Y1+.02, .10)], ORANGE))
    s = section(.175, 20)
    out += [bolt((x, Y1-.035, z), (0, -1, 0), .024, .020) for x, z in s]
    # Ring that ties it to the dome.
    out.append(loft([(-R+.42, .08), (-R+.42, .34), (-R+.30, .40), (-R+.02, .40), (-R-.08, .32), (-R-.08, .08)], TEAL))
    # The frame on the inside.
    out.append(loft([(Y0-.06, .02), (Y0+.02, .02), (Y0+.06, .06), (Y0+.06, .24), (Y0+.02, .28), (Y0-.75, .28)], ORANGE, name="Frame", inward=False))
    # Floor, a lamp above the hatch, handrails, a box with the lever, steps.
    out += [box(1.70, abs(Y1+R-.12)+.05, .06, MATT, .002, (0, (Y1-R+.12)/2, FLOOR-.032)), box(1.00, .30, .10, GUN, .03, (0, Y1-.16, FLOOR+2.52)), box(.80, .20, .035, LAMP, .01, (0, Y1-.18, FLOOR+2.455)), box(.14, .10, .16, GUN, .02, (0, Y1-.02, FLOOR+2.45))]
    for s in (-1, 1):
        out += [tube([(s*1.22, Y1-.02, FLOOR+.45), (s*1.22, Y1-.20, FLOOR+.45), (s*1.22, Y1-.20, FLOOR+1.55), (s*1.22, Y1-.02, FLOOR+1.55)], .026, ORANGE, 9, smooth=0),
                tube([(s*.86, Y1-.18, FLOOR+.02), (s*.86, Y1-.18, FLOOR+.86), (s*.86, Y1-.95, FLOOR+.86), (s*.86, Y1-1.85, .74), (s*.86, Y1-1.85, .02)], .024, STEEL, 8), tube([(s*.86, Y1-.95, FLOOR), (s*.86, Y1-.95, FLOOR+.86)], .020, STEEL, 7)]
    out += [to(raised(.24, .34, .03, .07, GUN, .01), (1.04, Y1-.03, FLOOR+1.30-.75), (0, -1, 0)) if False else box(.05, .05, .05, GUN, .01, (1.22, Y1-.10, FLOOR+1.55))]
    out += [box(1.80, .98, .06, STEEL, .012, (0, Y1-.50, FLOOR-.04)), box(1.86, .06, .11, ORANGE, .012, (0, Y1-1.0, FLOOR-.05)), box(1.62, .34, .05, STEEL, .01, (0, Y1-1.24, .24)), box(1.62, .34, .05, STEEL, .01, (0, Y1-1.60, .10))]
    for i in range(6):
        out.append(box(1.60, .012, .012, GUN, .003, (0, Y1-.14-.14*i, FLOOR-.005)))
    for s in (-1, 1):
        out += [tube([(s*.80, Y1-.95, FLOOR-.05), (s*.80, Y1-1.80, .04)], .032, GUN, 8), tube([(s*.84, Y1-.92, FLOOR-.06), (s*.84, Y1-.92, 0)], .034, GUN, 8), tube([(s*.90, Y1+.18, FLOOR-.06), (s*.90, Y1+.18, .02)], .05, STEEL, 10), move(lathe("Foot", [(0, .20), (.03, .21), (.07, .10), (.09, .05)], GUN, 18), s*.90, Y1+.18, 0),
                heap((s*1.35, Y1+.9, 0), .55, 1.0, .34, 51+s, SNOW, 18, 5)]
    # Lights left and right of the hatch.
    for s, m in ((-1, GREEN), (1, AMBER)):
        out += [move(lathe("Cup", [(0, .05), (.03, .05), (.03, 0)], GUN, 14), s*.72, Y1-.06, FLOOR+2.58), move(lathe("Lens", [(.03, .038), (.07, .034), (.09, .015), (.095, 0)], m, 14), s*.72, Y1-.06, FLOOR+2.58)]
    return out


def leaf():
    """The hatch, hinged on the right (+X)."""
    y = Y1+.10
    out = [to(raised(1.84, 2.08, .42, .10, WHITE, .02, base=-.02), (0, y, FLOOR+1.06)), to(raised(1.52, 1.76, .34, .135, TEAL, .02), (0, y, FLOOR+1.06)), to(raised(1.36, 1.60, .28, .15, WHITE, .015), (0, y, FLOOR+1.06)),
           to(lathe("Ring", [(.14, .37), (.18, .37), (.20, .34), (.20, .28), (.14, .26)], ORANGE, 34, turn=RX), (0, y, FLOOR+1.48)), to(lathe("Pane", [(.155, .28), (.19, .16), (.20, 0)], GLASS, 28, turn=RX), (0, y, FLOOR+1.48))]
    c = Vector((0, y-.22, FLOOR+.72))
    out += [tube([c+Vector((.24*math.cos(a), 0, .24*math.sin(a))) for a in [math.tau*i/26 for i in range(26)]], .026, ORANGE, 9, True), to(lathe("Hub", [(-.09, .05), (.02, .05), (.04, .03), (.04, 0)], GUN, 16, turn=RX), c)]
    for k in range(3):
        a = math.tau*k/3+math.pi/2
        out.append(tube([c, c+Vector((.24*math.cos(a), 0, .24*math.sin(a)))], .018, STEEL, 8))
    for z in (.42, 1.72):
        out += [box(.26, .07, .12, GUN, .015, (.78, y-.14, FLOOR+z)), tube([(.90, y-.15, FLOOR+z-.10), (.90, y-.15, FLOOR+z+.10)], .035, STEEL, 12)]
    out += [bolt((s*.60, y-.15, FLOOR+z), (0, -1, 0), .022, .018) for s in (-1, 1) for z in (.36, 1.06, 1.76)]
    return out


def crown():
    """On top: the cap with the vent, a lamp that turns, the aerial and a dish."""
    z = FLOOR+.10+H
    out = [lathe("Cap", [(z-.06, .86), (z+.04, .90), (z+.12, .84), (z+.17, .62), (z+.19, .60), (z+.24, .55), (z+.26, .30), (z+.26, 0)], WHITE, 48), lathe("Collar", [(z+.10, .88), (z+.13, .905), (z+.05, .945), (z+.0, .92)], ORANGE, 48)]
    for k in range(12):
        out.append(bolt(at(.74, 30*k, z+.145), (0, 0, 1), .024, .02))
    out += [move(lathe("Pipe", [(0, .12), (.34, .12), (.36, .20), (.42, .21), (.50, .10), (.51, 0)], STEEL, 22), .22, .26, z+.24), move(coil((0, 0, 0), .128, .22, 5, .010, GUN), .22, .26, z+.28),
            box(.34, .26, .18, PALE, .03, (-.28, .22, z+.33))]
    out += [tube([(-.26, -.24, z+.2), (-.26, -.24, z+1.65)], .026, WHITE, 10), tube([(-.26, -.24, z+1.6), (-.26, -.24, z+2.35)], .011, STEEL, 7), move(lathe("Ball", [(-.03, 0), (-.02, .03), (.02, .03), (.03, 0)], ORANGE, 12), -.26, -.24, z+2.36)]
    out += [box(.42, .03, .03, STEEL, .006, (-.26, -.24, z+1.35)), box(.035, .035, .20, ORANGE, .008, (-.46, -.24, z+1.38)), box(.035, .035, .20, ORANGE, .008, (-.06, -.24, z+1.38))]
    d = lathe("Dish", [(.0, 0), (.012, .11), (.045, .21), (.10, .30), (.105, .305), (.09, .305), (.03, .20), (-.012, .10), (-.012, 0)], WHITE, 32, turn=RX)
    out += hang([d, lathe("Horn", [(.0, .012), (.20, .010), (.23, .028), (.25, 0)], ORANGE, 10, turn=RX)], m=Matrix.Translation((.30, -.34, z+.62)) @ Matrix.Rotation(rad(-38), 4, "Z") @ Matrix.Rotation(-.60, 4, "X"))
    out += [tube([(.28, -.30, z+.2), (.28, -.30, z+.60)], .028, GUN, 9)]
    lamp = [move(lathe("Beacon", [(0, .085), (.02, .10), (.15, .10), (.21, .06), (.225, 0)], AMBER, 20), 0, 0, z+.31)]
    out.append(move(lathe("Beacon foot", [(0, .13), (.05, .13), (.06, .10), (.06, 0)], GUN, 20), 0, 0, z+.25))
    # A little flag, stiff in the wind, and what the last storm cost.
    out.append(sheet(lambda u, v: (-.26+.62*u, -.24+.05*math.sin(5*u+v), z+1.95+.36*v-.03*u), 10, 5, ORANGE))
    out.append(sheet(lambda u, v: (-.26+.62*(1-u), -.243+.05*math.sin(5*(1-u)+v), z+1.95+.36*v-.03*(1-u)), 10, 5, ORANGE))
    for d, t, w, h, m, roll in ((231.4, .13, .46, .38, CORANGE, 12), (180, .40, .40, .34, CTEAL, -9), (308.6, .60, .44, .36, CTEAL, 8), (51.4, .13, .5, .36, CREAM, -14)):
        p, n = bare(d, t), normal(d, t)
        q = p+n*(.02+cushion(d, t, .24)-.004)
        out.append(to(raised(w, h, .05, .022, m, .008), q, n, roll))
        for i in range(5):
            for s in (-1, 1):
                out.append(to(box(.012, .012, .055, DARK, .003, (0, 0, 0)), q+n*.024+(Matrix.Rotation(rad(roll), 3, n) @ (at(1, d+90)*(w*(i/4-.5)*.8)+n.cross(at(1, d+90))*s*h*.47)), n, roll))
    return out, lamp


def outside():
    """Boxes on the wall: air on one side, the plug of the mast on the other."""
    out = []
    unit = [box(1.05, .46, .80, WHITE, .05, (0, 0, .62)), box(1.09, .50, .08, TEAL, .02, (0, 0, .98)), box(.90, .36, .16, GUN, .02, (0, 0, .14))]
    unit += [lathe("Fan", [(-.02, .27), (.05, .27), (.06, .24), (.02, .23)], ORANGE, 30, turn=RX, at=(-.20, -.24, .60)) if False else to(lathe("Fan", [(-.02, .28), (.045, .28), (.055, .25), (.02, .235), (.0, 0)], ORANGE, 30, turn=RX), (-.18, -.23, .60))]
    for k in range(5):
        a = math.tau*k/5
        unit.append(to(box(.20, .012, .075, STEEL, .004, (.12, -.02, 0)), (-.18, -.235, .60), (0, -1, 0), math.degrees(a)))
    unit += [to(lathe("Hub", [(.0, .05), (.05, .045), (.06, 0)], GUN, 14, turn=RX), (-.18, -.235, .60))]
    unit += [box(.030, .04, .46, STEEL, .005, (.22+.055*i, -.235, .60)) for i in range(5)]
    unit += [tube([(.30, .10, 1.0), (.30, .12, 1.35), (.30, .36, 1.52), (.30, .62, 1.55)], .085, CREAM, 14, smooth=2), tube([(-.25, .10, 1.0), (-.25, .10, 1.22), (-.25, .34, 1.36), (-.25, .62, 1.38)], .085, CREAM, 14, smooth=2)]
    for x in (.30, -.25):
        unit.append(move(lathe("Clip", [(-.02, .10), (.02, .10)], ORANGE, 16), x, .10, 1.03))
    out += turned(unit, R+.72, 26)
    # Gas bottles in a rack.
    rack = [box(1.20, .44, .07, GUN, .015, (0, 0, .10)), tube([(-.58, -.20, .50), (.58, -.20, .50)], .020, ORANGE, 8), tube([(-.58, -.20, .95), (.58, -.20, .95)], .020, ORANGE, 8)]
    for s in (-1, 1):
        rack += [tube([(s*.58, -.20, .08), (s*.58, -.20, 1.05), (s*.58, .20, 1.05), (s*.58, .20, .08)], .022, GUN, 8)]
    for i in range(3):
        c = (CORANGE, WHITE, TEAL)[i] if i else ORANGE
        rack += [move(lathe("Bottle", [(.13, 0), (.13, .13), (.17, .165), (.95, .165), (1.06, .12), (1.11, .05), (1.13, .05)], c, 24), -.37+.37*i, 0), move(lathe("Valve", [(1.12, .04), (1.20, .04), (1.21, .065), (1.26, .065), (1.26, 0)], STEEL, 12), -.37+.37*i, 0)]
    rack += [tube([(-.37, 0, 1.2), (-.37, .16, 1.26), (0, .20, 1.24), (.37, .16, 1.26), (.37, 0, 1.2)], .014, RUBBER, 7, smooth=2)]
    out += turned(rack, R+.58, 152)
    # The socket for the cable of the mast.
    plug = [to(raised(.50, .56, .06, .16, GUN, .015), (0, 0, 0)), to(raised(.42, .48, .05, .19, WHITE, .015), (0, 0, 0)), to(lathe("Socket", [(.18, .13), (.25, .13), (.27, .11), (.27, .08), (.20, .07), (.20, 0)], ORANGE, 24, turn=RX), (0, 0, .05)), to(box(.05, .02, .05, GREEN, .005), (-.12, -.20, -.15)), to(box(.05, .02, .05, AMBER, .005), (.0, -.20, -.15))]
    return out, hang(plug, m=Matrix.Translation(at(R+.16, 306, FLOOR+.42)) @ Matrix.Rotation(rad(306+90), 4, "Z"))


# ------------------------------------------------------------------ the rooms
def deck():
    out = [lathe("Deck", [(FLOOR, 0), (FLOOR, R-.10)], MATT, 72), doorway(lathe("Skirting", [(FLOOR, R-.16), (FLOOR+.18, R-.16), (FLOOR+.20, R-.12)][::-1], TEAL, 72))]
    for o in out:
        bc.weld(o)
    out[0].data.flip_normals() if out[0].data.polygons[0].normal.z < 0 else None
    # A round rug under the table.
    c = at(1.15, WINDOW[0]+8)
    out += [move(lathe("Rug", [(0, 1.42), (.018, 1.42), (.020, 1.40), (.020, 1.16)], CORANGE, 48), c.x, c.y, FLOOR), move(lathe("Rug", [(.020, 1.16), (.021, .62)], CREAM, 48), c.x, c.y, FLOOR), move(lathe("Rug", [(.021, .62), (.021, 0)], CTEAL, 48), c.x, c.y, FLOOR)]
    for k in range(40):
        a = math.tau*k/40
        out.append(box(.012, .07, .008, ROPE, .002, (c.x+1.45*math.cos(a), c.y+1.45*math.sin(a), FLOOR+.006), Matrix.Rotation(a-math.pi/2, 3, "Z")))
    return out


def bunk(seed, blanket):
    """Head to the wall (+Y), 1.25 wide: Chubzes are not slim. A drawer below, a shelf and a reading lamp above."""
    g = random.Random(seed)
    out = [box(1.26, 2.10, .30, WHITE, .05, (0, 0, .19)), box(1.30, 2.14, .06, GUN, .02, (0, 0, .05)), box(1.16, 2.00, .20, PAD, .08, (0, .0, .42)), to(raised(1.06, .20, .03, .02, TEAL, .008), (0, -1.05, .19)), tube([(-.16, -1.085, .20), (-.16, -1.12, .20), (.16, -1.12, .20), (.16, -1.085, .20)], .014, STEEL, 7)]
    # Blanket with folds, thrown over the lower two thirds and hanging down.
    def spread(u, v):
        x, y = -.70+1.40*u, -1.06+1.42*v
        e = min(1., (.70-abs(x))/.14)
        z = .600+.035*math.sin(5*u+seed)*math.sin(4*v+1)+.035*lump(x, y, 0, 2.4, seed)
        if abs(x) > .57:
            z = .600-(abs(x)-.57)*2.1+.02*math.sin(v*26+seed)
        if v > .93:
            z += .03
        return (max(-.66, min(.66, x*(1 if abs(x) < .57 else .97))), y+.02*lump(x, y, 1, 2, seed), z)
    out.append(sheet(spread, 26, 26, blanket))
    out.append(hang([box(.80, .44, .17, CREAM, .075)], (g.uniform(-.06, .06), .74, .595), g.uniform(-9, 9))[0])
    out += [box(1.26, .10, .62, WHITE, .04, (0, 1.09, .55)), box(1.10, .26, .035, WOOD, .008, (0, 1.00, 1.02)), box(.05, .22, .10, GUN, .008, (-.48, 1.02, .96)), box(.05, .22, .10, GUN, .008, (.48, 1.02, .96))]
    out += [tube([(.42, 1.0, 1.03), (.42, .98, 1.28), (.36, .84, 1.36)], .010, STEEL, 7, smooth=2), hang([lathe("Shade", [(0, .025), (.03, .05), (.12, .085), (.12, .078), (.03, .04)], ORANGE, 18), lathe("Bulb", [(.10, .0), (.10, .07)][::-1], LAMP, 16)], m=Matrix.Translation((.36, .82, 1.37)) @ Matrix.Rotation(rad(160), 4, "X"))[0]]
    return out


def keepsakes(k):
    """What stands on the shelf over a bunk."""
    if k == 0:
        return [move(lathe("Pot", [(0, .05), (.09, .065), (.10, .065), (.10, .055), (.08, 0)], ORANGE, 16), -.30, 1.0, 1.038)]+[tube([(-.30, 1.0, 1.12), (-.30+.05*math.cos(a), 1.0+.04*math.sin(a), 1.24), (-.30+.13*math.cos(a), 1.0+.08*math.sin(a), 1.24+.05*math.sin(3*a))], .012, TEAL, 6, smooth=2) for a in [math.tau*i/6 for i in range(6)]]
    if k == 1:
        return [box(.05, .16, .22, TEAL, .008, (-.34, 1.0, 1.15)), box(.045, .16, .20, ORANGE, .008, (-.285, 1.0, 1.14)), box(.06, .16, .24, CREAM, .008, (-.23, 1.0, 1.16)), hang([box(.045, .16, .21, DARK, .008)], m=Matrix.Translation((-.155, 1.0, 1.14)) @ Matrix.Rotation(-.22, 4, "Y"))[0]]
    return [move(lathe("Globe", [(-.10, 0), (-.085, .055), (-.045, .09), (0, .10), (.045, .09), (.085, .055), (.10, 0)], TEAL, 20), -.28, 1.0, 1.19), move(lathe("Foot", [(0, .07), (.02, .07), (.03, .015), (.06, .012)], WOOD, 14), -.28, 1.0, 1.038), tube([(-.28+.115*math.cos(a), 1.0, 1.19+.115*math.sin(a)) for a in [math.pi*(-.5+i/12) for i in range(13)]], .007, STEEL, 6)]


def table():
    c = at(1.15, WINDOW[0]+8, FLOOR)
    out = [move(lathe("Top", [(.70, .0), (.70, .66), (.72, .70), (.755, .70), (.77, .67), (.77, 0)], WOOD, 44), *c), move(lathe("Edge", [(.715, .69), (.715, .715), (.76, .715), (.76, .69)], ORANGE, 44), *c), move(lathe("Stem", [(0, .40), (.03, .40), (.06, .30), (.09, .07), (.66, .06), (.70, .20)], GUN, 28), *c)]
    for k, m in enumerate((CORANGE, CTEAL, CORANGE)):
        s = c+at(1.12, 40+120*k)
        out += [move(lathe("Stool", [(0, .27), (.03, .27), (.05, .10), (.07, .05), (.38, .05), (.40, .22)], STEEL, 22), *s), move(lathe("Seat", [(.39, .0), (.39, .26), (.42, .31), (.48, .31), (.52, .26), (.535, .12), (.535, 0)], m, 26), *s)]
    # A pot of soup, three mugs, a pack of cards.
    out += [move(lathe("Pot", [(0, .0), (0, .15), (.02, .17), (.16, .17), (.17, .18), (.17, .16), (.12, .155), (.12, 0)], STEEL, 26), c.x, c.y, c.z+.77), move(lathe("Soup", [(.125, .155), (.128, 0)], CORANGE, 20), c.x, c.y, c.z+.77)]
    out += [tube([(c.x+s*.165, c.y-.05, c.z+.88), (c.x+s*.215, c.y-.05, c.z+.88), (c.x+s*.215, c.y+.05, c.z+.88), (c.x+s*.165, c.y+.05, c.z+.88)], .011, RUBBER, 7) for s in (-1, 1)]
    out += [tube([(c.x+.08, c.y+.05, c.z+.86), (c.x+.24, c.y+.17, c.z+1.05)], .010, STEEL, 7)]
    for k, m in enumerate((ORANGE, WHITE, TEAL)):
        p = c+at(.44, 62+118*k, .77)
        out += [move(lathe("Mug", [(0, 0), (0, .048), (.01, .055), (.11, .058), (.115, .055), (.10, .048), (.03, .045), (.03, 0)], m, 18), *p), tube([(p.x+.055, p.y, p.z+.09), (p.x+.095, p.y, p.z+.085), (p.x+.095, p.y, p.z+.04), (p.x+.055, p.y, p.z+.03)], .008, m, 6, smooth=1)]
    for k in range(5):
        p = c+Vector((-.12+.07*k, -.40+.012*k*k, .772+.002*k))
        out.append(box(.075, .11, .003, CREAM if k % 2 else ORANGE, .001, tuple(p), Matrix.Rotation(.3-.16*k, 3, "Z")))
    return out


def stove():
    """A heater with a window, its pipe goes out through the crown. A kettle on top."""
    out = [box(.92, .66, .10, GUN, .02, (0, 0, .05)), box(.82, .58, .80, ORANGE, .10, (0, 0, .52)), box(.90, .66, .06, GUN, .02, (0, 0, .95)), to(raised(.56, .44, .08, .035, GUN, .012), (0, -.29, .54)), to(raised(.44, .32, .06, .042, LAMP, .008), (0, -.29, .54))]
    out += [box(.018, .02, .34, GUN, .004, (-.15+.10*i, -.335, .54)) for i in range(4)]+[box(.46, .02, .018, GUN, .004, (0, -.337, .54))]
    out += [to(lathe("Knob", [(0, .035), (.03, .032), (.035, 0)], STEEL, 14, turn=RX), (x, -.29, .84)) for x in (-.22, -.10, .22)]
    out += [tube([(-.22, .10, .95), (-.22, .10, 2.35)], .075, STEEL, 16), move(lathe("Band", [(-.03, .085), (.03, .085)], GUN, 16), -.22, .10, 1.10), move(lathe("Band", [(-.03, .085), (.03, .085)], GUN, 16), -.22, .10, 1.80)]
    out += [move(lathe("Kettle", [(0, 0), (0, .15), (.02, .17), (.10, .16), (.17, .10), (.19, .05), (.20, .02), (.225, .02), (.24, 0)], TEAL, 24), .18, -.02, .98), tube([(.32, -.02, 1.05), (.39, -.02, 1.09), (.43, -.02, 1.17)], .020, TEAL, 8, smooth=1), tube([(.05, -.02, 1.13), (.07, -.02, 1.30), (.18, -.02, 1.35), (.29, -.02, 1.30), (.31, -.02, 1.13)], .010, WOOD, 7, smooth=2)]
    # Wood is dear here: a crate of bricks of ice and fuel beside it.
    out += [box(.50, .44, .36, WOOD, .02, (.80, .02, .19))]+[box(.17, .13, .10, DARK, .02, (.68+.12*(i % 3), -.06+.14*(i//3), .40+.03*(i % 2)), Matrix.Rotation(.4*i, 3, "Z")) for i in range(6)]
    return out


def lockers():
    out = []
    for k, m in enumerate((TEAL, WHITE, ORANGE)):
        x = -.66+.66*k
        out += [box(.62, .50, 1.80, WHITE, .03, (x, 0, .96)), to(raised(.54, 1.64, .05, .02, m, .010), (x, -.25, .98)), box(.06, .05, .22, GUN, .012, (x+.18, -.285, 1.0))]+[box(.28, .012, .016, GUN, .003, (x-.02, -.272, 1.58+.05*i)) for i in range(4)]
    out += [box(2.04, .54, .08, GUN, .02, (0, 0, .04)), box(2.04, .54, .05, WOOD, .012, (0, 0, 1.885))]
    # Spare helmets, a coil of rope, a rolled map.
    for x in (-.70, -.18):
        out += [move(lathe("Helmet ring", [(0, .19), (.05, .21), (.08, .20)], ORANGE if x < -.5 else TEAL, 26), x, 0, 1.91), move(lathe("Helmet", [(.06, .20), (.16, .225), (.28, .19), (.36, .10), (.385, 0)], GLASS, 26), x, 0, 1.91)]
    out += [tube([(.36+.15*math.cos(a*.7), .15*math.sin(a*.7), 1.93+.0035*a) for a in range(36)], .020, ROPE, 6), tube([(.62, -.20, 1.95), (.95, .16, 1.95)], .038, CREAM, 12)]
    return out


def desk():
    """Radio and the board of the base: three screens, levers, a chair."""
    out = [box(1.70, .62, .06, WOOD, .015, (0, -.02, .78)), box(1.70, .05, .06, ORANGE, .012, (0, -.33, .78))]
    for s in (-1, 1):
        out += [box(.36, .50, .74, WHITE, .03, (s*.64, .02, .38)), to(raised(.28, .16, .02, .02, TEAL, .006), (s*.64, -.23, .56)), to(raised(.28, .16, .02, .02, TEAL, .006), (s*.64, -.23, .34)), box(.12, .03, .025, STEEL, .006, (s*.64, -.265, .58)), box(.12, .03, .025, STEEL, .006, (s*.64, -.265, .36))]
    m = Matrix.Translation((0, .14, .82)) @ Matrix.Rotation(rad(-14), 4, "X")
    face = [box(1.50, .20, .62, GUN, .04, (0, .06, .32))]
    for x, w, c in ((-.48, .42, TEAL), (0, .46, "Deep lagoon"), (.48, .42, TEAL)):
        face += [to(raised(w, .30, .03, .02, WHITE, .006), (x, -.04, .42)), to(raised(w-.05, .25, .02, .026, "Base screen", .004), (x, -.04, .42))]
    for i in range(9):
        face.append(box(.045, .03, .035, (GREEN, AMBER, LAMP)[(i*5) % 3], .006, (-.60+.15*i, -.05, .20)))
    for i in range(6):
        face += [to(lathe("Knob", [(0, .030), (.03, .026), (.034, 0)], (ORANGE, STEEL)[i % 2], 12, turn=RX), (-.55+.13*i, -.045, .09))]
    for x in (.35, .50, .64):
        face += [tube([(x, -.05, .09), (x, -.16, .13)], .011, STEEL, 7), to(lathe("Ball", [(-.02, 0), (0, .026), (.02, 0)], ORANGE, 10, turn=RX), (x, -.17, .134))]
    out += hang(face, m=m)
    out += [tube([(.74, -.10, .81), (.74, -.10, .92), (.66, -.20, 1.06)], .010, GUN, 7, smooth=2), hang([lathe("Mic", [(-.05, .02), (-.03, .036), (.03, .036), (.05, .02)], STEEL, 12)], m=Matrix.Translation((.645, -.22, 1.08)) @ Matrix.Rotation(1.1, 4, "X"))[0]]
    s = (0, -.86)
    out += [move(lathe("Swivel", [(0, .30), (.03, .30), (.06, .08), (.42, .05), (.44, .22)], GUN, 24), *s), box(.60, .54, .13, CORANGE, .05, (s[0], s[1], .51)), hang([box(.58, .12, .62, CORANGE, .05)], m=Matrix.Translation((s[0], s[1]-.30, .92)) @ Matrix.Rotation(.12, 4, "X"))[0]]
    return out


def corner():
    """The place for the crew's own things: a peg board, a shelf, an empty frame. Decor comes in 0.47.5."""
    out = [to(raised(1.25, .80, .05, .03, WOOD, .008), (0, 0, 1.45))]
    for i in range(7):
        for j in range(4):
            out.append(to(lathe("Peg", [(.02, .012), (.034, .011), (.034, 0)], GUN, 8, turn=RX), (-.48+.16*i, 0, 1.18+.18*j)))
    out += [box(1.30, .28, .045, WOOD, .01, (0, -.10, .92)), box(.04, .22, .12, GUN, .008, (-.50, -.10, .85)), box(.04, .22, .12, GUN, .008, (.50, -.10, .85))]
    out += [tube([(-.32, -.04, 1.66), (-.32, -.05, 1.30)], .014, STEEL, 7), to(lathe("Head", [(0, .045), (.03, .045)], STEEL, 6, turn=RX), (-.32, -.02, 1.28)), tube([(.10+.11*math.cos(a), -.045, 1.50+.13*math.sin(a)) for a in [math.tau*i/18 for i in range(18)]], .018, CORANGE, 7, True)]
    return out


def lights():
    """The big lamp under the crown and a string of bulbs along the wall."""
    z = LAMP_Z
    out = [lathe("Shade", [(z+.30, .10), (z+.28, .22), (z+.10, .62), (z+.0, .74), (z-.02, .74), (z+.08, .60), (z+.24, .20)], ORANGE, 44), tube([(0, 0, z+.25), (0, 0, z+1.0)], .020, GUN, 8)]
    glow = [lathe("Glow", [(z+.09, .0), (z+.09, .52), (z+.03, .60)][::-1], LAMP, 36)]
    n = 30
    P = []
    for i in range(n+1):
        d = DOOR+24+(360-48)*i/n
        if abs((d-WINDOW[0]+180) % 360-180) < 19:
            t = .60
        else:
            t = .53
        p = bare(d, t, R-.36, H-.30)
        P.append(p-Vector((0, 0, .09*(i % 3 == 1)+.09*(i % 3 == 2))))
    P = [bare(DOOR+20, .56, R-.22, H-.22)]+P+[bare(DOOR-20, .56, R-.22, H-.22)]
    out.append(tube(P, .008, RUBBER, 6, smooth=2))
    for i, p in enumerate(P[2:-2]):
        out.append(move(lathe("Cap", [(-.055, .022), (0, .020), (0, 0)], GUN, 9), *p))
        glow.append(move(lathe("Bulb", [(-.13, 0), (-.12, .025), (-.09, .036), (-.06, .024), (-.055, .02)], LAMP, 10), *p))
    return out, glow


def rooms():
    out = deck()+table()
    for k, d in enumerate((20., 62., 104.)):
        out += turned(bunk(k+3, (CORANGE, CTEAL, CREAM)[k])+keepsakes(k), 2.86, d, FLOOR)
    out += turned(stove(), 3.42, 142, FLOOR)
    out += turned(desk(), 3.45, 239, FLOOR) if False else turned(desk(), 3.52, 172, FLOOR)
    out += turned(lockers(), 3.48, 311, FLOOR)
    return out


def base_dome():
    a, pane = framed(*WINDOW, "Window", bolts=28)
    hard, panes = a, [pane]
    for p in PORTS:
        b, q = framed(*p, "Port", bolts=10)
        hard += b
        panes.append(q)
    top, beacon = crown()
    box_, plug = outside()
    lamp, glow = lights()
    inner = lambda d, t: CTEAL if t < TIERS[1] else CREAM
    out_at("base_dome", DOME, [b42.solid("Shell", shell(.24, .02, outer, GORES*12, 40)+seams()+hard+tunnel()+foundation()+top+box_+plug), b42.solid("Lining", shell(-.05, -.24, inner, GORES*12, 40, True)), b42.solid("Rooms", rooms()+lamp),
                         b42.solid("Window", panes), b42.solid("Hatch", leaf()), b42.solid("Beacon", beacon), b42.solid("Glow", glow)])


# ------------------------------------------------------------------ the mast
MAST = 6.1


def tri(z, k):
    r = .46-.24*z/MAST
    return at(r, 90+120*k, z)


def battery(level):
    """One of three, looks to -Y. Five lamps show how full it is."""
    out = [box(.92, .50, .10, GUN, .02, (0, 0, .13)), box(.88, .46, .92, WHITE, .06, (0, 0, .64)), box(.92, .50, .08, TEAL, .02, (0, 0, 1.12)), to(raised(.70, .62, .06, .03, GUN, .01), (0, -.23, .66)), to(raised(.62, .54, .05, .04, PALE, .008), (0, -.23, .66))]
    for s in (-1, 1):
        out += [box(.05, .54, .86, ORANGE, .015, (s*.36, 0, .62)), bolt((s*.36, -.275, .98), (0, -1, 0), .018, .015), bolt((s*.36, -.275, .28), (0, -1, 0), .018, .015), tube([(s*.45, -.12, .80), (s*.52, -.12, .80), (s*.52, .12, .80), (s*.45, .12, .80)], .018, STEEL, 8)]
    lamps = []
    for i in range(5):
        (lamps if i < level else out).append(to(raised(.36, .055, .015, .055 if i < level else .045, "LED green" if i < level else GUN, .006), (-.08, -.23, .48+.09*i)))
    out += [to(lathe("Knob", [(.03, .06), (.07, .055), (.075, 0)], ORANGE, 18, turn=RX), (.21, -.23, .80)), to(box(.10, .02, .018, STEEL, .004), (.21, -.31, .80)), to(raised(.12, .16, .02, .05, GUN, .006), (.21, -.23, .56))]
    out += [box(.026, .30, .10, GUN, .004, (-.24+.08*i, 0, 1.20)) for i in range(7)]
    return out, lamps


def base_mast():
    out, lamps = [], []
    # Feet far apart, struts, ballast.
    for k in range(3):
        d = 90+120*k
        a, b = at(.42, d, 1.55), at(1.95, d, .12)
        out += [tube([a, b], .060, WHITE, 12), tube([a.lerp(b, .55), b], .044, STEEL, 12), tube([a.lerp(b, .50), a.lerp(b, .60)], .076, ORANGE, 14), tube([at(.44, d, .55), a.lerp(b, .72)], .030, GUN, 9), move(lathe("Foot", [(0, .30), (.03, .32), (.08, .25), (.11, .09), (.19, .08), (.20, 0)], GUN, 26), b.x, b.y, 0), heap((b.x, b.y, 0), .55, .5, .15, k+5, SNOW, 18, 5)]
        q, l = battery((5, 4, 5)[k])
        out += hang(q, m=Matrix.Translation(at(.80, d+60)) @ Matrix.Rotation(rad(d+60+90), 4, "Z"))
        lamps += hang(l, m=Matrix.Translation(at(.80, d+60)) @ Matrix.Rotation(rad(d+60+90), 4, "Z"))
        p = at(.80, d+60)
        out.append(heap((p.x*1.3, p.y*1.3, 0), .7, .6, .14, k+15, SNOW, 18, 5))
        # Cable from each battery up to the head.
        out.append(tube([at(.70, d+60, 1.24), at(.55, d+60, 1.42), at(.34, d+60, 1.50), at(.26, d+60, 1.75), at(.20, d+60, 3.0)], .022, RUBBER, 7, smooth=2))
        out.append(tube([tri(.10, k), tri(MAST, k)], .040, WHITE, 11))
        n = 11
        for i in range(n):
            z0, z1 = .55+(MAST-.7)*i/n, .55+(MAST-.7)*(i+1)/n
            j = (k+1) % 3
            out += [tube([tri(z0, k), tri(z1, j)] if i % 2 else [tri(z0, j), tri(z1, k)], .014, STEEL, 7), tube([tri(z1, k), tri(z1, j)], .016, GUN, 7)]
        # Guys with a tensioner.
        a, b = tri(4.7, k), at(3.7, d, .05)
        out += [tube([a, b], .011, ROPE, 6), tube([a.lerp(b, .86), a.lerp(b, .91)], .032, ORANGE, 9), tube([(b.x, b.y, -.1), tuple(at(3.78, d, .30))], .026, STEEL, 8), heap((b.x, b.y, 0), .32, .28, .12, k+25, SNOW, 12, 4)]
    out.append(lathe("Core", [(.05, .34), (.05, .40), (1.30, .40), (1.36, .34), (1.36, .0)], GUN, 26))
    for z in (2.30, 4.30):
        out += [lathe("Belt", [(z-.05, .30), (z-.05, .47-.24*z/MAST), (z+.05, .47-.24*z/MAST), (z+.05, .30)], ORANGE, 6)]
    # Rungs on the front face.
    for i in range(12):
        z = 1.70+.29*i
        out.append(tube([(-.17, -.33+.02*i, z), (.17, -.33+.02*i, z)], .015, ORANGE, 7))
    # The board with four sockets, on the front between two feet.
    board = [to(raised(.96, .62, .07, .12, GUN, .015), (0, 0, 0)), to(raised(.88, .54, .06, .14, WHITE, .012), (0, 0, 0))]
    for i in range(4):
        board += [to(lathe("Socket", [(.13, .085), (.20, .085), (.215, .07), (.215, .05), (.15, .045), (.15, 0)], (ORANGE, TEAL)[i % 2], 22, turn=RX), (-.315+.21*i, 0, -.08)), to(box(.035, .02, .035, GREEN, .004), (-.315+.21*i, -.15, .10))]
    board += [box(1.02, .26, .04, ORANGE, .012, (0, -.10, .33)), tube([(-.44, -.02, -.30), (-.44, .02, -.62)], .026, STEEL, 8), tube([(.44, -.02, -.30), (.44, .02, -.62)], .026, STEEL, 8)]
    out += hang(board, m=Matrix.Translation((0, -1.22, .98)) @ Matrix.Rotation(rad(-8), 4, "X"))
    out += [tube([(-.44, -1.24, .40), (-.44, -1.22, .0)], .026, STEEL, 8), tube([(.44, -1.24, .40), (.44, -1.22, 0)], .026, STEEL, 8)]
    # Two sun wings that fold down in a storm.
    wings = []
    for s in (-1, 1):
        w = [box(.16, .16, .20, GUN, .03, (0, 0, 0)), tube([(0, 0, 0), (1.95, 0, 0)], .028, STEEL, 9)]
        for p in range(2):
            x = .55+.98*p
            w += [box(.92, .035, 1.36, WHITE, .012, (x, -.04, 0))]
            for i in range(3):
                for j in range(4):
                    w.append(to(raised(.278, .312, .012, .010, CELL, .003), (x+(i-1)*.294, -.056, (j-1.5)*.330)))
            w += [box(.90, .03, .03, STEEL, .006, (x, .0, z)) for z in (-.40, .40)]
        o = hang(w, m=Matrix.Translation((s*.30, -.10, 3.55)) @ Matrix.Rotation(0 if s > 0 else math.pi, 4, "Y") @ Matrix.Rotation(rad(-34)*1, 4, "X"))
        wings += o
    out += [box(.70, .22, .22, GUN, .04, (0, -.04, 3.55))]
    out += [tube([(s*1.0, -.10, 3.55), (s*.22, -.02, 4.55)], .012, STEEL, 6) for s in (-1, 1)]
    # The generator and the wheel that catches the wind.
    out += [lathe("Generator", [(MAST-.12, .0), (MAST-.12, .26), (MAST-.08, .30), (MAST+.30, .30), (MAST+.36, .24), (MAST+.42, .12), (MAST+.44, .0)], TEAL, 32)]
    for k in range(16):
        out.append(hang([box(.022, .035, .30, GUN, .005, (0, -.31, MAST+.11))], turn=22.5*k)[0])
    out += [tube([(.30*math.cos(a), .30*math.sin(a), MAST-.09) for a in [math.tau*i/30 for i in range(30)]], .020, ORANGE, 8, True)]
    z0, z1, rr = MAST+.55, MAST+2.35, .82
    rotor = [tube([(0, 0, MAST+.40), (0, 0, z1+.12)], .042, STEEL, 12), lathe("Hub", [(z0-.06, .0), (z0-.06, .13), (z0+.06, .13), (z0+.06, 0)], GUN, 18), lathe("Hub", [(z1-.06, .0), (z1-.06, .13), (z1+.06, .13), (z1+.08, 0)], GUN, 18)]
    for k in range(3):
        def blade(u, v, side=1):
            a = rad(120*k+110*v)
            x = (u-.5)*.34
            thick = .030*math.sin(math.pi*u)**.6*side
            r = rr*(1-.10*(2*v-1)**2)
            c = Vector((math.cos(a), math.sin(a), 0))
            t = Vector((-math.sin(a), math.cos(a), 0))
            return c*(r+thick-.25*x*x)+t*x+Vector((0, 0, z0+(z1-z0)*v))
        rotor += [sheet(lambda u, v: blade(u, v, 1), 7, 22, ORANGE if k == 0 else WHITE), sheet(lambda u, v: blade(1-u, v, -1), 7, 22, ORANGE if k == 0 else WHITE)]
        for v in (0, 1):
            a = rad(120*k+110*v)
            p = Vector((math.cos(a)*rr*.90, math.sin(a)*rr*.90, z0 if v == 0 else z1))
            rotor.append(tube([(0, 0, p.z), p], .024, STEEL, 8))
            rotor.append(to(box(.30, .05, .06, GUN, .012), p, (math.cos(a), math.sin(a), 0)))
    beacon = [move(lathe("Beacon", [(0, .06), (.02, .075), (.12, .075), (.17, .045), (.18, 0)], AMBER, 18), 0, 0, z1+.14)]
    out_at("base_mast", POWER, [b42.solid("Mast", out), b42.solid("Wings", wings), b42.solid("Rotor", rotor), b42.solid("Beacon", beacon), b42.solid("Charge", lamps)])


# ------------------------------------------------------------------ on the way
def cage(w, d, h):
    """Corner posts, rails, skids and grips: what holds a folded module."""
    out = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            out += [box(.09, .09, h, WHITE, .015, (sx*(w/2-.045), sy*(d/2-.045), 0))]+[box(.13, .13, .13, ORANGE, .025, (sx*(w/2-.05), sy*(d/2-.05), z)) for z in (-h/2+.05, h/2-.05)]
        out += [box(.05, d-.1, .05, GUN, .01, (sx*(w/2-.045), 0, z)) for z in (-h/2+.05, h/2-.05)]
        out += [tube([(sx*(w/2-.02), -.22, .02), (sx*(w/2+.05), -.18, .02), (sx*(w/2+.05), .18, .02), (sx*(w/2-.02), .22, .02)], .022, RUBBER, 9)]
        out += [box(.10, d+.06, .06, GUN, .02, (sx*w*.28, 0, -h/2-.02))]
    for sy in (-1, 1):
        out += [box(w-.1, .05, .05, GUN, .01, (0, sy*(d/2-.045), z)) for z in (-h/2+.05, h/2-.05)]
    return out


def base_dome_box():
    """The dome with the air out: a fat roll of quilt, the hatch folded against it."""
    w, d, h = 1.24, 1.24, 1.10
    out = cage(w, d, h)
    def roll(u, v):
        a, x = math.tau*u, -.52+1.04*v
        g = abs(math.sin(math.pi*v*4))**.45
        r = .40+.085*g+.012*lump(math.cos(a), math.sin(a), x, 2.4, 3)
        return (x, r*math.cos(a)*1.0, r*math.sin(a)+.02)
    out.append(sheet(lambda u, v: roll(1-u, v), 48, 36, CREAM, True))
    for x in (-.26, 0, .26):
        out += [lathe("Strap", [(x-.030, .40), (x-.030, .425), (x+.030, .425), (x+.030, .40)], STRAP, 36, turn=RY, at=(0, 0, .02)), to(raised(.10, .10, .015, .03, STEEL, .006), (x, -.425, .06)), to(raised(.055, .05, .01, .045, ORANGE, .005), (x, -.425, .06))]
    for s in (-1, 1):        # the end of the roll shows its layers
        P = [(s*.525, (.05+.0034*i)*math.cos(i*.32), .02+(.05+.0034*i)*math.sin(i*.32)) for i in range(100)]
        out += [tube(P, .020, CTEAL if s < 0 else CORANGE, 6)]
    out += [to(raised(.66, .60, .14, .05, WHITE, .012), (0, .50, .02), (0, 1, 0)), to(raised(.54, .48, .10, .065, TEAL, .01), (0, .50, .02), (0, 1, 0)), to(lathe("Pane", [(.06, .13), (.08, 0)], GLASS, 20, turn=RX), (0, .50, .08), (0, 1, 0))]
    out += [box(.70, .30, .07, WHITE, .02, (0, 0, h/2-.02)), tube([(-.22, 0, h/2+.0), (-.22, 0, h/2+.08), (.22, 0, h/2+.08), (.22, 0, h/2)], .022, ORANGE, 9)]
    # The red-hot part: a lever in a guard, pull it and stand back.
    lever = [to(raised(.22, .30, .03, .05, GUN, .008), (.36, -d/2+.02, -.32)), tube([(.36, -d/2-.03, -.36), (.36, -d/2-.13, -.24)], .020, STEEL, 9), hang([lathe("Grip", [(-.05, .02), (-.04, .032), (.04, .032), (.05, .02)], ORANGE, 14)], m=Matrix.Translation((.36, -d/2-.14, -.23)) @ Matrix.Rotation(math.pi/2, 4, "Y"))[0]]
    out_at("base_dome_box", PACK, [b42.solid("Box", out), b42.solid("Lever", lever)])


def base_mast_box():
    """The mast as a bundle: three sections, the blades, the wings and one battery in the middle."""
    w, d, h = 1.24, 1.24, 1.10
    out = cage(w, d, h)
    for k, (y, z) in enumerate(((-.36, .20), (-.12, .36), (.13, .20))):
        P = [Vector((0, y+.10*math.cos(a), z+.10*math.sin(a))) for a in (math.pi/2, math.pi*7/6, math.pi*11/6)]
        for p in P:
            out.append(tube([p+Vector((-.56, 0, 0)), p+Vector((.56, 0, 0))], .020, WHITE, 9))
        for i in range(6):
            for a in range(3):
                q, r = P[a], P[(a+1) % 3]
                out.append(tube([q+Vector((-.54+.18*i, 0, 0)), r+Vector((-.36+.18*i, 0, 0))], .009, STEEL, 6))
        for s in (-1, 1):
            out.append(to(raised(.26, .24, .05, .02, ORANGE, .006), (s*.555, y, z-.02), (s, 0, 0)))
    out += hang(battery(0)[0], m=Matrix.Translation((0, -.24, -.55)) @ Matrix.Diagonal((.92, .92, .60, 1)))
    for i in range(2):
        out += [box(1.06, .045, .86, WHITE, .012, (0, .40+.09*i, -.05))]
    for i in range(3):
        for j in range(3):
            out.append(to(raised(.32, .26, .012, .012, CELL, .003), ((i-1)*.345, .515, -.05+(j-1)*.275), (0, 1, 0)))
    for k in range(3):
        o = sheet(lambda u, v, k=k: (-.55+1.10*v, .16+.075*k+.02*math.sin(math.pi*u), -.40+.34*u+.05*math.sin(v*2)), 6, 14, ORANGE if k == 0 else WHITE)
        q = sheet(lambda u, v, k=k: (-.55+1.10*v, .15+.075*k, -.06-.34*u+.05*math.sin(v*2)), 6, 14, ORANGE if k == 0 else WHITE)
        out += [o, q]
    for x in (-.30, .30):
        out += [box(.06, 1.14, .012, STRAP, .003, (x, 0, h/2-.055)), box(.06, .012, .92, STRAP, .003, (x, -.575, 0)), to(raised(.10, .10, .015, .03, STEEL, .006), (x, -.58, .22))]
    out += [move(lathe("Generator", [(-.10, .0), (-.10, .15), (.08, .16), (.12, .08), (.13, 0)], TEAL, 24), .30, .02, h/2+.02), move(lathe("Coil", [(0, .19), (.10, .19), (.10, .10), (0, .10)], RUBBER, 26), -.26, .0, h/2-.04)]
    lever = [to(raised(.22, .30, .03, .05, GUN, .008), (.44, -d/2+.02, -.30)), tube([(.44, -d/2-.03, -.34), (.44, -d/2-.13, -.22)], .020, STEEL, 9), hang([lathe("Grip", [(-.05, .02), (-.04, .032), (.04, .032), (.05, .02)], ORANGE, 14)], m=Matrix.Translation((.44, -d/2-.14, -.21)) @ Matrix.Rotation(math.pi/2, 4, "Y"))[0]]
    out_at("base_mast_box", PACK, [b42.solid("Box", out), b42.solid("Lever", lever)])


ALL = ["base_dome", "base_mast", "base_dome_box", "base_mast_box"]
def cold(ctx, P, N):
    """Snow and frost on what stands outside, nothing of it in the rooms."""
    import numpy as np
    k = bp.kit
    names = ctx["names"]
    snow = np.isin(ctx["ids"], [i for i, n in enumerate(names) if n.rstrip("~") == SNOW])
    if snow.any():
        rip = k.fbm(P[snow]*[1, .35, 1.6], 7, 61, 4)
        ctx["height"][snow] += rip*.012
        ctx["color"][snow] += (np.array(k.lin("#a9c8dc"))-ctx["color"][snow])*(np.clip((.55-rip)*.9+k.smooth(.8, .4, ctx["ao"][snow])*.5, 0, 1)*.5)[:, None]
    cloth = np.isin(ctx["ids"], [i for i, n in enumerate(names) if n.startswith("Canvas")])
    if cloth.any():           # creases of a skin that was folded for a long flight
        w = k.fbm(P[cloth]*[1, 1, 1.7], 3.2, 17, 4)
        ctx["height"][cloth] += (1-np.abs(2*w-1))**3*.006
        ctx["color"][cloth] *= (.93+.12*w)[:, None]
    out = np.ones(len(P), bool)
    if PART == "base_dome":
        q = P/DOME
        r = np.hypot(q[:, 0], q[:, 1])
        out = ~(((r/(R-.10))**2+(np.maximum(0, q[:, 2]-FLOOR)/(H-.02))**2 < 1) & (q[:, 2] > FLOOR-.1) | (np.abs(q[:, 0]) < 1.05) & (q[:, 1] < 0) & (q[:, 1] > Y1+.02) & (q[:, 2] > FLOOR-.05) & (q[:, 2] < FLOOR+2.2))
    f = k.smooth(.66, .90, np.maximum(0, N[:, 2])*.42+ctx["big"]*.42+ctx["mid"]*.30+.18*k.smooth(.6, 0, P[:, 2])-.08)*.75*(~snow & out)
    ctx["color"] += (np.array(k.lin("#dfe9f0"))*(.86+.22*ctx["fine"])[:, None]-ctx["color"])*f[:, None]
    ctx["rough"] += (.84-ctx["rough"])*f
    ctx["metal"] *= 1-f
    ctx["height"] += f*.002


PART = ""
if __name__ == "__main__":
    for part in [a for a in sys.argv[1:] if not a.startswith("-")] or ALL:
        if "--bake" in sys.argv:
            PART = part
            for q in bp.RECIPES.values():
                q["chips"] = min(q.get("chips", 0), .28)
            bp.outdoors = lambda ctx, P, N: None
            if part.endswith("box"):
                bp.REACH[part] = (.12, .0016)
                bp.FINE[part] = dict(gap=.0016, lift=.0024)
                bp.strip_hidden = lambda objects: (sum(len(o.data.polygons) for o in objects), 0)
                bp.bake(part, 1024, bp.MODELS, 24)
            else:
                bp.EXTRA[part] = cold
                bp.REACH[part] = (.7, .010) if part == "base_dome" else (.45, .006)
                bp.bake(part, 4096 if part == "base_dome" else 2048, bp.MODELS/"sites", 12 if part == "base_dome" else 20)
            continue
        bpy.ops.wm.read_factory_settings(use_empty=True)
        b42.materials()
        m = bpy.data.materials.new("Base screen")
        m.use_nodes = True
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (.02, .30, .26, 1)
        bc.MATS["Base screen"] = m
        globals()[part]()
