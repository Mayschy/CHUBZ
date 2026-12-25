"""P-02 Duo from inside, the bare cabin: wall with real windows, two seats, one long dashboard.

    python3 tools/build_duo_cabin.py  &&  python3 tools/build_interiors.py duo
Writes assets/source/parts/duo_interior.glb; build_interiors.py furnishes and paints it. The hull's
outline and the windows come from build_parts42.py. Blender -Y is where both look, the pilot sits at +X.
The numbers of the seats and of the two live screens are repeated in scripts/flight/cockpit_view.gd.
"""
import runpy
from pathlib import Path
import build_parts42 as P
import build_chubz as bc
import bake_parts as bp

globals().update({k: v for k, v in runpy.run_path(str(Path(__file__).with_name("build_models.py")), run_name="hardware_library").items() if not k.startswith("__")})
for m in bpy.data.materials:
    bc.MATS[m.name] = m
bc.MATS["Deep lagoon"] = material("Deep lagoon", (.02, .11, .12), .1, .4)

SEAT_X, SEAT_Y, SEAT_Z = .31, .46, -.26
FLOOR, CEILING = -.60, .60
OUT = P.Hull(P.DUO)
WALL = .062
IN = P.Hull([(-.62, .938), (-.50, .938)]+[(z, r-WALL) for z, r in P.DUO[1:]])


def aperture(deg, wide, z0, z1, corner):
    """Cutter: a rounded window outline drawn on the hull, pushed out along the radius."""
    a, h = math.radians(wide)/2, (z1-z0)/2
    mid, zc = math.radians(deg), (z0+z1)/2
    r = OUT.r(zc)
    ring_ = []
    for q, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for i in range(6):
            b = math.pi/2*(q+i/5)
            ring_.append((sx*(a*r-corner)+corner*math.cos(b), sz*(h-corner)+corner*math.sin(b)))
        if q in (0, 2):
            x0, x1 = (a*r-corner), -(a*r-corner)
            if q == 2:
                x0, x1 = x1, x0
            ring_ += [(x0+(x1-x0)*k/8, sz*h) for k in range(1, 8)]
    n = len(ring_)
    v = [(d*math.sin(mid+x/r), -d*math.cos(mid+x/r), zc+z) for d in (.45, 1.25) for x, z in ring_]
    f = [(i, (i+1) % n, n+(i+1) % n, n+i) for i in range(n)]+[tuple(reversed(range(n))), tuple(range(n, 2*n))]
    me = bpy.data.meshes.new("Aperture")
    me.from_pydata(v, [], f)
    o = bpy.data.objects.new("Aperture", me)
    bpy.context.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    return o


def moved(build, x=0., y=0., z=0.):
    before = set(bpy.data.objects)
    build()
    bpy.context.view_layer.update()
    for o in set(bpy.data.objects)-before:
        o.matrix_world = P.Matrix.Translation((x, y, z)) @ o.matrix_world


# ------------------------------------------------------------------ the dashboard
C = np.array((0, -.40, -.105))
TILT = .50
U, PN, PV = np.array((1, 0, 0)), np.array((0, math.cos(TILT), math.sin(TILT))), np.array((0, -math.sin(TILT), math.cos(TILT)))


def on(u, v, lift=0.):
    return tuple(C+u*U+v*PV+lift*PN)


def plate_on(name, u, v, lift, size, mat, radius=.004):
    return oriented(panel(name, on(u, v, lift), size, mat, radius), (TILT, 0, 0))


def dial(u, v, r, title, sweep):
    rot = (TILT-math.pi/2, 0, 0)
    disk("Dial bezel", on(u, v, .03), r, .02, edge, rot)
    disk("Dial", on(u, v, .041), r*.87, .004, rubber, rot)
    legend(title, on(u, v-r*.40, .0475), r*.30, tilt=TILT)
    needle = panel("Needle", on(u+r*.28*math.cos(sweep), v+r*.28*math.sin(sweep), .0520), (r*.78, .002, .003), orange, .0008)
    needle.rotation_mode = "YZX"
    needle.rotation_euler = (TILT, -sweep, 0)
    disk("Spindle", on(u, v, .0525), .005, .008, metal, rot, 12)
    for k in range(13):
        b = -.65+k*(math.pi+1.3)/12
        tick = panel("Tick", on(u+r*.7*math.cos(b), v+r*.7*math.sin(b), .0470), (r*(.2 if k % 3 == 0 else .10), .001, .002), led_red if k >= 11 else dial_face, .0002)
        tick.rotation_mode = "YZX"
        tick.rotation_euler = (TILT, -b, 0)


