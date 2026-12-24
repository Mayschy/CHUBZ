"""Field Kit: the fire extinguisher, in the paint of tools/build_fieldkit.py but in a file of its own.
    python3 tools/build_extinguisher.py      (pip install bpy)
Origin in the palm on the carrying handle; the horn looks where Chubz looks (Godot +Z)."""
import math
from build_fieldkit import RX, turned, slab
from build_chubz import RECIPES, KEEP, lathe, pad, band, curve, hexbolt, label, move, join, triangulate, publish, export, kit
from mathutils import Matrix



def extinguisher():
    p = [lathe("Tank", curve([(-.50, 0), (-.50, .10), (-.485, .125), (-.46, .132), (-.20, .132), (-.15, .124), (-.105, .085), (-.088, .046), (-.085, 0)], 26), "Red", 44)]
    p.append(lathe("Foot", band(-.512, -.468, .139, .008), "Rubber", 40))
    p.append(lathe("Belt", band(-.405, -.245, .1335, .002), "Ivory", 44))
    p.append(lathe("Collar", band(-.098, -.050, .050, .006), "Steel", 28))
    p.append(move(label("FIRE", .060, .004, "Red"), 0, -.137, -.318))
    p.append(move(label("NOT FOR SOUP", .017, .003, "Ink"), 0, -.137, -.367))
    # Valve block, fixed handle in the palm, lever above it.
    p += slab(.085, .075, .018, .085, "Steel", .008, at=(0, 0, -.022))
    p += slab(.050, .046, .020, .27, "Gun", .012, at=(0, .06, .012))
    p.append(move(turned(pad("Lever", .046, .27, .018, .020, "Orange", .006), Matrix.Rotation(-math.pi/2-.16, 3, "X")), 0, .055, .072))
    for s in (-1, 1):
        p.append(move(turned(hexbolt("Pin", .013, .030, "Gun"), Matrix.Rotation(s*math.pi/2, 3, "Z")), s*.028, -.02, .030))
    p.append(lathe("Gauge", band(-.012, .012, .030, .004), "Amber", 24, turn=RX, at=(.056, -.040, -.020)))
    # Straight pipe to a black horn: one tool, one hand.
    p.append(lathe("Pipe", [(.02, .019), (.20, .019)], "Steel", 18, turn=RX, at=(0, 0, .020)))
    p.append(lathe("Horn", curve([(.17, .022), (.19, .034), (.27, .048), (.36, .066), (.372, .070), (.376, .062), (.36, .055), (.20, .024), (.20, 0)], 26), "Rubber", 32, turn=RX, at=(0, 0, .020)))
    p.append(lathe("Band", band(.325, .348, .066, .004), "Amber", 32, turn=RX, at=(0, 0, .020)))
    return join("Extinguisher", p)


def main():
    out = [extinguisher()]
    triangulate(out)
    kit.unwrap(out, .003)
    f = kit.facts(out, 1024, .30, .010, 24)
    kit.assign(out, publish("extinguisher", kit.paint(f, RECIPES, 73)), KEEP)
    print("TRIS", {o.name: len(o.data.polygons) for o in out})
    export(out, "extinguisher")


if __name__ == "__main__":
    main()
