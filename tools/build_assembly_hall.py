"""Build the walkable CHUBZ assembly hall (assets/models/assembly_hall.glb).

Run:  python tools/build_assembly_hall.py   (needs the `bpy` module, e.g. pip install bpy==4.5.0 on Python 3.11)
Metres, Blender Z up. Exported with +Y up, so Godot (x, y, z) = Blender (x, z, -y).
Godot layout this matches (see scripts/hall.gd):
  crane portal columns at Godot x = +-10, z = 0; hook above the origin
  parts rows at Godot z = -14 / -22 / -29.5  (Blender y = 14 / 22 / 29.5)
  console at Godot (15, 0, 6), player spawn at Godot (0, 0, 17)
Material names are shared with daylight.gd (Floor/Cladding get the concrete finish, Beacon* glow).
"""
from pathlib import Path
from math import sin, cos, tau, pi, atan2
from random import Random
import bpy
from mathutils import Vector, Matrix

ROOT = Path(__file__).resolve().parents[1] / 'assets'
bpy.ops.wm.read_factory_settings(use_empty=True)
rng = Random(1207)
materials = {}
batches = {}

HALF = 36.0      # half width / depth
HEIGHT = 52.0    # roof deck
CRANE_X = 10.0
BEAM_Z = 46.0


def surface(name, rgb, rough=.54, metal=.05):
    mat = bpy.data.materials.new(name)
    color = tuple((c / 255) ** 2.2 for c in bytes.fromhex(rgb)) + (1,)
    mat.diffuse_color = color
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value = color
    shader.inputs['Metallic'].default_value = metal
    shader.inputs['Roughness'].default_value = rough
    materials[name] = mat
    return name


steel = surface('Steel', '344754', .36, .51)
alloy = surface('Alloy', '95a7ae', .37, .68)
ivory = surface('Enamel', 'e5e3d8', .39, .23)
wall = surface('Cladding', '81949a')
dark = surface('Rubber', '192934')
amber = surface('Safety', 'ffad38', .43, .2)
red = surface('Rescue', 'd65531')
teal = surface('Lagoon', '167880')
glass = surface('Tint', '236479', .16, .5)
lamp = surface('BeaconStrip', 'fff1cd')
signal = surface('BeaconAmber', 'ff9736')
floor = surface('Floor', '61707a', .42, .09)
wood = surface('Pallet', 'a77b4c', .8, 0)
grate = surface('Grating', '5d6a70', .45, .6)
navy = surface('Navy', '23384a', .5, .3)


def geometry(mat, verts, faces):
    points, polys = batches.setdefault(mat, ([], []))
    start = len(points)
    points.extend(verts)
    polys.extend(tuple(start + i for i in face) for face in faces)


def box(mat, pos, size, angle=0):
    rotation = Matrix.Rotation(angle, 3, 'Z')
    pts = [Vector(pos) + rotation @ Vector((x * size[0] / 2, y * size[1] / 2, z * size[2] / 2))
           for z in (-1, 1) for x, y in [(-1, -1), (1, -1), (1, 1), (-1, 1)]]
    geometry(mat, pts, [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])


def span(mat, a, b, w, h):
    """Box from corner a to corner b (axis aligned)."""
    box(mat, [(a[i] + b[i]) / 2 for i in range(3)], [abs(b[i] - a[i]) for i in range(3)])


def rod(mat, p, q, radius, sides=8, end=None):
    line = Vector(q) - Vector(p)
    transform = line.to_track_quat('Z', 'Y')
    pts = [Vector(center) + transform @ Vector((r * cos(tau * i / sides), r * sin(tau * i / sides), 0))
           for center, r in [(p, radius), (q, end if end is not None else radius)] for i in range(sides)]
    faces = [tuple(reversed(range(sides))), tuple(range(sides, 2 * sides))]
    faces.extend((i, (i + 1) % sides, (i + 1) % sides + sides, i + sides) for i in range(sides))
    geometry(mat, pts, faces)


def disk(mat, x, y, z, r, h, sides=64):
    rod(mat, (x, y, z), (x, y, z + h), r, sides)


def stripe(mat, r, w, z, segments=96, skip=0):
    for i in range(segments):
        if skip and i % skip == 0:
            continue
        a = tau * i / segments
        box(mat, (cos(a) * r, sin(a) * r, z), (w, tau * r / segments + .003, .002), a)


