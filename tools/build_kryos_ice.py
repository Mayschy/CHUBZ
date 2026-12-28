"""Looking for ice on Kryos (v0.0.45): the scanner in the hands, the drill folded and standing, its cable end, the block it
brings up and the flag that marks a place.

    python3 tools/build_kryos_ice.py [ice_scanner] [ice_drill_box] [ice_drill] [ice_plug] [ice_core] [ice_mark] [--bake]
Metres of the game. Blender +Y is -Z of the game (away from whoever carries it). No lettering anywhere.
"""
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
from mathutils import Matrix
import bake_parts as bp
import build_parts42 as b42
import build_chubz as bc
from build_chubz import move
from build_parts42 import RX, box, export, empty
from build_parts43 import lathe, tube, bolt, coil, clipped
from build_kryos45 import WHITE, TEAL, ORANGE, GUN, STEEL, RUBBER, STRAP, GREEN, AMBER

RY = Matrix.Rotation(math.pi/2, 3, "Y")
ICE, BAR = "LED ice", "LED bar"
rad = math.radians


def turned(o, m, at=(0, 0, 0)):
    o.data.transform(m.to_4x4())
    return move(o, *at)


def rot(deg, axis="X"):
    return Matrix.Rotation(rad(deg), 3, axis)


def polar(r, deg, z=0.):
    return r*math.cos(rad(deg)), r*math.sin(rad(deg)), z


# ------------------------------------------------------------------ the scanner
def ice_scanner():
    """A ground radar carried by two grips: horn in front and below, a hooded screen on top, the battery behind."""
    out = [box(.260, .230, .110, WHITE, .022, (0, -.010, 0)), box(.268, .150, .050, ORANGE, .012, (0, -.010, -.034)), box(.200, .245, .030, GUN, .008, (0, -.010, .046))]
    # The screen in its hood, tilted to the eyes.
    t = rot(-38)
    out += [turned(box(.206, .020, .118, GUN, .010), rot(52-90+8), (0, -.080, .098))]
    for s in (-1, 1):
        out += [turned(box(.012, .070, .110, GUN, .005), rot(-30), (s*.106, -.098, .112))]
        # Grips: a bar on two brackets each, rubber where the hand is.
        out += [box(.070, .030, .026, STEEL, .006, (s*.160, .050, .000)), box(.070, .030, .026, STEEL, .006, (s*.160, -.075, .000)), tube([(s*.196, .085, 0), (s*.196, -.110, 0)], .013, STEEL, 10),
                turned(lathe("Grip", [(-.060, .018), (-.054, .022), (-.030, .020), (-.006, .0225), (.018, .020), (.042, .0225), (.056, .022), (.062, .017)], RUBBER, 14), RX, (s*.196, -.012, 0))]
        out += [bolt((s*.1305, y, .026), (s, 0, 0), .006, .005) for y in (-.085, .065)]
        for k in range(5):
            out.append(box(.006, .070, .007, GUN, .002, (s*.131, -.010, -.050+k*.0105)))
    out.append(turned(box(.206, .078, .010, GUN, .004), rot(-22), (0, -.098, .164)))
    # Neck and horn: it looks down and ahead.
    out += [tube([(0, .095, .020), (0, .150, .012), (0, .182, -.028)], .030, GUN, 12, smooth=2), coil((0, .092, .020), .036, .028, 3, .005, STEEL, "Y")]
    horn = lathe("Horn", [(-.100, .128), (-.104, .122), (-.086, .112), (-.050, .060), (-.018, .040), (.010, .036), (.012, .034)], ORANGE, 28)
    cup = lathe("Cup", [(-.098, .120), (-.080, .106), (-.050, .055), (-.030, .036)][::-1], GUN, 28)
    tip = lathe("Feed", [(-.108, .0), (-.106, .016), (-.090, .020), (-.040, .012)], STEEL, 14)
    rim = tube([(.1265*math.cos(a), .1265*math.sin(a), -.102) for a in [math.tau*i/28 for i in range(28)]], .0055, RUBBER, 6, True)
    ribs = [turned(box(.006, .052, .056, WHITE, .002, (0, .066, -.040)), Matrix.Rotation(math.tau*k/6, 3, "Z")) for k in range(6)]
    for o in [horn, cup, tip, rim]+ribs:
        out.append(turned(o, rot(28), (0, .196, -.046)))
    # Battery with a strap, the whip aerial, the cable from one to the other.
    out += [box(.150, .040, .076, TEAL, .010, (0, -.140, -.012)), box(.020, .046, .082, STRAP, .003, (-.048, -.140, -.012)), box(.020, .046, .082, STRAP, .003, (.048, -.140, -.012)), box(.030, .010, .014, STEEL, .003, (0, -.162, .020))]
    out += [move(lathe("Foot", [(0, .013), (.012, .013), (.016, .008), (.034, .007), (.036, 0)], GUN, 12), .096, .070, .060), tube([(.096, .070, .090), (.100, .062, .200), (.112, .040, .300)], .0028, RUBBER, 6, smooth=2), move(lathe("Ball", [(-.008, 0), (-.005, .007), (.005, .007), (.008, 0)], ORANGE, 10), .112, .040, .303)]
    out.append(clipped_line([(-.060, -.150, .030), (-.112, -.090, .066), (-.108, .030, .066), (-.040, .110, .052), (0, .150, .044)], .0055))
    parts = [b42.solid("Scanner", out)]
    # Nine bars from the left to the right, the game lights them one after another.
    for k in range(9):
        h = .018+.0066*k
        b = box(.0150, .004, h, BAR, .002, (-.080+.020*k, 0, h/2-.040))
        parts.append(b42.solid("Bar%d" % k, [turned(b, rot(-30), (0, -.0925, .1045))]))
    parts.append(b42.solid("Eye", [move(lathe("Eye", [(0, .010), (.006, .010), (.012, .005), (.013, 0)], AMBER, 12), -.094, .072, .061)]))
    export("ice_scanner", parts)


