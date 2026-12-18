"""Studio renders of the G-01 Cargo Bay and the S/L crates (Cycles, CPU).

Run after tools/build_cargo.py:
  /home/claude/tools/bpyenv/bin/python tools/render_cargo.py [hero closed crates] [--preview]
Writes docs/renders/v018/cargo_hero.png, cargo_closed.png, crates.png
(--preview: small, few samples, into builds/v18_cargo-art/).
"""
from pathlib import Path
import math
import sys
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
PREVIEW = "--preview" in sys.argv
SHOTS = [a for a in sys.argv[1:] if not a.startswith("-") and not a.endswith(".py")] or ["hero", "closed", "crates"]
OUT = ROOT / ("builds/v18_cargo-art" if PREVIEW else "docs/renders/v018")
OUT.mkdir(parents=True, exist_ok=True)
FLOOR = -.85


def node_material(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    return mat, mat.node_tree


def setup_scene():
    bpy.ops.wm.open_mainfile(filepath=str(ROOT / "assets/source/cargo.blend"))
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    cy = scene.cycles
    cy.device = "CPU"
    cy.samples = 20 if PREVIEW else 64
    cy.adaptive_threshold = .03 if PREVIEW else .02
    cy.use_denoising = True
    cy.denoiser = "OPENIMAGEDENOISE"
    cy.max_bounces = 6
    cy.diffuse_bounces = 3
    cy.glossy_bounces = 3
    cy.transmission_bounces = 4
    cy.transparent_max_bounces = 12
    cy.caustics_reflective = cy.caustics_refractive = False
    cy.sample_clamp_indirect = 8
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 2
    scene.render.resolution_x, scene.render.resolution_y = (800, 450) if PREVIEW else (1280, 720)
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.compression = 15
    scene.view_settings.view_transform = "AgX"
    try:
        scene.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    scene.view_settings.exposure = 0
    # The crate collections stay in the file for instancing only.
    for name in ("crate_small", "crate_large"):
        bpy.context.view_layer.layer_collection.children[name].exclude = True
    return scene


def world():
    w = bpy.data.worlds.new("Studio teal")
    bpy.context.scene.world = w
    w.use_nodes = True
    t = w.node_tree
    t.nodes.clear()
    coord = t.nodes.new("ShaderNodeTexCoord")
    sep = t.nodes.new("ShaderNodeSeparateXYZ")
    ramp = t.nodes.new("ShaderNodeValToRGB")
    bg = t.nodes.new("ShaderNodeBackground")
    out = t.nodes.new("ShaderNodeOutputWorld")
    t.links.new(coord.outputs["Generated"], sep.inputs[0])
    t.links.new(sep.outputs["Z"], ramp.inputs["Fac"])
    ramp.color_ramp.elements[0].position = .35
    ramp.color_ramp.elements[0].color = (.004, .016, .018, 1)
    ramp.color_ramp.elements[1].position = 1.
    ramp.color_ramp.elements[1].color = (.06, .19, .2, 1)
    mid = ramp.color_ramp.elements.new(.62)
    mid.color = (.03, .1, .11, 1)
    t.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = .9
    t.links.new(bg.outputs[0], out.inputs[0])


def backdrop():
    """Floor with a curved cyclorama, dark teal with a soft radial falloff."""
    import bmesh
    mesh = bpy.data.meshes.new("Cyclorama")
    bm = bmesh.new()
    rows = []
    profile = [(-14, 0)] + [(6 + 3*math.sin(i/12*math.pi/2), 3 - 3*math.cos(i/12*math.pi/2)) for i in range(13)] + [(9, 14)]
    for y, z in profile:
        rows.append([bm.verts.new((x, y, z + FLOOR)) for x in (-20, -6, 0, 6, 20)])
    for r0, r1 in zip(rows, rows[1:]):
        for i in range(4):
            bm.faces.new((r0[i], r0[i + 1], r1[i + 1], r1[i]))
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("Cyclorama", mesh)
    bpy.context.scene.collection.objects.link(obj)
    for p in mesh.polygons:
        p.use_smooth = True
    mat, t = node_material("Backdrop")
    bsdf = t.nodes["Principled BSDF"]
    coord = t.nodes.new("ShaderNodeTexCoord")
    grad = t.nodes.new("ShaderNodeTexGradient")
    grad.gradient_type = "SPHERICAL"
    mapping = t.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (.09, .09, .09)
    ramp = t.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (.006, .02, .023, 1)
    ramp.color_ramp.elements[1].color = (.028, .105, .112, 1)
    t.links.new(coord.outputs["Object"], mapping.inputs["Vector"])
    t.links.new(mapping.outputs["Vector"], grad.inputs["Vector"])
    t.links.new(grad.outputs["Fac"], ramp.inputs["Fac"])
    t.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = .42
    bsdf.inputs["Specular IOR Level"].default_value = .35
    mesh.materials.append(mat)
    return obj


def area(name, loc, target, power, size, color):
    data = bpy.data.lights.new(name, "AREA")
    data.energy = power
    data.size = size
    data.color = color
    data.shape = "DISK"
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = loc
    direction = Vector(target) - Vector(loc)
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    return obj


def point(name, loc, power, color, radius=.05):
    data = bpy.data.lights.new(name, "POINT")
    data.energy = power
    data.color = color
    data.shadow_soft_size = radius
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = loc
    return obj


def studio(target=(0, 0, 0), scale=1.):
    tx, ty, tz = target
    area("Key", (tx - 3.2*scale, ty - 3.6*scale, tz + 3.4*scale), target, 650*scale**2, 2.4*scale, (1, .93, .84))
    area("Fill", (tx + 4.2*scale, ty - 2.2*scale, tz + 1.2*scale), target, 260*scale**2, 3.5*scale, (.75, .88, 1))
    area("Rim", (tx + 1.4*scale, ty + 3.8*scale, tz + 3.0*scale), target, 700*scale**2, 1.6*scale, (.55, 1, .95))


def camera(loc, target, lens, focus, fstop):
    data = bpy.data.cameras.new("Camera")
    data.lens = lens
    data.sensor_width = 36
    data.dof.use_dof = True
    data.dof.focus_distance = focus
    data.dof.aperture_fstop = fstop
    cam = bpy.data.objects.new("Camera", data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam
    return cam


def instance(collection, loc, yaw=0.):
    empty = bpy.data.objects.new(collection + " instance", None)
    empty.instance_type = "COLLECTION"
    empty.instance_collection = bpy.data.collections[collection]
    empty.location = loc
    empty.rotation_euler.z = math.radians(yaw)
    bpy.context.scene.collection.objects.link(empty)
    return empty


def additive(name, color, strength, mode):
    """Transparent + emission. mode 'core': bright where we look through the
    middle (volume-like), 'rim': bright at grazing angles (halo)."""
    mat, t = node_material(name)
    t.nodes.clear()
    out = t.nodes.new("ShaderNodeOutputMaterial")
    add = t.nodes.new("ShaderNodeAddShader")
    tr = t.nodes.new("ShaderNodeBsdfTransparent")
    em = t.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (*color, 1)
    lw = t.nodes.new("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = .5
    shape = t.nodes.new("ShaderNodeMath")
    shape.operation = "POWER"
    shape.inputs[1].default_value = 1.5 if mode == "core" else 2.2
    if mode == "core":
        inv = t.nodes.new("ShaderNodeMath")
        inv.operation = "SUBTRACT"
        inv.inputs[0].default_value = 1
        t.links.new(lw.outputs["Facing"], inv.inputs[1])
        t.links.new(inv.outputs[0], shape.inputs[0])
    else:
        t.links.new(lw.outputs["Facing"], shape.inputs[0])
    # Fade along the object's generated Z (cone: emitter -> crate).
    coord = t.nodes.new("ShaderNodeTexCoord")
    sep = t.nodes.new("ShaderNodeSeparateXYZ")
    fade = t.nodes.new("ShaderNodeMapRange")
    fade.inputs["To Min"].default_value = 1. if mode == "core" else 1.
    fade.inputs["To Max"].default_value = .35 if mode == "core" else 1.
    t.links.new(coord.outputs["Generated"], sep.inputs[0])
    t.links.new(sep.outputs["Z"], fade.inputs["Value"])
    mul = t.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    t.links.new(shape.outputs[0], mul.inputs[0])
    t.links.new(fade.outputs[0], mul.inputs[1])
    gain = t.nodes.new("ShaderNodeMath")
    gain.operation = "MULTIPLY"
    gain.inputs[1].default_value = strength
    t.links.new(mul.outputs[0], gain.inputs[0])
    t.links.new(gain.outputs[0], em.inputs["Strength"])
    t.links.new(tr.outputs[0], add.inputs[0])
    t.links.new(em.outputs[0], add.inputs[1])
    t.links.new(add.outputs[0], out.inputs["Surface"])
    return mat


def fx(obj):
    obj.visible_shadow = False
    obj.visible_diffuse = False
    obj.visible_glossy = False
    for poly in obj.data.polygons:
        poly.use_smooth = True
    return obj


def beam(emitter, crate_center, crate_size):
    """Tractor beam for the render: a glowing cone from the lens to the crate's back,
    a halo shell around the crate, teal light and a few drifting motes."""
    teal = (.12, 1., .82)
    p = emitter.matrix_world.translation
    back = crate_center.y + crate_size/2
    length = p.y - back + .05
    bpy.ops.mesh.primitive_cone_add(vertices=48, radius1=.085, radius2=crate_size*.56, depth=length,
                                    end_fill_type="NOTHING", location=(p.x, p.y - length/2, p.z))
    cone = fx(bpy.context.object)
    cone.name = "Beam cone"
    cone.rotation_euler.x = math.pi/2       # generated Z runs from the lens to the crate
    cone.data.materials.append(additive("Beam core", teal, 2.2, "core"))
    # Halo: a slightly larger rounded box around the hovering crate.
    bpy.ops.mesh.primitive_cube_add(size=crate_size + .05, location=crate_center)
    halo = bpy.context.object
    halo.name = "Beam halo"
    bev = halo.modifiers.new("Round", "BEVEL")
    bev.width = .05
    bev.segments = 4
    halo.data.materials.append(additive("Beam halo", teal, 1.6, "rim"))
    fx(halo)
    # Two thin pulse rings near the lens.
    for k, f in enumerate((.3, .75)):
        r = .085 + (crate_size*.56 - .085)*f
        bpy.ops.mesh.primitive_torus_add(major_segments=48, minor_segments=6, major_radius=r,
                                         minor_radius=.0025, location=(p.x, p.y - length*f, p.z))
        ring = fx(bpy.context.object)
        ring.rotation_euler.x = math.pi/2
        ring.data.materials.append(additive("Beam ring", teal, 3.5 - k, "rim"))
    point("Beam light", (p.x, p.y - .04, p.z), 18, (.15, 1, .8), .08)
    point("Beam fill", (p.x, crate_center.y - crate_size*.7, p.z + crate_size*.35), 5, (.2, 1, .85), .15)
    import random
    rnd = random.Random(int(abs(p.z)*1000) + 7)
    mote = additive("Mote", (.5, 1, .92), 9, "rim")
    for i in range(22):
        a = rnd.uniform(0, math.tau)
        rad = crate_size*.5*rnd.uniform(1.02, 1.12)
        y = crate_center.y + rnd.uniform(-.5, .5)*crate_size
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=rnd.uniform(.003, .006),
                                              location=(p.x + rad*math.cos(a)*.98, y, p.z + rad*math.sin(a)*.9))
        o = fx(bpy.context.object)
        o.data.materials.append(mote)


def bay_objects():
    return {o.name: o for o in bpy.data.collections["cargo_bay"].all_objects}


def set_doors(degrees):
    objs = bay_objects()
    objs["DoorL"].rotation_euler.z = math.radians(degrees)
    objs["DoorR"].rotation_euler.z = -math.radians(degrees)
    bpy.context.view_layer.update()


def render(name):
    bpy.context.scene.render.filepath = str(OUT / f"{name}.png")
    bpy.ops.render.render(write_still=True)
    print("wrote", bpy.context.scene.render.filepath)


def shot_hero():
    setup_scene()
    world()
    backdrop()
    set_doors(105)
    objs = bay_objects()
    # Bay stands on its lower flange; turn it a little towards the camera.
    s0, s1 = objs["Slot0"].matrix_world.translation, objs["Slot1"].matrix_world.translation
    c0 = Vector((s0.x, s0.y, s0.z + .01))
    c1 = Vector((s1.x, s1.y - .02, s1.z + .02))
    instance("crate_large", c0, 3)
    instance("crate_small", c1, -7)
    beam(objs["Emitter0"], c0, .62)
    beam(objs["Emitter1"], c1, .44)
    # More crates on the floor around the bay.
    instance("crate_large", (1.35, -.55, FLOOR + .31), -24)
    instance("crate_small", (1.32, -.6, FLOOR + .62 + .22), -8)
    instance("crate_small", (1.02, -1.25, FLOOR + .22), 31)
    instance("crate_large", (-1.4, .35, FLOOR + .31), 14)
    studio((0, 0, 0), 1.)
    camera((-1.75, -5.3, .5), (.15, 0, -.12), 42, 5.45, 5.6)
    render("cargo_hero")


def shot_closed():
    setup_scene()
    world()
    backdrop()
    set_doors(0)
    # Mini stack: P-01 capsule on top of the bay (joint at y = +0.85, capsule height 1.24).
    bpy.ops.import_scene.gltf(filepath=str(ROOT / "assets/models/capsule.glb"))
    for o in bpy.context.selected_objects:
        if o.parent is None:
            o.location.z += .85 + .62
    instance("crate_large", (1.2, -.75, FLOOR + .31), -18)
    instance("crate_small", (1.24, -.72, FLOOR + .62 + .22), 10)
    instance("crate_small", (-1.25, -.55, FLOOR + .22), 22)
    studio((0, 0, .4), 1.15)
    camera((2.3, -6.2, 1.2), (0, 0, .5), 40, 6.6, 6.3)
    render("cargo_closed")


def shot_crates():
    setup_scene()
    world()
    backdrop()
    bpy.context.view_layer.layer_collection.children["cargo_bay"].exclude = True
    instance("crate_large", (-.2, .05, FLOOR + .31), -28)
    instance("crate_small", (.42, -.33, FLOOR + .22), 22)
    studio((.1, 0, FLOOR + .3), .6)
    camera((1.05, -2.15, FLOOR + 1.0), (.1, -.1, FLOOR + .27), 55, 2.36, 4.5)
    render("crates")


for shot in SHOTS:
    {"hero": shot_hero, "closed": shot_closed, "crates": shot_crates}[shot]()
