"""Field Kit: the workbench and the hand props (wrench, spyglass, horn).
    python3 tools/build_fieldkit.py      (pip install bpy)
Same helpers and paint as the Chubz. Props keep the axes of social/kit.gd."""
import math
import bpy
from mathutils import Matrix
from build_chubz import RECIPES, KEEP, lathe, pad, band, curve, knob, hexbolt, label, move, join, triangulate, publish, export, kit

RX = Matrix.Rotation(math.pi/2, 3, "X")      # lathe axis -> -Y (Godot +Z)
RECIPES["Red"] = dict(color="#ef4a3e", rough=.34, chips=.3, grime=.35)
RECIPES["Mat"] = dict(color="#2f4b55", rough=.85, kind="rubber", grime=.4)


def turned(o, m):
    o.data.transform(m.to_4x4() if len(m) == 3 else m)
    return o


def slab(w, h, corner, depth, material, edge=.006, at=(0, 0, 0), tilt=0.0):
    """Rounded plate with two faces, centred on y = 0."""
    out = []
    for turn in (0, math.pi):
        o = pad("Slab", w, h, corner, depth/2, material, edge, 3)
        turned(o, Matrix.Rotation(turn, 3, "Z"))
        turned(o, Matrix.Rotation(tilt, 3, "Y"))
        out.append(move(o, *at))
    return out


def wrench():
    p = slab(.078, .56, .03, .044, "Steel", at=(0, 0, .14))
    p += slab(.100, .30, .045, .064, "Rubber", .012, at=(0, 0, .0))
    for z in (-.115, .115):
        p += slab(.108, .024, .010, .072, "Amber", .004, at=(0, 0, z))
    p += slab(.20, .13, .045, .070, "Steel", .010, at=(.012, 0, .43))
    p += slab(.076, .20, .020, .066, "Steel", .010, at=(-.072, 0, .535), tilt=-.14)
    p += slab(.066, .17, .018, .060, "Orange", .010, at=(.078, 0, .535), tilt=.08)
    p.append(lathe("Screw", [(-.035, .0)]+[(-.035+i*.0055, .024 if i % 2 else .029) for i in range(13)]+[(.034, 0)], "Amber", 20, at=(.030, 0, .455)))
    for s in (-1, 1):
        b = hexbolt("Pin", .016, .042, "Gun")
        p.append(move(turned(b, Matrix.Rotation(0 if s > 0 else math.pi, 3, "Z")), 0, 0, .40))
    return join("Wrench", p)


def spyglass():
    p = []
    for i, (r, z, m) in enumerate(((.068, -.15, "Amber"), (.0885, .07, "TealDark"), (.109, .29, "Amber"))):
        p.append(lathe("Tube", [(z-.15, r-.012), (z-.146, r-.002), (z-.14, r), (z+.13, r), (z+.14, r-.004)], m, 40, turn=RX))
        for d in (-.128, .118):
            p.append(lathe("Ring", band(z+d-.012, z+d+.012, r+.010, .005), "Steel", 40, turn=RX))
    p.append(lathe("Hood", band(.415, .462, .126, .010, 3), "Orange", 44, turn=RX))
    p.append(lathe("Lens", curve([(.440, .108), (.452, .06), (.456, 0)], 8), "Screen", 36, turn=RX))
    p.append(lathe("Cup", curve([(-.335, .0), (-.335, .040), (-.325, .066), (-.30, .074), (-.285, .066)], 12), "Rubber", 32, turn=RX))
    for i in range(12):
        a = math.tau*i/12
        g = pad("Knurl", .014, .10, .005, .008, "Gun", .003)
        turned(g, Matrix.Rotation(math.pi/2, 3, "X"))
        g.data.transform(Matrix.Translation((0, 0, .0885)))
        turned(g, Matrix.Rotation(a, 3, "Y"))
        p.append(move(g, 0, -.07, 0))
    return join("Spyglass", p)


def horn():
    p = [lathe("Bulb", curve([(-.335, 0), (-.325, .05), (-.27, .115), (-.20, .132), (-.13, .112), (-.085, .055), (-.075, .035)], 22), "Red", 40, turn=RX)]
    for z in (-.215, -.185):
        p.append(lathe("Rib", band(z-.006, z+.006, .1345, .003), "Red", 40, turn=RX))
    p.append(lathe("Neck", band(-.095, -.055, .052, .006), "Steel", 28, turn=RX))
    p.append(lathe("Throat", curve([(-.06, .034), (.05, .036), (.13, .050), (.22, .095), (.30, .165), (.332, .196)], 22), "Amber", 48, turn=RX))
    p.append(lathe("Lip", [(.322, .186), (.330, .200), (.340, .204), (.348, .198), (.346, .186), (.332, .180)], "Steel", 48, turn=RX))
    p.append(lathe("Bell", curve([(.337, .184), (.30, .150), (.22, .082), (.13, .040), (.12, 0)], 18), "Ink", 44, turn=RX))
    p += slab(.05, .10, .02, .05, "Gun", .006, at=(0, .02, -.058))
    return join("Horn", p)