def text(mat, body, pos, size, depth=.08, rot=(pi / 2, 0, 0)):
    bpy.ops.object.text_add(location=pos, rotation=rot)
    obj = bpy.context.object
    obj.data.body = body
    obj.data.size = size
    obj.data.extrude = depth
    obj.data.align_x = 'CENTER'
    obj.data.align_y = 'CENTER'
    bpy.ops.object.convert(target='MESH')
    mesh = obj.data
    mw = obj.matrix_world
    geometry(mat, [mw @ v.co for v in mesh.vertices], [tuple(p.vertices) for p in mesh.polygons])
    bpy.data.objects.remove(obj)


def ibeam(mat, x, y, z0, z1, w=.6, d=.6, along_x=True):
    h = z1 - z0
    zc = (z0 + z1) / 2
    if along_x:
        box(mat, (x, y - d / 2 + .04, zc), (w, .08, h))
        box(mat, (x, y + d / 2 - .04, zc), (w, .08, h))
        box(mat, (x, y, zc), (.06, d, h))
    else:
        box(mat, (x - d / 2 + .04, y, zc), (.08, w, h))
        box(mat, (x + d / 2 - .04, y, zc), (.08, w, h))
        box(mat, (x, y, zc), (d, .06, h))
    box(dark, (x, y, z0 + .03), (w + .3, d + .3, .06))
    for dx in (-1, 1):
        for dy in (-1, 1):
            disk(alloy, x + dx * (w / 2 + .08), y + dy * (d / 2 + .08), z0 + .06, .035, .06, 8)


def railing(p, q, height=1.1, posts=2.0, mat=None):
    mat = mat or amber
    p, q = Vector(p), Vector(q)
    n = max(1, int((q - p).length / posts))
    for z in (height, height * .5):
        rod(mat, p + Vector((0, 0, z)), q + Vector((0, 0, z)), .035, 6)
    for i in range(n + 1):
        c = p.lerp(q, i / n)
        rod(mat, c, c + Vector((0, 0, height)), .03, 6)
    box(mat, ((p.x + q.x) / 2, (p.y + q.y) / 2, p.z + .06), ((q - p).length + .05 if abs(q.x - p.x) > abs(q.y - p.y) else .03,
        (q - p).length + .05 if abs(q.y - p.y) > abs(q.x - p.x) else .03, .12))


def stairs(x0, y0, z0, z1, run_y, width=1.4):
    """Straight stair along +y (or -y if run_y < 0) from (x0,y0,z0) up to z1."""
    steps = int((z1 - z0) / .19)
    rise = (z1 - z0) / steps
    go = run_y / steps
    for i in range(steps):
        box(grate, (x0, y0 + go * (i + .5), z0 + rise * (i + 1) - .03), (width, abs(go) + .02, .05))
    for side in (-1, 1):
        rod(steel, (x0 + side * width / 2, y0, z0), (x0 + side * width / 2, y0 + run_y, z1), .06, 6)
        rod(amber, (x0 + side * width / 2, y0, z0 + 1.0), (x0 + side * width / 2, y0 + run_y, z1 + 1.0), .03, 6)
        for t in (0, .5, 1):
            yy = y0 + run_y * t
            zz = z0 + (z1 - z0) * t
            rod(amber, (x0 + side * width / 2, yy, zz), (x0 + side * width / 2, yy, zz + 1.0), .03, 6)


# ------------------------------------------------------------------ floor

