"""Scissor lift of the assembly hall (scripts/hall_gantry.gd puts the pieces together and moves them).

    cd tools && python3 build_lift.py      writes assets/models/sites/lift.glb and data/sites/lift.json

+x looks at the rocket (bridge), +z is the boarding side, -x carries the pedestal and the tow bar.
Moving pieces stand apart from each other so that nothing is baked into their shading, and 1 m above
their own origin: the site shader puts floor dust on everything near local y = 0.
"""
import math
import site_kit
from site_kit import Site

NAVY, NAVY2, ORANGE, AMBER, WHITE = "#1c3344", "#2a475c", "#e8742c", "#ffb03a", "#e9e4d6"
STEEL, EDGE, PLATE, PLATE2, ROD, RUBBER, TEAL = "#94a1a8", "#3d4950", "#66727a", "#8b979e", "#d3dade", "#24292e", "#1f8f8a"
site_kit.FINISH.update({STEEL: (.40, .55), EDGE: (.5, .4), PLATE: (.55, .45), PLATE2: (.42, .55), ROD: (.16, .9), RUBBER: (.9, 0),
                        NAVY: (.45, .1), NAVY2: (.45, .1), ORANGE: (.42, .05), AMBER: (.45, 0)})

ARM, DEPTH, THICK = 3.2, .12, .055       # the same numbers stand in hall_gantry.gd
DECK_X, DECK_Z = 1.7, 1.5
s = Site("lift")
slot = 0


def loose(name):
    """A piece with its own origin: draw at y = 1 above it."""
    global slot
    slot += 1
    s.part(name, (slot*14, 9, 0))
    return s.push((slot*14, 9, 0))


def bolt(x, y, z, r=.022, pitch=90, color=ROD):
    s.cyl((x, y, z), r, .014, color, seg=6, b=.003, pitch=pitch)


def checker(x0, x1, z0, z1, y, pitch=.17):
    """Tread plate: low raised lozenges, turned alternately."""
    V, N, F = [], [], []
    nx, nz = int((x1-x0)/pitch), int((z1-z0)/pitch)
    for i in range(nx):
        for k in range(nz):
            cx, cz = x0+(i+.5)*(x1-x0)/nx, z0+(k+.5)*(z1-z0)/nz
            a = math.pi/4*(1 if (i+k) % 2 else -1)
            u, v = (math.cos(a), math.sin(a)), (-math.sin(a), math.cos(a))
            ring = [(cx+u[0]*p+v[0]*q, y, cz+u[1]*p+v[1]*q) for p, q in ((.062, 0), (0, .017), (-.062, 0), (0, -.017))]
            for j in range(4):
                A, B = ring[j], ring[(j+1) % 4]
                T = (cx, y+.007, cz)
                m = ((A[0]+B[0])/2-cx, .03, (A[2]+B[2])/2-cz)
                q = math.sqrt(sum(c*c for c in m))
                for p in (A, B, T):
                    V.append(p); N.append([c/q for c in m])
                F.append((len(V)-3, len(V)-2, len(V)-1))
    s.add(V, N, F, PLATE2)


def rail(a, b, posts, top=1.1):
    """Handrail along x or z between two points on the deck edge: posts, two rails, kick plate."""
    ax, az, bx, bz = *a, *b
    for t in posts:
        x, z = ax+(bx-ax)*t, az+(bz-az)*t
        s.tube([(x, 1, z), (x, 1+top, z)], .026, ORANGE, 10)
        s.box((x, 1.012, z), (.11, .024, .11), NAVY, .006)
    s.tube([(ax, 1+top, az), (bx, 1+top, bz)], .034, ORANGE, 12)
    s.tube([(ax, 1+top*.52, az), (bx, 1+top*.52, bz)], .022, ORANGE, 10)
    size = (abs(bx-ax)+.02, .13, .016) if abs(bx-ax) > abs(bz-az) else (.016, .13, abs(bz-az)+.02)
    s.box(((ax+bx)/2, 1.075, (az+bz)/2), size, NAVY, .004)