def bench():
    p = slab(3.6, 1.1, .07, .09, "TealDark", .014)
    for o in p:
        turned(o, Matrix.Rotation(math.pi/2, 3, "X"))
        move(o, 0, 0, .85)
    m = pad("Cutting mat", 3.36, .86, .05, .008, "Mat", .004, 8)
    p.append(move(turned(m, Matrix.Rotation(-math.pi/2, 3, "X")), 0, 0, .895))
    for side in (-1, 1):
        for x in (-.9, 0, .9):
            pass
    # Bumper rail with a light strip, drawers and stencil under the top.
    p.append(move(pad("Rail", 3.52, .055, .02, .022, "Orange", .006, 8), 0, -.545, .85))
    p.append(move(pad("Strip", 3.30, .014, .006, .028, "Glow", .003, 8), 0, -.545, .85))
    for x in (-.62, .62):
        p.append(move(pad("Drawer", 1.10, .20, .03, .040, "Ivory", .010, 5), x, -.46, .68))
        p.append(move(pad("Pull", .34, .036, .015, .066, "Gun", .010), x, -.46, .69))
        for dx in (-.49, .49):
            p.append(move(hexbolt("Bolt", .014, .048, "Steel"), x+dx, -.46, .68))
    box = slab(2.40, .24, .03, .92, "TealDark", .012, at=(0, 0, .685))
    p += box
    p.append(move(label("FIELD KIT", .11, .004, "Print"), 0, -.505, .5))
    p.append(move(pad("Name", .86, .15, .03, .040, "Gun", .008), 0, -.46, .5))
    for x in (-1.52, 1.52):
        for y in (-.40, .40):
            p.append(lathe("Leg", [(.06, .045), (.78, .045), (.80, .06)], "Steel", 20, at=(x, y, 0)))
            p.append(lathe("Leg band", band(.40, .46, .052, .006), "Orange", 24, at=(x, y, 0)))
            p.append(lathe("Foot", curve([(0, 0), (.0, .075), (.02, .088), (.05, .08), (.075, .05)], 10), "Rubber", 24, at=(x, y, 0)))
        for z in (.18, .60):
            t = lathe("Brace", [(-.40, .026), (.40, .026)], "Gun", 14, turn=RX, at=(x, 0, z))
            p.append(t)
    p += [turned(o, Matrix.Identity(3)) for o in ()]
    shelf = slab(3.0, .80, .05, .04, "Steel", .008)
    for o in shelf:
        turned(o, Matrix.Rotation(math.pi/2, 3, "X"))
        p.append(move(o, 0, 0, .20))
    # Spares on the shelf.
    for i, (x, r, m) in enumerate(((-1.1, .10, "Amber"), (-.86, .085, "Orange"), (.95, .11, "Mint"))):
        p.append(lathe("Can", [(.22, r-.01), (.225, r), (.44, r), (.45, r-.012), (.45, r-.03), (.44, r-.035), (.44, 0)], m, 32, at=(x, .05*i, 0)))
        p.append(lathe("Can band", band(.30, .34, r+.004, .003), "Ivory", 32, at=(x, .05*i, 0)))
    p += slab(.46, .20, .03, .34, "Orange", .012, at=(.35, .02, .33))
    p += slab(.10, .05, .02, .05, "Gun", .008, at=(.35, .02, .45))
    # Cradles for the six tools.
    for i in range(6):
        x = (i-2.5)*.56
        for y in (-.17, .17):
            for s in (-1, 1):
                c = pad("Cradle", .05, .07, .015, .03, "Gun", .006)
                turned(c, Matrix.Rotation(s*.5, 3, "Y"))
                p.append(move(c, x+s*.095, y, .915))
    return join("Bench", p)


def main():
    out = [bench(), wrench(), spyglass(), horn()]
    triangulate(out)
    kit.unwrap(out, .003)
    f = kit.facts(out, 2048, .30, .010, 24)
    kit.assign(out, publish("fieldkit", kit.paint(f, RECIPES, 71)), KEEP)
    print("TRIS", {o.name: len(o.data.polygons) for o in out})
    export(out, "fieldkit")


if __name__ == "__main__":
    main()