def floor_and_markings():
    box(dark, (0, 0, -.12), (2 * HALF + 1, 2 * HALF + 1, .2))
    for x in range(-34, 35, 4):
        for y in range(-34, 35, 4):
            box(floor, (x, y, -.02), (3.94, 3.94, .04))
    # central assembly circle under the crane
    disk(steel, 0, 0, .0, 8.4, .004)
    disk(alloy, 0, 0, .0, 8.1, .006)
    disk(floor, 0, 0, .0, 7.95, .008)
    stripe(amber, 8.25, .16, .011, 120, 6)
    stripe(ivory, 5.2, .07, .012)
    stripe(ivory, 2.6, .05, .012)
    for i in range(24):
        a = tau * i / 24
        box(dark, (7.6 * cos(a), 7.6 * sin(a), .012), (.6, .13, .003), a)
    for i in range(4):
        a = tau * i / 4
        box(ivory, (6.4 * cos(a), 6.4 * sin(a), .013), (1.6, .14, .003), a)
    # crane rails in the floor (along Blender y)
    for side in (-1, 1):
        for dx in (-.35, .35):
            box(steel, (side * CRANE_X + dx, 0, .01), (.12, 2 * HALF - 2, .03))
        for y in range(-34, 35, 2):
            box(dark, (side * CRANE_X, y, .006), (.9, .2, .012))
    # walkway lanes
    for x in (-15.0, 15.0):
        for dx in (-.25, .25):
            box(amber, (x + dx, -2, .012), (.12, 64, .004))
    for y in (10.0, -12.0):
        for dy in (-.25, .25):
            box(amber, (0, y + dy, .012), (30, .12, .004))
    # chevron hazard band at the front door
    for i in range(-15, 16):
        box(amber if i % 2 else dark, (i * 1.0, -33.6, .012), (1.0, 1.4, .004), .4)
    # parts storage zones: darker inlay with bay numbers
    for row_y, depth in ((14, 6.8), (22, 6.8), (29.5, 5.6)):
        box(navy, (0, row_y, .006), (66, depth, .006))
        for side in (-1, 1):
            box(amber, (0, row_y + side * depth / 2, .012), (66, .14, .004))
        for i in range(5):
            x = (i - 2) * 13.0
            box(ivory, (x - 6.4, row_y, .013), (.12, depth - .4, .004))
            box(ivory, (x + 6.4, row_y, .013), (.12, depth - .4, .004))
    # floor drains
    for x in (-24, 24):
        for y in (-24, 0, 24):
            box(steel, (x, y, .005), (1.2, .5, .01))
            for k in range(8):
                box(dark, (x - .5 + k * .14, y, .011), (.05, .4, .003))


# ------------------------------------------------------------------ walls, columns, windows

def side_wall(side):
    """Long wall at x = side*HALF (Godot x)."""
    x = side * HALF
    box(teal, (x - side * .12, 0, 1.6), (.25, 2 * HALF, 3.2))
    box(amber, (x - side * .26, 0, 3.25), (.06, 2 * HALF, .18))
    box(dark, (x - side * .26, 0, .1), (.06, 2 * HALF, .2))
    box(wall, (x, 0, 8.6), (.3, 2 * HALF, 10.8))
    for y in range(-35, 36):
        box(wall, (x - side * .19, y + .5, 8.6), (.08, .1, 10.8))
    # window band 14..30 with mullions
    box(wall, (x, 0, 14.2), (.4, 2 * HALF, .5))
    box(glass, (x, 0, 22.3), (.06, 2 * HALF, 15.6))
    for y in range(-36, 37, 3):
        box(steel, (x - side * .1, y, 22.3), (.2, .14, 15.6))
    for z in (18.2, 22.3, 26.4):
        box(steel, (x - side * .1, 0, z), (.2, 2 * HALF, .12))
    box(wall, (x, 0, 41.1), (.3, 2 * HALF, 22))
    for y in range(-35, 36):
        box(wall, (x - side * .19, y + .5, 41.1), (.08, .1, 22))
    box(steel, (x - side * .2, 0, 30.2), (.4, 2 * HALF, .4))
    for y in range(-36, 37, 9):
        ibeam(steel, x - side * .55, y, 0, HEIGHT - 1, .7, .8, along_x=False)
        box(amber, (x - side * .55, y, 1.0), (.82, .72, 2.0))
        box(dark, (x - side * .55, y, .35), (.84, .74, .25))
    # cable trays and pipes
    for z in (6.4, 6.9):
        box(alloy, (x - side * 1.1, 0, z), (.5, 2 * HALF - 2, .06))
    for z, mat, r in ((5.2, red, .11), (5.6, alloy, .09), (6.0, teal, .13)):
        rod(mat, (x - side * 1.5, -HALF + 1, z), (x - side * 1.5, HALF - 1, z), r, 10)
    for y in range(-33, 34, 6):
        for z, r in ((5.2, .14), (5.6, .12), (6.0, .16)):
            rod(steel, (x - side * 1.5, y - .08, z), (x - side * 1.5, y + .08, z), r, 10)
        box(steel, (x - side * 1.0, y, 5.6), (1.2, .1, .1))


