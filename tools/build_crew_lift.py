"""The launch pad's crew lift (scripts/flight/crew_lift.gd puts the pieces together and moves them).

    cd tools && python3 build_crew_lift.py

-x looks at the rocket. Deck: 2.5 x 1.48 m, its top at y = 0. The mast is built from 1 m sections.
Colliders stay in crew_lift.gd. A Chubz outside is .87 m tall, so everything here is small.
"""
import math
import site_kit
from build_crew_chair import Small, bolt, rod, NAVY, SLATE, ORANGE, AMBER, WHITE, STEEL, EDGE, ROD, RUBBER, RED, lin
import numpy as np

PLATE, PLATE2, TEAL, SAND, NAVY2 = "#66727a", "#8b979e", "#1f8f8a", "#cdb487", "#2a475c"
site_kit.FINISH.update({PLATE: (.55, .45), PLATE2: (.42, .55), TEAL: (.42, .05), SAND: (.95, 0), NAVY2: (.45, .1)})
MAST, POST, SHEAVE = 1.53, .56, .16             # mast axis, its columns, rope wheel radius


def checker(s, x0, x1, z0, z1, y, pitch=.105):
    """Tread plate: low raised lozenges, turned alternately."""
    V, N, F = [], [], []
    nx, nz = int((x1-x0)/pitch), int((z1-z0)/pitch)
    for i in range(nx):
        for k in range(nz):
            cx, cz = x0+(i+.5)*(x1-x0)/nx, z0+(k+.5)*(z1-z0)/nz
            a = math.pi/4*(1 if (i+k) % 2 else -1)
            u, v = (math.cos(a), math.sin(a)), (-math.sin(a), math.cos(a))
            ring = [(cx+u[0]*p+v[0]*q, y, cz+u[1]*p+v[1]*q) for p, q in ((.038, 0), (0, .010), (-.038, 0), (0, -.010))]
            for j in range(4):
                A, B = ring[j], ring[(j+1) % 4]
                T = (cx, y+.004, cz)
                m = ((A[0]+B[0])/2-cx, .02, (A[2]+B[2])/2-cz)
                q = math.sqrt(sum(c*c for c in m))
                for p in (A, B, T):
                    V.append(p); N.append([c/q for c in m])
                F.append((len(V)-3, len(V)-2, len(V)-1))
    s.add(V, N, F, PLATE2)


def stripes(s, a, b, y, w, n, axis="x"):
    """Flat hazard band on a floor edge."""
    for i in range(n):
        t = a[0]+(b[0]-a[0])*(i+.5)/n if axis == "x" else a[1]+(b[1]-a[1])*(i+.5)/n
        size = abs((b[0]-a[0]) if axis == "x" else (b[1]-a[1]))/n+.0005
        at = (t, y, a[1]) if axis == "x" else (a[0], y, t)
        s.box(at, (size, .005, w) if axis == "x" else (w, .005, size), AMBER if i % 2 == 0 else EDGE, .001)


s = Small("crew_lift")
s.reach = .8

with s.loose("Section"):                                           # y 0..1, repeated up the mast
    for z in (-1, 1):
        s.box((1.53, .5, z*POST), (.17, 1, .15), NAVY, .010)
        s.box((1.436, .5, z*POST), (.026, 1, .06), ROD, .004)          # guide rail the deck's shoes run on
        s.box((1.53, .5, z*(POST+.079)), (.09, .86, .008), NAVY2, .003)
        for y in (.06, .94): s.box((1.53, y, z*POST), (.186, .05, .166), EDGE, .006)
        for y in (.06, .94):
            for d in (-.05, .05): bolt(s, (1.53+d, y, z*(POST+.083)), .012, .008, "z" if z > 0 else "-z")
    s.box((1.53, .06, 0), (.07, .055, 1.0), STEEL, .008)
    s.box((1.53, .56, 0), (.05, .045, 1.0), STEEL, .008)
    for a, b in (((1.53, .08, -.49), (1.53, .54, .49)), ((1.53, 1.03, -.49), (1.53, .58, .49))): rod(s, a, b, .017, STEEL, 8)
    for z in (-.42, .42): s.box((1.72, .5, z), (.022, 1, .022), STEEL, .003)      # guides of the counterweight
    s.box((1.63, .06, .42), (.17, .03, .03), STEEL, .003); s.box((1.63, .06, -.42), (.17, .03, .03), STEEL, .003)