def clipped_line(points, r):
    return tube(points, r, RUBBER, 7, smooth=3)


# ------------------------------------------------------------------ the drill
def helix(r, z0, z1, turns, core, material):
    """Auger: a flight wound round a core, thin at the rim."""
    n = int(turns*18)
    v, f = [], []
    for i in range(n+1):
        a, z = math.tau*turns*i/n, z1+(z0-z1)*i/n
        c, s = math.cos(a), math.sin(a)
        v += [(core*.8*c, core*.8*s, z+.010), (r*c, r*s, z+.003), (r*c, r*s, z-.003), (core*.8*c, core*.8*s, z-.010)]
    for i in range(n):
        for k in range(4):
            f.append((i*4+k, i*4+(k+1) % 4, i*4+4+(k+1) % 4, i*4+4+k))
    f += [(3, 2, 1, 0), tuple(n*4+k for k in range(4))]
    o = bc.mesh("Auger", v, f, material)
    bc.weld(o)
    return o


def motor(z):
    """Drive head around the axis, its foot at z."""
    out = [move(lathe("Can", [(0, .105), (.012, .118), (.190, .118), (.205, .104), (.225, .060), (.228, 0)], ORANGE, 30), 0, 0, z+.055), move(lathe("Gear", [(0, .052), (.004, .092), (.050, .098), (.058, .090)], GUN, 24), 0, 0, z)]
    for k in range(14):
        out.append(turned(box(.014, .007, .120, GUN, .002, (.122, 0, z+.150)), Matrix.Rotation(math.tau*k/14, 3, "Z")))
    out += [tube([(.119*math.cos(a), .119*math.sin(a), z+.076) for a in [math.tau*i/30 for i in range(30)]], .0065, STEEL, 6, True)]
    return out