def end_walls():
    # back wall (Blender +y, behind the parts rows)
    y = HALF
    box(teal, (0, y - .12, 1.6), (2 * HALF, .25, 3.2))
    box(amber, (0, y - .26, 3.25), (2 * HALF, .06, .18))
    box(wall, (0, y, 27.6), (2 * HALF, .3, 48.8))
    for x in range(-35, 36):
        box(wall, (x + .5, y - .19, 27.6), (.1, .08, 48.8))
    box(glass, (0, y - .1, 36), (48, .06, 10))
    for x in range(-24, 25, 4):
        box(steel, (x, y - .2, 36), (.16, .2, 10))
    for z in (31, 36, 41):
        box(steel, (0, y - .2, z), (48, .2, .14))
    text(teal, 'CHUBZ', (0, y - .3, 22), 9.0, .25)
    text(navy, 'ROCKET ASSEMBLY HALL  /  NO SMOKING NEAR PROPELLANT', (0, y - .3, 15.6), 1.2, .05)
    for x in range(-36, 37, 9):
        ibeam(steel, x, y - .55, 0, HEIGHT - 1, .8, .7)
    # front wall with the big door (Blender -y, behind the spawn)
    y = -HALF
    for sx in (-1, 1):
        box(wall, (sx * 25.5, y, 26), (21, .3, 52))
        box(teal, (sx * 25.5, y + .12, 1.6), (21, .25, 3.2))
        for x in range(15, 36):
            box(wall, (sx * (x + .5), y + .19, 26), (.1, .08, 52))
    box(wall, (0, y, 45), (30, .3, 14))
    # door panels
    for i in range(18):
        z = .9 + i * 2.0
        box(alloy, (0, y + .25, z), (29.6, .22, 1.92))
        box(steel, (0, y + .37, z + .9), (29.6, .05, .1))
        for x in range(-14, 15, 2):
            box(steel, (x, y + .37, z), (.08, .04, 1.7))
    for sx in (-1, 1):
        box(steel, (sx * 15.2, y + .4, 19), (.6, .7, 38))
        for i in range(19):
            box(amber if i % 2 else dark, (sx * 15.2, y + .76, 1 + i * 2), (.6, .04, 2.0))
    box(steel, (0, y + .5, 38.4), (31, 1.0, .9))
    for k in range(10):
        box(amber if k % 2 else dark, (-13.5 + k * 3, y + 1.02, 38.4), (3, .04, .5))
    text(ivory, 'BAY 01', (0, y + .45, 34.5), 2.4, .05, rot=(pi / 2, 0, pi))
    # personnel doors in the end wall
    for sx in (-1, 1):
        x = sx * 20
        box(steel, (x, y + .25, 1.35), (1.8, .2, 2.7))
        box(teal, (x, y + .36, 1.3), (1.5, .06, 2.5))
        box(glass, (x, y + .4, 1.9), (.8, .02, .4))
        box(lamp, (x, y + .45, 2.85), (1.3, .2, .12))
        box(signal, (x, y + .45, 3.2), (.8, .08, .3))
        text(ivory, 'EXIT', (x, y + .5, 3.2), .22, .02, rot=(pi / 2, 0, pi))
    for x in range(-36, 37, 9):
        if abs(x) > 16:
            ibeam(steel, x, y + .55, 0, HEIGHT - 1, .8, .7)


# ------------------------------------------------------------------ roof

def roof():
    box(wall, (0, 0, HEIGHT + .15), (2 * HALF + .6, 2 * HALF + .6, .3))
    for y in range(-36, 37, 9):
        bottom, top = 46.8, 50.8
        box(steel, (0, y, top), (2 * HALF, .4, .4))
        box(steel, (0, y, bottom), (2 * HALF, .4, .4))
        for k in range(-18, 18):
            x0 = k * 2.0
            rod(alloy, (x0, y, bottom), (x0 + 1, y, top), .09, 6)
            rod(alloy, (x0 + 1, y, top), (x0 + 2, y, bottom), .09, 6)
        # light rows hung under the trusses
        for x in (-27, -18, -9, 9, 18, 27):
            for s in (-1, 1):
                rod(steel, (x + s * 1.3, y, bottom), (x + s * 1.3, y, 44.2), .02, 4)
            box(dark, (x, y, 44.1), (3.2, .9, .3))
            box(lamp, (x, y, 43.93), (3.0, .7, .06))
    for x in range(-34, 35, 4):
        box(steel, (x, 0, 51.15), (.25, 2 * HALF, .3))
    # skylights
    for y in range(-31, 32, 9):
        if abs(y) < 36:
            box(glass, (0, y + 4.5, HEIGHT + .32), (52, 3.0, .08)) if y + 4.5 < 36 else None
    # ventilation ducts
    for x in (-22, 22):
        rod(alloy, (x, -HALF + 2, 42.6), (x, HALF - 2, 42.6), .7, 16)
        for y in range(-30, 31, 10):
            rod(steel, (x, y - .1, 42.6), (x, y + .1, 42.6), .78, 16)
            rod(alloy, (x, y, 41.9), (x, y, 41.0), .35, 12)
            disk(dark, x, y, 40.95, .37, .05, 12)


