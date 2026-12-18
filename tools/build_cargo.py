"""G-01 Cargo Bay and the S / L cargo crates (v0.0.18).

Run:  /home/claude/tools/bpyenv/bin/python tools/build_cargo.py
Writes assets/models/crate_small.glb, crate_large.glb, cargo_bay.glb and the
editable source assets/source/cargo.blend.

Materials, procedural surface maps and the tube/ring/flange/panel helpers are
reused from build_models.py through its "hardware_library" guard (the same way
build_hardware.py does it), so nothing there is executed or exported.

Frames (glTF exporter, +Y up):  Godot (x, y, z) = Blender (x, z, -y).
The bay opening faces Blender -Y, i.e. Godot +Z, like the capsule/passenger hatch.

Cargo bay nodes in the GLB (checked by loading the GLB in Godot 4.8 and printing the tree):
  Slot0   Godot (0, -0.3625, 0)    lower cell centre
  Slot1   Godot (0, +0.3625, 0)    upper cell centre
  Emitter0/1  Godot (0, -/+0.3625, -0.385)  lens face on the back wall, looking +Z
  DoorL   hinge at Godot (+0.4477, 0, +0.5316), leaf child "DoorL_leaf" (covers x > 0)
  DoorR   hinge at Godot (-0.4477, 0, +0.5316), leaf child "DoorR_leaf" (covers x < 0)
  Open:  DoorL.rotation.y = +105 deg,  DoorR.rotation.y = -105 deg  (verified: both
  leaves swing outward to +Z and clear the hull over the whole 0..105 deg sweep).
Cells: 0.74 wide (x) x 0.695 high x 0.90 deep to the emitter face; a 0.62 crate in a
slot keeps >= 3.7 cm on every side, and the opening (0.74 x 0.695 per cell) lets it
through with the doors open.
"""
from pathlib import Path
import math
import sys
import runpy
import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

source = Path(__file__).with_name("build_models.py")
globals().update(runpy.run_path(str(source), run_name="hardware_library"))
bpy.context.preferences.filepaths.save_version = 0

# ---------------------------------------------------------------------------
# Fonts, extra materials and baked decal textures

FONT = None
for candidate in ("/usr/share/fonts/truetype/google-fonts/ofl/archivoblack/ArchivoBlack-Regular.ttf",
                  "C:/Windows/Fonts/ariblk.ttf", "C:/Windows/Fonts/arialbd.ttf"):
    if Path(candidate).exists():
        FONT = bpy.data.fonts.load(candidate)
        break


def srgb(img):
    return np.where(img < .0031308, img*12.92, 1.055*np.clip(img, 0, None)**(1/2.4)-.055)


def image_material(name, pixels, metal, rough, normal=None):
    mat = material(name, (1, 1, 1), metal, rough)
    image = bake(name+" colour", srgb(pixels))
    image.colorspace_settings.name = "sRGB"
    tree = mat.node_tree
    shader = tree.nodes.get("Principled BSDF")
    node = tree.nodes.new("ShaderNodeTexImage")
    node.image = image
    node.location = (-600, 300)
    tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
    if normal is not None:
        nm = tree.nodes.new("ShaderNodeTexImage")
        nm.image = normal
        nm.location = (-600, -200)
        bump = tree.nodes.new("ShaderNodeNormalMap")
        tree.links.new(nm.outputs["Color"], bump.inputs["Color"])
        tree.links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    return mat


def hazard_pixels(size=128, a=(.98, .565, .025), b=(.018, .022, .026)):
    v, u = np.indices((size, size)) / size
    band = ((u + v) * 2) % 1 < .5
    rng = np.random.default_rng(18)
    grime = .88 + .12*np.sin(u*math.tau*3)*np.sin(v*math.tau*2) + rng.normal(0, .03, u.shape)
    img = np.where(band[..., None], np.array(a), np.array(b)) * grime[..., None]
    # Chipped paint: a few lighter scratches through both colours.
    for _ in range(18):
        y, x = rng.integers(0, size, 2)
        run = rng.integers(4, 14)
        img[y, (x + np.arange(run)) % size] = (.42, .43, .42)
    return img


def barcode_pixels(seed, w=256, h=64):
    rng = np.random.default_rng(seed)
    img = np.ones((h, w, 3)) * .82
    x = 14
    while x < w - 18:
        bw = int(rng.integers(2, 7))
        if rng.random() < .6:
            img[10:h-8, x:x+bw] = .03
        x += bw + int(rng.integers(1, 4))
    img[:, :6] = img[:, -6:] = .82
    return img


def tread_maps(size=128):
    # Diamond tread plate: alternating lozenges on a periodic lattice.
    v, u = np.indices((size, size)) * math.tau / size
    a, b = 4*(u + v), 4*(u - v)
    lozenge = np.exp(-6*np.sin(a/2)**2 - 1.2*np.sin(b)**2)
    alt = np.exp(-6*np.sin(b/2)**2 - 1.2*np.sin(a)**2)
    checker = (np.sin(a/2)*np.sin(b/2) > 0)
    height = np.where(checker, lozenge, alt) + np.random.default_rng(3).normal(0, .04, u.shape)
    dx, dy = (np.roll(height, 1, k) - np.roll(height, -1, k) for k in (1, 0))
    n = np.stack((dx*.9, dy*.9, np.ones_like(u)), -1)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return bake("Tread normal", n*.5 + .5)