# ------------------------------------------------------------------ chassis
s.part("Chassis")
s.box((-.05, .075, 0), (3.5, .03, 2.9), EDGE, .008)                                   # belly pan under the folded pile
for q in (-1, 1):
    s.box((-.08, .275, q*1.485), (3.6, .31, .13), NAVY, .025)
    s.box((-.12, .431, q*1.535), (3.5, .012, .026), AMBER, .003)
    s.box((-.08, .275, q*1.553), (2.0, .20, .008), NAVY2, .003)
    s.box((0, .105, q*1.33), (3.3, .012, .16), STEEL, .003)                            # roller track
    for x in (-1.25, 1.25):                                                            # castor brackets
        s.box((x, .40, q*1.68), (.30, .05, .30), NAVY, .012)
        s.box((x, .33, q*1.575), (.24, .16, .05), NAVY, .012)
        for d in (-.1, .1): bolt(x+d, .425, q*1.78, .016, 0)
s.box((1.75, .275, 0), (.20, .31, 3.10), NAVY, .025)                                   # front beam, holds the outrigger
s.box((1.835, .431, 0), (.026, .012, 3.06), AMBER, .003)
for k in range(9): s.box((1.853, .275, -1.2+k*.3), (.006, .30, .15), AMBER, .002, roll=0)
s.box((-2.02, .33, 0), (.42, .42, 3.10), NAVY, .04)                                    # power pack across the back
s.box((-2.215, .541, 0), (.026, .012, 3.02), AMBER, .003)
for z in (.05, .95): s.box((-2.02, .545, z), (.30, .014, .62), NAVY2, .006)            # service lids
for z in (-.20, .30, .70, 1.20):
    for x in (-2.14, -1.90): bolt(x, .552, z, .012, 0)
for k in range(8): s.box((-2.233, .34, .35+k*.055), (.012, .22, .025), EDGE, .003)     # vent
s.box((-2.234, .34, 1.18), (.012, .24, .42), NAVY2, .003)
for x in (1.0, 1.36): bolt(-2.24, .43, x, .012, 90)
s.text("STAIRS WERE CONSIDERED", (-2.243, .35, 1.18), .021, WHITE, yaw=-90, depth=.004)
s.text("LIFT 01", (-2.243, .40, 1.18), .045, AMBER, yaw=-90, depth=.004)
s.text("LOAD 1200 KG", (0, .275, -1.558), .11, WHITE, yaw=180, depth=.006)
# pedestal
s.box((-2.02, .60, -.98), (.34, .10, .42), NAVY, .02)
s.box((-2.02, .86, -.98), (.16, .50, .20), NAVY, .02)
with s.push((-2.06, 1.13, -.98), roll=28):
    s.box((0, 0, 0), (.32, .10, .44), WHITE, .03)
    s.box((0, .052, 0), (.27, .012, .39), NAVY, .004)
    for z, c in ((-.09, TEAL), (.09, ORANGE)): s.cyl((-.03, .055, z), .058, .012, EDGE, seg=20, b=.003)
    s.cyl((.075, .055, -.09), .018, .012, AMBER, seg=10, b=.003)
    s.text("E", (.085, .062, -.13), .036, WHITE, yaw=-90, pitch=-90, depth=.004)
    s.text("Q", (.085, .062, .09), .036, WHITE, yaw=-90, pitch=-90, depth=.004)
# tow bar
for z in (-.42, .62):
    s.box((-2.27, .46, z), (.10, .12, .12), EDGE, .015)
s.tube([(-2.27, .46, -.42), (-2.36, .56, -.42), (-2.52, .90, -.42), (-2.56, .96, -.37), (-2.56, .97, -.30), (-2.56, .97, .50),
        (-2.56, .96, .57), (-2.52, .90, .62), (-2.36, .56, .62), (-2.27, .46, .62)], .032, ORANGE, 10)
s.tube([(-2.56, .97, -.22), (-2.56, .97, .42)], .043, RUBBER, 12)

