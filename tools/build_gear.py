"""K-9 Titan leg and R-4 RCS block: python3 tools/build_gear.py [big_leg] [rcs]
Then drop assets/source/parts/<part>.glb and run tools/bake_parts.py <part>.
x points away from the hull, z up, metres. Every link hangs down (-z) from its
own bearing; the folded pose matches scripts/parts/titan_leg.gd at t = 0."""
from pathlib import Path
import math
import runpy
import sys
import bpy
from mathutils import Matrix, Vector

globals().update(runpy.run_path(str(Path(__file__).with_name("build_models.py")), run_name="hardware_library"))
bpy.context.preferences.filepaths.save_version = 0

# Same numbers as titan_leg.gd.
HIP = Vector((-.04, 0, 1.05))
FOOT, KNEE, FIRST = 1.91, 1.745, 1.68        # along the strut when folded
BRACKET = Vector((-.20, .50, -.75))
LUG = .20
SWEEP, STROKE = math.radians(28), 3.164
SOLE = .32


def pin(x, y, z, length, r, mat, axis="y", name="Pin", sides=24):
    rot = {"y": (math.pi/2, 0, 0), "x": (0, math.pi/2, 0), "z": (0, 0, 0)}[axis]
    obj = disk(name, (x, y, z), r, length, mat, rot, sides)
    if r > .025:
        bevel = obj.modifiers.new("Edge", "BEVEL")
        bevel.width = min(.008, length*.2)
        bevel.segments = 2
    return obj


def hose(name, points, r, mat):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = r
    curve.bevel_resolution = 3
    curve.resolution_u = 8
    spline = curve.splines.new("BEZIER")
    spline.bezier_points.add(len(points)-1)
    for p, q in zip(spline.bezier_points, points):
        p.co = q
        p.handle_left_type = p.handle_right_type = "AUTO"
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    curve.materials.append(mat)
    return obj


def print_on(text, at, size, right, up, mat):
    """Flat lettering: `right` is the reading direction, `up` the top of a letter."""
    bpy.ops.object.text_add()
    obj = bpy.context.object
    obj.name = text
    obj.data.body = text
    obj.data.align_x = obj.data.align_y = "CENTER"
    obj.data.size = size
    obj.data.resolution_u = 3
    obj.data.materials.append(mat)
    r, u = Vector(right), Vector(up)
    obj.matrix_world = Matrix.Translation(at) @ Matrix((r, u, r.cross(u))).transposed().to_4x4()
    return obj


def sleeve(name, a, b, r, mat, r2=None):
    """Tube between the distances a < b down the strut."""
    return tube(name, -(a+b)/2, r if r2 is None else r2, r, b-a, mat)


# ------------------------------------------------------------------ K-9