crate_paint = material("Crate enamel", (.023, .355, .385), .14, .4)
coat(crate_paint, alloy_maps, .12, .09)
door_paint = material("Door enamel", (.023, .355, .385), .16, .36)
coat(door_paint, alloy_maps, .09, .08)
corner_paint = material("Corner orange", (.93, .26, .048), .12, .36)
coat(corner_paint, alloy_maps, .14, .1)
bay_liner = material("Bay liner", (.11, .15, .165), .35, .48)
coat(bay_liner, alloy_maps, .18, .1)
stencil = material("Stencil paint", (.86, .84, .74), 0, .62)
stencil_dark = material("Stencil ink", (.02, .03, .035), 0, .58)
webbing = material("Cargo strap", (.98, .5, .02), .02, .72)
coat(webbing, surface_maps("Strap weave", "weave", 128), .25, .1)
hazard = image_material("Hazard stripes", hazard_pixels(), .1, .5)
barcode = image_material("Crate code", barcode_pixels(44), 0, .55)
barcode_l = image_material("Crate code L", barcode_pixels(62), 0, .55)
tread = image_material("Tread plate", np.ones((4, 4, 3))*np.array((.075, .09, .1)), .7, .42, tread_maps())
emitter_glow = glow("Tractor emitter", (.12, 1., .86), 7)
emitter_soft = glow("Tractor coil", (.05, .62, .58), 2.5)
bay_lamp = glow("Bay lamp", (1., .88, .7), 5)
beacon_teal = glow("Crate beacon", (.12, 1., .85), 8)
beacon_amber = glow("Crate beacon amber", (1., .45, .04), 8)
lamp_red = glow("Bay status red", (1., .06, .03), 3)


def smooth_faces(obj, smooth=True):
    for face in obj.data.polygons:
        face.use_smooth = smooth
    return obj


def mesh_object(name, verts, faces, mat, uvs=None):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    if uvs is not None:
        layer = mesh.uv_layers.new(name="UVMap")
        for face in mesh.polygons:
            for loop in face.loop_indices:
                layer.data[loop].uv = uvs[mesh.loops[loop].vertex_index]
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(mat)
    return obj


def hull_patch(name, a0, a1, z0, z1, r, mat, thick=0., uv=(1., 1.), bevel=.005, segs=None):
    """Curved panel on the cylinder of radius r (a=0 faces Blender -Y). With a0 < a1
    the normals face outward; `thick` grows outward."""
    segs = segs or max(2, int(abs(a1 - a0) / (math.tau/96)) + 1)
    verts, uvs, faces = [], [], []
    for j, z in enumerate((z0, z1)):
        for i in range(segs + 1):
            a = a0 + (a1 - a0)*i/segs
            verts.append((r*math.sin(a), -r*math.cos(a), z))
            uvs.append((r*(a - a0)*uv[0], (z - z0)*uv[1]))
    for i in range(segs):
        faces.append((i, i + 1, segs + 2 + i, segs + 1 + i))
    obj = smooth_faces(mesh_object(name, verts, faces, mat, uvs))
    if thick:
        solid = obj.modifiers.new("Plate", "SOLIDIFY")
        solid.thickness = thick
        solid.offset = 1
        if bevel:
            bev = obj.modifiers.new("Rolled edge", "BEVEL")
            bev.width = min(bevel, thick*.45)
            bev.segments = 2
        obj.modifiers.new("Face normals", "WEIGHTED_NORMAL")
    return obj


def quad(name, center, w, h, a, mat, uv_scale=None, up=None):
    """Flat decal facing (sin a, -cos a, 0): width along the tangent, height along Z.
    With up='y' the quad lies flat (facing +Z), w along X and h along Y."""
    cx, cy, cz = center
    if up == "z":
        corners = [(-w/2, -h/2), (w/2, -h/2), (w/2, h/2), (-w/2, h/2)]
        verts = [(cx + x, cy + y, cz) for x, y in corners]
    else:
        t = (math.cos(a), math.sin(a), 0)
        verts = [(cx + t[0]*x, cy + t[1]*x, cz + y)
                 for x, y in [(-w/2, -h/2), (w/2, -h/2), (w/2, h/2), (-w/2, h/2)]]
    su, sv = uv_scale or (w/h, 1)
    uvs = [(0, 0), (su, 0), (su, sv), (0, sv)]
    return smooth_faces(mesh_object(name, verts, [(0, 1, 2, 3)], mat, uvs), False)


def text_mesh(name, body, size, mat, res=2):
    curve = bpy.data.curves.new(name, "FONT")
    curve.body = body
    if FONT:
        curve.font = FONT
    curve.size = size
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    curve.resolution_u = res
    carrier = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(carrier)
    deps = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(carrier.evaluated_get(deps))
    bpy.data.objects.remove(carrier, do_unlink=True)
    bpy.data.curves.remove(curve)
    mesh.materials.clear()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return smooth_faces(obj, False)


def stencil_flat(body, center, size, a, mat=stencil, res=2, face="side"):
    """Painted text on a flat face. face='side': facing (sin a, -cos a, 0); 'top': +Z."""
    obj = text_mesh(body, body, size, mat, res)
    obj.location = center
    obj.rotation_euler = (0, 0, a) if face == "top" else (math.pi/2, 0, a)
    return obj


def stencil_wrap(body, a_center, z, r, size, mat=stencil, res=2):
    """Painted text wrapped onto the cylinder (outward normal, reads left to right)."""
    obj = text_mesh(body, body, size, mat, res)
    for v in obj.data.vertices:
        x, y = v.co.x, v.co.y
        a = a_center + x/r
        v.co = (r*math.sin(a), -r*math.cos(a), z + y)
    return obj


