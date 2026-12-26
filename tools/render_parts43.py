"""Studio pictures of the v0.0.43 machines (Cycles, CPU).

    python3 tools/render_parts43.py <folder> [shot ...] [--samples=128] [--scale=100] [--size=1920x1080] [--raw]
--raw takes the unpainted models of assets/source/parts.
Metres of a rocket, Blender axes. The Puffin's nose is +Y, the Garage's door is -Y.
"""
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
from mathutils import Matrix, Vector, noise
import render_parts42 as r42
from render_parts42 import ROOT, OPT, RAW, flat, load, studio, area, shoot, keys, chubz, bulb, WARM, COOL, AMBER

SEATS = [(0, .55, .49), (-.305, .06, .46), (.305, .06, .46)]
CRATE = (0, -.58, .705)
ROCKET = (("quad", 1.8), ("garage", 2.2), ("shoulder", 1.8), ("capsule", 1.24), ("chute", .42))
SIT = .086                          # the seat of the trousers over the origin of a flying Chubz


def own(name, at=(0, 0, 0), turn=0.):
    return load(name, at, turn, path="assets/source/parts/%s.glb" % name if RAW else None)


def size():
    if "size" in OPT:
        s = bpy.context.scene
        s.render.resolution_x, s.render.resolution_y = map(int, OPT["size"].split("x"))


def riders(at=(0, 0, 0), turn=0., poses=("ride", "rail_l", "cheer")):
    m = Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    for p, (x, y, z) in zip(poses, SEATS):
        chubz(p, tuple(m @ Vector((x, y, z-SIT))), 180+turn)


def crate(at=(0, 0, 0), turn=0., kind="crate_large"):
    m = Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    load(kind, tuple(m @ Vector(CRATE)), turn)


def front():
    studio(0, 6)
    size()
    own("puffin", turn=215)
    chubz("stand", (1.42, -.55, 0), 4)
    keys(1., (.2, 0, .5), .95)
    shoot("puffin_front", (.9, -6.4, 1.85), (.40, 0, .53), 70)


def rear():
    studio(0, 6)
    size()
    own("puffin", turn=36)
    riders(turn=36)
    crate(turn=36)
    keys(1., (0, 0, .5), .95)
    shoot("puffin_rear", (.7, -6.2, 2.25), (.02, 0, .57), 74)


def detail():
    """The empty seats, the dash and the pumps from above the stern."""
    studio(0, 6)
    size()
    own("puffin", turn=238)
    keys(1., (0, 0, .5), .95)
    shoot("puffin_detail", (.2, -3.1, 2.15), (.10, -.05, .60), 52)


def tail():
    studio(0, 6)
    size()
    own("puffin", turn=22)
    keys(1., (0, 0, .5), .95)
    shoot("puffin_tail", (.9, -3.4, 1.1), (.33, -.7, .62), 60)


def nose():
    studio(0, 6)
    size()
    own("puffin", turn=215)
    keys(1., (0, 0, .5), .95)
    shoot("puffin_nose", (.5, -3.4, 1.5), (.33, -.5, .55), 55)


