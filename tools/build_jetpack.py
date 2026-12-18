"""v0.0.18 Chubz jetpack. Blender as a Python module:
    /home/claude/tools/bpyenv/bin/python tools/build_jetpack.py [--render]
Writes assets/models/jetpack.glb and assets/source/jetpack.blend; with
--render also docs/renders/v018/jetpack.png (Cycles, small).

Units: Chubz metres (the full-size hangar Chubz; outside the rocket Chubz and
the pack are shown at half size). Blender frame = pip.blend frame shifted to
the mount point: the origin sits on the back of the life-support pack at
pip (0, .47, .62); +Y points away from the back, Z up. After the glTF axis
swap the pack hangs off the suit at Godot suit-local (0, .62, -.47).
Nodes in the GLB (jetpack.gd relies on the names):
  "Jetpack"  all static geometry, joined
  "Needle"   gauge needle, origin on the dial axis (rotate around local Z)
  "NozzleL" / "NozzleR"  empties at the copper nozzle exits, -Z (Godot -Y) is the jet
"""
from pathlib import Path
import math
import sys
import runpy
import bpy

# Same materials, bevels and texture maps as every other workshop model.
source = Path(__file__).with_name("build_models.py")
globals().update(runpy.run_path(str(source), run_name="hardware_library"))
bpy.context.preferences.filepaths.save_version = 0

ivory = material("Porcelain", (.88, .81, .65), .23, .29)
dark = material("Petrol", (.014, .128, .16), .32, .36)

TANK_X = .115
TANK_Y = .152
TANK_R = .086
NOZZLE_Z = -.392


def strap_ring(name, z, half_x, half_y, centre_y, height, mat):
    """A flat belt around the torso: an elliptic band, rectangular section."""
    verts, faces = [], []
    n = 40
    t = .016
    for i in range(n):
        a = math.tau * i / n
        for r, dz in ((0, -height / 2), (0, height / 2), (t, height / 2), (t, -height / 2)):
            verts.append(((half_x + r) * math.cos(a), centre_y + (half_y + r) * math.sin(a), z + dz))
    for i in range(n):
        j = (i + 1) % n
        for k in range(4):
            l = (k + 1) % 4
            faces.append((i * 4 + k, j * 4 + k, j * 4 + l, i * 4 + l))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.uv_layers.new()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(mat)
    for face in mesh.polygons:
        face.use_smooth = False
    bevel = obj.modifiers.new("Rolled edge", "BEVEL")
    bevel.width = .004
    bevel.segments = 2
    return obj


def jetpack():
    # Frame and harness plate against the life-support pack.
    panel("Back plate", (0, .022, 0), (.4, .044, .5), graphite, .02)
    for z in (-.17, .17):
        panel("Cross rail", (0, .058, z), (.36, .03, .05), metal, .012)
    # Two fat orange tanks with teal bands and aluminium end valves.
    for side in (-1, 1):
        x = side * TANK_X
        tube("Tank", 0, TANK_R, TANK_R, .38, orange, x, TANK_Y)
        ball("Tank dome", (x, TANK_Y, .19), (TANK_R, TANK_R, .066), orange)
        ball("Tank dome", (x, TANK_Y, -.19), (TANK_R, TANK_R, .066), orange)
        for z in (-.12, .12):
            ring("Tank band", z, TANK_R + .002, .012, teal, x, TANK_Y)
        tube("Tank stripe", 0, TANK_R + .004, TANK_R + .004, .05, teal, x, TANK_Y)
        tube("Valve neck", .27, .026, .026, .05, metal, x, TANK_Y)
        disk("Valve wheel", (x, TANK_Y, .3), .036, .014, graphite, vertices=16)
        ring("Valve rim", .3, .036, .006, orange, x, TANK_Y)
        # Copper nozzle under each tank: graphite throat, flared bell, dark exit.
        tube("Throat", -.272, .034, .03, .04, graphite, x, TANK_Y)
        tube("Nozzle bell", -.335, .064, .034, .094, copper, x, TANK_Y)
        ring("Nozzle lip", NOZZLE_Z + .006, .063, .007, copper, x, TANK_Y)
        disk("Nozzle exit", (x, TANK_Y, NOZZLE_Z + .004), .052, .006, rubber, vertices=24)
        # Clamps that hold the tank to the plate.
        for z in (-.12, .12):
            panel("Clamp", (x, .07, z), (.06, .05, .03), metal, .008)
        # Short shoulder hooks tucked under the collar seal.
        hook = panel("Shoulder hook", (side * .16, -.07, .25), (.05, .16, .026), dark, .008)
        hook.rotation_euler.x = -.5
    # Manifold between the tanks with the little fuel gauge on its back.
    panel("Manifold", (0, .13, -.04), (.085, .11, .34), teal, .02)
    for z in (-.15, -.06):
        panel("Manifold vent", (0, .186, z), (.05, .004, .012), dark, .002)
    tube("Crossfeed", -.24, .016, .016, 2 * TANK_X, metal, 0, TANK_Y).rotation_euler.y = math.pi / 2
    gauge_z = .085
    for r, d, y, m in ((.05, .02, .19, metal), (.041, .012, .2, ivory)):
        disk("Gauge", (0, y, gauge_z), r, d, m, (math.pi / 2, 0, 0), 28)
    ring("Gauge bezel", 0, .046, .006, orange).location = (0, .205, gauge_z)
    bpy.context.object.rotation_euler.x = math.pi / 2
    # Scale ticks from empty (left) to full (right), red sector at the bottom.
    for i in range(7):
        a = math.radians(-120 + 40 * i)
        tick = panel("Gauge tick", (.031 * math.sin(a), .207, gauge_z + .031 * math.cos(a)),
                     (.004, .002, .011), port if i == 0 else graphite, .001)
        tick.rotation_euler.y = a
    disk("Needle hub", (0, .209, gauge_z), .006, .006, graphite, (math.pi / 2, 0, 0), 12)
    # Belts around the torso with front buckles (pip torso centre at y -.47).
    for z, half_x in ((.1, .462), (-.19, .452)):
        strap_ring("Belt", z, half_x, .356, -.47, .042, dark)
        panel("Buckle", (0, -.47 - .372, z), (.08, .018, .05), metal, .006)
        panel("Buckle latch", (0, -.47 - .382, z), (.05, .008, .022), orange, .003)