def chamfer(name, pos, size, mat, w=.003):
    """Low-poly box with a single chamfer (44 triangles) for small hardware."""
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos)
    obj = finish(name, mat)
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bev = obj.modifiers.new("Chamfer", "BEVEL")
    bev.width = w
    bev.segments = 1
    obj.modifiers.new("Face normals", "WEIGHTED_NORMAL")
    return obj


def hoop(name, z, radius, minor, mat, x=0, y=0, major=32, minor_segs=6):
    bpy.ops.mesh.primitive_torus_add(major_segments=major, minor_segments=minor_segs,
                                     major_radius=radius, minor_radius=minor, location=(x, y, z))
    return finish(name, mat)


def scuff(center, axis, r, mat=edge):
    """Polished wear spot: a flat hexagon lying on a face whose normal is +-axis."""
    verts = []
    for i in range(6):
        a = i*math.tau/6 + .3
        d = [0, 0, 0]
        others = [k for k in range(3) if k != axis]
        d[others[0]] = r*math.cos(a)*(1.4 if i % 2 else 1)
        d[others[1]] = r*math.sin(a)
        verts.append(tuple(center[k] + d[k] for k in range(3)))
    face = list(range(6)) if center[axis] > 0 else list(reversed(range(6)))
    if axis == 1:
        face.reverse()
    obj = mesh_object("Scuff", verts, [tuple(face)], mat, [(0, 0)]*6)
    return smooth_faces(obj, False)


def flange_lite(z):
    """build_models.flange() look with lighter latches and decal scuffs."""
    ring("Gasket", z, .652, .022, graphite)
    for angle in (.19, .23, 1.35, 2.4, 3.8, 5.65):
        p = (.6745*math.sin(angle), -.6745*math.cos(angle), z)
        verts = [(p[0] + math.cos(angle)*dx, p[1] + math.sin(angle)*dx, z + dz)
                 for dx, dz in ((-.03, -.003), (.03, -.003), (.03, .003), (-.03, .003))]
        smooth_faces(mesh_object("Seating scuff", verts, [(0, 1, 2, 3)], edge, [(0, 0)]*4), False)
    for i in range(12):
        a = i*math.tau/12
        bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=6, location=(.659*math.cos(a), .659*math.sin(a), z))
        latch = finish("Latch", metal)
        latch.scale = (.026, .026, .032)


def rivet(center, a, r, mat=edge):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=6, ring_count=3, radius=1, location=center)
    obj = finish("Rivet", mat)
    obj.scale = (r, r*.55, r)
    obj.rotation_euler.z = a
    return obj


def rod(name, p, axis, radius, length, mat, verts=12):
    """Cylinder along 'x', 'y' or 'z'."""
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=length, location=p)
    obj = finish(name, mat)
    obj.rotation_euler = {"x": (0, math.pi/2, 0), "y": (math.pi/2, 0, 0), "z": (0, 0, 0)}[axis]
    bev = obj.modifiers.new("Machined edge", "BEVEL")
    bev.width = min(.004, radius*.3)
    bev.segments = 1
    return obj


# ---------------------------------------------------------------------------
# Crates. Everything stays inside the +-size/2 cube (physics box = visual box).