def snowfield(sun=(-38, 9), warm=(1, .80, .60), power=4.2, extent=60., bump=.10, dent=None):
    """Outdoors at Polar Cap: low sun, blue shade, hills on the horizon. sun: (compass degrees, height)."""
    studio()
    bpy.data.objects.remove(bpy.data.objects["Sweep"])
    size()
    sc = bpy.context.scene
    w = sc.world.node_tree
    bg = w.nodes["Background"]
    tc, sep, ramp = w.nodes.new("ShaderNodeTexCoord"), w.nodes.new("ShaderNodeSeparateXYZ"), w.nodes.new("ShaderNodeValToRGB")
    w.links.new(tc.outputs["Generated"], sep.inputs[0])
    w.links.new(sep.outputs[2], ramp.inputs[0])
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = .0, (.80, .66, .56, 1)
    e[1].position, e[1].color = .55, (.10, .22, .42, 1)
    k = e.new(.10)
    k.color = (.52, .62, .72, 1)
    w.links.new(ramp.outputs[0], bg.inputs[0])
    bg.inputs[1].default_value = .85
    lamp = bpy.data.lights.new("Sun", "SUN")
    lamp.energy, lamp.angle, lamp.color = power, math.radians(1.2), warm
    o = bpy.data.objects.new("Sun", lamp)
    bpy.context.collection.objects.link(o)
    a, h = map(math.radians, sun)
    d = Vector((math.sin(a)*math.cos(h), math.cos(a)*math.cos(h), math.sin(h)))
    o.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    n = 340
    v = []
    for j in range(n+1):
        for i in range(n+1):
            # Fine in the middle, coarse at the rim.
            u, q = 2*i/n-1, 2*j/n-1
            x, y = extent*(.18*u+.82*u**5), extent*(.18*q+.82*q**5)
            r = math.hypot(x, y)
            z = bump*noise.fractal(Vector((x*.22, y*.22, 0)), 1., 2., 5)*min(1, .25+r*.10)-.02
            z += .012*noise.noise(Vector((x*1.1+y*.5, y*3.2, 1)))
            z += 3.6*max(0, (r-22)/38)**1.6*(1+.8*noise.noise(Vector((x*.05, y*.05, 3))))
            if dent:
                z += dent(x, y)
            v.append((x, y, z))
    me = bpy.data.meshes.new("Snowfield")
    me.from_pydata(v, [], [(j*(n+1)+i, j*(n+1)+i+1, (j+1)*(n+1)+i+1, (j+1)*(n+1)+i) for j in range(n) for i in range(n)])
    me.polygons.foreach_set("use_smooth", [True]*len(me.polygons))
    m = flat("Snowfield", (.80, .86, .92), .72)
    t = m.node_tree
    tx, bm = t.nodes.new("ShaderNodeTexNoise"), t.nodes.new("ShaderNodeBump")
    tx.inputs["Scale"].default_value, tx.inputs["Detail"].default_value = 9., 8.
    co = t.nodes.new("ShaderNodeTexCoord")
    t.links.new(co.outputs["Object"], tx.inputs[0])
    t.links.new(tx.outputs[0], bm.inputs["Height"])
    bm.inputs["Strength"].default_value, bm.inputs["Distance"].default_value = .35, .05
    t.links.new(bm.outputs[0], t.nodes["Principled BSDF"].inputs["Normal"])
    me.materials.append(m)
    bpy.context.collection.objects.link(bpy.data.objects.new("Snowfield", me))


def outside(name, cam, to, lens, who=None, turn=0):
    snowfield((-62, 16))
    own(name, turn=turn)
    if who:
        chubz(*who)
    shoot(name, cam, to, lens)


def kicker():
    outside("snow_kicker", (-13, -13, 4.2), (.2, .6, 1.35), 42, ("stand", (-4.4, -2.6, 0), -30), 0)


def kicker_back():
    snowfield((40, 18))
    own("snow_kicker", turn=0)
    chubz("point", (3.9, 9.6, 0), 200)
    shoot("snow_kicker_back", (9.5, 17.5, 3.0), (.0, 5.4, 1.6), 42)


def gate():
    outside("race_gate", (-10.5, -7.5, 1.9), (-6.9, 0, 1.65), 34, ("stand", (-5.2, -1.2, 0), -20))


def marker():
    outside("drop_marker", (-.6, -6.0, 2.5), (-.45, .25, .62), 38, ("point", (1.65, -.75, 0), -12))


def camp():
    outside("polar_camp", (-3.0, -11.4, 3.1), (.1, .2, .95), 36, ("wave" if False else "stand", (.55, -3.0, 0), 12))


def slide(g, door=1., out=1., down=0.):
    """The Garage at work: door 0..1, arms and deck out 0..1, deck lowered by `down` metres. Cables included."""
    turn = lambda o, m: setattr(o, "matrix_basis", o.matrix_basis @ m)
    d = g["Door"]
    d.rotation_mode = "QUATERNION"
    d.rotation_quaternion = Matrix.Rotation(math.radians(-100*door), 3, "X").to_quaternion() @ d.rotation_quaternion
    for n, k in (("ArmL", 3.), ("ArmR", 3.), ("ArmL2", 1.5), ("ArmR2", 1.5), ("Deck", 3.)):
        g[n].location.y -= k*out
    g["Deck"].location.z -= down
    bpy.context.view_layer.update()
    steel = flat("Cable", (.10, .11, .12), .45, .8)
    for i in range(4):
        a = g["Hook%d" % i].matrix_world.translation
        e = g["Eye%d" % i].matrix_world
        b = e @ (e.inverted().to_3x3() @ (g["root"].matrix_world.to_3x3() @ Vector((0, -3.*out, -down))))
        if (a-b).length < .01:
            continue
        cable = bpy.data.curves.new("Cable", "CURVE")
        cable.dimensions = "3D"
        cable.bevel_depth = .007
        sp = cable.splines.new("POLY")
        sp.points.add(1)
        sp.points[0].co, sp.points[1].co = (*a, 1), (*b, 1)
        cable.materials.append(steel)
        bpy.context.collection.objects.link(bpy.data.objects.new("Cable", cable))