# ------------------------------------------------------------------ buttons, beacon
for name, c in (("ButtonUp", TEAL), ("ButtonDown", ORANGE)):
    with loose(name): s.cyl((0, 1, 0), .044, .03, c, seg=20, b=.008)
with loose("Beacon"):
    s.cyl((0, 1, 0), .062, .03, EDGE, seg=16, b=.006)
    s.lathe((0, 1.03, 0), [(.048, 0), (.05, .06), (.04, .095), (0, .11)], AMBER, 16, glow="BeaconAmber", sharp=50)

# ------------------------------------------------------------------ deck
with loose("Deck"):
    s.box((0, .965, 0), (3.36, .05, 2.96), PLATE, .006, grid=1.2)
    checker(-1.6, 1.6, -1.4, 1.4, .99)
    for q in (-1, 1):
        s.box((0, .945, q*1.46), (3.4, .11, .08), ORANGE, .014)
        s.box((1.66, .945, q*1.11), (.08, .11, .78), ORANGE, .014)                     # the bridge leaves between them
        s.box((0, .937, q*1.205), (3.2, .012, .15), STEEL, .003)                       # upper roller track
    s.box((-1.66, .945, 0), (.08, .11, 3.0), ORANGE, .014)
    s.box((1.66, .98, 0), (.08, .04, 1.46), ORANGE, .010)
    for x in (-1.0, -.35, .33): s.box((x, .92, 0), (.07, .05, 2.84), NAVY, .008)
    for z in (-.78, .78): s.box((.7, .915, z), (1.86, .05, .05), STEEL, .008)          # bridge slides
    X, Z = DECK_X-.05, DECK_Z-.05
    rail((-X, -Z), (X, -Z), (0, .25, .5, .75, 1))
    rail((-X, -Z), (-X, Z), (.25, .5, .75, 1))
    rail((-X, Z), (-.76, Z), (1,)); rail((.76, Z), (X, Z), (0, 1))
    rail((X, -Z), (X, -.76), (1,)); rail((X, .76), (X, Z), (0,))
    s.box((0, .945, 1.502), (1.44, .07, .006), AMBER, .002)                            # where to get on
    s.box((-.4125, 1.80, -1.45), (.76, .26, .02), NAVY, .006)                          # load plate between two posts, readable from both sides
    for yaw, z in ((180, -1.462), (0, -1.438)): s.text("LOAD 1200 KG", (-.4125, 1.80, z), .078, WHITE, yaw=yaw, depth=.006)
    s.box((-1.56, 2.02, .95), (.16, .06, .40), WHITE, .02)                             # deck controls
    for z, c in ((.87, TEAL), (1.03, ORANGE)): s.cyl((-1.56, 2.05, z), .04, .022, c, seg=18, b=.006)
    s.box((-1.59, 1.93, .95), (.05, .16, .05), EDGE, .008)
with loose("Gate"):                                                                    # leaf .72 wide, slides behind the fixed rail
    for x in (-.34, .34): s.tube([(x, 1.10, 0), (x, 2.06, 0)], .02, AMBER, 8)
    for y in (1.10, 1.56, 2.06): s.tube([(-.34, y, 0), (.34, y, 0)], .02, AMBER, 8)
with loose("Bridge"):                                                                  # reaches from x = -1.25 to 0
    s.box((-.60, .982, 0), (1.30, .03, 1.38), PLATE, .006)
    checker(-1.16, 0, -.62, .62, .997)
    for q in (-1, 1):
        s.box((-.60, .982, q*.69), (1.30, .05, .03), ORANGE, .008)
    s.box((.045, .982, 0), (.05, .05, 1.41), AMBER, .012)
    for k in range(7): s.box((-.05, .9985, -.57+k*.19), (.10, .004, .095), AMBER, .001)
with loose("Step"):                                                                    # hinged at the chassis side; treads along +z
    for q in (-1, 1):
        s.prism((q*.62, 1, 0), [(0, .40), (0, .30), (-.44, -.02), (-.53, -.02), (-.53, .06)], .03, NAVY, yaw=90)
    for y, z in ((.13, .43), (.27, .24), (.41, .06)):
        s.box((0, 1+y-.015, z), (1.22, .03, .19), PLATE, .006)
        s.box((0, 1+y-.013, z+.09), (1.22, .034, .025), AMBER, .005)