def ice_drill():
    """Three legs, a lattice mast, the head that runs down it and the chute where the block comes out (towards -Y)."""
    out = []
    top = 2.36
    # Mast: two rails behind the auger with rungs between them, a crown with a pulley.
    for s in (-1, 1):
        out += [box(.050, .042, 2.05, WHITE, .008, (s*.155, .150, 1.330)), box(.016, .018, 1.98, STEEL, .003, (s*.155, .122, 1.330))]
        for k in range(8):
            out.append(tube([(s*.135, .150, .42+.25*k), (-s*.135, .150, .62+.25*k)] if k < 7 else [(s*.135, .150, 2.27), (-s*.135, .150, 2.27)], .010, GUN, 7))
    out += [box(.400, .120, .060, ORANGE, .014, (0, .130, top)), box(.120, .260, .046, GUN, .010, (0, .040, top+.030)), turned(lathe("Wheel", [(-.016, .050), (-.012, .056), (0, .046), (.012, .056), (.016, .050)], STEEL, 22), RY, (0, -.040, top+.075))]
    out += [tube([(0, -.095, top+.070), (0, -.095, top-.10)], .006, RUBBER, 6), tube([(0, .010, top+.115), (0, .130, top+.080), (0, .176, 2.1), (0, .182, .62)], .006, RUBBER, 6, smooth=2)]
    # The table the auger goes through, its box of works behind, winch and socket on it.
    out += [move(lathe("Table", [(0, .150), (0, .290), (.012, .302), (.052, .302), (.064, .290), (.064, .150)], WHITE, 40), 0, 0, .330), tube([(.297*math.cos(a), .297*math.sin(a), .362) for a in [math.tau*i/40 for i in range(40)]], .012, ORANGE, 8, True)]
    out += [box(.420, .220, .300, TEAL, .022, (0, .290, .520)), box(.430, .160, .030, GUN, .008, (0, .290, .668)), box(.300, .016, .200, GUN, .008, (0, .402, .530))]
    for k in range(6):
        out.append(box(.250, .012, .010, STEEL, .002, (0, .412, .452+.030*k)))
    out += [turned(lathe("Drum", [(-.075, .062), (-.068, .062), (-.066, .040), (.066, .040), (.068, .062), (.075, .062)], GUN, 20), RY, (0, .215, .735)), turned(coil((0, 0, -.060), .046, .120, 9, .006, RUBBER), RY, (0, .215, .735))]
    for s in (-1, 1):
        out += [box(.016, .070, .110, STEEL, .004, (s*.088, .215, .722)), bolt((s*.212, .220, .610), (s, 0, 0), .010, .007), bolt((s*.212, .360, .610), (s, 0, 0), .010, .007), bolt((s*.212, .220, .430), (s, 0, 0), .010, .007), bolt((s*.212, .360, .430), (s, 0, 0), .010, .007)]
    out += [turned(lathe("Socket", [(0, .052), (.016, .052), (.022, .044), (.024, .032), (.008, .030), (.008, 0)], ORANGE, 22), RY, (.208, .290, .520))]
    # Legs: a tube in a tube, a pad with spikes, braces to the mast.
    for deg in (90, 215, 325):
        a, b = polar(.255, deg, .400), polar(.560, deg, .215)
        c = polar(.860, deg, .055)
        out += [tube([a, b], .036, WHITE, 12), tube([b, c], .025, STEEL, 12), tube([[a[i]+(b[i]-a[i])*t for i in range(3)] for t in (.86, 1.02)], .043, ORANGE, 14)]
        out += [move(lathe("Pad", [(0, .105), (.012, .112), (.026, .104), (.036, .050), (.066, .038), (.070, 0)], GUN, 22), c[0], c[1], 0), move(lathe("Ankle", [(-.030, .0), (-.022, .030), (.016, .036), (.030, .020), (.034, 0)], ORANGE, 14), *c)]
        for k in (-1, 1):
            p = polar(.302, deg+k*16, .365)
            out.append(tube([p, polar(.500, deg+k*3, .250)], .012, GUN, 7))
        out += [turned(box(.070, .110, .050, GUN, .010), Matrix.Rotation(rad(deg-90), 3, "Z"), polar(.285, deg, .392))]
    # The chute on the open side.
    out += [turned(box(.330, .330, .016, STEEL, .005), rot(24), (0, -.420, .235))]
    for s in (-1, 1):
        out += [turned(box(.018, .340, .080, ORANGE, .005), rot(24), (s*.170, -.418, .270)), tube([(s*.120, -.500, .200), (s*.120, -.500, .010)], .014, GUN, 8), move(lathe("Shoe", [(0, .036), (.010, .036), (.016, .018)], GUN, 12), s*.120, -.500, 0)]
    out += [clipped_line([(.190, .300, .665), (.200, .200, .800), (.182, .155, 1.10), (.186, .152, 1.60), (.170, .150, 2.10), (.100, .100, 2.30)], .009)]
    parts = [b42.solid("Drill", out)]
    # What moves: the head on its rails (origin at the foot of the gear), the auger in it (turns round Z).
    head = empty("Head", (0, 0, 1.72))
    works = motor(0.0)
    for s in (-1, 1):
        works += [box(.070, .120, .110, GUN, .010, (s*.130, .092, .110)), box(.030, .044, .150, STEEL, .005, (s*.155, .118, .110))]
    works += [box(.160, .030, .060, ORANGE, .008, (0, .130, .110)), tube([(0, -.095, .10), (0, -.095, .20)], .010, STEEL, 7), tube([(.075*math.cos(a), 0, .285+.030*math.sin(a)) for a in [math.pi*i/8 for i in range(9)]], .010, STEEL, 7)]
    w = b42.solid("Head_works", works)
    w.parent = head
    turn = empty("Turn", (0, 0, 0))
    turn.parent = head
    au = [helix(.128, -1.26, -.10, 6.5, .030, STEEL), move(lathe("Core", [(-1.30, .022), (-1.28, .030), (.02, .030), (.02, 0)], GUN, 14), 0, 0, 0), move(lathe("Tip", [(-1.42, 0), (-1.40, .012), (-1.30, .048), (-1.27, .050), (-1.25, .030)], ORANGE, 12), 0, 0, 0)]
    for k in range(3):
        au.append(turned(box(.090, .016, .050, STEEL, .003, (.070, 0, -1.265)), Matrix.Rotation(math.tau*k/3, 3, "Z")))
    a = b42.solid("Auger", au)
    a.parent = turn
    lamp = b42.solid("Lamp", [move(lathe("Lens", [(0, .034), (.010, .038), (.052, .034), (.064, .020), (.068, 0)], AMBER, 16), -.140, .130, top+.030)])
    parts += [head, w, turn, a, lamp, empty("SocketAt", (.232, .290, .520)), empty("Mouth", (0, -.60, .30))]
    bpy.context.view_layer.update()
    export("ice_drill", parts)