def gopen():
    studio(-1.1, 10)
    size()
    g = own("garage", turn=20)
    slide(g, 1, .0, 0)
    own("puffin", tuple(Matrix.Rotation(math.radians(20), 3, "Z") @ Vector((0, 0, -.86))), 200)
    keys(1., (0, 0, 0), 1.6)
    area((.5, -5, -.6), (0, 0, -.1), (2, 1), 160, WARM)
    shoot("garage_open", (1.2, -9.2, .7), (.1, -.4, .02), 66)


def gshut():
    studio(-1.1, 10)
    size()
    own("garage", (-1.75, 0, 0), 20)
    own("garage", (1.75, .3, 0), 205)
    keys(1., (0, 0, 0), 1.9)
    shoot("garage_shut", (.4, -10.6, 1.5), (0, 0, -.05), 58)


def groom():
    """Into the empty room."""
    studio(-1.1, 10)
    size()
    g = own("garage")
    slide(g, 1, .55, 0)
    keys(1., (0, 0, 0), 1.6)
    area((.5, -5, -.6), (0, 0, -.1), (2, 1), 160, WARM)
    shoot("garage_room", (.9, -5.2, .55), (0, 0, -.12), 42)


def bay():
    """On a rocket at Polar Cap: the deck half way down with the Puffin on it."""
    snowfield((-58, 17))
    z = 0
    for part, h in ROCKET:
        if part == "garage":
            floor = z+h/2
        else:
            load(part, (0, 0, z+h/2), -24)
        z += h
    g = own("garage", (0, 0, floor), -24)
    down = .95
    slide(g, 1, 1, down)
    m = Matrix.Rotation(math.radians(-24), 3, "Z")
    p = Vector((0, 0, floor)) + m @ Vector((0, -3, -.86-down))
    own("puffin", tuple(p), 180-24)
    crate(tuple(p), 180-24)
    chubz("point", (1.65, -3.5, 0), 205)
    chubz("stand", (-3.75, -3.2, 0), 20)
    bulb(tuple(Vector((0, 0, floor)) + m @ Vector((0, -.3, .55))), 60)
    shoot("bay", (.6, -13.6, 2.0), (-.70, -.9, 2.42), 42)


def dent(x, y):
    """Trail of the hero shot, and what lies on its borders."""
    k = x-track(y)
    if y > 1.2:
        return 0.
    return -.045*math.exp(-(k/.52)**4)+.035*math.exp(-((abs(k)-.70)/.12)**2)


def track(y):
    return -.030*min(0, y)**2


def run():
    """Three of them and a crate, in a hurry."""
    import random
    snowfield((-105, 13), power=5., dent=dent, bump=.05)
    rng = random.Random(4)
    lean = Matrix.Translation((0, 0, .022)) @ Matrix.Rotation(math.radians(3.0), 4, "Y") @ Matrix.Rotation(math.radians(2.5), 4, "X")
    before = set(bpy.data.objects)
    p = own("puffin")
    p["Fan"].rotation_mode = "XYZ"
    riders(poses=("ride", "rail_l", "cheer"))
    crate()
    for o in set(bpy.data.objects)-before:
        if o.parent is None:
            o.matrix_world = lean @ o.matrix_world
    # Powder: grains thrown out by the skirt and blown back by the fan, in three sizes.
    grain = flat("Grain", (.93, .96, 1.), .6)
    grain.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = (.75, .85, 1., 1)
    grain.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = .12
    balls = []
    for sub in (1, 2):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=sub, radius=1)
        q = bpy.context.object
        q.data.materials.append(grain)
        q.data.polygons.foreach_set("use_smooth", [True]*len(q.data.polygons))
        q.hide_render = True
        balls.append(q.data)
    for i in range(9500):
        back = rng.random()**1.25*5.2
        side = rng.choice((-1, 1))
        y = .5-back
        spread = .10+.20*back
        x = track(y)+side*(.60+abs(rng.gauss(0, spread)))*rng.choice((1, 1, 1, .5))
        z = abs(rng.gauss(0, .06+.15*min(back, 2.6)))*max(.25, 1-.10*back)
        r = rng.choice((.0022, .003, .003, .004, .0055, .008))*(1.35 if z < .12 else .9)
        if abs(x) < .62 and -1.2 < y < 1.2:
            continue
        o = bpy.data.objects.new("Grain", balls[r > .007])
        o.location = (x, y, z)
        o.scale = (r, r*rng.uniform(1, 2.6), r)
        bpy.context.collection.objects.link(o)
    # The fine cloud between them.
    for side in (-1, 1):
        for k in range(9):
            back = .35+.62*k
            y = .35-back
            r = .16+.085*k
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=1, location=(track(y)+side*(.66+.05*k), y, r*.45))
            q = bpy.context.object
            q.scale = (r, .50, r*.95)
            q.data.materials.append(puff(.95*(1-k/10.5)))
    shoot("puffin_run", (-3.15, 3.35, .92), (.05, -.35, .50), 33, 5.6, (-.1, .7, .7))


