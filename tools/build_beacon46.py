"""L-1 of v0.0.44.6: a flat amber light bar like those on service vehicles.

python tools/build_beacon46.py            (geometry: assets/models/lamp.glb)
The mounting side is x = -.15, the light looks along +x. Nothing sticks out of the old size.
"""
import shutil

import bpy

import bake_parts as bp
import build_parts42 as b42
from build_kryos45 import GUN, STEEL, ORANGE, WHITE, RUBBER
from build_parts42 import box, export
from build_parts43 import bolt, tube, lathe
from build_chubz import move

LENS = "Beacon amber"


def lamp():
    out = [box(.016, .285, .150, STEEL, .004, (-.142, 0, 0)), box(.040, .300, .128, GUN, .012, (-.116, 0, 0)), box(.014, .286, .112, WHITE, .005, (-.0935, 0, 0))]
    lens = []
    for s in (-1, 1):
        # Two chambers of ribbed glass, a dark bridge between them, bumpers at the ends.
        lens.append(box(.044, .122, .092, LENS, .010, (-.070, s*.0665, 0)))
        lens += [box(.047, .0055, .080, LENS, .002, (-.0672, s*(.0145+.0172*k), 0)) for k in range(1, 7)]
        out += [box(.058, .013, .108, GUN, .005, (-.072, s*.1365, 0)), box(.026, .036, .050, RUBBER, .006, (-.137, s*.125, 0))]
        for z in (-1, 1):
            out += [bolt((-.0862, s*.131, z*.0505), (1, 0, 0), .0052, .004), bolt((-.134, s*.106, z*.0688), (1, 0, 0), .0075, .006)]
        out.append(box(.030, .010, .030, STEEL, .002, (-.074, s*.0665, 0)))
    out += [box(.056, .012, .100, GUN, .004, (-.072, 0, 0)), box(.018, .300, .010, ORANGE, .003, (-.112, 0, .0668)), box(.018, .300, .010, ORANGE, .003, (-.112, 0, -.0668))]
    # The cable goes into the hull below.
    out += [move(lathe("Gland", [(-.018, .012), (.0, .013), (.010, .010), (.012, 0)], STEEL, 10), -.116, .085, -.074), tube([(-.116, .085, -.074), (-.114, .080, -.098), (-.128, .070, -.110), (-.147, .066, -.112)], .0055, RUBBER, 7, smooth=2)]
    export("lamp", [b42.solid("Lamp", out), b42.solid("Lens", lens)])


if __name__ == "__main__":
    if True:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        b42.materials()
        m = bpy.data.materials.get(LENS) or bpy.data.materials.new(LENS)
        m.use_nodes = True
        n = m.node_tree.nodes["Principled BSDF"].inputs
        n["Base Color"].default_value = (1., .36, .015, 1.)
        n["Roughness"].default_value = .18
        import build_chubz as bc
        bc.MATS[LENS] = m
        # Too small for a bake (the wear covers all of it): plain paint.
        for name, c, metal, rough in ((GUN, (.022, .026, .030), .1, .55), (WHITE, (.05, .058, .066), .1, .5), (STEEL, (.42, .45, .47), .8, .4), (ORANGE, (.80, .13, .02), 0., .4), (RUBBER, (.012, .012, .013), 0., .9)):
            for key in (name, name+"~"):
                q = bpy.data.materials.get(key)
                if not q: continue
                q.use_nodes = True
                i = q.node_tree.nodes["Principled BSDF"].inputs
                i["Base Color"].default_value, i["Metallic"].default_value, i["Roughness"].default_value = (*c, 1.), metal, rough
        lamp()
        shutil.copy(bp.SOURCE/"lamp.glb", bp.MODELS/"lamp.glb")