def crate(size, large):
    h = size/2
    f = .05 if large else .036          # frame bar section
    c = .12 if large else .082          # corner cap
    skin = h - (.016 if large else .012)  # panel surface
    panel("Crate shell", (0, 0, 0), (2*skin,)*3, crate_paint, .01)

    # Frame: 12 edge bars between the corner caps.
    for axis in range(3):
        others = [k for k in range(3) if k != axis]
        for s1 in (-1, 1):
            for s2 in (-1, 1):
                p, dims = [0, 0, 0], [0, 0, 0]
                p[others[0]] = s1*(h - f/2)
                p[others[1]] = s2*(h - f/2)
                dims[axis] = size - 2*c + .01
                dims[others[0]] = dims[others[1]] = f
                panel("Frame bar", tuple(p), tuple(dims), metal, .007 if large else .006)

    # Corner caps with polished scuffs (and gussets + bolts on the heavy crate).
    rng = np.random.default_rng(7 if large else 5)
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                center = (sx*(h - c/2), sy*(h - c/2), sz*(h - c/2))
                panel("Corner cap", center, (c,)*3, corner_paint, .0155 if large else .013)
                axis = int(rng.integers(0, 3))
                p = [sx*(h - c/2 + .004), sy*(h - c/2 + .004), sz*(h - c/2 + .004)]
                p[axis] = (sx, sy, sz)[axis]*(h - .0016)
                p[axis] = (sx, sy, sz)[axis]*(h - .0004)
                scuff(tuple(p), axis, .013)
                if large:
                    for k in (0, 1):
                        if k == 0:
                            pos, dims = (sx*(skin + .003), sy*(h - c - .035), sz*(h - c/2 - .01)), (.008, .07, c*.75)
                        else:
                            pos, dims = (sx*(h - c - .035), sy*(skin + .003), sz*(h - c/2 - .01)), (.07, .008, c*.75)
                        chamfer("Gusset", pos, dims, graphite, .002)
                        bolt = (sx*(h - .0042), sy*(h - c/2), sz*(h - c/2)) if k == 0 else \
                               (sx*(h - c/2), sy*(h - .0042), sz*(h - c/2))
                        disk("Cap bolt", bolt, .012, .008, steel,
                             (0, math.pi/2, 0) if k == 0 else (math.pi/2, 0, 0), 8)

    # Front/back (+-Y): big class letter and the line stencils.
    letter = "L" if large else "S"
    for a in (0, math.pi):
        n = (math.sin(a), -math.cos(a))
        off = skin + .0015
        stencil_flat(letter, (n[0]*off, n[1]*off, size*.07), size*.42, a, stencil, res=4)
        stencil_flat("CHUBZ CARGO", (n[0]*off, n[1]*off, -size*.17), size*.075, a, stencil, 2)
        if large:
            stencil_flat("HEAVY  80 KG", (n[0]*off, n[1]*off, -size*.255), size*.06, a, stencil, 2)
            quad("Hazard band", (n[0]*(skin + .0012), n[1]*(skin + .0012), -size*.355),
                 size - 2*c, .045, a, hazard, ((size - 2*c)/.09, .5))
        else:
            stencil_flat("30 KG", (n[0]*off, n[1]*off, -size*.27), size*.055, a, stencil, 2)

    # Sides (+-X): recessed grab handle, code label, pressed ribs on the small crate.
    for a in (math.pi/2, -math.pi/2):
        n = (math.sin(a), -math.cos(a))
        zh = size*.2
        chamfer("Handle pocket", (n[0]*(skin + .002), 0, zh), (.006, .16 if large else .15, .07), graphite, .004)
        panel("Handle bar", (n[0]*(skin + .0055), 0, zh + .008),
              (.011, .13 if large else .12, .016), orange if large else polymer, .006)
        for e in (-1, 1):
            chamfer("Handle standoff", (n[0]*(skin + .004), e*.055, zh + .008), (.012, .016, .02), metal, .003)
        quad("Code label", (n[0]*(skin + .0012), 0, -size*.2), .12, .03, a,
             barcode_l if large else barcode, (1, 1))
        stencil_flat("CC-0" + ("62" if large else "44"), (n[0]*(skin + .0015), 0, -size*.27),
                     size*.045, a, stencil, 1)
        if not large:
            for rz in (-.36, .36):
                rib = chamfer("Rib", (n[0]*(skin + .004), 0, rz*size), (size - 2*f - .01, .008, .018), metal, .003)
                rib.rotation_euler.z = a

    # Straps on the large crate: loops over the lid, sides and floor at y = +-0.2 size.
    if large:
        for y in (-.2*size, .2*size):
            w = .05
            chamfer("Strap", (0, y, skin + .003), (size - 2*f, w, .006), webbing, .002)
            chamfer("Strap", (0, y, -skin - .003), (size - 2*f, w, .006), webbing, .002)
            for sx in (-1, 1):
                chamfer("Strap", (sx*(skin + .003), y, 0), (.006, w, size - 2*f), webbing, .002)
                chamfer("Buckle", (sx*(skin + .008), y, -.05*size), (.01, w + .016, .05), steel, .003)
                chamfer("Buckle bar", (sx*(skin + .012), y, -.05*size), (.006, w + .02, .012), edge, .002)

    # Lid: beacon in a guard ring, "UP" arrow.
    top = skin
    beacon = beacon_amber if large else beacon_teal
    bx, by = (-.26*size, 0) if large else (-.24*size, .24*size)
    ux, uy = (.17*size, -.06*size) if large else (.16*size, -.2*size)
    disk("Beacon base", (bx, by, top + .002), .04, .006, graphite, (0, 0, 0), 20)
    ball("Beacon dome", (bx, by, top - .002), (.027, .027, .013), beacon)
    hoop("Beacon guard", top + .006, .036, .004, metal, bx, by, 20, 5)
    stencil_flat("UP", (ux, uy, top + .0015), size*.07, 0, stencil, 2, face="top")
    verts = [(ux - .04, uy + .08*size, top + .0015), (ux + .04, uy + .08*size, top + .0015),
             (ux, uy + .15*size, top + .0015)]
    smooth_faces(mesh_object("Up arrow", verts, [(0, 1, 2)], stencil, [(0, 0), (1, 0), (.5, 1)]), False)
    # Skids underneath.
    for y in (-.3*size, .3*size):
        chamfer("Skid", (0, y, -skin - .006), (size - 2*c, .05, .012), graphite, .003)


def crate_small():
    crate(.44, False)


def crate_large():
    crate(.62, True)


# ---------------------------------------------------------------------------
# G-01 Cargo Bay.  Blender frame: Z up, opening towards -Y.

R = .655            # outer skin
HALF_W = .37        # cell half width (x)
BACK = .45          # back wall (Blender +y)
Z_OPEN = .71        # cells span z in [-.71,-.015] and [.015,.71]
MID = .015          # half thickness of the floor between the cells
SLOT_Z = (Z_OPEN + MID)/2
A_OPEN = math.asin(HALF_W/R)       # hull edge of the opening (34.4 deg)
A_DOOR = .662                       # door leaf reaches this angle (covers the jamb)
A_HINGE = .7                        # hinge axis angle
R_HINGE = .695
Z_DOOR = .727
HINGE = (R_HINGE*math.sin(A_HINGE), -R_HINGE*math.cos(A_HINGE))
OPEN_DEG = 105.


def hull():
    bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=R, depth=1.6, location=(0, 0, 0))
    skin = finish("Hull skin", enamel)
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, (BACK - 1.)/2, 0))
    cells = bpy.context.object
    cells.dimensions = (2*HALF_W, 1. + BACK, 2*Z_OPEN)
    cells.data.materials.append(bay_liner)
    mod = skin.modifiers.new("Cells", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    mod.material_mode = "TRANSFER"
    mod.object = cells
    apply_modifiers(skin)
    bpy.data.objects.remove(cells, do_unlink=True)
    with bpy.context.temp_override(object=skin, active_object=skin, selected_objects=[skin],
                                   selected_editable_objects=[skin]):
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(30))
    bev = skin.modifiers.new("Machined edge", "BEVEL")
    bev.width = .006
    bev.segments = 2
    bev.limit_method = "ANGLE"
    skin.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
    return skin