# ------------------------------------------------------------------ mezzanines and office

def mezzanine(side):
    x = side * (HALF - 2.3)
    z = 10.0
    box(grate, (x, 0, z), (3.6, 2 * HALF - 2, .12))
    box(steel, (x - side * 1.75, 0, z - .25), (.25, 2 * HALF - 2, .5))
    for y in range(-34, 35, 2):
        box(dark, (x, y, z + .065), (3.5, .05, .01))
    for y in range(-27, 28, 9):
        ibeam(steel, x - side * 1.6, y, 0, z - .1, .4, .4, along_x=False)
    railing((x - side * 1.8, -HALF + 1, z), (x - side * 1.8, -4, z))
    railing((x - side * 1.8, 4, z), (x - side * 1.8, HALF - 1, z))
    stairs(x - side * .1, -4.1, 0, z, 8.2, 1.4) if False else None
    # stair down to the floor (along -y towards the spawn side)
    sx = x - side * 2.8
    stairs(sx, 6.0, 0.0, z, -14.0 + 4.0, 1.4)
    box(grate, (sx, -4.6, z), (1.6, 1.4, .12))
    # lockers and cabinets on the mezzanine
    for i in range(8):
        yy = -30 + i * 1.0
        box(navy, (x + side * 1.3, yy, z + 1.05), (.6, .95, 2.0))
        box(alloy, (x + side * .99, yy, z + 1.3), (.02, .06, .3))
        for k in range(3):
            box(dark, (x + side * .99, yy, z + 1.8 - k * .06), (.02, .5, .02))


def office():
    # two storey site office in the front-left corner (Blender -x, -y)
    cx, cy = -28.0, -29.0
    w, d = 12.0, 9.0
    for level in range(2):
        z0 = level * 4.2
        box(ivory, (cx, cy, z0 + .15), (w, d, .3))
        box(teal if level == 0 else ivory, (cx, cy - d / 2, z0 + 2.1), (w, .2, 3.9))
        box(ivory, (cx + w / 2, cy, z0 + 2.1), (.2, d, 3.9))
        for k in range(5):
            gx = cx - w / 2 + 1.5 + k * 2.3
            box(glass, (gx, cy + d / 2, z0 + 2.4), (1.9, .08, 1.6))
            box(steel, (gx, cy + d / 2 + .03, z0 + 1.55), (2.1, .14, .1))
            box(steel, (gx, cy + d / 2 + .03, z0 + 3.25), (2.1, .14, .1))
        box(ivory, (cx, cy + d / 2, z0 + .8), (w, .2, 1.6))
        box(ivory, (cx, cy + d / 2, z0 + 3.7), (w, .2, .8))
        for gx in (cx - w / 2 + .3, cx + w / 2 - .3):
            box(ivory, (gx, cy + d / 2, z0 + 2.4), (.6, .2, 1.6))
        for gy in range(3):
            box(glass, (cx + w / 2 + .03, cy - 2.5 + gy * 2.5, z0 + 2.4), (.08, 1.9, 1.6))
    box(steel, (cx, cy, 8.55), (w + .4, d + .4, .3))
    box(red, (cx, cy + d / 2 + .3, 8.9), (6, .1, .9))
    text(ivory, 'FLIGHT CONTROL', (cx, cy + d / 2 + .38, 8.9), .55, .03)
    railing((cx - w / 2, cy + d / 2 + .1, 4.2), (cx + w / 2, cy + d / 2 + .1, 4.2), mat=steel)
    box(teal, (cx + 3, cy + d / 2 + .02, 1.3), (1.4, .12, 2.5))
    box(lamp, (cx + 3, cy + d / 2 + .1, 2.7), (1.2, .18, .1))
    stairs(cx + w / 2 + 1.2, cy + d / 2 + 2.2, 0, 4.2, -9.0, 1.2) if False else None
    # AC units on the roof
    for k in range(2):
        box(alloy, (cx - 3 + k * 5, cy, 9.4), (2.2, 1.6, 1.4))
        disk(dark, cx - 3 + k * 5, cy, 10.1, .6, .04, 16)