def station(s, name):
    """One half of the dashboard: a live screen, four dials, switches."""
    x = s*SEAT_X
    plate_on("Screen frame", x, .040, .026, (.236, .020, .150), graphite, .008)
    plate_on("Screen lip", x, .040, .033, (.216, .012, .130), edge, .004)
    plate_on("Screen glass", x, .040, .0385, (.204, .006, .118), rubber, .002)
    # u runs to the viewer's left here: text is turned round, dials read the same.
    for u, v, r, title, sweep in ((-.165, .062, .040, "PSI", 1.3), (.165, .062, .040, "OXY", 2.3), (-.165, -.030, .034, "VOLTS", .8), (.165, -.030, .034, "TEMP", 1.8)):
        dial(x+u, v, r, title, sweep)
    plate_on("Name plate", x, -.058, .022, (.190, .008, .030), graphite, .003)
    legend(name, on(x, -.058, .0295), .017, tilt=TILT, mat=dial_face)
    rot = (TILT-math.pi/2, 0, 0)
    for i in range(7):
        u = x-.090+i*.030
        disk("Switch boot", on(u, -.098, .024), .008, .012, metal, rot, 10)
        up = (i*3+(s > 0)) % 4 > 0
        lever = panel("Toggle", on(u, -.098+(.006 if up else -.006), .038), (.005, .005, .026), edge, .0015)
        lever.rotation_euler = (TILT+(.5 if up else 2.6), 0, 0)
    for i, m in enumerate((led_green, led_green, led_amber if s > 0 else led_red, led_green)):
        ball("Panel LED", on(x+(-.185 if i < 2 else .150)+(i % 2)*.035, -.098, .024), (.0065,)*3, m)


def yoke(s):
    """Both have one. One of them is connected."""
    x = s*SEAT_X
    a, b = np.array((x, -.42, -.27)), np.array((x, -.255, -.205))
    P.pipe([tuple(a), tuple((a+b)/2+np.array((0, .02, 0))), tuple(b)], .016, "Brushed aluminium")
    ball("Yoke hub", tuple(b), (.030, .022, .026), graphite)
    for k in (-1, 1):
        P.pipe([(x, b[1], b[2]), (x+k*.055, b[1]+.004, b[2]+.004), (x+k*.088, b[1]+.010, b[2]+.022), (x+k*.092, b[1]+.004, b[2]+.075)], .0115, "Boot tread")
        ball("Yoke button", (x+k*.092, b[1]+.016, b[2]+.076), (.008,)*3, orange if s > 0 else metal)