def emitter(k, zc):
    """Tractor-beam emitter on the back wall of cell k (faces Blender -Y = Godot +Z)."""
    face_y = .385
    root = bpy.data.objects.new(f"Emitter{k}", None)
    bpy.context.collection.objects.link(root)
    root.empty_display_type = "SINGLE_ARROW"
    root.empty_display_size = .15
    root.location = (0, face_y, zc)
    before = set(bpy.data.objects)
    y = BACK
    side_on = (math.pi/2, 0, 0)
    disk("Emitter base", (0, y - .006, zc), .2, .014, graphite, side_on, 32)
    disk("Emitter housing", (0, y - .03, zc), .15, .04, metal, side_on, 32)
    ring("Coil", zc, .128, .012, emitter_soft, 0, y - .052).rotation_euler.x = math.pi/2
    disk("Lens bezel", (0, y - .052, zc), .1, .012, graphite, side_on, 32)
    disk("Emitter lens", (0, face_y + .001, zc), .082, .008, emitter_glow, side_on, 32)
    ring("Focus ring", zc, .175, .007, metal, 0, face_y + .004).rotation_euler.x = math.pi/2
    for i in range(3):
        a = i*math.tau/3 + math.pi/2
        x, z = .19*math.cos(a), zc + .19*math.sin(a)
        chamfer("Prong", (x, y - .035, z), (.026, .06, .026), graphite, .004)
        panel("Prong tip", (x*.95, face_y + .012, zc + (z - zc)*.95), (.03, .02, .03), orange, .006)
    for i in range(8):
        a = i*math.tau/8 + math.pi/8
        rivet((.18*math.cos(a), y - .014, zc + .18*math.sin(a)), 0, .009, steel)
    inverse = Matrix.Translation(root.location).inverted()
    for o in set(bpy.data.objects) - before:
        o.parent = root
        o.matrix_parent_inverse = inverse
    return root


def cell_dressing(k, zc):
    floor = zc - (SLOT_Z - MID)      # = -.71 for k=0, .015 for k=1
    ceil = zc + (SLOT_Z - MID)
    # Tread plate floor insert and the yellow footprint of a large crate.
    quad("Floor tread", (0, (BACK - .5)/2, floor + .001), 2*HALF_W - .02, BACK + .5,
         0, tread, (5, 6.4), up="z")
    for (cx, cy, w, hgt) in ((0, -.31, .64, .014), (0, .31, .64, .014), (-.31, 0, .014, .64), (.31, 0, .014, .64)):
        quad("Footprint", (cx, cy, floor + .0018), w, hgt, 0, yellow, (1, 1), up="z")
    quad("Sill stripes", (0, -.505, floor + .0022), 2*HALF_W - .03, .05, 0, hazard,
         ((2*HALF_W - .03)/.1, .5), up="z")
    # Side walls: vertical ribs, lamps along the upper corners, stencils.
    for sx in (-1, 1):
        x = sx*HALF_W
        for y in (-.32, -.02, .28):
            chamfer("Wall rib", (x - sx*.007, y, zc), (.014, .03, ceil - floor - .01), graphite, .004)
        housing = panel("Lamp housing", (x - sx*.012, -.02, ceil - .026), (.024, .78, .04), graphite, .006)
        lamp = panel("Bay lamp", (x - sx*.025, -.02, ceil - .028), (.006, .74, .022), bay_lamp, .002)
        for y in (-.25, .2):
            chamfer("Tie-down", (x - sx*.006, y, floor + .06), (.012, .05, .03), steel, .004)
        stencil_flat(f"BAY {k + 1}", (x - sx*.0015, .12, zc + .12), .06, -sx*math.pi/2, stencil, 2)
    # Back wall: load limit and chevrons around the emitter.
    stencil_flat("MAX 80 KG", (0, BACK - .0015, zc + .265), .045, 0, stencil, 2)
    for sx in (-1, 1):
        quad("Back stripes", (sx*.29, BACK - .0012, zc - .2), .1, .16, 0, hazard, (1, 1.6))
        panel("Status lamp", (sx*.29, BACK - .006, zc + .2), (.03, .012, .03),
              lamp_red if k == 0 and sx < 0 else led_green, .006)