def mount():
    panel("Backbone", (-.268, 0, .13), (.064, .34, 2.10), graphite, .022)
    panel("Shim", (-.235, 0, .02), (.012, .20, 1.55), teal, .004)
    # Feet long enough for the 2.1 m hulls, whose skin falls away faster.
    for z in (.95, .25, -.45):
        panel("Hull foot", (-.345, 0, z), (.17, .27, .15), metal, .015)
    for z in (.62, .40, .10, -.12, -.34):
        for y in (-.135, .135):
            pin(-.233, y, z, .02, .017, edge, "x", "Hull bolt", 6)
    # Hip.
    for s in (-1, 1):
        y = s*.225
        panel("Hip cheek", (-.135, y, 1.05), (.29, .055, .40), enamel, .03)
        panel("Hip gusset", (-.215, y*1.18, 1.02), (.12, .05, .52), graphite, .012)
        pin(HIP.x, s*.262, 1.05, .035, .098, orange, name="Hip cap")
        pin(HIP.x, s*.284, 1.05, .022, .054, graphite, name="Hip nut", sides=6)
        for k in range(6):
            a = k*math.tau/6
            pin(HIP.x+.076*math.cos(a), s*.281, 1.05+.076*math.sin(a), .012, .010, edge, name="Cap bolt", sides=6)
        # Accumulators beside the hip, piped to the side brackets.
        tube("Accumulator", .90, .064, .064, .40, teal, -.20, s*.385)
        ball("Accumulator end", (-.20, s*.385, 1.10), (.064, .064, .05), teal)
        ball("Accumulator end", (-.20, s*.385, .70), (.064, .064, .05), teal)
        for z in (.77, 1.03):
            tube("Strap", z, .070, .070, .034, metal, -.20, s*.385)
            panel("Strap foot", (-.26, s*.33, z), (.075, .16, .036), graphite, .008)
        tube("Charge valve", .635, .018, .018, .07, copper, -.20, s*.385)
        hose("Feed hose", [(-.20, s*.385, .61), (-.24, s*.33, .57), (-.272, s*.215, .46), (-.274, s*.193, -.1), (-.274, s*.21, -.5), (-.262, s*.35, -.63), (-.255, s*.42, -.66)], .013, rubber)
        hose("Hip hose", [(-.20, s*.385, 1.14), (-.17, s*.37, 1.22), (-.11, s*.29, 1.235), (-.07, s*.225, 1.20)], .013, rubber)
        # Side bracket.
        y = s*BRACKET.y
        panel("Bracket shoe", (-.36, y, -.75), (.20, .20, .30), metal, .015)
        panel("Bracket plate", (-.272, y, -.75), (.05, .23, .36), graphite, .014)
        for z in (-.89, -.61):
            for dy in (-.078, .078):
                pin(-.243, y+dy, z, .018, .016, edge, "x", "Bracket bolt", 6)
        for dz in (-.088, .088):
            panel("Bracket ear", (-.205, y, -.75+dz), (.11, .12, .034), orange, .012)
        pin(BRACKET.x, y, -.75, .225, .030, steel, "z", "Bracket pin")
        panel("Cross tie", (-.279, s*.29, -.75), (.036, .30, .13), graphite, .010)
    pin(HIP.x, 0, 1.05, .53, .062, steel, name="Hip axle")
    panel("Junction", (-.232, 0, .60), (.045, .17, .20), graphite, .014)
    # Stow latch near the foot.
    panel("Latch block", (-.225, 0, -.70), (.05, .20, .15), orange, .014)


def barrel():
    pin(0, 0, 0, .36, .128, graphite, name="Trunnion", sides=32)
    pin(0, 0, 0, .385, .088, metal, name="Bush", sides=32)
    sleeve("Neck", .06, .24, .142, graphite)
    sleeve("Cylinder", .22, 1.52, .165, enamel)
    sleeve("Signal band", .34, .47, .1685, orange)
    sleeve("Lagoon band", 1.24, 1.34, .1685, teal)
    for s in (.235, .84, 1.505):
        sleeve("Swage", s-.022, s+.022, .177, metal)
    sleeve("Gland", 1.525, 1.60, .178, graphite)
    radial("Gland bolt", 12, .178, -1.562, (.026, .014, .034), edge)
    ring("Wiper", -1.602, .148, .011, rubber)
    for s in (-1, 1):
        hose("Pressure line", [(.04, s*.17, -.20), (.045, s*.186, -.32), (.045, s*.186, -.9), (.045, s*.186, -1.40), (.04, s*.17, -1.50)], .0135, copper)
        for z in (-.52, -1.02):
            panel("Line clamp", (.045, s*.178, z), (.056, .040, .046), graphite, .008)
    panel("Name plate", (.158, 0, -.87+.03), (.030, .150, .47), graphite, .008)
    print_on("K-9", (.1765, 0, -.735), .118, (0, 0, 1), (0, -1, 0), dial_face)
    print_on("NOT A DOG", (.1765, 0, -.97), .030, (0, 0, 1), (0, -1, 0), dial_face)


def first():
    sleeve("Slide", -1.45, -.02, .134, metal)
    sleeve("Collar", -.066, 0, .156, graphite)
    radial("Collar bolt", 8, .156, .033, (.024, .012, .026), edge)
    sleeve("Mark", -.16, -.12, .1355, orange)


def second():
    sleeve("Slide", -1.45, -.02, .107, metal)
    sleeve("Knee collar", -.052, .055, .152, orange)
    ring("Knee seal", .052, .118, .010, rubber)
    ring("Knee lip", -.055, .112, .010, rubber)
    for s in (-1, 1):
        panel("Lug", (0, s*.160, 0), (.085, .070, .085), graphite, .012)
        ball("Lug ball", (0, s*LUG, 0), (.052, .052, .052), steel)
    sleeve("Mark", -.17, -.13, .1085, orange)


