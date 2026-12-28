"""The rest of the base on Kryos (v0.0.47.5): the ice melter, the shed for two Puffins, the lights round the landing place, how
they travel, and what hangs in the dome.

    python3 tools/build_kryos475.py [base_melter] [base_shed] [base_lights] [base_melter_box] [base_shed_box] [base_lights_box] [base_decor] [posters] [--bake]
Drawn at the size of people like build_kryos47.py and shrunk on the way out; base_lights is in metres of the game. No lettering.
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
import build_kryos47 as k47
from build_chubz import move
from build_parts42 import RX, box, raised, export
from build_parts43 import lathe, tube, to, bolt, coil
from build_polar43 import heap, sheet, lump
from build_kryos45 import WHITE, TEAL, ORANGE, GUN, STEEL, GOLD, RUBBER, SNOW, STRAP, PALE, GLASS, LAMP, GREEN, AMBER, hang
from build_kryos47 import CREAM, CTEAL, CORANGE, PAD, DARK, WOOD, ROPE, MATT, RY, rad, at, cage, corner, out_at

K = .64
ICE = "LED ice"
SHED_W, SHED_D, SHED_H = 3.15, 5.0, 2.95


def node(name, objects, origin=(0, 0, 0)):
    """A part that turns or grows about `origin`."""
    o = b42.solid(name, objects, origin)
    o.location = origin
    return o


def shrunk(name, k, parts):
    for o in parts:
        o.data.transform(Matrix.Scale(k, 4))
        o.location = [c*k for c in o.location]
    bpy.context.view_layer.update()
    export(name, parts)


# ------------------------------------------------------------------ the melter
def base_melter():
    out = []
    # Skid.
    for y in (-.62, .62):
        out += [box(3.3, .14, .16, GUN, .02, (0, y, .26)), box(3.34, .06, .05, ORANGE, .01, (0, y-.06 if y < 0 else y+.06, .32))]
    for x in (-1.35, 0, 1.35):
        out.append(box(.14, 1.3, .12, GUN, .02, (x, 0, .24)))
    for x in (-1.45, 1.45):
        for y in (-.62, .62):
            out += [tube([(x, y, .3), (x, y, .06)], .055, STEEL, 12), move(lathe("Foot", [(0, .22), (.03, .23), (.07, .16), (.10, .07), (.13, .06)], GUN, 20), x, y, 0)]
    out += [heap((-1.5, .8, 0), .8, .55, .24, 3, SNOW, 20, 6), heap((1.4, .85, 0), .7, .5, .20, 8, SNOW, 20, 6), heap((.2, -1.0, 0), .5, .3, .10, 11, SNOW, 16, 5)]
    # The tank lies on the left.
    c = Vector((-.72, .08, 1.02))
    rows = [(-.98, 0), (-.97, .26), (-.90, .46), (-.76, .60), (-.60, .64)]
    out.append(lathe("Tank", rows+[(-x, r) for x, r in reversed(rows)], WHITE, 48, turn=RY, at=tuple(c)))
    for x in (-.55, .0, .55):
        out.append(lathe("Band", [(x-.05, .62), (x-.05, .665), (x+.05, .665), (x+.05, .62)], ORANGE if x else TEAL, 48, turn=RY, at=tuple(c)))
        out += [box(.10, .96, .34, GUN, .02, (c.x+x, c.y, .46))]
    out += [move(lathe("Dome", [(-.05, .20), (.06, .20), (.10, .16), (.12, .0)], STEEL, 24), c.x-.35, c.y, c.z+.62), move(lathe("Cap", [(.10, .07), (.18, .07), (.20, .10), (.25, .10), (.25, 0)], ORANGE, 14), c.x-.35, c.y, c.z+.62)]
    for k in range(8):
        a = math.tau*k/8
        out.append(bolt((c.x-.35+.17*math.cos(a), c.y+.17*math.sin(a), c.z+.68), (0, 0, 1), .018, .015))
    # Gauge: a glass tube in front of the tank, its filling is a part of its own.
    g = Vector((-1.18, -.66, .56))
    out += [box(.20, .08, .10, GUN, .02, (g.x, g.y+.04, g.z-.04)), box(.20, .08, .10, GUN, .02, (g.x, g.y+.04, g.z+.98))]+[tube([(g.x+s*.075, g.y, g.z), (g.x+s*.075, g.y, g.z+.94)], .010, STEEL, 6) for s in (-1, 1)]
    out += [box(.05, .012, .012, ORANGE if k in (0, 6) else STEEL, .003, (g.x+.11, g.y-.01, g.z+.06+.135*k)) for k in range(7)]
    level = node("Level", [move(lathe("Level", [(0, 0), (0, .048), (.86, .048), (.86, 0)], ICE, 16), g.x, g.y, g.z+.03)], (g.x, g.y, g.z+.03))
    tubeglass = b42.solid("Tube", [move(lathe("Tube", [(0, .060), (.92, .060)], GLASS, 18), g.x, g.y, g.z)])
    # Oven on the right with its window and the funnel on top.
    o = Vector((.92, .02, 0))
    out += [box(1.20, 1.12, .12, GUN, .03, (o.x, o.y, .38)), box(1.12, 1.04, .92, ORANGE, .10, (o.x, o.y, .90)), box(1.18, 1.10, .08, GUN, .03, (o.x, o.y, 1.38)), to(raised(.66, .48, .09, .05, GUN, .014), (o.x, o.y-.52, .88)), to(raised(.52, .34, .06, .035, WHITE, .008), (o.x, o.y-.52, .88))]
    out += [box(.022, .03, .38, GUN, .005, (o.x-.18+.12*i, o.y-.585, .88)) for i in range(4)]
    fire = b42.solid("Fire", [to(raised(.50, .32, .05, .055, LAMP, .008), (o.x, o.y-.52, .88))])
    for k in range(7):
        out.append(box(.03, .62, .05, STEEL, .006, (o.x+.575, o.y, .60+.085*k)))
    f = 1.42
    out += [lathe("Funnel", [(f, .36), (f+.16, .38), (f+.30, .46), (f+.86, .90), (f+.93, .93), (f+.96, .90), (f+.90, .86), (f+.32, .40), (f+.10, .30)], STEEL, 44, at=(o.x, o.y, 0)), lathe("Rim", [(f+.86, .905), (f+.90, .965), (f+.97, .965), (f+.985, .92), (f+.955, .885)], TEAL, 44, at=(o.x, o.y, 0)),
            lathe("Throat", [(f+.12, .33), (f+.10, 0)], DARK, 24, at=(o.x, o.y, 0))]
    for k in range(6):
        a = math.tau*k/6
        p, q = Vector((o.x+.42*math.cos(a), o.y+.42*math.sin(a), f+.02)), Vector((o.x+.80*math.cos(a), o.y+.80*math.sin(a), f+.70))
        out.append(tube([p, (p.x+.30*math.cos(a), p.y+.30*math.sin(a), f+.12), q], .022, ORANGE, 8))
    grind = []
    for s in (-1, 1):
        w = [tube([(-.26, 0, 0), (.26, 0, 0)], .05, GUN, 12)]
        for i in range(6):
            for j in range(5):
                a = math.tau*j/5+i*.4
                w.append(box(.05, .03, .11, STEEL, .008, (-.21+.084*i, .075*math.cos(a), .075*math.sin(a)), Matrix.Rotation(a-math.pi/2, 3, "X")))
        grind.append(node("Roll%d" % (0 if s < 0 else 1), hang(w, (o.x, o.y+s*.12, f+.22)), (o.x, o.y+s*.12, f+.22)))
    # Chimney, pipes from the oven to the tank, valve wheel.
    out += [tube([(o.x+.36, o.y+.44, 1.38), (o.x+.36, o.y+.50, 1.7), (o.x+.62, o.y+.86, 2.1), (o.x+.62, o.y+.86, 2.9)], .085, GUN, 14, smooth=2), move(lathe("Hat", [(-.05, .09), (.02, .10), (.06, .19), (.16, .06), (.17, 0)], ORANGE, 20), o.x+.62, o.y+.86, 2.92),
            tube([(.34, .30, .70), (.14, .30, .70), (.10, .30, .86), (.10, .26, 1.0)], .06, STEEL, 12, smooth=2), tube([(.36, -.30, 1.16), (.20, -.36, 1.22), (-.10, -.44, 1.40), (-.36, -.30, 1.58), (-.36, -.05, 1.62)], .035, RUBBER, 8, smooth=2)]
    v = Vector((.14, -.10, .80))
    out += [tube([(v.x, v.y+.36, v.z), (v.x, v.y-.02, v.z)], .022, STEEL, 8), tube([(v.x+.13*math.cos(a), v.y-.02, v.z+.13*math.sin(a)) for a in [math.tau*i/20 for i in range(20)]], .018, ORANGE, 8, True)]+[tube([(v.x, v.y-.02, v.z), (v.x+.13*math.cos(a), v.y-.02, v.z+.13*math.sin(a))], .012, STEEL, 6) for a in (.3, 2.4, 4.5)]
    # The hose reel in front.
    r = Vector((-.42, -.92, .62))
    out += [box(.70, .10, .10, GUN, .02, (r.x, -.70, .34)), box(.06, .30, .52, GUN, .015, (r.x-.32, r.y+.08, .56)), box(.06, .30, .52, GUN, .015, (r.x+.32, r.y+.08, .56))]
    drum = [lathe("Drum", [(-.27, .33), (-.24, .34), (-.22, .33), (-.22, .15), (.22, .15), (.22, .33), (.24, .34), (.27, .33)], WHITE, 34, turn=RY, at=(0, 0, 0))]
    for k in range(3):
        h = coil((0, 0, 0), .19+.052*k, .40, 7, .027, ORANGE)
        h.data.transform(RY.to_4x4())
        drum.append(move(h, -.20))
    drum += [tube([(.30, 0, 0), (.38, 0, 0), (.38, .16, 0), (.46, .16, 0)], .016, STEEL, 7)]+[box(.02, .05, .50, STEEL, .005, (s*.275, 0, 0), Matrix.Rotation(a, 3, "X")) for s in (-1, 1) for a in (0, math.pi/2)]
    reel = node("Reel", hang(drum, tuple(r)), tuple(r))
    out += [tube([(r.x+.10, r.y-.27, r.z-.05), (r.x+.14, r.y-.30, .30), (r.x+.42, r.y-.30, .22), (r.x+.62, r.y-.16, .42)], .027, ORANGE, 8, smooth=2), hang([lathe("Nozzle", [(-.10, .03), (-.02, .045), (.08, .045), (.10, .06), (.16, .06), (.16, .0)], STEEL, 16)], m=Matrix.Translation((r.x+.66, r.y-.12, .50)) @ Matrix.Rotation(.3, 4, "Y"))[0]]
    # The board: socket for the cable, two lamps.
    b = Vector((o.x-.02, o.y-.60, .52))
    out += [to(raised(.44, .20, .03, .06, WHITE, .008), (o.x, o.y-.53, .52)), to(lathe("Socket", [(.04, .10), (.11, .10), (.13, .08), (.13, .055), (.06, .05), (.06, 0)], TEAL, 22, turn=RX), (o.x-.10, o.y-.53, .52)), to(box(.045, .02, .045, GREEN, .004), (o.x+.06, b.y-.0, .54)), to(box(.045, .02, .045, AMBER, .004), (o.x+.14, b.y-.0, .54))]
    shrunk("base_melter", K, [b42.solid("Melter", out), level, tubeglass, fire, reel]+grind)


# ------------------------------------------------------------------ the shed
def arch(k=0., n=30, low=0.):
    """Section of the tent, k metres outside its lining: upright sides, round top."""
    out = []
    for i in range(n+1):
        a = math.pi*i/n
        c, s = math.cos(a), math.sin(a)
        out.append((math.copysign(abs(c)**.62, c)*(SHED_W+k), low+(s**.80)*(SHED_H+k)))
    return out


def skin_(rows, material, inward=False, n=30, name="Tent"):
    v = [(x, y, z) for y, k in rows for x, z in arch(k, n)]
    m = n+1
    f = [(j*m+i, j*m+i+1, (j+1)*m+i+1, (j+1)*m+i) for j in range(len(rows)-1) for i in range(n)]
    return bc.mesh(name, v, f if inward else [q[::-1] for q in f], material)


def base_shed():
    out = []
    F, B = -SHED_D/2, SHED_D/2
    # Six fat rolls, a strap in every valley.
    n = 6
    for r in range(n):
        y0, y1 = F+SHED_D*r/n, F+SHED_D*(r+1)/n
        out.append(skin_([(y0+(y1-y0)*i/9, .10+.20*math.sin(math.pi*i/9)**.55 if 0 < i < 9 else .10) for i in range(10)], (CTEAL, CREAM, CREAM, CREAM, CREAM, CTEAL)[r]))
        if r:
            out.append(skin_([(y0-.045, .10), (y0-.045, .150), (y0+.045, .150), (y0+.045, .10)], CORANGE))
    out.append(skin_([(F, .0), (B, .0)], CREAM, True, name="Lining"))
    # The mouth: a rigid hoop, the curtain rolled up under it.
    for y, m in ((F, WHITE), (B, WHITE)):
        s = -1 if y < 0 else 1
        out += [skin_([(y+s*.16, -.04), (y+s*.16, .30), (y+s*.10, .35), (y-s*.06, .35), (y-s*.06, .30)][::s*-1], m, name="Hoop"), skin_([(y-s*.02, -.04), (y+s*.16, -.04)][::s], m, True, name="Hoop")]
        out += [bolt((x, y+s*.16, z), (0, s, 0), .026, .022) for x, z in arch(.13, 14)[1:-1]]
    roll = [(x*.86, F+.06, z-.42) for x, z in arch(0, 16)[4:-4]]
    out += [tube([(-2.1, F+.02, 2.56), (2.1, F+.02, 2.56)], .15, CORANGE, 16)]+[lathe("Strap", [(-.04, .155), (-.04, .17), (.04, .17), (.04, .155)], STRAP, 16, turn=RY, at=(x, F+.02, 2.56)) for x in (-1.5, -.5, .5, 1.5)]+[tube([(x, F+.02, 2.56), (x, F+.02, 2.56+.24)], .010, ROPE, 5) for x in (-1.5, -.5, .5, 1.5)]
    # The back wall with a round window.
    wall = arch(.02, 30)
    V = [(x, B+.04, z) for x, z in wall]
    c = Vector((0, B+.04, 1.62))
    W = [(c.x+.52*math.cos(math.pi*i/30), c.y, c.z+.52*math.sin(math.pi*i/30)) for i in range(31)]
    W2 = [(c.x-.52*math.cos(math.pi*i/20), c.y, c.z-.52*math.sin(math.pi*i/20)) for i in range(21)]
    V2 = [(wall[-1][0]+(wall[0][0]-wall[-1][0])*i/20, B+.04, wall[0][1]) for i in range(21)]
    for a, b in ((V, W), (V2, W2)):
        m = len(a)
        f = [(i, i+1, m+i+1, m+i) for i in range(m-1)]
        out += [bc.mesh("Back", a+b, f, CTEAL), bc.mesh("Back", [(x, y-.05, z) for x, y, z in a+b], [q[::-1] for q in f], CTEAL)]
    out += [to(lathe("Ring", [(-.12, .49), (-.12, .60), (.05, .62), (.09, .58), (.09, .50), (.04, .47)], ORANGE, 40, turn=RX), c, (0, 1, 0))]
    pane = b42.solid("Window", [to(lathe("Pane", [(.0, .50), (.05, .25), (.06, 0)], GLASS, 30, turn=RX), c, (0, 1, 0))])
    # Floor plates, two bays with a bumper each, a gutter of lamps.
    for i in range(4):
        for j in range(3):
            out.append(box(2*SHED_W/4-.05, SHED_D/3-.05, .06, MATT, .012, (-SHED_W+SHED_W/4+SHED_W/2*i, F+SHED_D/6+SHED_D/3*j, .05)))
    for s in (-1, 1):
        x = s*1.5
        out += [box(.06, SHED_D-.9, .012, ORANGE, .003, (x-1.12, -.1, .086)), box(.06, SHED_D-.9, .012, ORANGE, .003, (x+1.12, -.1, .086)), box(1.7, .22, .24, RUBBER, .08, (x, B-.55, .20)), box(1.74, .06, .10, ORANGE, .02, (x, B-.67, .20))]
        # Charger on the wall: a box, a coiled lead, a gun in its holster.
        q = Vector((s*(SHED_W-.42), .9, .85))
        t = Matrix.Translation(q) @ Matrix.Rotation(rad(-90 if s > 0 else 90), 4, "Z")
        w = [box(.46, .22, .80, WHITE, .04, (0, 0, .1)), box(.50, .26, .07, TEAL, .02, (0, 0, .52)), to(raised(.30, .22, .03, .03, "Base screen", .006), (0, -.10, .30)), box(.04, .02, .04, GREEN, .004, (-.10, -.12, .10)), box(.04, .02, .04, AMBER, .004, (-.02, -.12, .10)), box(.10, .12, .20, GUN, .02, (.14, -.16, .02)), tube([(-.12, -.10, -.22), (-.12, -.26, -.40), (.06, -.30, -.46), (.14, -.22, -.12)], .022, ORANGE, 7, smooth=2), box(.10, .10, .66, GUN, .02, (0, .02, -.52))]
        out += hang(w, m=t)
        # Lockers of odds and ends in the back corners.
        out += [box(.62, .50, .52, (TEAL, ORANGE)[s > 0], .05, (s*(SHED_W-.75), B-.45, .36)), box(.56, .46, .40, WHITE, .04, (s*(SHED_W-.72), B-.43, .84)), tube([(s*(SHED_W-.72)+.16*math.cos(a*.6), B-.43+.16*math.sin(a*.6), 1.08+.004*a) for a in range(32)], .024, ROPE if s < 0 else ORANGE, 6)]
    # Skis and a pole on the back wall, a tyre nobody needs.
    out += [box(.09, .03, 1.30, ORANGE, .012, (1.45+.13*k, B-.06, 1.30), Matrix.Rotation(.05, 3, "Y")) for k in range(2)]+[tube([(1.85, B-.10, .70), (1.80, B-.10, 1.98)], .014, STEEL, 7), move(lathe("Basket", [(-.01, .07), (.01, .07)], RUBBER, 12), 1.845, B-.10, .82)]
    out += [to(lathe("Tyre", [(-.09, .30), (-.10, .40), (-.05, .46), (.05, .46), (.10, .40), (.09, .30)], RUBBER, 28, turn=RX), (-1.55, B-.16, 1.45)), to(lathe("Rim", [(-.05, .30), (-.05, .10), (.02, .08), (.02, 0)], STEEL, 24, turn=RX), (-1.55, B-.16, 1.45))]
    # Ridge: a cable with three lamps.
    glow = []
    out.append(tube([(0, F+.2, SHED_H-.10), (0, -1.2, SHED_H-.20), (0, 0, SHED_H-.12), (0, 1.3, SHED_H-.20), (0, B-.2, SHED_H-.10)], .014, RUBBER, 6, smooth=2))
    for y in (-1.5, 0, 1.5):
        z = SHED_H-.24
        out.append(move(lathe("Shade", [(.10, .05), (.08, .10), (-.06, .27), (-.10, .28), (-.04, .25), (.06, .10)], ORANGE, 24), 0, y, z))
        glow.append(move(lathe("Bulb", [(-.05, .0), (-.05, .20)][::-1], LAMP, 20), 0, y, z))
    # Ropes, pegs, snow against the sides, ramp of plates in front, two lamps at the mouth.
    for s in (-1, 1):
        for y in (-1.67, 0, 1.67):
            a, b = Vector((s*(SHED_W*.86), y, SHED_H*.72)), Vector((s*(SHED_W+1.7), y, .05))
            out += [tube([a+Vector((s*.10, 0, .05)), b], .013, ROPE, 6), tube([a.lerp(b, .80), a.lerp(b, .88)], .034, ORANGE, 9), tube([(b.x, b.y, -.1), (b.x+s*.06, b.y, .24)], .026, STEEL, 8), heap((b.x, b.y, 0), .28, .24, .10, int(y*3)+s+30, SNOW, 12, 4)]
        out += [heap((s*(SHED_W+.35), .6, 0), .62, 1.9, .42, 40+s, SNOW, 26, 7), heap((s*(SHED_W+.3), -1.6, 0), .5, .9, .26, 44+s, SNOW, 20, 6)]
        out += [tube([(s*(SHED_W+.10), F-.25, 0), (s*(SHED_W+.10), F-.25, 1.7)], .030, GUN, 9), move(lathe("Cup", [(1.68, .06), (1.72, .09), (1.76, .09), (1.76, 0)], ORANGE, 16), s*(SHED_W+.10), F-.25)]
        glow.append(move(lathe("Lens", [(1.76, .075), (1.88, .07), (1.94, .03), (1.95, 0)], LAMP, 16), s*(SHED_W+.10), F-.25))
    out += [heap((0, B+.6, 0), 2.3, .55, .5, 47, SNOW, 30, 7), box(4.9, .62, .05, STEEL, .012, (0, F-.38, .035)), box(4.9, .06, .055, ORANGE, .01, (0, F-.70, .03))]
    shrunk("base_shed", K, [b42.solid("Shed", out), pane, b42.solid("Glow", glow)])


# ------------------------------------------------------------------ the lights round the landing place, metres of the game
RING, POST = 6.1, 8.6


def base_lights():
    out, lamps = [], [[], [], []]
    n = 18
    for k in range(n):
        a = 360*k/n
        m = Matrix.Rotation(rad(a), 4, "Z") @ Matrix.Translation((RING, 0, 0))
        w = [box(1.15, 1.52, .05, WHITE, .012, (0, 0, .035)), box(1.05, 1.40, .02, MATT, .006, (0, 0, .062)), box(.10, 1.40, .024, ORANGE if k % 2 else TEAL, .006, (.44, 0, .064)), box(.07, 1.40, .024, WHITE, .006, (-.46, 0, .064))]
        w += [bolt((x, y, .066), (0, 0, 1), .020, .014) for x in (-.36, .30) for y in (-.62, .62)]
        w += [lathe("Cup", [(.05, .14), (.075, .14), (.09, .11), (.09, .0)], GUN, 22, at=(0, 0, 0)), box(.16, .12, .06, GUN, .015, (0, .82, .035))]
        out += hang(w, m=m)
        lamps[k % 3] += hang([lathe("Lens", [(.088, .095), (.105, .08), (.115, .04), (.116, 0)], LAMP, 18)], m=m)
    out.append(tube([(at(RING+.04*math.sin(k*2.1), 360*k/72+10, .03)) for k in range(72)], .022, RUBBER, 6, True))
    heads = []
    for k in range(4):
        a = 45+90*k
        p = at(POST, a)
        out += [tube([(p.x, p.y, 0), (p.x, p.y, 2.5)], .035, WHITE, 11), tube([(p.x, p.y, 1.1), (p.x, p.y, 1.32)], .050, ORANGE, 12), move(lathe("Foot", [(0, .16), (.03, .17), (.06, .10), (.10, .05)], GUN, 18), p.x, p.y, 0), heap((p.x, p.y, 0), .34, .30, .12, k+3, SNOW, 14, 5)]
        for j in range(3):
            q = at(.42, a+120*j)
            out.append(tube([(p.x, p.y, .62), (p.x+q.x, p.y+q.y, .03)], .015, STEEL, 7))
        m = Matrix.Translation((p.x, p.y, 2.5)) @ Matrix.Rotation(rad(a+90), 4, "Z")      # -Y of the head looks at the middle
        m = Matrix.Translation((p.x, p.y, 2.5)) @ Matrix.Rotation(rad(a-90), 4, "Z")
        for s in (-1, 1):
            t = m @ Matrix.Translation((s*.20, -.04, .06)) @ Matrix.Rotation(.55, 4, "X")
            out += hang([box(.30, .14, .22, GUN, .02), box(.32, .16, .025, ORANGE, .008, (0, -.01, .12))]+[box(.014, .05, .20, STEEL, .003, (-.10+.05*i, .09, 0)) for i in range(5)], m=t)
            heads += hang([to(raised(.26, .18, .02, .02, LAMP, .005), (0, -.068, 0))], m=t)
        out += hang([box(.52, .05, .05, STEEL, .01)], m=m)
        out.append(tube([(p.x, p.y, .30), tuple(p*(1-.10)+Vector((0, 0, .04))), tuple(at(RING+.62, a+3, .03))], .018, RUBBER, 6, smooth=2))
    # A wind sock on the first post.
    p = at(POST, 45, 2.95)
    out += [tube([(p.x, p.y, 2.5), (p.x, p.y, 3.02)], .018, STEEL, 8), move(lathe("Cap", [(0, .03), (.03, .03), (.05, 0)], ORANGE, 10), p.x, p.y, 3.01)]
    sock = [tube([(.12*math.cos(a)*0+.10, .12*math.cos(a), .12*math.sin(a)) for a in [math.tau*i/20 for i in range(20)]], .010, STEEL, 6, True), tube([(0, 0, 0), (.10, .0, .12)], .007, STEEL, 5), tube([(0, 0, 0), (.10, 0, -.12)], .007, STEEL, 5)]
    for i in range(5):
        def cloth(u, v, i=i):
            t = (i+v)/5
            r = .12-.055*t
            return (.10+.85*t, r*math.cos(math.tau*u), r*math.sin(math.tau*u)-.05*t*t)
        for flip in (0, 1):
            sock.append(sheet((lambda u, v: cloth(1-u, v)) if flip else cloth, 16, 3, CORANGE if i % 2 == 0 else CREAM, True))
    export("base_lights", [b42.solid("Ring", out), b42.solid("Lamps0", lamps[0]), b42.solid("Lamps1", lamps[1]), b42.solid("Lamps2", lamps[2]), b42.solid("Heads", heads), node("Sock", hang(sock, tuple(p)), tuple(p))])


# ------------------------------------------------------------------ on the way
def lever(x=.44, z=-.30, d=1.24):
    return [to(raised(.22, .30, .03, .05, GUN, .008), (x, -d/2+.02, z)), tube([(x, -d/2-.03, z-.04), (x, -d/2-.13, z+.08)], .020, STEEL, 9), hang([lathe("Grip", [(-.05, .02), (-.04, .032), (.04, .032), (.05, .02)], ORANGE, 14)], m=Matrix.Translation((x, -d/2-.14, z+.09)) @ Matrix.Rotation(math.pi/2, 4, "Y"))[0]]


def base_melter_box():
    out = cage(1.24, 1.24, 1.10)
    rows = [(-.50, 0), (-.49, .14), (-.44, .24), (-.36, .29)]
    out += [lathe("Tank", rows+[(-x, r) for x, r in reversed(rows)], WHITE, 34, turn=RY, at=(0, .22, -.20))]+[lathe("Band", [(x-.03, .28), (x-.03, .31), (x+.03, .31), (x+.03, .28)], ORANGE, 34, turn=RY, at=(0, .22, -.20)) for x in (-.24, .24)]
    out += [box(.62, .50, .46, ORANGE, .05, (-.18, -.28, -.26)), to(raised(.36, .26, .05, .03, GUN, .01), (-.18, -.53, -.26)), box(.66, .54, .05, GUN, .02, (-.18, -.28, -.02)), hang([lathe("Funnel", [(0, .14), (.12, .18), (.36, .40), (.40, .42), (.42, .40), (.38, .37), (.12, .15)], STEEL, 34), lathe("Rim", [(.37, .405), (.40, .44), (.44, .44), (.45, .40)], TEAL, 34)], m=Matrix.Translation((.05, .0, .02)))[0]]
    out += hang([lathe("Rim", [(.37, .405), (.40, .44), (.44, .44), (.45, .40), (.42, .38)], TEAL, 34)], (.05, 0, .02))
    out += [move(coil((0, 0, 0), .20, .16, 5, .026, ORANGE), .05, 0, .28), tube([(.40, -.36, -.48), (.40, -.36, .30)], .055, GUN, 12), tube([(.40, -.20, -.48), (.40, -.20, .20)], .045, STEEL, 12)]
    for x in (-.40, .34):
        out += [box(.06, 1.14, .012, STRAP, .003, (x, 0, .50)), box(.06, .012, .94, STRAP, .003, (x, -.578, 0)), to(raised(.10, .10, .015, .03, STEEL, .006), (x, -.58, .26))]
    out_at("base_melter_box", .5, [b42.solid("Box", out), b42.solid("Lever", lever(.46))])


def base_shed_box():
    out = cage(1.24, 1.24, 1.10)
    def roll(u, v, r0, c, m):
        a, x = math.tau*u, -.52+1.04*v
        r = r0*(1+.16*abs(math.sin(math.pi*v*5))**.5)+.010*lump(math.cos(a), math.sin(a), x, 2.4, m)
        return (x, c[0]+r*math.cos(a), c[1]+r*math.sin(a))
    for i, (r0, c, m) in enumerate(((.215, (-.26, -.24), CTEAL), (.215, (.26, -.24), CREAM), (.215, (0, .20), CTEAL))):
        out.append(sheet(lambda u, v: roll(1-u, v, r0, c, i), 34, 34, m, True))
        for s in (-1, 1):
            out.append(tube([(s*.525, c[0]+(.03+.0019*k)*math.cos(k*.34), c[1]+(.03+.0019*k)*math.sin(k*.34)) for k in range(90)], .013, CORANGE if i != 1 else CTEAL, 6))
    for x in (-.30, .30):
        out += [box(.06, 1.14, .012, STRAP, .003, (x, 0, .50)), box(.06, .012, .94, STRAP, .003, (x, -.578, 0)), to(raised(.10, .10, .015, .03, STEEL, .006), (x, -.58, .20)), to(raised(.055, .05, .01, .045, ORANGE, .005), (x, -.58, .20))]
    out += [tube([(-.54, y, .44), (.54, y, .44)], .022, WHITE, 9) for y in (-.40, -.33, .33, .40)]+[box(.96, .05, .62, MATT, .01, (0, .54, -.06)), box(1.0, .04, .66, WHITE, .01, (0, .575, -.06))]
    out_at("base_shed_box", .5, [b42.solid("Box", out), b42.solid("Lever", lever())])


def base_lights_box():
    out = cage(1.24, 1.24, 1.10)
    for i in range(7):
        out += [box(1.02, .96, .045, WHITE, .01, (.012*(i % 2), .04, -.46+.075*i)), box(.94, .88, .012, MATT, .004, (.012*(i % 2), .04, -.434+.075*i)), box(.98, .05, .05, (ORANGE, TEAL)[i % 2], .008, (0, -.44, -.46+.075*i))]
    for i in range(4):
        y = -.33+.22*i
        out += [tube([(-.52, y, .16), (.52, y, .16)], .030, WHITE, 10), tube([(-.12, y, .16), (.10, y, .16)], .042, ORANGE, 11)]
        t = Matrix.Translation((-.36+.24*i, -.10+.08*(i % 2), .33)) @ Matrix.Rotation(.5, 4, "X")
        out += hang([box(.20, .12, .18, GUN, .015), to(raised(.16, .13, .015, .015, LAMP, .004), (0, -.058, 0))], m=t)
    out += [hang([sheet(lambda u, v: (.32*v, (.075-.03*v)*math.cos(-math.tau*u), (.075-.03*v)*math.sin(-math.tau*u)), 14, 4, CORANGE, True)], m=Matrix.Translation((-.05, .36, .40)) @ Matrix.Rotation(.5, 4, "Z"))[0], move(coil((0, 0, 0), .15, .10, 5, .020, RUBBER), .28, .34, .24)]
    for x in (-.30, .30):
        out += [box(.06, 1.14, .012, STRAP, .003, (x, 0, .50)), box(.06, .012, .94, STRAP, .003, (x, -.578, 0)), to(raised(.10, .10, .015, .03, STEEL, .006), (x, -.58, .26))]
    out_at("base_lights_box", .5, [b42.solid("Box", out), b42.solid("Lever", lever())])


# ------------------------------------------------------------------ in the dome
def base_decor():
    """Each stands or hangs at the origin; -Y looks into the room."""
    shelf = hang(corner(), (0, 0, -.92))
    frame = [box(.62, .035, .05, WOOD, .010, (0, 0, .40)), box(.62, .035, .05, WOOD, .010, (0, 0, -.40)), box(.05, .035, .84, WOOD, .010, (-.285, 0, 0)), box(.05, .035, .84, WOOD, .010, (.285, 0, 0)), box(.56, .012, .78, DARK, .003, (0, .012, 0))]+[to(lathe("Tack", [(.015, .022), (.028, .018), (.032, 0)], ORANGE, 10, turn=RX), (x, 0, z)) for x in (-.285, .285) for z in (-.40, .40)]
    def pot(m, r=.15):
        return [lathe("Pot", [(0, 0), (0, r*.78), (.02, r*.84), (.22, r), (.25, r*1.08), (.29, r*1.08), (.29, r*.92), (.24, r*.88), (.24, 0)], m, 28), lathe("Saucer", [(0, 0), (0, r*1.1), (.03, r*1.25), (.03, r*1.1), (.012, r)], WHITE, 26)]
    g = random.Random(4)
    fern = pot(ORANGE)
    for k in range(15):
        a, l, h = k*2.4, g.uniform(.24, .42), g.uniform(.34, .72)
        d = Vector((math.cos(a), math.sin(a), 0))
        side = Vector((-math.sin(a), math.cos(a), 0))
        def leaf(u, v, a=a, l=l, h=h, d=d, side=side):
            w = .050*math.sin(math.pi*min(1, .08+v*.92))**.7
            return Vector((0, 0, .24))+d*(l*v**1.2)+Vector((0, 0, h*math.sin(v*2.2)))+side*(u-.5)*2*w+Vector((0, 0, .02*abs(u-.5)))
        fern += [sheet(leaf, 2, 8, "Leaf"), sheet(lambda u, v, f=leaf: f(1-u, v), 2, 8, "Leaf")]
    rock = pot(TEAL)
    for k in range(6):
        a, h, r = k*1.05, (.62, .36, .44, .30, .40, .26)[k], (.075, .05, .055, .045, .05, .04)[k]
        m = Matrix.Translation((0 if k == 0 else .07*math.cos(a*1.2), 0 if k == 0 else .07*math.sin(a*1.2), .22)) @ Matrix.Rotation(0 if k == 0 else .38, 4, Vector((-math.sin(a*1.2), math.cos(a*1.2), 0)))
        rock += hang([lathe("Crystal", [(0, r*.8), (h*.72, r), (h, r*.12), (h, 0)], ICE, 6)], m=m)
    cactus = pot(CREAM)
    for x, z0, z1, r, bend in ((0, .24, .86, .095, 0), (1, .46, .72, .055, .17), (-1, .38, .60, .050, .15)):
        def body(u, v, x=x, z0=z0, z1=z1, r=r, bend=bend):
            a = math.tau*u
            t = min(1., v*1.0)
            rr = r*(1+.10*math.cos(8*a))*(1 if t < .82 else math.sqrt(max(0, 1-((t-.82)/.18)**2)))
            return (x*bend*(1 if x else 0)+rr*math.cos(a), rr*math.sin(a), z0+(z1-z0)*t)
        cactus.append(sheet(body, 32, 14, "Leaf", True))
        if x:
            cactus.append(tube([(0, 0, z0+.06), (x*bend*.6, 0, z0-.01), (x*bend, 0, z0+.04)], r*.82, "Leaf", 12, smooth=2))
    cactus.append(move(lathe("Flower", [(0, .02), (.03, .055), (.05, .05), (.03, .015), (.05, 0)], CORANGE, 12), 0, 0, .855))
    shrunk("base_decor", K, [b42.solid("Shelf", shelf), b42.solid("Frame", frame), b42.solid("Plant0", fern), b42.solid("Plant1", rock), b42.solid("Plant2", cactus)])


def posters():
    """Six pictures for the frames, 352 x 480 each, side by side in one file."""
    from PIL import Image, ImageDraw, ImageFilter
    W, H, S = 352, 480, 3
    sheet_ = Image.new("RGB", (W*6, H))
    INK, CR, TE, OR, YE, NIGHT, ICEC, PINK = "#22303a", "#f1e4cc", "#1f8f86", "#e8622c", "#f3b63f", "#1b2942", "#a9cfe4", "#d98aa8"
    def page(bg):
        im = Image.new("RGB", (W*S, H*S), bg)
        return im, ImageDraw.Draw(im)
    def P(*a): return [v*S for v in a]
    def chub(d, x, y, r, turn=0):
        """An egg in a suit seen from far away."""
        from math import cos, sin
        def q(px, py): return ((x+px*cos(turn)-py*sin(turn))*S, (y+px*sin(turn)+py*cos(turn))*S)
        def blob(px, py, rr, c): u, v = q(px, py); d.ellipse([u-rr*S, v-rr*S, u+rr*S, v+rr*S], fill=c)
        for s in (-1, 1): blob(s*r*.45, r*1.05, r*.30, OR); blob(s*r*.98, r*.35, r*.26, YE)
        blob(0, r*.30, r*.92, TE); blob(0, -r*.45, r*.80, "#dfeef2"); blob(0, -r*.45, r*.66, YE)
        for s in (-1, 1): blob(s*r*.24, -r*.50, r*.09, INK)
    def stars(d, n, seed, top=1.):
        g = random.Random(seed)
        for _ in range(n):
            x, y, r = g.uniform(8, W-8), g.uniform(8, H*top), g.choice((.8, 1.2, 2))
            d.ellipse(P(x-r, y-r, x+r, y+r), fill="#f6eed8")
    out = []
    # 1: a rocket over the ice moon.
    im, d = page(NIGHT); stars(d, 60, 1)
    d.ellipse(P(-90, 250, 442, 782), fill=ICEC); d.ellipse(P(-60, 290, 380, 760), fill="#c3deec")
    for x, y, r in ((90, 340, 26), (220, 400, 34), (150, 440, 16), (290, 350, 14)): d.ellipse(P(x-r, y-r*.6, x+r, y+r*.6), fill="#93bcd4")
    d.polygon(P(176, 60, 214, 130, 214, 235, 138, 235, 138, 130), fill=CR); d.pieslice(P(138, 48, 214, 200), 180, 360, fill=OR); d.ellipse(P(158, 128, 194, 164), fill=TE); d.ellipse(P(165, 135, 187, 157), fill=ICEC)
    d.polygon(P(138, 190, 104, 250, 138, 240), fill=TE); d.polygon(P(214, 190, 248, 250, 214, 240), fill=TE); d.polygon(P(150, 238, 202, 238, 176, 316), fill=YE); d.polygon(P(162, 238, 190, 238, 176, 286), fill=CR); out.append(im)
    # 2: a hen with a helmet.
    im, d = page(YE); d.ellipse(P(26, 60, 326, 360), fill="#f7cf73")
    d.ellipse(P(92, 220, 262, 400), fill=CR); d.polygon(P(236, 280, 306, 210, 282, 350), fill=CR); d.ellipse(P(116, 110, 232, 250), fill=CR); d.ellipse(P(130, 270, 220, 360), fill="#e2d2b2")
    for x in (146, 170, 194): d.ellipse(P(x-14, 92, x+16, 130), fill=OR)
    d.ellipse(P(150, 160, 164, 174), fill=INK); d.polygon(P(116, 178, 84, 192, 118, 204), fill=OR); d.ellipse(P(108, 202, 128, 232), fill=OR)
    d.ellipse(P(70, 76, 270, 276), outline="#ffffff", width=7*S); d.arc(P(88, 94, 252, 258), 200, 250, fill="#ffffff", width=9*S); d.rounded_rectangle(P(104, 258, 236, 284), 12*S, fill=TE)
    for x in (150, 200): d.line(P(x, 396, x, 440), fill=OR, width=7*S); d.line(P(x-16, 442, x+16, 442), fill=OR, width=7*S)
    out.append(im)
    # 3: the kettle.
    im, d = page(TE); d.rectangle(P(0, 350, 352, 480), fill="#17665f")
    d.rounded_rectangle(P(90, 210, 262, 372), 60*S, fill=OR); d.rectangle(P(90, 300, 262, 350), fill=OR); d.rounded_rectangle(P(84, 340, 268, 372), 14*S, fill="#b8471b"); d.ellipse(P(150, 186, 202, 216), fill=INK); d.arc(P(96, 120, 256, 290), 190, 350, fill=INK, width=11*S); d.polygon(P(250, 280, 312, 214, 322, 230, 262, 326), fill=OR); d.ellipse(P(112, 236, 142, 296), fill="#f28d60")
    for k in range(3): d.arc(P(262+k*8, 60+k*46, 322+k*4, 118+k*46), 90 if k % 2 else -90, 270 if k % 2 else 90, fill=CR, width=9*S)
    out.append(im)
    # 4: the wind takes one along.
    im, d = page(CR)
    for k in range(9): d.arc(P(-60+k*14, 60+k*44, 300+k*9, 130+k*44), 200, 330, fill=(ICEC, "#cfe0e4")[k % 2], width=8*S)
    d.rectangle(P(44, 150, 52, 440), fill=INK); d.polygon(P(52, 150, 180, 172, 180, 196, 52, 206), fill=OR); d.polygon(P(92, 157, 126, 163, 126, 201, 92, 204), fill="#ffffff"); d.rectangle(P(0, 432, 352, 480), fill="#c9dbe4"); chub(d, 238, 290, 44, .9); out.append(im)
    # 5: crystals at night.
    im, d = page("#2b2350"); stars(d, 40, 5, .5); d.ellipse(P(214, 40, 290, 116), fill="#5fb3a6"); d.ellipse(P(226, 58, 262, 84), fill="#e9dfb0")
    for x, w, h, a, b in ((70, 34, 190, "#7d6be0", "#a596ff"), (150, 46, 300, "#5fd3e8", "#b0f1fa"), (232, 40, 220, "#c673d8", "#eba6f2"), (292, 26, 140, "#5fd3e8", "#b0f1fa"), (28, 22, 110, "#c673d8", "#eba6f2")):
        d.polygon(P(x-w/2, 440, x-w/2, 440-h*.75, x, 440-h, x+w/2, 440-h*.75, x+w/2, 440), fill=a); d.polygon(P(x-w/2, 440, x-w/2, 440-h*.75, x, 440-h, x-w*.08, 440), fill=b)
    d.rectangle(P(0, 432, 352, 480), fill="#cfc6ee"); out.append(im)
    # 6: home.
    im, d = page("#f0b28a"); d.ellipse(P(96, 70, 256, 230), fill="#f7d9a8"); d.polygon(P(0, 300, 90, 240, 190, 300, 290, 220, 352, 270, 352, 480, 0, 480), fill="#8fb4cc"); d.rectangle(P(0, 350, 352, 480), fill="#e4eef3")
    d.pieslice(P(66, 220, 286, 500), 180, 360, fill=TE); d.pieslice(P(66, 220, 286, 440), 200, 340, fill=CR); d.rectangle(P(66, 330, 286, 362), fill=TE); d.ellipse(P(100, 280, 156, 336), fill=OR); d.ellipse(P(107, 287, 149, 329), fill=YE); d.rounded_rectangle(P(196, 292, 246, 364), 14*S, fill=OR); d.rounded_rectangle(P(203, 300, 239, 364), 10*S, fill=CR); d.line(P(176, 222, 176, 180), fill=INK, width=4*S); d.polygon(P(176, 180, 210, 190, 176, 202), fill=OR); chub(d, 300, 380, 20); out.append(im)
    g = random.Random(9)
    for i, im in enumerate(out):
        d = ImageDraw.Draw(im)
        d.rectangle([0, 0, W*S-1, H*S-1], outline="#efe6d2", width=11*S)
        sheet_.paste(im.resize((W, H), Image.LANCZOS), (i*W, 0))
    grain = Image.effect_noise(sheet_.size, 9).convert("L")
    sheet_ = Image.blend(sheet_, Image.merge("RGB", [grain]*3), .05)
    path = bp.TEXTURES/"base_posters.webp"
    sheet_.save(path, quality=90)
    print("POSTERS", path)


def frosted(ctx, P, N):
    """Snow outside; under the tent of the shed there is none."""
    import numpy as np
    k47.PART = ""
    before = ctx["color"].copy(), ctx["rough"].copy(), ctx["metal"].copy(), ctx["height"].copy()
    k47.cold(ctx, P, N)
    if PART == "base_shed":
        q = P/K
        inside = (np.abs(q[:, 1]) < SHED_D/2+.02) & (np.maximum(0, np.abs(q[:, 0])/(SHED_W+.05))**3.2+(np.maximum(0, q[:, 2])/(SHED_H+.05))**2.5 < 1)
        snow = np.isin(ctx["ids"], [i for i, n in enumerate(ctx["names"]) if n.rstrip("~") == SNOW])
        inside &= ~snow
        for key, old in zip(("color", "rough", "metal", "height"), before):
            ctx[key][inside] = old[inside]


PART = ""
ALL = ["base_melter", "base_shed", "base_lights", "base_melter_box", "base_shed_box", "base_lights_box", "base_decor", "posters"]
if __name__ == "__main__":
    bp.RECIPES["Leaf"] = dict(color="#3f8a4c", rough=.62, metal=0, chips=0, grime=.25, tone=.35)
    for PART in [a for a in sys.argv[1:] if not a.startswith("-")] or ALL:
        if PART == "posters":
            posters()
            continue
        if "--bake" in sys.argv:
            for q in bp.RECIPES.values():
                q["chips"] = min(q.get("chips", 0), .28)
            bp.outdoors = lambda ctx, P, N: None
            if PART.endswith("box") or PART == "base_decor":
                bp.REACH[PART] = (.12, .0016)
                bp.FINE[PART] = dict(gap=.0016, lift=.0024)
                bp.strip_hidden = lambda objects: (sum(len(o.data.polygons) for o in objects), 0)
                bp.bake(PART, 1024, bp.MODELS, 24)
            else:
                bp.EXTRA[PART] = frosted
                bp.REACH[PART] = (.45, .006)
                bp.bake(PART, 2048, bp.MODELS/"sites", 16)
            continue
        bpy.ops.wm.read_factory_settings(use_empty=True)
        b42.materials()
        for name, colour in (("Base screen", (.02, .30, .26, 1)), (ICE, (.35, .72, .95, 1))):
            m = bpy.data.materials.new(name)
            m.use_nodes = True
            m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = colour
            bc.MATS[name] = m
        globals()[PART]()