def needle():
    """Separate pointer: origin on the dial axis, points up (full) at rest."""
    obj = panel("Needle", (0, 0, .015), (.005, .003, .034), orange, .001)
    bpy.context.scene.cursor.location = (0, 0, 0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    obj.location = (0, .212, .085)
    return obj


def build():
    group = bpy.data.collections.new("jetpack")
    bpy.context.scene.collection.children.link(group)
    before = set(bpy.data.objects)
    jetpack()
    statics = set(bpy.data.objects) - before
    pointer = needle()
    nozzles = []
    for name, side in (("NozzleL", -1), ("NozzleR", 1)):
        empty = bpy.data.objects.new(name, None)
        empty.empty_display_size = .05
        empty.location = (side * TANK_X, TANK_Y, NOZZLE_Z)
        bpy.context.collection.objects.link(empty)
        nozzles.append(empty)
    for obj in list(statics) + [pointer] + nozzles:
        for old in list(obj.users_collection):
            old.objects.unlink(obj)
        group.objects.link(obj)
    # Runtime copy: one joined mesh + needle + nozzle empties.
    bpy.ops.object.select_all(action="DESELECT")
    for obj in statics:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = min(statics, key=lambda o: o.name)
    bpy.ops.object.duplicate()
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.join()
    joined = bpy.context.object
    joined.name = "Jetpack"
    bpy.ops.object.select_all(action="DESELECT")
    pointer.select_set(True)
    bpy.context.view_layer.objects.active = pointer
    bpy.ops.object.duplicate()
    bpy.ops.object.convert(target="MESH")
    runtime_needle = bpy.context.object
    pointer.name = "Needle source"
    runtime_needle.name = "Needle"
    bpy.ops.object.select_all(action="DESELECT")
    for obj in [joined, runtime_needle] + nozzles:
        obj.select_set(True)
    pending = SOURCE / "jetpack.pending.glb"
    bpy.ops.export_scene.gltf(filepath=str(pending), use_selection=True, export_apply=True)
    pending.replace(MODELS / "jetpack.glb")
    for obj in (joined, runtime_needle):
        bpy.data.objects.remove(obj, do_unlink=True)
    pointer.name = "Needle"
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "jetpack.blend"))


def render(path: Path):
    """Small Cycles portrait of the pack, three-quarter view from behind."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 900
    scene.render.resolution_y = 700
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    world = bpy.data.worlds.new("Studio") if not scene.world else scene.world
    scene.world = world
    world.use_nodes = True
    background = world.node_tree.nodes.get("Background")
    background.inputs[0].default_value = (.035, .09, .11, 1)
    background.inputs[1].default_value = .8
    # Floor disc to catch a soft shadow.
    bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=1.6, depth=.02, location=(0, 0, -.62))
    bpy.context.object.data.materials.append(material("Floor", (.05, .11, .13), 0, .6))
    for name, loc, energy, size, color in (("Key", (1.4, 1.6, 1.4), 95, 1.2, (1, .94, .85)),
                                           ("Rim", (-1.6, -.6, 1.2), 70, .8, (.55, .9, .95)),
                                           ("Fill", (.2, 2.2, -.2), 22, 1.5, (1, 1, 1))):
        data = bpy.data.lights.new(name, "AREA")
        data.energy = energy
        data.size = size
        data.color = color
        light = bpy.data.objects.new(name, data)
        light.location = loc
        direction = -light.location
        light.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(light)
    cam_data = bpy.data.cameras.new("Camera")
    cam_data.lens = 58
    cam = bpy.data.objects.new("Camera", cam_data)
    cam.location = (1.05, 1.55, .42)
    target = bpy.data.objects.new("Target", None)
    target.location = (0, .05, -.04)
    scene.collection.objects.link(target)
    scene.collection.objects.link(cam)
    track = cam.constraints.new("TRACK_TO")
    track.target = target
    track.track_axis = "TRACK_NEGATIVE_Z"
    track.up_axis = "UP_Y"
    scene.camera = cam
    # Hide the torso belts in the portrait (they wrap an invisible body).
    for obj in bpy.data.objects:
        if obj.name.startswith(("Belt", "Buckle")):
            obj.hide_render = True
    path.parent.mkdir(parents=True, exist_ok=True)
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


build()
if "--render" in sys.argv:
    render(ROOT / "docs/renders/v018/jetpack.png")