def door_leaf(side):
    """One clamshell leaf. side=+1 covers x>0 (DoorL), -1 covers x<0 (DoorR)."""
    a0, a1 = (.0025, A_DOOR) if side > 0 else (-A_DOOR, -.0025)
    leaf = hull_patch("Door leaf", a0, a1, -Z_DOOR, Z_DOOR, R + .009, door_paint, .022, (1.3, 1.3), .006)
    # Solidify keeps the outer skin on slot 0 (enamel); the inner face gets the liner.
    leaf.data.materials.append(bay_liner)
    leaf.modifiers["Plate"].material_offset = 1
    leaf.modifiers["Plate"].material_offset_rim = 1
    rim_r = R + .009 + .022
    # Raised perimeter rails and a mid rib aligned with the cell floor.
    for z0, z1 in ((-Z_DOOR + .002, -Z_DOOR + .04), (Z_DOOR - .04, Z_DOOR - .002), (-.025, .025)):
        hull_patch("Door rail", a0, a1, z0, z1, rim_r - .004, metal, .008, (3, 3), 0)
    for a in ((a1 - .025, a1 - .002) if side > 0 else (a0 + .002, a0 + .025),
              (a0, a0 + .03) if side > 0 else (a1 - .03, a1)):
        hull_patch("Door rail", a[0], a[1], -Z_DOOR + .04, Z_DOOR - .04, rim_r - .004, metal, .008, (3, 3), 0)
    # Hazard stripe band along the meeting edge.
    seam = (a0 + .035, a0 + .11) if side > 0 else (a1 - .11, a1 - .035)
    hull_patch("Seam stripes", seam[0], seam[1], -Z_DOOR + .05, Z_DOOR - .05, rim_r + .0008, hazard,
               0, (1/.05, 1/.05))
    # Orange grab handle and latch dogs at the seam.
    a_h = a0 + .16 if side > 0 else a1 - .16
    for z in (.33, -.4):
        rr = rim_r + .028
        p = (rr*math.sin(a_h), -rr*math.cos(a_h), z)
        bar = panel("Door handle", p, (.026, .026, .2), orange, .01)
        bar.rotation_euler.z = a_h
        for e in (-1, 1):
            q = ((rim_r + .012)*math.sin(a_h), -(rim_r + .012)*math.cos(a_h), z + e*.085)
            chamfer("Handle standoff", q, (.022, .03, .022), metal, .004).rotation_euler.z = a_h
    for z in (-.55, -.18, .18, .55):
        aa = a0 + .012 if side > 0 else a1 - .012
        p = ((rim_r + .004)*math.sin(aa), -(rim_r + .004)*math.cos(aa), z)
        chamfer("Latch dog", p, (.03, .014, .05), graphite, .004).rotation_euler.z = aa
    # Stencils: "G-01" on the right leaf (x<0), "CARGO" on the left leaf.
    mid = (a0 + a1)/2 + side*.05
    stencil_wrap("CARGO" if side > 0 else "G-01", mid, .5, rim_r + .001, .085, stencil, 2)
    stencil_wrap("BAY 2", mid, .15, rim_r + .001, .045, stencil, 2)
    stencil_wrap("BAY 1", mid, -.24, rim_r + .001, .045, stencil, 2)
    for z in (-.6, -.12, .26, .62):
        for aa in (a0 + .05, a1 - .05):
            rivet(((rim_r - .001)*math.sin(aa), -(rim_r - .001)*math.cos(aa), z), aa, .008)
    # Hinge arms and the moving knuckles (between the fixed ones on the hull).
    ah = A_HINGE*side
    hx, hy = R_HINGE*math.sin(ah), -R_HINGE*math.cos(ah)
    for z in (-.5, 0, .5):
        rod("Door knuckle", (hx, hy, z), "z", .017, .15, metal, 14)
        ae = side*(A_DOOR - .03)
        ex, ey = (R + .02)*math.sin(ae), -(R + .02)*math.cos(ae)
        arm = panel("Hinge arm", ((hx + ex)/2, (hy + ey)/2, z), (math.hypot(hx - ex, hy - ey) + .02, .018, .12),
                    graphite, .005)
        arm.rotation_euler.z = math.atan2(hy - ey, hx - ex)
    return leaf


def bay_exterior():
    # Interface flanges and latch rings, compatible with the Small stack (r .68).
    for sign in (-1, 1):
        tube("Interface flange", sign*.815, .685, .685, .07, metal)
        flange_lite(sign*.765)
        hoop("Worn edge", sign*.84, .671, .008, edge, major=64, minor_segs=4)
    # Jamb, header and sill trims framing the opening (doors rest on them).
    for sign in (-1, 1):
        lo, hi = sorted((sign*A_OPEN, sign*(A_HINGE + .07)))
        hull_patch("Jamb", lo, hi, -Z_DOOR - .02, Z_DOOR + .02, R, graphite, .008, (3, 3), 0)
    for z0, z1 in ((Z_OPEN, Z_DOOR + .02), (-Z_DOOR - .02, -Z_OPEN)):
        hull_patch("Header", -A_HINGE - .07, A_HINGE + .07, z0, z1, R, graphite, .008, (3, 3), 0)
    # Fixed hinge knuckles on the hull.
    for side in (-1, 1):
        ah = A_HINGE*side
        hx, hy = R_HINGE*math.sin(ah), -R_HINGE*math.cos(ah)
        for z in (-.67, -.25, .25, .67):
            length = .08 if abs(z) > .6 else .17
            zz = z if abs(z) < .6 else math.copysign(.66, z)
            rod("Hinge knuckle", (hx, hy, zz), "z", .017, length, edge, 14)
        for z in (-.68, .68):
            mount = panel("Hinge mount", ((R + .012)*math.sin(ah + side*.04), -(R + .012)*math.cos(ah + side*.04), z),
                          (.07, .03, .05), graphite, .006)
            mount.rotation_euler.z = ah
        for z in (-.705, .705):
            disk("Pin cap", (hx, hy, z), .012, .01, steel, (0, 0, 0), 10)
    # Teal identification bands around the back (the doors take the front).
    for z0, z1 in ((.56, .66), (-.66, -.56)):
        hull_patch("Cargo band", A_HINGE + .07, math.tau - A_HINGE - .07, z0, z1, R, teal, .004, (3, 3), 0)
        for zz in (z0 + .012, z1 - .012):
            for i in range(16):
                a = A_HINGE + .14 + i*(math.tau - 2*A_HINGE - .28)/15
                rivet(((R + .004)*math.sin(a), -(R + .004)*math.cos(a), zz), a, .006)
    # Stencils on the back and sides.
    stencil_wrap("G-01 CARGO BAY", math.pi, .2, R + .0012, .075, stencil_dark, 2)
    stencil_wrap("CHUBZ", math.pi, .02, R + .0012, .13, stencil_dark, 2)
    for a in (math.pi/2 + .15, -math.pi/2 - .15):
        stencil_wrap("NO STEP", a, .45, R + .0012, .04, stencil_dark, 2)
    for a in (-2.05,):
        hull_patch("Side stripes", a - .08, a + .08, -.44, -.32, R + .0008, hazard, 0, (1/.06, 1/.06))
    # Lifting lugs, service lines and vents on the back half.
    for a in (math.pi/2, math.pi, -math.pi/2):
        lug = panel("Lifting lug", (.69*math.sin(a), -.69*math.cos(a), .74), (.07, .05, .05), orange, .007)
        lug.rotation_euler.z = a
    def on_hull(a, r):
        return r*math.sin(a), -r*math.cos(a)
    x, y = on_hull(2.39, .687)
    tube("Service line", -.02, .028, .028, 1.3, copper, x, y)
    for z in (-.55, -.18, .18, .55):
        rod("Clamp", (x, y, z), "z", .04, .035, metal, 16)
    x, y = on_hull(2.25, .68)
    tube("Power line", -.02, .02, .02, 1.3, graphite, x, y)
    for z in (-.5, 0, .5):
        rod("Clamp", (x, y, z), "z", .03, .03, metal, 12)
    for i in range(5):
        x, y = on_hull(1.95, R + .01)
        panel("Vent", (x, y, -.45 + i*.055), (.2, .03, .028), graphite, .008).rotation_euler.z = 1.95
    a = -2.05
    cover = panel("Access cover", ((R + .006)*math.sin(a), -(R + .006)*math.cos(a), .05), (.26, .02, .36), paint, .02)
    cover.rotation_euler.z = a
    for dz in (-.15, .15):
        for dx in (-.105, .105):
            p = ((R + .017)*math.sin(a) + dx*math.cos(a), -(R + .017)*math.cos(a) + dx*math.sin(a), .05 + dz)
            rivet(p, a, .01, metal)
    # Status lamps beside the opening.
    for side in (-1, 1):
        a = side*(A_HINGE + .14)
        p = ((R + .012)*math.sin(a), -(R + .012)*math.cos(a), .64)
        panel("Door lamp housing", p, (.05, .025, .05), graphite, .008).rotation_euler.z = a
        p = ((R + .026)*math.sin(a), -(R + .026)*math.cos(a), .64)
        ball("Door lamp", p, (.016, .008, .016), led_amber).rotation_euler.z = a
    # Panel seams.
    for z in (-.3, .3):
        hull_patch("Seam", A_HINGE + .07, math.tau - A_HINGE - .07, z - .004, z + .004, R - .0005, graphite, 0)