def ram():
    sleeve("Piston", -1.60, -.06, .081, metal)
    sleeve("Stop", -.100, -.050, .118, graphite)
    ring("Boot", -.052, .098, .014, rubber)
    ball("Ankle ball", (0, 0, 0), (.088, .088, .088), steel)


def foot():
    shell("Socket", [(.030, .099), (-.215, .10), (-.215, .235), (-.15, .205), (-.07, .158), (.006, .150), (.036, .128), (.030, .099)], graphite)
    ring("Socket lip", .034, .112, .012, copper)
    for i in range(8):
        a = i*math.tau/8+math.pi/8
        pin(.196*math.cos(a), .196*math.sin(a), -.142, .024, .015, edge, "z", "Socket bolt", 6)
    shell("Pad", [(-.292, .10), (-.292, .425), (-.268, .444), (-.246, .440), (-.217, .395), (-.205, .20), (-.205, .10)], enamel)
    shell("Pad band", [(-.2660, .4480), (-.2470, .4470), (-.2330, .4270)], orange)
    for i in range(8):
        a = i*math.tau/8
        rib = panel("Rib", (.29*math.cos(a), .29*math.sin(a), -.206), (.225, .030, .046), metal, .010)
        rib.rotation_euler.z = a
        pin(.385*math.cos(a+math.pi/8), .385*math.sin(a+math.pi/8), -.208, .018, .017, edge, "z", "Pad bolt", 6)
    tube("Tread core", -.298, .405, .41, .026, rubber)
    for r, count in ((.35, 16), (.215, 10)):
        radial("Tread", count, r, -.309, (math.tau*r/count*.62, .105, .022), rubber)
    tube("Tread boss", -.309, .10, .10, .022, rubber)


def link_a(length):
    """Side strut, hull half: two plates with a spacer."""
    for s in (-1, 1):
        panel("Side plate", (0, s*.043, -length/2), (.104, .024, length-.02), enamel, .010)
        panel("Side recess", (0, s*.055, -length/2), (.050, .006, length*.62), graphite, .002)
    for z in (-length*.24, -length*.5, -length*.76):
        panel("Spacer", (0, 0, z), (.056, .070, .06), teal, .006)
    ball("Heel", (0, 0, 0), (.066, .066, .066), graphite)
    pin(0, 0, -length, .125, .058, orange, name="Elbow cap")
    pin(0, 0, -length, .148, .030, edge, name="Elbow nut", sides=6)


def link_b(length):
    """Side strut, foot half: a tube that locks straight between the plates."""
    sleeve("Rod", .06, length-.07, .040, metal)
    sleeve("Rod sleeve", length*.30, length*.72, .051, enamel)
    for s in (length*.30, length*.72):
        sleeve("Rod ring", s-.016, s+.016, .056, orange)
    pin(0, 0, -length, .056, .055, graphite, name="Eye")
    sleeve("Eye neck", length-.10, length-.03, .026, graphite)
    ball("Toe", (0, 0, 0), (.064, .064, .064), graphite)
    sleeve("Toe neck", .03, .10, .040, graphite)


def along(at, direction, normal):
    """Link frame: -z runs along `direction`, y is the hinge axis."""
    z = -direction.normalized()
    y = (normal-z*normal.dot(z)).normalized()
    return Matrix.Translation(at) @ Matrix((y.cross(z), y, z)).transposed().to_4x4()