# ------------------------------------------------------------------ mechanism
with loose("Arm"):
    s.box((0, 1, 0), (ARM, DEPTH, THICK), STEEL, .010)
    for q in (-1, 1):
        s.box((0, 1+q*(DEPTH/2-.012), 0), (ARM-.02, .026, THICK+.012), EDGE, .004)     # flanges
        for x in (-1.6, 0, 1.6):
            s.cyl((x, 1, q*(THICK/2-.004)), .066, .014, EDGE, seg=18, b=.003, pitch=q*90)
            s.cyl((x, 1, q*(THICK/2+.008)), .034, .012, ROD, seg=6, b=.003, pitch=q*90)
with loose("Tube"):                                                                    # unit length along z
    s.tube([(0, 1, -.5), (0, 1, .5)], .038, PLATE, 10)
with loose("Roller"):
    s.cyl((0, 1, -.05), .055, .10, ROD, seg=18, b=.008, pitch=90)
    s.cyl((0, 1, -.058), .03, .116, EDGE, seg=10, b=.004, pitch=90)
with loose("Barrel"):                                                                  # along +x from its lower eye
    s.cyl((0, 1, -.06), .065, .12, EDGE, seg=16, b=.01, pitch=90)
    s.cyl((.04, 1, 0), .072, 1.72, NAVY2, seg=20, b=.01, roll=-90)
    for x in (.10, 1.66): s.cyl((x, 1, 0), .084, .10, EDGE, seg=20, b=.01, roll=-90)
    s.tube([(.16, 1.085, 0), (.22, 1.10, 0), (1.6, 1.10, 0), (1.7, 1.085, 0)], .012, RUBBER, 6)
with loose("Rod"):                                                                     # along -x from its upper eye
    s.cyl((0, 1, -.055), .06, .11, EDGE, seg=16, b=.01, pitch=90)
    s.cyl((-1.55, 1, 0), .042, 1.52, ROD, seg=18, b=.004, roll=-90)

# ------------------------------------------------------------------ running gear
with loose("Fork"):                                                                    # swivels about its origin; wheel trails by .07
    s.cyl((0, 1.345, 0), .075, .03, STEEL, seg=16, b=.006)
    s.box((-.03, 1.33, 0), (.20, .025, .15), STEEL, .006)
    for q in (-1, 1): s.prism((0, 1, q*.075), [(-.115, .13), (-.03, .13), (.07, .34), (-.13, .34)], .014, STEEL)
    s.cyl((-.07, 1.17, -.09), .02, .18, ROD, seg=8, b=.003, pitch=90)
with loose("Wheel"):
    s.cyl((0, 1, -.055), .17, .11, RUBBER, seg=28, b=.022, pitch=90)
    for q in (-1, 1):
        s.cyl((0, 1, q*.050), .105, .012, WHITE, seg=22, b=.003, pitch=q*90)
        s.cyl((0, 1, q*.058), .04, .012, EDGE, seg=12, b=.003, pitch=q*90)
        for k in range(5):
            a = k*math.tau/5
            bolt(math.cos(a)*.074, 1+math.sin(a)*.074, q*.058, .010, q*90)
with loose("Outrigger"):                                                               # slides along +z, jack at the outer end
    s.box((0, 1, -.42), (.11, .11, .92), ORANGE, .012)
    s.box((0, 1.06, .09), (.13, .38, .13), ORANGE, .016)
    s.cyl((0, 1.25, .09), .04, .04, EDGE, seg=12, b=.006)
with loose("Foot"):
    s.cyl((0, 1.02, 0), .036, .34, ROD, seg=14, b=.004)
    s.cyl((0, 1, 0), .15, .035, EDGE, seg=22, b=.01)
    s.cyl((0, 1.03, 0), .06, .04, STEEL, seg=14, b=.01)
s.save()