def cargo_bay():
    hull()
    bay_exterior()
    # Cell floor between the two cells, its hazard edge and the bulkhead lip.
    panel("Cell floor", (0, (BACK - .53)/2, 0), (2*HALF_W, BACK + .53, 2*MID), graphite, .004)
    quad("Floor edge stripes", (0, -.531, 0), 2*HALF_W - .02, 2*MID - .006, 0, hazard,
         ((2*HALF_W - .02)/(2*MID), 1))
    for k, zc in enumerate((-SLOT_Z, SLOT_Z)):
        slot = bpy.data.objects.new(f"Slot{k}", None)
        bpy.context.collection.objects.link(slot)
        slot.empty_display_type = "CUBE"
        slot.empty_display_size = .31
        slot.location = (0, 0, zc)
        cell_dressing(k, zc)
        emitter(k, zc)
    for side, name in ((1, "DoorL"), (-1, "DoorR")):
        pivot = bpy.data.objects.new(name, None)
        bpy.context.collection.objects.link(pivot)
        pivot.empty_display_type = "ARROWS"
        pivot.empty_display_size = .1
        pivot.location = (HINGE[0]*side, HINGE[1], 0)
        before = set(bpy.data.objects)
        door_leaf(side)
        inverse = Matrix.Translation(pivot.location).inverted()
        for o in set(bpy.data.objects) - before:
            o.parent = pivot
            o.matrix_parent_inverse = inverse


# ---------------------------------------------------------------------------
# Export helpers

def collect(name, build):
    before = set(bpy.data.objects)
    build()
    objects = set(bpy.data.objects) - before
    group = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(group)
    for obj in objects:
        for old in list(obj.users_collection):
            old.objects.unlink(obj)
        group.objects.link(obj)
    return group


def batch_world(objects, name):
    """Duplicate, apply modifiers and world transforms, and join into one mesh
    (custom normals survive the join, like build_models.export)."""
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    meshes = [o for o in objects if o.type in ("MESH", "CURVE", "FONT")]
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.duplicate()
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.join()
    out = bpy.context.object
    out.name = name
    out.data.name = name
    return out