with s.loose("Base"):
    s.box((1.60, .06, 0), (.80, .12, 1.72), EDGE, .02)
    s.box((1.60, .125, 0), (.72, .02, 1.60), PLATE, .006)
    for z in (-1, 1):
        for x in (1.28, 1.92): bolt(s, (x, .12, z*.78), .026, .022, "y")
        s.prism((1.53, .26, z*(POST+.12)), [(-.20, -.13), (.20, -.13), (.09, .16), (-.09, .16)], .026, ORANGE)
    for z in (-.30, .30):                                            # buffers under the counterweight
        s.cyl((1.72, .13, z), .045, .10, EDGE, seg=16, b=.006); s.cyl((1.72, .23, z), .055, .05, RUBBER, seg=16, b=.012)
    with s.push((1.96, .13, 0)):                                      # winch behind the mast
        s.box((.06, .06, 0), (.34, .12, .92), NAVY, .014)
        s.cyl((.05, .27, -.20), .14, .40, STEEL, seg=30, b=.006, pitch=90)
        for z in (-.21, .20): s.cyl((.05, .27, z), .175, .018, ORANGE, seg=32, b=.004, pitch=90)
        for i in range(11): s.ring((.05, .27, -.165+i*.033), .142, .0145, EDGE, 26, 6, pitch=90)
        s.cyl((.05, .27, -.44), .115, .22, TEAL, seg=26, b=.02, pitch=90)
        for i in range(4): s.ring((.05, .27, -.40+i*.045), .115, .007, EDGE, 26, 6, pitch=90)
        s.box((.05, .30, .34), (.24, .34, .20), WHITE, .022)
        s.box((.172, .32, .34), (.006, .20, .15), NAVY, .002)
        with s.push((.176, .32, .34), yaw=90):
            s.text("400 V", (0, .045, 0), .034, AMBER, depth=.003); s.text("IT KNOWS", (0, -.005, 0), .017, WHITE, depth=.003); s.text("WHO TOUCHED IT", (0, -.035, 0), .012, WHITE, depth=.003)

with s.loose("Crown"):                                             # y = 0 is the top of the mast
    s.box((1.53, .055, 0), (.40, .11, 1.42), ORANGE, .018)
    for z in (-1, 1):
        s.box((1.53, -.05, z*POST), (.21, .12, .19), EDGE, .010)
        s.box((1.56, .22, z*.36), (.30, .24, .022), NAVY, .006); s.box((1.56, .22, z*.24), (.30, .24, .022), NAVY, .006)
        s.cyl((1.56, .24, z*.30-.075), .026, .15, ROD, seg=16, b=.003, pitch=90)
    s.box((1.335, .055, 0), (.008, .075, .80), NAVY, .002)
    with s.push((1.330, .055, 0), yaw=-90): s.text("CREW LIFT", (0, 0, 0), .050, WHITE, depth=.003)
    for z in (-.62, .62):                                             # work lights look down at the deck
        s.tube([(1.40, .06, z), (1.22, .10, z), (1.12, .05, z)], .014, STEEL, 8)
        with s.push((1.10, .02, z), roll=-28):
            s.cyl((0, -.03, 0), .060, .07, EDGE, r2=.036, seg=20, b=.006); s.cyl((0, -.034, 0), .050, .008, WHITE, seg=20, b=.002, glow="BeaconStrip")
    s.cyl((1.60, .11, 0), .010, .62, STEEL, seg=8, b=.002)              # windsock on its pole, still
    s.lathe((1.60, .69, 0), [(.052, 0), (.050, .05), (.044, .10), (.036, .16), (.028, .22)], ORANGE, 14, roll=-96)

with s.loose("Sheave"):                                            # turns around z
    for z in (-.028, .016): s.cyl((0, 0, z), SHEAVE, .012, WHITE, seg=36, b=.003, pitch=90)
    s.cyl((0, 0, -.018), SHEAVE-.018, .036, EDGE, seg=36, b=.002, pitch=90)
    s.cyl((0, 0, -.036), .040, .072, ORANGE, seg=18, b=.004, pitch=90)
    for i in range(6): s.cyl((.092*math.cos(i*1.0472), .092*math.sin(i*1.0472), -.031), .020, .062, NAVY, seg=12, b=.002, pitch=90)