def ice_drill_box():
    """The same drill folded into a crate of .62 m: legs along the edges, the head in the middle, the auger in pieces."""
    w = .305
    out = [box(.596, .596, .046, GUN, .012, (0, 0, -.282)), box(.560, .560, .016, STEEL, .005, (0, 0, -.250))]
    for x in (-1, 1):
        for y in (-1, 1):
            out += [tube([(x*(w-.034), y*(w-.034), -.262), (x*(w-.034), y*(w-.034), .262)], .026, WHITE, 12), box(.074, .074, .062, ORANGE, .014, (x*(w-.036), y*(w-.036), .276)), box(.074, .074, .062, ORANGE, .014, (x*(w-.036), y*(w-.036), -.276))]
    for s in (-1, 1):
        for z in (.281, -.120):
            out += [box(.470, .026, .036, TEAL, .006, (0, s*(w-.030), z)), box(.026, .470, .036, TEAL, .006, (s*(w-.030), 0, z))]
        # Carrying bars where the hands go.
        out += [tube([(s*(w-.030), -.110, .110), (s*(w+.002), -.100, .110), (s*(w+.002), .100, .110), (s*(w-.030), .110, .110)], .015, RUBBER, 9, smooth=1), box(.024, .300, .050, WHITE, .006, (s*(w-.034), 0, .110))]
        # Legs with their pads, lashed on both sides.
        out += [tube([(s*.170, -.215, -.205), (s*.170, .215, -.205)], .034, WHITE, 12), tube([(s*.170, -.215, -.130), (s*.170, .215, -.130)], .024, STEEL, 12), turned(lathe("Pad", [(0, .062), (.012, .066), (.022, .058), (.028, .024), (.034, 0)], GUN, 18), RX, (s*.170, -.212, -.170))]
        out += [box(.090, .022, .172, STRAP, .004, (s*.170, y, -.166)) for y in (-.095, .105)]
    out += [o for o in motor(-.235)]
    # Three lengths of auger standing in a rack at the back, tips up.
    for k in (-1, 0, 1):
        out += [move(helix(.058, -.205, .205, 4.0, .014, STEEL), k*.142, .185, .010), move(lathe("Core", [(-.235, .014), (.225, .014), (.245, .006), (.247, 0)], GUN if k else ORANGE, 10), k*.142, .185, .010)]
    out += [box(.460, .030, .024, ORANGE, .006, (0, .185, .150)), move(coil((0, 0, 0), .072, .070, 6, .010, RUBBER), 0, -.185, -.235), box(.036, .160, .012, STRAP, .003, (0, -.185, -.152))]
    export("ice_drill_box", [b42.solid("Box", out), b42.solid("Lamp", [move(lathe("Lens", [(0, .015), (.010, .015), (.018, .006), (.019, 0)], AMBER, 12), 0, 0, .046)])])


# ------------------------------------------------------------------ small things
def ice_plug():
    """The end of the cable. It lies along Y, the contacts look to +Y, the origin is where the hands hold it."""
    out = [turned(lathe("Plug", [(-.130, .014), (-.120, .022), (-.060, .026), (-.052, .040), (-.030, .044), (.030, .044), (.040, .050), (.066, .050), (.070, .044), (.072, .034), (.100, .034), (.104, .028), (.105, 0)], ORANGE, 22), rot(-90))]
    out += [turned(lathe("Collar", [(-.026, .046), (-.020, .050), (.020, .050), (.026, .046)], RUBBER, 22), rot(-90))]
    out += [turned(lathe("Pin", [(.098, .007), (.126, .007), (.130, .004), (.131, 0)], STEEL, 8), rot(-90), (x, 0, z)) for x, z in ((.014, .010), (-.014, .010), (0, -.014))]
    for s in (-1, 1):
        out.append(tube([(s*.040, -.030, 0), (s*.098, -.022, 0), (s*.098, .030, 0), (s*.042, .038, 0)], .010, STEEL, 8, smooth=1))
    export("ice_plug", [b42.solid("Plug", out)])