def triangles(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def export_glb(name, selection):
    bpy.ops.object.select_all(action="DESELECT")
    for o in selection:
        o.select_set(True)
    pending = SOURCE / f"{name}.pending.glb"
    bpy.ops.export_scene.gltf(filepath=str(pending), use_selection=True, export_apply=True)
    pending.replace(MODELS / f"{name}.glb")


def export_crate(name, build):
    group = collect(name, build)
    mesh = batch_world(group.objects, "CrateMesh")
    lo = [min(v.co[i] for v in mesh.data.vertices) for i in range(3)]
    hi = [max(v.co[i] for v in mesh.data.vertices) for i in range(3)]
    print(f"{name}: {triangles(mesh)} tris, bbox {[round(x, 4) for x in lo]} .. {[round(x, 4) for x in hi]}")
    export_glb(name, [mesh])
    bpy.data.objects.remove(mesh, do_unlink=True)
    return group


def bvh(obj, matrix=None):
    me = obj.data
    m = matrix if matrix is not None else obj.matrix_world
    verts = [m @ v.co for v in me.vertices]
    return BVHTree.FromPolygons(verts, [tuple(p.vertices) for p in me.polygons])


def box_bvh(center, half):
    cx, cy, cz = center
    hx, hy, hz = half
    verts = [(cx + sx*hx, cy + sy*hy, cz + sz*hz) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    return BVHTree.FromPolygons([Vector(v) for v in verts], faces)


def door_matrix(side, degrees):
    """World matrix of a door leaf mesh (built at the hinge, local) opened by `degrees`
    around Blender +Z = Godot +Y. DoorL (side +1) uses +deg, DoorR (side -1) -deg."""
    pivot = Matrix.Translation((HINGE[0]*side, HINGE[1], 0))
    return pivot @ Matrix.Rotation(math.radians(degrees), 4, "Z")


def check_bay(static, leaves):
    """Geometric acceptance: crate L fits each slot with 3 cm, passes the opening with
    the doors open, and the leaves sweep 0..105 deg without touching the hull."""
    ok = True
    tree = bvh(static)
    margin = .03
    for k, zc in enumerate((-SLOT_Z, SLOT_Z)):
        hits = tree.overlap(box_bvh((0, 0, zc), (.31 + margin,)*3))
        print(f"slot{k}: L crate +3 cm overlaps static: {len(hits)}")
        ok &= not hits
    open_trees = [bvh(leaf, door_matrix(side, side*OPEN_DEG)) for side, leaf in leaves]
    for k, zc in enumerate((-SLOT_Z, SLOT_Z)):
        worst = 0
        for step in range(29):
            y = -step*.05
            box = box_bvh((0, y, zc), (.31 + .02, .31 + .02, .31 + .02))
            worst += len(tree.overlap(box)) + sum(len(t.overlap(box)) for t in open_trees)
        print(f"slot{k}: L crate (+2 cm) sliding out through the open doors: {worst} hits")
        ok &= worst == 0
    for side, leaf in leaves:
        bad = []
        for deg in range(0, int(OPEN_DEG) + 1, 5):
            t = bvh(leaf, door_matrix(side, side*deg))
            hits = tree.overlap(t) if deg else []
            if hits:
                bad.append(deg)
                if len(bad) == 1 or deg == OPEN_DEG:
                    spots = {tuple(round(c, 2) for c in static.data.polygons[i].center) for i, _ in hits[:400]}
                    print(f"  {deg} deg hits near", sorted(spots)[:12])
        # Direction check: the leaf centroid must move to Blender -Y (Godot +Z).
        centre = sum((v.co for v in leaf.data.vertices), Vector()) / len(leaf.data.vertices)
        c0 = door_matrix(side, 0) @ centre
        c1 = door_matrix(side, side*OPEN_DEG) @ centre
        print(f"door side {side:+d}: rot {side*OPEN_DEG:+.0f} deg; centroid y {c0.y:.3f} -> {c1.y:.3f}, "
              f"x {c0.x:.3f} -> {c1.x:.3f}; hull hits at {bad or 'none'}")
        ok &= not bad and c1.y < c0.y - .05 and side*(c1.x - c0.x) > .2
    print("cargo bay geometry check:", "OK" if ok else "FAILED")
    return ok


def export_bay():
    group = collect("cargo_bay", cargo_bay)
    objs = set(group.objects)
    pivots = {n: bpy.data.objects[n] for n in ("DoorL", "DoorR", "Emitter0", "Emitter1", "Slot0", "Slot1")}
    def descendants(root):
        out = []
        for c in root.children:
            out.append(c)
            out += descendants(c)
        return out
    door_parts = {n: descendants(pivots[n]) for n in ("DoorL", "DoorR")}
    emit_parts = {n: descendants(pivots[n]) for n in ("Emitter0", "Emitter1")}
    moving = set(sum(door_parts.values(), [])) | set(sum(emit_parts.values(), [])) | set(pivots.values())
    static = batch_world([o for o in objs if o not in moving], "CargoBay")
    exported = [static]
    leaves = []
    for name, parts in door_parts.items():
        leaf = batch_world(parts, name + "_leaf")
        hinge = pivots[name].matrix_world.translation.copy()
        leaf.data.transform(Matrix.Translation(-hinge))
        leaf.parent = pivots[name]
        leaf.matrix_parent_inverse = Matrix.Identity(4)
        leaves.append((1 if name == "DoorL" else -1, leaf))
        exported.append(leaf)
    for name, parts in emit_parts.items():
        hw = batch_world(parts, name + "_hw")
        hw.data.transform(Matrix.Translation(-pivots[name].matrix_world.translation))
        hw.parent = pivots[name]
        hw.matrix_parent_inverse = Matrix.Identity(4)
        exported.append(hw)
    total = sum(triangles(o) for o in exported)
    print("cargo_bay tris:", {o.name: triangles(o) for o in exported}, "total", total)
    ok = check_bay(static, leaves)
    export_glb("cargo_bay", exported + list(pivots.values()))
    for o in exported:
        bpy.data.objects.remove(o, do_unlink=True)
    return group, ok


crate_small_group = export_crate("crate_small", crate_small)
crate_large_group = export_crate("crate_large", crate_large)
bay_group, bay_ok = export_bay()

# Review layout in the source file; instance offsets let render_cargo.py place
# collection instances at the local origins.
for group, dx in ((crate_small_group, -1.3), (crate_large_group, -2.3)):
    group.instance_offset = (dx, 0, 0)
    for obj in group.objects:
        if obj.parent is None:
            obj.location.x += dx
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "cargo.blend"))
if not bay_ok:
    sys.exit(1)