def cabin():
    # Wall: floor, tapering side, ceiling, tunnel to the top hatch.
    rows = [(z, IN.r(z)) for z in (-.62, -.50, -.40, -.30, -.20, -.10, .0, .10, .20, .30, .40, .50, .585)]
    rows += [(.615, .55), (.622, .34), (.72, .34)]
    hull = wall("Cabin wall", rows, .045, cabin_liner)
    cutters = [aperture(s*deg, wide-1.2, P.PANE_Z[0]+.012, P.PANE_Z[1]-.012, .045) for s in (-1, 1) for deg, wide in P.PANES]
    pd, pz, pr = P.PORTHOLE
    cutters += [radial_cutter(math.radians(s*pd), pz, pr-.004, .45, 1.3) for s in (-1, 1)]
    cut([hull], cutters)
    G = P.Hull([(z, r-.020) for z, r in P.DUO])
    zc, h = (P.PANE_Z[0]+P.PANE_Z[1])/2, P.PANE_Z[1]-P.PANE_Z[0]
    base = IN.r(zc)
    for s in (-1, 1):
        for deg, wide in P.PANES:
            w = math.radians(wide)*base
            # The frame inside: a ring round the hole, no plate behind it.
            for grow, width, lift, m in ((.054, .046, .020, "Satin gunmetal"), (.018, .016, .028, "Signal orange")):
                e = .005
                f = P.slab(w+grow, h+grow, .050+grow*.5, [(0, -.006), (0, lift-e), (e, lift), (width-e, lift), (width, lift-e), (width, -.030)], m, cap=False, bend=5)
                IN.put(f, s*deg, zc, inward=True)
            bc.MATS["glazing"] = cabin_glass
            g = P.slab(math.radians(wide)*G.r(zc)+.01, h+.01, .05, [(0, 0)], "glazing")
            G.put(g, s*deg, zc, inward=True)
            for x in (-.5, .5):
                for z in (-.5, .5):
                    b = P.hexbolt("Frame bolt", .008, .007, "Polished contact wear")
                    IN.put(b, s*deg+math.degrees(x*(w+.008)/base), zc+z*(h+.010), .019, inward=True)
        r = IN.r(pz)
        face = P.Matrix.Rotation(math.radians(s*pd), 4, "Z") @ P.Matrix.Translation((0, -r, pz)) @ P.Matrix.Rotation(math.atan(float(IN.d(pz))), 4, "X") @ P.Matrix.Rotation(math.pi, 4, "Z")
        for profile, m in (([(-.03, pr+.046), (.014, pr+.046), (.022, pr+.038), (.022, pr+.006), (.014, pr), (-.040, pr)], "Satin gunmetal"),
                           ([(.018, pr+.012), (.030, pr+.010), (.030, pr+.002), (.018, pr-.002)], "Signal orange")):
            P.lathe("Port rim", profile, m, 40, turn=P.RX).data.transform(face)
        P.lathe("Port glass", [(-.045, pr+.004), (-.045, 0)], "glazing", 32, turn=P.RX).data.transform(face)
        for k in range(8):
            a = k*math.tau/8+.39
            P.move(P.hexbolt("Port bolt", .008, .007, "Polished contact wear"), (pr+.029)*math.cos(a), -.020, (pr+.029)*math.sin(a)).data.transform(face)
    # Floor, ceiling hatch.
    disk("Floor", (0, 0, FLOOR-.012), .965, .024, graphite, vertices=48)
    disk("Floor mat", (0, -.06, FLOOR+.006), .80, .012, rubber, vertices=48)
    disk("Hatch lid", (0, 0, .715), .335, .03, graphite, vertices=40)
    ring("Hatch seal", .690, .322, .014, copper)
    ring("Tunnel lip", .622, .352, .014, orange)
    handwheel(.70, .14, True)

    # Padding: under the windows, between them and the back, behind the seats.
    def pads(a0, a1, z0, z1, n=1):
        for s in (-1, 1):
            for i in range(n):
                lo, hi = a0+(a1-a0)*i/n+.012, a0+(a1-a0)*(i+1)/n-.012
                arc("Wall pad", *sorted((s*lo, s*hi)), z0, z1, IN.r(z0)-.017, IN.r(z1)-.017, .026, cabin_pad, 8)
    pads(.62, 2.50, -.56, -.31, 3)
    pads(.62, 2.50, -.28, -.02, 3)
    pads(2.02, 2.62, .015, .235, 1)
    pads(2.02, 2.62, .265, .485, 1)
    # The friend's hatch in the back, seen between the seats.
    door = arc("Hatch door", math.pi-.33, math.pi+.33, -.36, .12, IN.r(-.36)-.030, IN.r(.12)-.030, .034, enamel, 12)
    for a, b, z0, z1 in ((-.40, -.335, -.42, .18), (.335, .40, -.42, .18), (-.40, .40, .125, .18), (-.40, .40, -.42, -.365)):
        arc("Door frame", math.pi+a, math.pi+b, z0, z1, IN.r(z0)-.022, IN.r(z1)-.022, .046, graphite, 10 if b-a > .2 else 2)
    panel("Door handle", (0, IN.r(-.1)-.085, -.10), (.26, .026, .026), orange, .010)
    for x in (-.10, .10):
        panel("Handle standoff", (x, IN.r(-.1)-.060, -.10), (.024, .05, .024), metal, .005)

    # Seats on a common plinth.
    for s in (-1, 1):
        moved(lambda: crew_seat(SEAT_Y, SEAT_Z, .40), s*SEAT_X)
        panel("Seat plinth", (s*SEAT_X, SEAT_Y-.15, (FLOOR+SEAT_Z)/2-.02), (.30, .34, SEAT_Z-FLOOR-.04), graphite, .03)
        panel("Plinth band", (s*SEAT_X, SEAT_Y-.15, FLOOR+.10), (.31, .35, .045), teal, .012)
        panel("Footrest", (s*SEAT_X, -.34, FLOOR+.055), (.36, .16, .05), rubber, .014).rotation_euler.x = .3
    # Console between them: one throttle for two hands.
    panel("Console", (0, .02, (FLOOR-.27)/2), (.135, .62, -.27-FLOOR), graphite, .025)
    panel("Console top", (0, .02, -.262), (.125, .60, .016), polymer, .006)
    panel("Console trim", (0, .02, -.300), (.141, .60, .018), orange, .005)
    for x in (-.026, .026):
        panel("Throttle slot", (x, -.10, -.252), (.012, .17, .008), rubber, .003)
        lever = panel("Throttle lever", (x, -.125, -.200), (.010, .012, .11), metal, .003)
        lever.rotation_euler.x = .35
        ball("Throttle knob", (x, -.145, -.145), (.022, .020, .020), orange if x > 0 else enamel)
    for i in range(7):
        panel("Throttle detent", (0, -.17+i*.024, -.252), (.014, .004, .004), edge, .001)
    for i, m in enumerate((led_green, led_amber, led_green, led_green)):
        ball("Console LED", (-.036+i*.024, .035, -.252), (.006,)*3, m)

    # The dashboard: one board for two, a shelf over it.
    plate_on("Instrument panel", 0, 0, 0, (1.16, .035, .285), graphite, .014)
    plate_on("Panel face", 0, 0, .020, (1.12, .010, .262), polymer, .008)
    for s in (-1, 1):
        plate_on("Panel cheek", s*.592, 0, .004, (.032, .060, .30), orange, .010)
    glare = panel("Glare shield", (0, -.470, .042), (1.10, .23, .022), rubber, .010)
    panel("Glare lip", (0, -.362, .042), (1.10, .020, .030), graphite, .008)
    panel("Dash body", (0, -.50, -.13), (1.02, .16, .28), graphite, .03)
    panel("Dash foot", (0, -.52, -.43), (.80, .12, .36), graphite, .03)
    station(1, "PILOT")
    station(-1, "MORAL SUPPORT")
    # What belongs to both sits in the middle.
    plate_on("Shared plate", 0, .035, .024, (.118, .012, .165), graphite, .006)
    legend("P-02", on(0, .095, .0345), .026, tilt=TILT)
    legend("DUO", on(0, .070, .0345), .015, tilt=TILT, mat=screen_glow)
    for i, (title, m) in enumerate((("BUS", led_green), ("AIR", led_green), ("COM", led_amber), ("HULL", led_green))):
        ball("Annunciator", on(.034, .046-i*.021, .032), (.006,)*3, m)
        legend(title, on(-.012, .046-i*.021, .0345), .013, tilt=TILT)
    plate_on("Turns plate", 0, -.074, .026, (.140, .010, .036), graphite, .003)
    legend("ONE STAGE BUTTON", on(0, -.0665, .0350), .0125, tilt=TILT)
    legend("TAKE TURNS", on(0, -.0825, .0350), .0125, tilt=TILT, mat=led_amber)
    rot = (TILT-math.pi/2, 0, 0)
    disk("Button guard", on(0, -.110, .026), .018, .014, edge, rot, 20)
    disk("Button", on(0, -.110, .036), .013, .014, led_red, rot, 20)
    for s in (-1, 1):
        yoke(s)

    # Overhead: switches over the windscreen, two lamps.
    for s in (-1, 1):
        a = s*.33
        arc("Overhead panel", a-.27, a+.27, .492, .580, IN.r(.492)-.022, IN.r(.58)-.022, .026, graphite, 8)
        for i in range(6):
            b = a+(-.20+i*.08)
            r = IN.r(.536)-.040
            disk("Switch boot", (r*math.sin(b), -r*math.cos(b), .536), .009, .020, metal, (math.pi/2-.35, 0, b), 10)
            r2 = IN.r(.508)-.037
            ball("Switch LED", (r2*math.sin(b), -r2*math.cos(b), .508), (.006,)*3, (led_green, led_amber, led_green, led_green, led_red, led_green)[(i+(s > 0)) % 6])
        x, y = s*.40, .16
        disk("Lamp housing", (x, y, .600), .062, .034, graphite, vertices=28)
        disk("Lamp", (x, y, .580), .047, .012, lamp_warm, vertices=28)


if __name__ == "__main__":
    before = set(bpy.data.objects)
    cabin()
    objects = [o for o in bpy.data.objects if o not in before]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.join()
    bpy.context.object.name = "duo_interior"
    bpy.ops.export_scene.gltf(filepath=str(bp.SOURCE/"duo_interior.glb"), use_selection=True, export_apply=True)
    s = [on(k*SEAT_X, .040, .0425) for k in (1, -1)]
    print("CABIN tris", sum(len(p.vertices)-2 for p in bpy.context.object.data.polygons), "screens (Blender)", [[round(float(c), 4) for c in p] for p in s], "tilt", TILT)