# ------------------------------------------------------------------ crane portal

def crane():
    for side in (-1, 1):
        x = side * CRANE_X
        # bogie with wheels on the floor rails
        box(navy, (x, 0, .55), (1.4, 4.4, .7))
        box(amber, (x, 0, .95), (1.5, 4.5, .12))
        for y in (-1.6, 1.6):
            for dx in (-.35, .35):
                rod(dark, (x + dx - .08, y, .32), (x + dx + .08, y, .32), .32, 16)
        for k in range(8):
            box(amber if k % 2 else dark, (x, -2.21 + k * .63 / 1.0 * 0 - 2.2 + 2.2, .55), (1.42, .02, .6)) if False else None
        for y in (-2.22, 2.22):
            for k in range(4):
                box(amber if k % 2 else dark, (x - .53 + k * .35, y, .55), (.35, .02, .66))
        # Bolted feet, laced power conduits and hoist inspection plates
        for dx in (-.8,.8):
            for dy in (-.8,.8):
                box(steel,(x+dx,dy,1.08),(.44,.44,.16))
                for u in (-.15,.15):
                    for v in (-.15,.15):
                        rod(alloy,(x+dx+u,dy+v,1.15),(x+dx+u,dy+v,1.23),.042,6)
                for k in range(1,23):
                    rod(navy,(x+dx,dy,k*2+.93),(x+dx,dy,k*2+1.07),.139,12)
        for j in range(3):
            rod(steel,(x+.12*j,0,1),(x+.12*j,0,45),.048,12)
        for face in (-1,1):
            box(navy,(x,face*.936,8),(2.36,.1,1.24))
            box(amber,(x,face*.94,7.4),(2.36,.115,.074))
            box(lamp,(x,face*.99,8.63),(2.1,.12,.044))
        # lattice column 1.6 x 1.6
        c = .8
        for dx in (-c, c):
            for dy in (-c, c):
                rod(amber, (x + dx, dy, 1.0), (x + dx, dy, BEAM_Z), .11, 8)
        z = 1.0
        while z < BEAM_Z - .5:
            nz = min(z + 2.0, BEAM_Z)
            for (ax, ay), (bx, by) in [((-c, -c), (c, -c)), ((c, -c), (c, c)), ((c, c), (-c, c)), ((-c, c), (-c, -c))]:
                rod(amber, (x + ax, ay, z), (x + bx, by, z), .05, 6)
                rod(steel, (x + ax, ay, z), (x + bx, by, nz), .04, 6)
            z = nz
        # ladder on the outer face with hoops
        lx = x + side * (c + .45)
        for dy in (-.25, .25):
            rod(alloy, (lx, dy, 1.0), (lx, dy, BEAM_Z), .03, 6)
        for k in range(int((BEAM_Z - 1) / .3)):
            rod(alloy, (lx, -.25, 1.2 + k * .3), (lx, .25, 1.2 + k * .3), .02, 5)
        for k in range(int((BEAM_Z - 4) / 1.5)):
            zz = 3.5 + k * 1.5
            for a in range(8):
                p = (lx + side * .4 * cos(pi * a / 7 - pi / 2 * 0) * 0 + side * .35 * sin(pi * a / 7), .4 * cos(pi * a / 7), zz)
                q = (lx + side * .35 * sin(pi * (a + 1) / 7), .4 * cos(pi * (a + 1) / 7), zz)
                if a < 7:
                    rod(alloy, p, q, .018, 4)
        # hazard band at the bottom of the column
        for k in range(6):
            box(amber if k % 2 == 0 else dark, (x, 0, 1.3 + k * .3), (1.8, 1.8, .3)) if False else None
        box(red, (x, 0, 2.2), (1.75, 1.75, .06))
        text(ivory, '40 T', (x, -1.01, 8.0), .58, .03)
    # main girder (box beam) and trolley rails
    gx = CRANE_X + 1.5
    box(amber, (0, -.75, BEAM_Z + 1.0), (2 * gx, .12, 2.0))
    box(amber, (0, .75, BEAM_Z + 1.0), (2 * gx, .12, 2.0))
    box(navy, (0, 0, BEAM_Z), (2 * gx, 1.62, .14))
    box(navy, (0, 0, BEAM_Z + 2.0), (2 * gx, 1.62, .14))
    for k in range(-11, 12):
        box(steel, (k * 1.0, -.82, BEAM_Z + 1.0), (.06, .04, 1.9))
        box(steel, (k * 1.0, .82, BEAM_Z + 1.0), (.06, .04, 1.9))
    for k in range(-5, 6):
        box(dark, (k * 2.1, -.83, BEAM_Z + 1.65), (1.05, .03, .45)) if k % 2 else None
    for dy in (-.45, .45):
        box(steel, (0, dy, BEAM_Z + 2.12), (2 * gx, .14, .1))
    railing((-gx, -.8, BEAM_Z + 2.07), (gx, -.8, BEAM_Z + 2.07), mat=amber)
    railing((-gx, .8, BEAM_Z + 2.07), (gx, .8, BEAM_Z + 2.07), mat=amber)
    # trolley (fixed in the middle for now)
    box(navy, (0, 0, BEAM_Z + 2.7), (2.6, 2.2, 1.0))
    box(amber, (0, 0, BEAM_Z + 3.25), (2.7, 2.3, .1))
    rod(steel, (-.9, 0, BEAM_Z + 2.4), (.9, 0, BEAM_Z + 2.4), .45, 16)
    for dy in (-.9, .9):
        for dx in (-1.0, 1.0):
            rod(dark, (dx, dy - .08, BEAM_Z + 2.2), (dx, dy + .08, BEAM_Z + 2.2), .18, 12)
    box(signal, (0, -1.12, BEAM_Z + 2.9), (.5, .06, .2))
    text(ivory, 'BAY CRANE', (0, -.82, BEAM_Z + 1.0), .8, .03)
    # end carriages joining columns and girder
    for side in (-1, 1):
        box(navy, (side * CRANE_X, 0, BEAM_Z - .4), (2.2, 2.4, .8))