def ice_core():
    """A cylinder of old blue ice in a light frame, .5 m."""
    w = .235
    out = []
    for z in (-1, 1):
        out += [move(lathe("Dish", [(0, .150), (0, .205), (.010, .214), (.030, .214), (.040, .200), (.040, .160)], WHITE, 32), 0, 0, -.250 if z < 0 else .210), box(.120, .120, .012, STEEL, .004, (0, 0, z*.2435))]
        for x in (-1, 1):
            out.append(turned(box(.500, .040, .024-.004*x, GUN, .006), Matrix.Rotation(rad(45*x), 3, "Z"), (0, 0, z*(.232+.0045*x))))
    for x in (-1, 1):
        for y in (-1, 1):
            out += [tube([(x*.176, y*.176, -.235), (x*.176, y*.176, .235)], .013, STEEL, 9), box(.056, .056, .040, ORANGE, .010, (x*.182, y*.182, .226)), box(.056, .056, .040, ORANGE, .010, (x*.182, y*.182, -.226))]
        out.append(tube([(x*.190, -.085, .060), (x*(w+.012), -.075, .060), (x*(w+.012), .075, .060), (x*.190, .085, .060)], .013, RUBBER, 9, smooth=1))
        out.append(tube([(x*.176, -.176, .060), (x*.190, 0, .060), (x*.176, .176, .060)], .009, STEEL, 7))
    ice = [lathe("Ice", [(-.205, .0), (-.205, .150), (-.190, .160), (-.110, .157), (-.100, .161), (.020, .158), (.030, .162), (.120, .157), (.190, .160), (.205, .148), (.205, 0)], ICE, 26)]
    export("ice_core", [b42.solid("Frame", out), b42.solid("Ice", ice)])


def ice_mark():
    """Planted where the scanner found something."""
    out = [move(lathe("Spike", [(-.10, 0), (0, .014), (.012, .060), (.024, .064), (.034, .030), (.060, .016)], GUN, 16), 0, 0, 0), tube([(0, 0, .03), (0, 0, 1.05)], .011, WHITE, 10)]
    out += [move(lathe("Band", [(-.05, .0112), (-.048, .0135), (.048, .0135), (.05, .0112)], ORANGE, 12), 0, 0, z) for z in (.30, .55, .80)]
    out += [box(.012, .210, .130, ORANGE, .004, (0, .116, .960)), box(.016, .020, .150, STEEL, .003, (0, .014, .960))]
    for a in (30, 150, 270):
        out.append(tube([(0, 0, .20), polar(.110, a, .012)], .006, STEEL, 6))
    export("ice_mark", [b42.solid("Mark", out), b42.solid("Lamp", [move(lathe("Lens", [(0, .018), (.008, .024), (.036, .022), (.046, .010), (.048, 0)], AMBER, 14), 0, 0, 1.05)])])


ALL = ["ice_scanner", "ice_drill_box", "ice_drill", "ice_plug", "ice_core", "ice_mark"]
if __name__ == "__main__":
    for part in [a for a in sys.argv[1:] if not a.startswith("-")] or ALL:
        if "--bake" in sys.argv:
            big = part == "ice_drill"
            bp.REACH[part] = (.45, .0045) if big else (.12, .0014)
            for r in bp.RECIPES.values():
                r["chips"] = min(r.get("chips", 0), .30)
            snow = getattr(bp, "snow_of", bp.outdoors)
            bp.snow_of, bp.outdoors = snow, snow if part in ("ice_drill", "ice_mark") else (lambda ctx, P, N: None)      # what lies in a bay is dry
            bp.FINE[part] = dict(gap=.0024, lift=.0036) if not big else dict(gap=.003, lift=.007)
            bp.strip_hidden = lambda objects: (sum(len(o.data.polygons) for o in objects), 0)
            bp.bake(part, 2048 if big else 512 if part in ("ice_plug", "ice_mark") else 1024, bp.MODELS, 24)
            continue
        bpy.ops.wm.read_factory_settings(use_empty=True)
        b42.materials()
        for name, colour in ((ICE, (.35, .72, .95, 1)), (BAR, (.10, .95, .55, 1)), (AMBER, (1, .45, .05, 1)), (GREEN, (.1, .9, .4, 1))):
            m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
            m.use_nodes = True
            m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = colour
            bc.MATS[name] = m
        globals()[part]()