def puff(density):
    """Soft ball of powder: a volume that thins out to its rim."""
    m = bpy.data.materials.new("Puff")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    out, vol = t.nodes.new("ShaderNodeOutputMaterial"), t.nodes.new("ShaderNodeVolumeScatter")
    vol.inputs["Color"].default_value = (.95, .97, 1, 1)
    vol.inputs["Anisotropy"].default_value = .25
    co, le, no = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeVectorMath"), t.nodes.new("ShaderNodeTexNoise")
    le.operation = "LENGTH"
    no.inputs["Scale"].default_value, no.inputs["Detail"].default_value = 3.4, 4
    t.links.new(co.outputs["Object"], le.inputs[0])
    t.links.new(co.outputs["Generated"], no.inputs[0])
    a, b, c = [t.nodes.new("ShaderNodeMath") for _ in range(3)]
    a.operation, b.operation, c.operation = "SUBTRACT", "MULTIPLY_ADD", "MULTIPLY"
    a.inputs[0].default_value = .62
    t.links.new(le.outputs["Value"], a.inputs[1])
    t.links.new(no.outputs[0], b.inputs[0])
    b.inputs[1].default_value = .9
    b.inputs[2].default_value = -.18
    add = t.nodes.new("ShaderNodeMath")
    add.operation, add.use_clamp = "ADD", True
    t.links.new(a.outputs[0], add.inputs[0])
    t.links.new(b.outputs[0], add.inputs[1])
    t.links.new(add.outputs[0], c.inputs[0])
    c.inputs[1].default_value = density*5
    t.links.new(c.outputs[0], vol.inputs["Density"])
    # Light bounces about in powder far longer than the renderer follows it.
    glow, k, both = t.nodes.new("ShaderNodeEmission"), t.nodes.new("ShaderNodeMath"), t.nodes.new("ShaderNodeAddShader")
    glow.inputs[0].default_value = (.62, .72, .86, 1)
    k.operation = "MULTIPLY"
    k.inputs[1].default_value = .55
    t.links.new(c.outputs[0], k.inputs[0])
    t.links.new(k.outputs[0], glow.inputs[1])
    t.links.new(vol.outputs[0], both.inputs[0])
    t.links.new(glow.outputs[0], both.inputs[1])
    t.links.new(both.outputs[0], out.inputs["Volume"])
    return m


def park():
    """Gate and ramp, with a Puffin on its way."""
    snowfield((-62, 16), bump=.05)
    own("snow_kicker", (1.5, 15, 0))
    own("race_gate")
    own("puffin", (-1.3, -1.7, .03), -14)
    riders((-1.3, -1.7, .03), -14)
    chubz("point", (4.6, -1.6, 0), 40)
    shoot("race_gate_ramp", (-3.2, -11.0, 2.0), (.45, 4, 1.55), 25)


def dash():
    studio(0, 6)
    size()
    own("puffin", turn=0)
    keys(1., (0, 0, .5), .95)
    shoot("puffin_dash", (.35, .05, 1.35), (0, .88, .64), 40)


SHOTS = {"bay": bay, "run": run, "park": park, "kicker": kicker, "kicker_back": kicker_back, "gate": gate, "marker": marker, "camp": camp, "gopen": gopen, "gshut": gshut, "groom": groom, "dash": dash, "front": front, "rear": rear, "detail": detail, "tail": tail, "nose": nose}
if __name__ == "__main__":
    for key in [a for a in sys.argv[2:] if not a.startswith("--")] or list(SHOTS):
        SHOTS[key]()