with s.loose("Rope"): rod(s, (0, 0, 0), (0, 1, 0), .011, EDGE, 7)      # 1 m, scaled in y

with s.loose("Weight"):                                            # counterweight, centred
    s.box((0, 0, 0), (.13, .70, .70), NAVY, .010)
    for i in range(5):
        s.box((.012, -.27+i*.135, 0), (.125, .118, .62), [EDGE, PLATE, EDGE, PLATE, EDGE][i], .010)
    for y in (-.30, .30):
        for z in (-.395, .395): s.box((0, y, z), (.05, .09, .10), STEEL, .008)
    s.box((.080, .065, 0), (.006, .16, .50), WHITE, .002)
    with s.push((.084, .065, 0), yaw=90):
        s.text("COUNTERWEIGHT", (0, .035, 0), .042, NAVY, depth=.003); s.text("HAD A BIG BREAKFAST", (0, -.030, 0), .024, ORANGE, depth=.003)
    for z in (-.30, .30): s.cyl((0, .35, z), .026, .05, ROD, seg=12, b=.004)

with s.loose("Deck"):
    s.box((0, -.030, 0), (2.44, .05, 1.42), PLATE, .005, grid=1.0)
    checker(s, -1.08, 1.05, -.60, .60, -.0052)
    s.box((-.08, -.003, 0), (.46, .012, 1.06), NAVY2, .004)               # rubber mat with the only advice anybody needs
    s.text("STAND HERE", (-.16, .0035, .0), .125, WHITE, yaw=-90, pitch=-90, depth=.004)
    s.text("LOOK CONFIDENT", (.06, .0035, .0), .052, AMBER, yaw=-90, pitch=-90, depth=.004)
    for q in (-1, 1):
        s.box((0, -.055, q*.715), (2.5, .11, .05), ORANGE, .010)
        for x in (-.72, .0, .72): s.box((x, -.095, q*.36), (.05, .07, .70), NAVY, .006)
        s.box((0, -.100, q*.30), (2.36, .055, .045), STEEL, .006)
    s.box((-1.225, -.050, 0), (.05, .10, 1.48), ORANGE, .010); s.box((1.225, -.055, 0), (.05, .11, 1.48), ORANGE, .010)
    stripes(s, (-1.15, -.66), (-1.15, .66), -.002, .075, 12, "z")
    # Handrails left and right of the hatch side.
    for q in (-1, 1):
        z = q*.70
        for x in (-1.20, -.68, -.16):
            s.tube([(x, -.02, z), (x, .485, z)], .015, STEEL, 10); s.box((x, -.004, z), (.065, .016, .055), NAVY, .004)
        s.tube([(-1.205, .30, z), (-1.225, .42, z), (-1.19, .49, z), (-.17, .49, z), (-.135, .42, z), (-.155, .30, z)], .019, ORANGE, 12)
        s.tube([(-1.20, .255, z), (-.16, .255, z)], .011, STEEL, 9)
        s.box((-.68, .055, z), (1.06, .085, .010), NAVY, .003)
        s.tube([(-.98, .49, z), (-.42, .49, z)], .0235, RUBBER, 12)
    # Back wall: control cabinet, guide shoes behind it.
    s.box((1.20, .42, 0), (.08, .86, 1.22), NAVY, .018)
    s.box((1.20, .865, 0), (.11, .035, 1.27), ORANGE, .012)
    s.box((1.152, .44, 0), (.018, .74, 1.10), WHITE, .010)
    for z in (-.50, .50):
        for y in (.12, .76): bolt(s, (1.143, y, z), .013, .008, "-x")
    s.box((1.140, .655, -.10), (.012, .165, .76), NAVY, .004)
    with s.push((1.133, .655, -.10), yaw=-90):
        s.text("CREW LIFT", (0, .025, 0), .072, WHITE, depth=.004); s.text("3 CREW  OR  1 PIANO", (0, -.042, 0), .030, AMBER, depth=.004)
    with s.push((1.115, .42, .16), roll=0):                                # button box
        s.box((.02, 0, 0), (.055, .22, .44), EDGE, .014)
        for z, name, word, c in ((-.11, "E", "UP", TEAL), (.11, "Q", "DOWN", ORANGE)):
            s.cyl((-.012, .02, z), .052, .016, WHITE, seg=24, b=.004, roll=90)
            with s.push((-.0125, -.068, z), yaw=-90): s.text(word, (0, 0, 0), .027, WHITE, depth=.003)
    s.box((1.140, .42, -.30), (.010, .20, .30), AMBER, .003)                # rules
    with s.push((1.134, .42, -.30), yaw=-90):
        for i, t in enumerate(("NO RUNNING", "NO JUMPING", "NO GOODBYES")): s.text(t, (0, .055-.055*i, 0), .026, NAVY, depth=.002)
    s.box((1.140, .165, -.28), (.012, .16, .40), EDGE, .004)                 # vent
    for i in range(5): s.box((1.131, .11+.028*i, -.28), (.010, .010, .34), STEEL, .002)
    with s.push((1.09, .0, .44)):                                          # fire bucket on its hook
        s.box((.045, .235, 0), (.02, .03, .05), EDGE, .004)
        s.lathe((0, .03, 0), [(0, 0), (.050, 0), (.068, .125), (.072, .130), (.066, .132), (.062, .112), (0, .118)], RED, 22, sharp=25)
        s.lathe((0, .142, 0), [(.0605, 0), (.030, .012), (0, .018)], SAND, 18)
        s.tube([(0, .155, -.069), (.010, .215, -.045), (.022, .238, 0), (.010, .215, .045), (0, .155, .069)], .005, STEEL, 6)
    for q in (-1, 1):                                                      # rear corner posts carry the lamps
        s.tube([(1.15, -.02, q*.70), (1.15, .56, q*.70)], .017, STEEL, 10); s.box((1.15, -.004, q*.70), (.075, .016, .055), NAVY, .004)
        s.tube([(1.15, .50, q*.70), (1.20, .50, q*.60)], .013, STEEL, 8)
        s.cyl((1.15, .555, q*.70), .036, .022, EDGE, seg=18, b=.004)
        # Guide shoes on the mast.
        s.box((1.315, .02, q*POST), (.20, .10, .12), NAVY, .010); s.box((1.315, .72, q*POST), (.20, .10, .12), NAVY, .010)
        for y in (.02, .72):
            for d in (-.052, .052): s.cyl((1.436, y-.032, q*POST+d), .028, .064, RUBBER, seg=16, b=.005)
            s.cyl((1.394, y, q*POST-.026), .028, .052, ORANGE, seg=16, b=.005, pitch=90)
        s.box((1.32, .86, q*.30), (.20, .05, .09), ORANGE, .010); s.cyl((1.40, .87, q*.30), .024, .05, ROD, seg=12, b=.004)   # rope anchors
    with s.push((1.258, .43, 0), yaw=90): s.text("DECK 1 OF 1", (0, 0, 0), .06, WHITE, depth=.006)

