"""Pictures of the base (v0.0.47): python3 tools/render_kryos47.py <folder> [dome] [cut] [inside] [mast] [boxes] [all]"""
import math, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
from mathutils import Matrix, Vector
import render_parts42 as r42
import render_parts43 as r43
from render_kryos44 import dusk
from render_parts42 import OPT, load, studio, area, shoot, chubz, bulb
from build_kryos47 import DOME as K
import build_kryos47 as k47
FLOOR, LAMP_Z = k47.FLOOR*K, k47.LAMP_Z*K
RAWP = "assets/source/parts/%s.glb"
GLOWS = {"Bay lamp": 6, "LED amber": 6, "LED green": 6, "Screen": 1.6}


def finish():
    r43.size()
    for m in bpy.data.materials:
        if not m.use_nodes: continue
        b = m.node_tree.nodes.get("Principled BSDF")
        n = m.name.split(".")[0]
        if not b: continue
        if n in GLOWS:
            b.inputs["Emission Color"].default_value = b.inputs["Base Color"].default_value
            b.inputs["Emission Strength"].default_value = GLOWS[n]
        if n.startswith(("Canvas", "Pad")):
            t = m.node_tree
            w = t.nodes.new("ShaderNodeTexNoise"); w.inputs["Scale"].default_value = 60; w.inputs["Detail"].default_value = 3
            u = t.nodes.new("ShaderNodeBump"); u.inputs["Strength"].default_value = .12; u.inputs["Distance"].default_value = .01
            c = t.nodes.new("ShaderNodeTexCoord")
            t.links.new(c.outputs["Object"], w.inputs[0]); t.links.new(w.outputs[0], u.inputs["Height"]); t.links.new(u.outputs[0], b.inputs["Normal"])


def dome(where=(0, 0, 0), turn=0, clear=True):
    q = load("base_dome", where, turn, path=RAWP % "base_dome")
    if clear:
        m = r42.glass("Bubble", (.88, .97, 1.)) if hasattr(r42, "glass") else None
        for s in q["Window"].material_slots: s.material = m
    f = Matrix.Translation(where) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    bulb(f @ Vector((0, 0, LAMP_Z-.10)), 120, (1, .78, .52)); bulb(f @ Vector((-1.4, 0, FLOOR+1.3)), 34, (1, .80, .56)); bulb(f @ Vector((1.0, 1.0, FLOOR+1.35)), 34, (1, .80, .56))
    return q


def s_dome():
    dusk((-140, 20), 3.6, .7); dome(); finish()
    area((0, -4.65, 1.72), (0, -5.8, .1), (.45, .12), 26, (1, .86, .66))
    chubz("point", (-1.9, -5.0, 0), 160); chubz("cheer", (-3.3, -3.9, 0), 150)
    shoot("a_dome", (-6.3, -9.2, 1.75), (-.15, -.75, 1.40), 34)


def s_side():
    dusk((-140, 20), 3.6, .7); dome(); finish()
    chubz("point", (4.9, -1.6, 0), 130)
    shoot("b_side", (8.4, -6.4, 2.5), (.5, -.2, 1.25), 34)


def s_cut():
    """The upper half taken off, from above."""
    import bmesh
    studio(tone=(.10, .115, .135)); q = dome(clear=False)
    for n in ("Shell", "Lining", "Window", "Glow", "Beacon"):
        o = q[n]
        b = bmesh.new(); b.from_mesh(o.data)
        inv = o.matrix_world.inverted()
        bmesh.ops.bisect_plane(b, geom=b.verts[:]+b.edges[:]+b.faces[:], plane_co=inv @ Vector((0, 0, FLOOR+1.32*K)), plane_no=(inv.to_3x3() @ Vector((0, 0, 1))).normalized(), clear_outer=True)
        b.to_mesh(o.data); b.free()
    o = q["Rooms"]
    b = bmesh.new(); b.from_mesh(o.data)
    bmesh.ops.delete(b, geom=[v for v in b.verts if (o.matrix_world @ v.co).z > FLOOR+2.40*K], context="VERTS"); b.to_mesh(o.data); b.free()
    finish()
    area((-4, -5, 7), (0, 0, .3), (3.5, 3.5), 900); area((5, -2, 5), (0, 0, .3), (3, 3), 340, (.75, .87, 1)); area((0, 5, 5), (0, 0, .3), (4, 1.5), 340)
    chubz("point", (.55, -.75, FLOOR), 150)
    shoot("c_plan", (-2.3, -7.2, 7.9), (0, -.55, .1), 38)


def s_inside():
    dusk((-140, 20), 3.6, .7); dome(); finish()
    bulb((.5, -1.4, 1.5), 40, (1, .84, .62))
    chubz("point", (.10, .25, FLOOR), 20); chubz("cheer", (-1.35, .72, FLOOR), 40)
    shoot("d_inside", (.75, -2.15, FLOOR+1.12), (-.38, .9, FLOOR+.72), 17)


def s_window():
    dusk((-140, 20), 3.6, .7); dome(); finish()
    chubz("point", (-1.95, -.35, FLOOR), -70)
    shoot("e_window", (1.55, .75, FLOOR+1.12), (-1.6, -.95, FLOOR+.86), 19)


def s_mast():
    dusk((-140, 20), 3.6, .7); load("base_mast", path=RAWP % "base_mast"); finish()
    chubz("point", (-1.35, -1.9, 0), 160)
    shoot("f_mast", (-4.4, -10.8, 1.6), (.1, 0, 2.95), 31)


def s_board():
    dusk((-140, 20), 3.6, .7); load("base_mast", path=RAWP % "base_mast"); finish()
    chubz("point", (-1.15, -1.15, 0), 150)
    shoot("g_board", (-1.5, -4.4, 1.35), (.05, 0, .78), 34)


def s_boxes():
    studio(tone=(.10, .115, .135))
    load("base_dome_box", (-.44, 0, .31), 24, path=RAWP % "base_dome_box"); load("base_mast_box", (.46, .05, .31), -24, path=RAWP % "base_mast_box"); finish()
    area((-2, -2, 2.5), (0, 0, .3), (1.5, 1.5), 170); area((2, -1, 1.5), (0, 0, .3), (1, 1), 70, (.7, .85, 1)); area((0, 2, 1.8), (0, 0, .4), (1.5, .5), 90)
    chubz("point", (1.30, .1, 0), 200)
    shoot("h_boxes", (.1, -3.1, 1.2), (.28, 0, .40), 40)


def s_all():
    dusk((-140, 20), 3.6, .7); dome(); load("base_mast", (6.4, 2.4, 0), -20, path=RAWP % "base_mast"); finish()
    chubz("point", (2.6, -4.6, 0), 190)
    shoot("i_all", (-3.8, -16.5, 2.1), (2.6, 0, 2.35), 34)


args = [a for a in sys.argv[1:] if not a.startswith("-")]
r42.OUT = Path(args[0]); r42.OUT.mkdir(parents=True, exist_ok=True)
for k, v in (("samples", "20"), ("size", "960x540")): OPT.setdefault(k, v)
for s in args[1:]: globals()["s_"+s]()