# ------------------------------------------------------------------ props

def workbench(x, y, angle=0):
    r = Matrix.Rotation(angle, 3, 'Z')
    def at(dx, dy, dz): return tuple(Vector((x, y, 0)) + r @ Vector((dx, dy, dz)))
    box(wood, at(0, 0, .92), (2.4, .9, .07), angle)
    box(navy, at(0, 0, .45), (2.3, .8, .06), angle)
    for dx in (-1.1, 1.1):
        for dy in (-.38, .38):
            box(steel, at(dx, dy, .45), (.07, .07, .9), angle)
    box(navy, at(.7, 0, .55), (.8, .78, .7), angle)
    for k in range(3):
        box(alloy, at(.7, -.4, .35 + k * .2), (.3, .02, .03), angle)
    box(alloy, at(0, .42, 1.6), (2.3, .04, 1.2), angle)
    for k in range(6):
        for m in range(3):
            box(dark if (k + m) % 2 else red, at(-.9 + k * .36, .38, 1.25 + m * .35), (.06, .05, .25), angle)
    box(steel, at(-.8, -.25, 1.05), (.25, .2, .2), angle)
    box(red, at(.2, -.1, 1.0), (.5, .3, .12), angle)


def cabinet(x, y, angle=0):
    r = Matrix.Rotation(angle, 3, 'Z')
    def at(dx, dy, dz): return tuple(Vector((x, y, 0)) + r @ Vector((dx, dy, dz)))
    box(red, at(0, 0, .62), (1.1, .65, 1.0), angle)
    for k in range(5):
        box(steel, at(0, -.33, .3 + k * .18), (.95, .03, .04), angle)
    box(alloy, at(0, 0, 1.14), (1.15, .7, .05), angle)
    for dx in (-.45, .45):
        for dy in (-.25, .25):
            rod(dark, at(dx, dy - .04, .08), at(dx, dy + .04, .08), .07, 8)
    box(steel, at(.62, 0, .9), (.04, .5, .04), angle)


def gas_rack(x, y):
    box(steel, (x, y, .05), (2.2, .7, .1))
    for k in range(5):
        cx = x - .85 + k * .42
        rod(teal if k % 2 else ivory, (cx, y, .1), (cx, y, 1.45), .14, 12)
        rod(steel, (cx, y, 1.45), (cx, y, 1.62), .05, 6)
    for z in (.7, 1.2):
        box(amber, (x, y - .2, z), (2.2, .05, .06))