for name, c, t in (("ButtonUp", TEAL, "E"), ("ButtonDown", ORANGE, "Q")):   # pressed along +x
    with s.loose(name):
        s.cyl((0, 0, 0), .040, .026, c, seg=22, b=.007, roll=90)
        with s.push((-.0265, 0, 0), yaw=-90): s.text(t, (0, 0, 0), .040, WHITE, depth=.003)
with s.loose("Beacon"):                                            # on a corner post
    s.lathe((0, 0, 0), [(.027, 0), (.029, .030), (.024, .052), (.012, .062), (0, .064)], AMBER, 18, glow="BeaconAmber", sharp=50)
with s.loose("Bridge"):                                            # x -.5..+.5, scaled in x; the deck side is +x
    s.box((0, -.036, 0), (1, .06, .82), PLATE, .004, grid=.3)
    for i in range(9): s.box((-.444+i*.111, -.004, 0), (.045, .008, .74), PLATE2, .002)
    for q in (-1, 1):
        s.box((0, -.045, q*.415), (1, .085, .030), ORANGE, .006)
        s.box((0, -.10, q*.25), (1, .06, .035), NAVY, .006)
with s.loose("Rail"):                                              # handrail post of the bridge
    s.tube([(0, -.03, 0), (0, .46, 0)], .014, STEEL, 10); s.ball((0, .47, 0), .022, ORANGE, seg=14, rows=8)
with s.loose("Bar"): rod(s, (-.5, 0, 0), (.5, 0, 0), .016, ORANGE, 12)
s.save()