def leg():
    def spot(s, sweep=0):
        return HIP+Vector((math.sin(sweep), 0, -math.cos(sweep)))*s
    far = spot(KNEE+STROKE*2/3, SWEEP)+Vector((0, LUG, 0))
    length = (far-BRACKET).length*.5*1.004
    links = [("Mount", mount, Matrix()), ("Barrel", barrel, Matrix.Translation(HIP)),
             ("First", first, Matrix.Translation(spot(FIRST))), ("Second", second, Matrix.Translation(spot(KNEE))),
             ("Ram", ram, Matrix.Translation(spot(FOOT))),
             ("Pad", foot, Matrix.Translation(spot(FOOT)) @ Matrix.Rotation(-math.pi/2, 4, "Y"))]
    for name, s in (("L", 1), ("R", -1)):
        a = Vector((BRACKET.x, s*BRACKET.y, BRACKET.z))
        b = spot(KNEE)+Vector((0, s*LUG, 0))
        d = b-a
        pole = Vector((0, 0, 1))
        pole = (pole-d*pole.dot(d)/d.length_squared).normalized()
        elbow = (a+b)/2+pole*math.sqrt(length**2-d.length_squared/4)
        normal = d.cross(pole)
        links += [("Strut"+name+"A", lambda: link_a(length), along(a, elbow-a, normal)),
                  ("Strut"+name+"B", lambda: link_b(length), along(b, elbow-b, normal))]
    print("STRUT", length)
    outputs = [batch(*link) for link in links]
    bpy.ops.object.select_all(action="DESELECT")
    for obj in outputs:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(MODELS/"big_leg.glb"), use_selection=True, export_apply=True)


def batch(name, build, frame):
    before = set(bpy.data.objects)
    build()
    bpy.context.view_layer.update()
    pieces = [o for o in bpy.data.objects if o not in before]
    bpy.ops.object.select_all(action="DESELECT")
    for piece in pieces:
        piece.select_set(True)
    bpy.context.view_layer.objects.active = pieces[0]
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    obj.matrix_world = frame
    return obj


# ------------------------------------------------------------------ R-4

def block():
    panel("Base", (-.150, 0, 0), (.034, .42, .46), graphite, .014)
    for y in (-.15, .15):
        for z in (-.17, .17):
            panel("Hull foot", (-.205, y, z), (.11, .085, .085), metal, .010)
            pin(-.130, y*1.18, z*1.12, .016, .017, edge, "x", "Base bolt", 6)
    panel("Housing", (-.062, 0, 0), (.150, .285, .285), enamel, .035)
    panel("Housing seam", (-.070, 0, 0), (.030, .291, .291), teal, .030)
    # Nitrogen bottle, half sunk in the housing.
    ball("Bottle", (.040, 0, 0), (.118, .118, .118), enamel)
    band = ring("Bottle band", 0, .117, .0085, orange)
    band.location = (.044, 0, 0)
    band.rotation_euler.y = math.pi/2
    pin(.160, 0, 0, .022, .030, metal, "x", "Fill port")
    pin(.172, 0, 0, .012, .017, orange, "x", "Fill cap", 6)
    cant = math.radians(12)
    for i in range(4):
        a = i*math.pi/2
        side = Vector((0, math.sin(a), math.cos(a)))
        # -z of a tube looks into the thruster, so flip the bell to face outwards.
        turn = Matrix.Rotation(-a, 4, "X") @ Matrix.Rotation(cant, 4, "Y")
        before = set(bpy.data.objects)
        panel("Valve", (0, 0, .168), (.088, .088, .060), graphite, .010)
        panel("Valve lid", (0, 0, .152), (.098, .060, .020), orange, .005)
        shell("Bell", [(.190, .030), (.200, .026), (.222, .036), (.252, .050), (.284, .060)], steel)
        shell("Inner liner", [(.284, .055), (.252, .045), (.222, .031), (.200, .020), (.199, .001)], ceramic)
        ring("Nozzle lip", .284, .0575, .0055, edge)
        ring("Cooling rib", .222, .037, .005, copper)
        for obj in [o for o in bpy.data.objects if o not in before]:
            obj.matrix_world = Matrix.Translation((-.045, 0, 0)) @ turn @ obj.matrix_basis
        across = Vector((0, side.z, -side.y))
        hose("Feed pipe", [Vector((.10, 0, 0))+side*.060+across*.045, Vector((.085, 0, 0))+side*.120+across*.055, Vector((.028, 0, 0))+side*.150+across*.036], .0085, copper)
    print_on("R-4", (.0145, .108, .112), .040, (0, 1, 0), (0, 0, 1), graphite)
    print_on("N2", (.0145, -.108, -.112), .036, (0, 1, 0), (0, 0, 1), graphite)


wanted = [a for a in sys.argv[1:] if not a.startswith("-")] or ["big_leg", "rcs"]
if "big_leg" in wanted:
    leg()
if "rcs" in wanted:
    export("rcs", block)