def crates(x, y, n=3):
    box(wood, (x, y, .07), (1.2, 1.0, .14))
    for k in range(3):
        box(wood, (x, y - .4 + k * .4, .02), (1.2, .1, .04)) if False else None
    for k in range(n):
        box(ivory if k % 2 else alloy, (x + rng.uniform(-.05, .05), y, .14 + .45 + k * .9), (1.1, .9, .9), rng.uniform(-.06, .06))
        box(amber, (x, y - .46, .14 + .45 + k * .9), (.5, .02, .18))


def barrels(x, y):
    for dx, dy in ((0, 0), (.62, 0), (0, .62), (.62, .62)):
        rod(teal if (dx + dy) else red, (x + dx, y + dy, 0), (x + dx, y + dy, .9), .29, 16)
        for z in (.3, .6):
            rod(steel, (x + dx, y + dy, z - .02), (x + dx, y + dy, z + .02), .3, 16)


def extinguisher(x, y, facing):
    rod(red, (x, y, .3), (x, y, .85), .09, 10)
    rod(dark, (x, y, .85), (x, y, .95), .03, 6)
    box(red, (x, y + facing * .05, 1.6), (.4, .02, .4))
    box(ivory, (x, y + facing * .06, 1.6), (.25, .02, .25))


def props():
    for k, y in enumerate((-22, -16, -2, 4)):
        workbench(-HALF + 2.2, y, pi / 2)
        workbench(HALF - 2.2, y + 1.5, -pi / 2)
    for y in (-8, -6.6):
        cabinet(-HALF + 2.0, y, pi / 2)
        cabinet(HALF - 2.0, y, -pi / 2)
    gas_rack(HALF - 1.0, 8.0) if False else None
    gas_rack(26, -33.8)
    gas_rack(-14, 34.6) if False else None
    for x, y in ((30, -20), (31.5, -24), (-31, 6), (-31, 30), (31, 32.5), (31, 24)):
        crates(x, y, rng.randint(1, 3))
    barrels(-33, 34)
    barrels(32.2, 9)
    for x, y, f in ((-35.4, -12, 0), (35.4, -12, 0), (-35.4, 12, 0), (35.4, 12, 0), (-8, 35.6, -1), (8, 35.6, -1)):
        extinguisher(x, y, f)
    # pallet jack and a few loose items
    box(red, (20, -16, .25), (.7, 1.4, .3))
    for dx in (-.22, .22):
        box(steel, (20 + dx, -17.3, .08), (.16, 1.6, .08))
    rod(dark, (20, -15.3, .35), (20, -14.9, 1.3), .03, 6)
    # wall signs
    for x, msg in ((-20, 'HARD HATS'), (20, 'LIFT ZONE'), (0, 'KEEP CLEAR OF HOOK')):
        box(amber, (x, HALF - .32, 5.2), (len(msg) * .42 + .8, .05, 1.0)) if x else None
    text(dark, 'KEEP CLEAR OF HOOK', (0, -HALF + .7, 4.8), .5, .02, rot=(pi / 2, 0, pi)) if False else None
    # hanging banners
    for x in (-18, 18):
        box(teal, (x, 34.8, 30), (5, .05, 9))
        box(amber, (x, 34.75, 26), (5, .05, .4))
        text(ivory, 'P-01' if x < 0 else 'E-02', (x, 34.7, 31), 1.6, .03)


def finish(site):
    collection = bpy.data.collections.new(site)
    bpy.context.scene.collection.children.link(collection)
    bpy.ops.object.select_all(action='DESELECT')
    for name, (verts, faces) in batches.items():
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(verts, [], faces)
        mesh.materials.append(materials[name])
        obj = bpy.data.objects.new(name, mesh)
        collection.objects.link(obj)
        obj.select_set(True)
        if name in (amber, steel, teal, ivory, red, navy):
            bevel = obj.modifiers.new('Rolled edges', 'BEVEL')
            bevel.width = .012
            bevel.segments = 1
            bevel.use_clamp_overlap = False
            bevel.harden_normals = True
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "source" / "assembly_hall.blend"))
    bpy.ops.export_scene.gltf(filepath=str(ROOT / 'models' / f'{site}.glb'), use_selection=True,
                              export_apply=True, export_yup=True)
    print('exported', site, {k: len(v[0]) for k, v in batches.items()})
    batches.clear()


floor_and_markings()
for s in (-1, 1):
    side_wall(s)
    mezzanine(s)
end_walls()
roof()
office()
crane()
props()
finish('assembly_hall')
