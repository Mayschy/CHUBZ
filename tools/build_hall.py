"""The assembly hall: assets/models/sites/hall.glb + data/sites/hall.json.

    python build_hall.py
World metres of scenes/hall.tscn: crane hook above the origin, the big door at +z, the lettered wall
at -z, galleries along x = +-46. Anchors of the furniture (console, counter, lift) are in hall.gd.
"""
import math
from site_props import *

HALF, ROOF, BEAM, COL = 46.0, 74.0, 66.0, 14.0
WALL, INK, IRON, PALE, PAINT = "#dbd7cb", "#1c3344", "#6d7a83", "#e9e4d6", "#e8742c"
TEAL_ = "#2f7674"
FLOOR, SEAM, PLATE = "#7c8184", "#4f565b", "#5f686f"
FINISH.update({FLOOR: (.46, .0), SEAM: (.8, 0), PLATE: (.36, .55), WALL: (.86, 0), INK: (.5, .1), IRON: (.45, .55), PALE: (.5, 0), PAINT: (.48, .05)})
FRAMES = [-46+11.5*k for k in range(9)]


def beam(s, a, b, w, d, color, b_=.03):
    """Box from a to b, w across and d deep."""
    a, b = np.array(a, float), np.array(b, float); v = b-a; L = np.linalg.norm(v)
    yaw = math.degrees(math.atan2(v[0], v[2])); pitch = -math.degrees(math.asin(v[1]/L))
    s.box((a+b)/2, (w, d, L), color, b_, yaw=yaw, pitch=pitch, grid=8)


def floor(s):
    s.part("Floor")
    s.box((0, -.21, 0), (HALF*2+1, .4, HALF*2+1), SEAM, .02, grid=6)
    n = 8; w = HALF*2/n
    for i in range(n):
        for k in range(n):
            s.box((-HALF+w*(i+.5), -.02, -HALF+w*(k+.5)), (w-.06, .04, w-.06), FLOOR, .008, grid=3)
    # assembly circle under the hook
    s.lathe((0, .0, 0), [(10.2, 0), (10.2, .006), (9.7, .006)], PAINT, 96)
    s.lathe((0, .0, 0), [(9.7, .006), (9.7, .008), (0, .008)], PLATE, 96)
    for i in range(12):
        with s.push(yaw=i*30): s.box((0, .009, 6.6), (.05, .006, 6.0), SEAM, .001, grid=20)
    for r in (3.6, 6.7): s.lathe((0, .0, 0), [(r+.05, .008), (r+.05, .013), (r-.05, .013), (r-.05, .008)], SEAM, 80)
    for i in range(36):
        with s.push(yaw=i*10): s.box((0, .012, 9.25), (.09 if i % 3 else .16, .006, .35 if i % 3 else .6), PALE, .001, grid=20)
    # walkways: one pale line on each side
    def lane(a, b, half=1.5):
        a, b = np.array(a, float), np.array(b, float); v = (b-a)/np.linalg.norm(b-a); q = np.array((-v[1], v[0]))*half
        for sg in (-1, 1): beam(s, (*(a+q*sg)[:1], .008, (a+q*sg)[1]), (*(b+q*sg)[:1], .008, (b+q*sg)[1]), .12, .006, PALE, .001)
    lane((0, 44), (0, 12)); lane((-34, -26), (34, -26)); lane((-34, -24.5), (-34, 42)); lane((34, -24.5), (34, 42))
    for x in (-COL, COL):                                  # crane rails
        for dx in (-.5, .5): s.box((x+dx, .012, 0), (.14, .03, HALF*2-3), IRON, .008, grid=12)
    for i in range(-22, 23): s.box((i*.95, .008, 42.6), (.55, .006, 1.5), PAINT if i % 2 else INK, .001, yaw=28, grid=20)


def walls(s):
    s.part("Walls")
    for sx in (-1, 1):
        with s.push(yaw=90*sx):                            # local +z looks out, -z into the hall
            z = HALF
            s.box((0, 2.6, z), (HALF*2, 5.2, .5), INK, .02, grid=5)
            s.box((0, 5.26, z-.28), (HALF*2, .14, .12), PAINT, .02, grid=8)
            s.box((0, 10.6, z), (HALF*2, 10.8, .36), WALL, .02, grid=5)
            s.box((0, 60.0, z), (HALF*2, 28.4, .36), WALL, .02, grid=6)
            for k in range(8):                              # ribs and glazing between the frames
                x0 = -46+11.5*k
                for i in range(1, 5):
                    x = x0+2.3*i
                    s.box((x, 10.6, z-.22), (.62, 10.6, .2), WALL, .07, grid=12); s.box((x, 60, z-.22), (.62, 28.2, .2), WALL, .07, grid=12)
            s.box((0, 16.1, z-.1), (HALF*2, .5, .8), IRON, .04, grid=8); s.box((0, 45.7, z-.1), (HALF*2, .6, .8), IRON, .04, grid=8)
            for k in range(8):
                x0 = -46+11.5*k
                for i in range(1, 4): s.box((x0+2.875*i, 30.9, z-.1), (.16, 29.4, .26), IRON, .02, grid=12)
                for y in (22.2, 28.1, 34.0, 39.9): s.box((x0+5.75, y, z-.1), (11.3, .16, .26), IRON, .02, grid=12)
    # lettered wall behind the crane
    z = -HALF
    s.box((0, 2.6, z), (HALF*2, 5.2, .5), INK, .02, grid=5); s.box((0, 5.26, z+.28), (HALF*2, .14, .12), PAINT, .02, grid=8)
    s.box((0, ROOF/2+2.6, z), (HALF*2, ROOF-5.2, .36), WALL, .02, grid=6)
    for i in range(-19, 20):
        if i % 5: s.box((i*2.3, ROOF/2+2.6, z+.24), (.62, ROOF-5.4, .2), WALL, .07, grid=14)
    s.box((0, 27.5, z+.36), (66, 17, .3), WALL, .04, grid=6)
    s.text("CHUBZ", (0, 28.6, z+.6), 11.5, INK, depth=.5)
    s.box((0, 20.6, z+.52), (57, .34, .2), PAINT, .03, grid=8)
    s.text("ASSEMBLY HALL 01      MAX 40 T      63 M UNDER THE HOOK", (0, 11.6, z+.4), 1.0, INK, depth=.08)
    # door wall
    z = HALF
    for sx in (-1, 1):
        s.box((sx*34.5, ROOF/2, z), (23, ROOF, .5), WALL, .02, grid=6); s.box((sx*34.5, 2.6, z-.1), (23, 5.2, .5), INK, .02, grid=5)
        for i in range(1, 10): s.box((sx*(23+2.3*i), ROOF/2+2.6, z-.34), (.62, ROOF-5.4, .2), WALL, .07, grid=14)
        s.box((sx*22.6, 31, z-.5), (1.5, 62, 1.5), IRON, .06, grid=8)
        for i in range(4): s.box((sx*22.6, .8+1.6*i, z-1.27), (1.5, .8, .06), PAINT, .01)
        with s.push((sx*30, 0, z-.35), yaw=180): door(s, (0, 0, 0), 0, 1.9, 3.0, INK); s.box((0, 3.75, .1), (1.7, .5, .12), "#fff1cd", .03, glow="BeaconStrip"); s.text("EXIT", (0, 3.75, .18), .3, INK, depth=.02)
    s.box((0, 68, z), (46, 12, .5), WALL, .02, grid=6); s.box((0, 62.6, z-.6), (47, 1.4, 1.7), IRON, .06, grid=8)
    for sx in (-1, 1):                                      # two leaves
        for k in range(4):
            x = sx*(2.75+5.5*k)
            s.box((x, 31, z-.25), (5.36, 61.6, .34), PALE if k < 3 else WALL, .05, grid=6)
            for y in range(1, 12): s.box((x, y*5.15, z-.46), (5.2, .22, .1), IRON, .02, grid=12)
            s.box((x, 31, z-.46), (.3, 61, .12), IRON, .02, grid=12)
        s.box((sx*.35, 31, z-.5), (.3, 61.6, .3), INK, .04, grid=8)
    s.text("01", (-11, 42, z-.62), 15, INK, yaw=180, depth=.14)


def glazing(s):
    s.part("Glazing")                                       # throws no shadow: the sun comes in here
    for sx in (-1, 1):
        s.box((sx*HALF, 30.9, 0), (.08, 29.2, HALF*2-.4), "#bfe0ee", .01, glow="Skylight", grid=100)
        s.box((sx*17, ROOF, 0), (6.6, .08, HALF*2-6), "#bfe0ee", .01, glow="Skylight", grid=100)


def structure(s):
    s.part("Frames")
    for z in FRAMES:
        zz = max(-45.3, min(45.3, z))
        for sx in (-1, 1):
            x = sx*(HALF-.75)
            s.box((x, ROOF/2, zz), (1.1, ROOF, .7), IRON, .05, grid=8)
            s.box((x, .55, zz), (1.4, 1.1, 1.0), CONCRETE, .08); s.box((x, 2.2, zz), (1.16, 1.7, .76), PAINT, .05)
            beam(s, (sx*(HALF-1.2), 58, zz), (sx*(HALF-12), ROOF-4.2, zz), .4, .5, IRON)
        if abs(zz) < 45:
            s.box((0, ROOF-.6, zz), (HALF*2-2, .7, .5), IRON, .04, grid=10); s.box((0, ROOF-4.4, zz), (HALF*2-2, .5, .5), IRON, .04, grid=10)
            for k in range(-9, 9):
                x0 = k*4.9
                beam(s, (x0, ROOF-4.3, zz), (x0+2.45, ROOF-.7, zz), .2, .2, IRON); beam(s, (x0+2.45, ROOF-.7, zz), (x0+4.9, ROOF-4.3, zz), .2, .2, IRON)
    s.part("Roof")
    for x, w in ((0, 27.2), (-33.4, 26.2), (33.4, 26.2)): s.box((x, ROOF+.2, 0), (w, .4, HALF*2+.6), WALL, .02, grid=7)
    for sx in (-1, 1):
        for z in (-HALF+1.5, HALF-1.5): s.box((sx*17, ROOF+.2, z), (7, .4, 3.4), WALL, .02)
        for z in np.arange(-40, 41, 5.0): s.box((sx*17, ROOF-.1, z), (6.8, .3, .2), IRON, .03, grid=12)
        s.tube([(sx*37, 62, -HALF+1), (sx*37, 62, HALF-1)], 1.15, SILVER, 18)
        for z in np.arange(-40, 41, 5.75): s.ring((sx*37, 62, z), 1.17, .07, IRON, 24, 6, pitch=90); s.tube([(sx*37, 63, z), (sx*37, ROOF-4.4, z)], .05, IRON, 5) if abs(z) < 38 else None
        for z in np.arange(-34, 35, 11.5): s.lathe((sx*37, 60.0, z), [(.9, 0), (1.0, .1), (.6, .9), (.6, 1.2)], SILVER, 16)
    # the light ring around the hook
    s.part("Ring")
    s.lathe((0, 60.6, 0), [(17.6, 0), (18.3, .15), (18.3, .75), (17.6, .9), (16.9, .75), (16.9, .15), (17.6, 0)], INK, 96, sharp=50)
    s.lathe((0, 60.55, 0), [(17.1, .04), (17.6, 0), (18.1, .04)][::-1], "#fff1cd", 96, glow="BeaconStrip")
    for i in range(12):
        a = math.radians(i*30+15); s.tube([(17.6*math.sin(a), 61.4, 17.6*math.cos(a)), (17.6*math.sin(a), ROOF-4.4, 17.6*math.cos(a))], .05, IRON, 5)
    for sx in (-1, 1):                                       # long lamps over the aisles
        for z in np.arange(-34.5, 35, 11.5):
            s.box((sx*29, 57, z), (.7, .34, 7), INK, .08, grid=10); s.box((sx*29, 56.8, z), (.5, .08, 6.7), "#fff1cd", .02, glow="BeaconStrip", grid=20)
            for q in (-2.8, 2.8): s.tube([(sx*29, 57.1, z+q), (sx*29, ROOF-4.4, z+q)], .03, IRON, 4)


def crane(s):
    s.part("Crane")
    for sx in (-1, 1):
        with s.push((sx*COL, 0, 0)):
            s.box((0, .7, 0), (2.4, .9, 7.0), INK, .14, hit=True); s.box((0, 1.24, 0), (2.5, .16, 7.1), PAINT, .04)
            for z in (-2.6, -1.3, 1.3, 2.6):
                for dx in (-.5, .5): s.cyl((dx-.13, .36, z), .36, .26, DARK, roll=-90, seg=20)
            for z in (-3.52, 3.52):
                for k in range(5): s.box((-.96+.48*k, .7, z), (.3, .8, .05), PAINT if k % 2 == 0 else PALE, .01, roll=20)
            c = .95
            for dx in (-c, c):
                for dz in (-c, c): s.box((dx, (BEAM+1.3)/2, dz), (.3, BEAM-1.3, .3), PAINT, .05, grid=9)
            y = 2.0
            for k in range(20):
                y1 = y+3.2
                for (a, b) in (((-c, -c), (c, -c)), ((c, -c), (c, c)), ((c, c), (-c, c)), ((-c, c), (-c, -c))):
                    if k % 2: a, b = b, a
                    beam(s, (a[0], y, a[1]), (b[0], y1, b[1]), .11, .11, IRON); beam(s, (a[0], y1, a[1]), (b[0], y1, b[1]), .12, .12, PAINT)
                y = y1
            s.solid((0, BEAM/2, 0), (2.2, BEAM, 2.2))
            for k in range(1, 7):                            # height marks
                for yaw in (0, 90*-sx):
                    with s.push((0, k*10, 0), yaw): s.box((0, 0, c+.2), (1.5, 1.05, .08), INK, .04); s.text(str(k*10), (0, 0, c+.26), .66, PALE, depth=.03)
            with s.push((sx*(c+.5), 0, 0), yaw=90):
                for x in (-.3, .3): s.tube([(x, 1.3, 0), (x, BEAM, 0)], .04, SILVER, 6)
                for k in range(int(BEAM/.45)-3): s.tube([(-.3, 1.7+.45*k, 0), (.3, 1.7+.45*k, 0)], .025, SILVER, 4)
                for k in range(20): s.ring((0, 4.2+3*k, sx*.02+.38*sx), .46, .025, SILVER, 16, 4)
            s.box((0, BEAM-.7, 0), (3.0, 1.4, 3.4), INK, .14)
    L = COL*2+4.4
    for z in (-.95, .95): s.box((0, BEAM+1.2, z), (L, 2.6, .24), PAINT, .06, grid=6)
    s.box((0, BEAM, 0), (L, .2, 2.2), INK, .04, grid=6); s.box((0, BEAM+2.5, 0), (L, .2, 2.4), INK, .04, grid=6)
    for k in range(-7, 8):
        for z in (-1.09, 1.09): s.box((k*2.2, BEAM+1.2, z), (.12, 2.4, .08), PAINT, .02)
    for z, yaw in ((-1.14, 180), (1.14, 0)): s.text("40 T", (-8.8, BEAM+1.2, z), 1.5, INK, yaw=yaw, depth=.06); s.text("CHUBZ", (8.8, BEAM+1.2, z), 1.2, INK, yaw=yaw, depth=.06)
    for z in (-.6, .6): s.box((0, BEAM+2.68, z), (L, .16, .16), IRON, .02, grid=12)
    railing(s, (-L/2, BEAM+2.6, 1.15), (L/2, BEAM+2.6, 1.15), 1.1, PAINT, 2.2)
    s.box((0, BEAM+3.4, 0), (3.6, 1.2, 2.6), INK, .16); s.cyl((-1.3, BEAM+3.5, 0), .62, 2.6, IRON, roll=-90, seg=26); s.box((0, BEAM+4.1, 0), (3.7, .14, 2.7), PAINT, .04)


def gallery(s):
    s.part("Gallery")
    for sx in (-1, 1):
        x = sx*42.9
        s.box((x, 9.92, 0), (5.6, .16, HALF*2-1.4), PLATE, .03, grid=4); s.box((x-sx*2.75, 9.72, 0), (.24, .56, HALF*2-1.4), INK, .04, grid=8)
        s.solid((x, 9.92, 0), (5.6, .16, HALF*2-1.4))
        for z in FRAMES[1:-1]:
            s.box((sx*40.3, 4.8, z), (.32, 9.6, .32), IRON, .04, grid=10); s.box((sx*40.3, .5, z), (.6, 1.0, .6), PAINT, .06); beam(s, (sx*40.4, 8.0, z), (sx*42.6, 9.7, z), .16, .16, IRON)
            s.solid((sx*40.3, 1.2, z), (.6, 2.4, .6))
        for a, b in ((-45, -3.2), (-.6, 45)):
            railing(s, (sx*40.2, 10, a), (sx*40.2, 10, b), 1.15, PAINT, 2.3); s.solid((sx*40.2, 10.6, (a+b)/2), (.1, 1.2, b-a))
        # stairs along the gallery: foot at z = 14, top at z = -.7
        x = sx*39.1; n = 50; top, foot = -.7, 14.0
        s.box((x, 9.92, -1.9), (2.0, .16, 2.6), PLATE, .03); s.solid((x, 9.92, -1.9), (2.0, .16, 2.6))
        for i in range(n): s.box((x, 10*(i+1)/n-.03, foot+(top-foot)*(i+.5)/n), (1.7, .06, .33), PLATE, .012, grid=9)
        for q in (-.92, .92):
            beam(s, (x+q, -.1, foot), (x+q, 9.85, top), .1, .42, INK)
            beam(s, (x+q, 1.05, foot), (x+q, 11.05, top), .07, .07, PAINT); beam(s, (x+q, .55, foot), (x+q, 10.55, top), .04, .04, PAINT)
            for t in np.linspace(0, 1, 8): y = 10*t; z = foot+(top-foot)*t; s.tube([(x+q, y, z), (x+q, y+1.05, z)], .035, PAINT, 6)
        s.data.setdefault("ramps", []).append([[x, 0, foot], [x, 10, top], 1.8, .2])
        for q in (-.92, .92): s.data["ramps"].append([[x+q, 1.05, foot], [x+q, 11.05, top], .08, 1.0])
        for a, b in (((x-.95, -3.2), (x+.95, -3.2)), ((x-sx*.98, -3.2), (x-sx*.98, -.8))):
            railing(s, (a[0], 10, a[1]), (b[0], 10, b[1]), 1.15, PAINT, 1.2); s.solid(((a[0]+b[0])/2, 10.6, (a[1]+b[1])/2), (abs(b[0]-a[0])+.08, 1.2, abs(b[1]-a[1])+.08))
        # services under the gallery
        for y, c, r in ((8.7, PAINT, .13), (8.3, SILVER, .10), (7.9, INK, .16)): s.tube([(sx*45.0, y, -44), (sx*45.0, y, 44)], r, c, 10)
        for z in np.arange(-40, 41, 5.75): s.box((sx*45.2, 8.3, z+2.8), (.5, 1.3, .12), IRON, .02)
        s.box((sx*44.4, 9.3, 0), (.7, .1, HALF*2-4), SILVER, .02, grid=10)
        for z in FRAMES[:-1]: s.box((sx*42.6, 9.66, z+5.75), (.34, .12, 5.4), INK, .03, grid=12); s.box((sx*42.6, 9.58, z+5.75), (.24, .06, 5.2), "#fff1cd", .01, glow="BeaconStrip", grid=20)
        for z in (-28.75, 5.75, 28.75): s.lamp((sx*41.5, 8.4, z), "#ffe2b8", 15, 5.)
    # control room over the right corner by the door
    with s.push((40.5, 10, 37.5)):
        s.box((0, .12, 0), (10.6, .24, 14.6), INK, .05); s.box((0, 6.1, 0), (11, .5, 15), INK, .08); s.box((0, 6.42, 0), (11.2, .14, 15.2), PAINT, .03)
        s.box((-5.1, .8, 0), (.3, 1.3, 14.4), PALE, .05); s.box((0, .8, -7.1), (10.2, 1.3, .3), PALE, .05)
        for k in range(6): s.box((-5.1, 3.6, -5.9+2.36*k), (.12, 4.4, 2.2), GLASS, .02, glow="BeaconWindow", grid=9); s.box((-5.12, 3.6, -7.1+2.36*k), (.22, 4.6, .16), INK, .03)
        for k in range(4): s.box((-3.7+2.5*k, 3.6, -7.1), (2.3, 4.4, .12), GLASS, .02, glow="BeaconWindow", grid=9); s.box((-4.95+2.5*k, 3.6, -7.12), (.16, 4.6, .22), INK, .03)
        s.text("FLIGHT CONTROL", (-5.36, 6.1, 0), .42, PALE, yaw=-90, depth=.04); s.solid((0, 3, 0), (10.4, 6, 14.4))


def bench(s, at, yaw):
    with s.push(at, yaw):
        s.box((0, .98, 0), (3.6, .12, 1.2), WOOD, .03); s.box((0, .5, 0), (3.3, .08, 1.0), INK, .02)
        for x in (-1.65, 1.65):
            for z in (-.48, .48): s.box((x, .47, z), (.12, .94, .12), IRON, .02)
        s.box((1.05, .62, 0), (1.1, .68, 1.0), INK, .04)
        for k in range(3): s.box((1.05, .42+.2*k, .52), (.5, .04, .05), SILVER, .01)
        s.box((0, 2.1, -.62), (3.6, 1.7, .08), IRON, .03)
        for k in range(9): s.box((-1.5+.37*k, 2.35-.1*(k % 3), -.55), (.08, .7-.1*(k % 4), .06), [SILVER, PAINT, DARK][k % 3], .02)
        s.box((0, 3.05, -.3), (3.2, .1, .3), "#fff1cd", .02, glow="BeaconStrip")
        s.box((-1.1, 1.2, .1), (.5, .32, .36), PAINT, .05); s.cyl((-.3, 1.04, .2), .14, .32, SILVER); s.box((.4, 1.1, .1), (.44, .14, .3), DARK, .03)
        s.solid((0, .55, 0), (3.6, 1.1, 1.2)); s.solid((0, 2.1, -.62), (3.6, 1.8, .1))


def furniture(s):
    s.part("Furniture")
    for z in (-19, -12.5, 24, 30.5): bench(s, (-44.2, 0, z), 90)
    for z in (-19, -12.5): bench(s, (44.2, 0, z), -90)
    for sx, zs in ((-1, (-33, -31.6, -30.2, -28.8, -27.4)), (1, (-33, -31.6, -30.2, -28.8, -27.4))):
        for z in zs:                                          # lockers
            s.box((sx*44.7, 1.6, z), (1.1, 3.0, 1.3), INK, .06); s.box((sx*44.12, 1.6, z), (.06, 2.8, 1.16), IRON, .03); s.box((sx*44.06, 1.6, z+.42), (.06, .3, .07), PAINT, .01)
        s.solid((sx*44.7, 1.6, -30.2), (1.2, 3.2, 7.0))
    for x, z, yaw in ((-45.4, 0, 90), (45.4, 0, -90), (-20, -45.5, 0), (20, -45.5, 0)):
        with s.push((x, 0, z), yaw): s.box((0, 2.1, .0), (1.0, 1.5, .16), PALE, .03); s.cyl((0, 1.1, .3), .17, .85, RED, seg=16); s.cyl((0, 1.95, .3), .06, .16, DARK, seg=10); s.box((0, 2.5, .1), (.5, .5, .04), RED, .02)
    # low steel stands for the parts on show (HallSession.STOCK)
    for x in (-32.5, -19.5, -6.5, 6.5, 19.5, 32.5):
        s.lathe((x, 0, -36), [(3.1, 0), (3.1, .22), (2.95, .3), (0, .3)], IRON, 48, sharp=40); s.lathe((x, .3, -36), [(2.8, 0), (2.8, .012), (2.62, .012), (2.62, 0)], PAINT, 48); s.drum((x, 0, -36), 3.0, .3)
        with s.push((x, 0, -32.2)): s.box((0, .55, 0), (1.5, .08, .7), INK, .03, pitch=28); s.box((0, .27, -.05), (.1, .54, .1), IRON, .02)
    for sx, z0 in ((-1, -8.0), (1, -5.5)):                      # two shelves for small parts
        with s.push((sx*43.2, 0, z0), yaw=-90*sx):
            s.box((0, .22, 0), (8.6, .16, 3.0), IRON, .04, hit=True); s.box((0, .26, 1.5), (8.7, .1, .1), PAINT, .02)
            for x in (-4, 0, 4): s.box((x, .08, 0), (.3, .16, 2.8), INK, .03)
    # cargo bays wait on two square stands (scripts/cargo/cargo_corner.gd)
    for x in (30.5, 35.5):
        s.box((x, .15, 26), (3.7, .3, 3.7), IRON, .05, hit=True); s.box((x, .3, 26), (3.4, .02, 3.4), PAINT, .004); s.box((x, .305, 26), (3.1, .02, 3.1), IRON, .004)
        with s.push((x, 0, 28.7)): s.box((0, .55, 0), (1.5, .08, .7), INK, .03, pitch=28); s.box((0, .27, -.05), (.1, .54, .1), IRON, .02)
    # a transport trailer with something under a tarpaulin
    with s.push((27, 0, -15), yaw=4):
        s.box((0, 1.0, 0), (3.6, .36, 11.5), INK, .08); s.box((0, 1.2, 0), (3.7, .1, 11.6), PAINT, .03); s.solid((0, .8, 0), (3.6, 1.0, 11.5))
        for z in (-4.2, -2.9, 2.9, 4.2):
            for x in (-1.3, 1.3): s.cyl((x-.28, .52, z), .52, .56, RUBBER, roll=-90, seg=22); s.cyl((x-.3, .52, z), .24, .6, SILVER, roll=-90, seg=14)
        s.tube([(0, .9, 5.6), (0, .7, 7.6)], .12, IRON, 8); s.ring((0, .7, 7.8), .22, .06, IRON, 16, 6)
        prof = [(1.75, 0), (1.72, .5), (1.6, 1.3), (1.62, 2.1), (1.2, 2.9), (.5, 3.4), (0, 3.5)]
        for z, k in ((-2.4, 1.0), (2.2, .82)):
            s.lathe((0, 1.24, z), [(r*k*(1+.035*(i % 2)), y*k) for i, (r, y) in enumerate(prof)], "#7d8a83", 14, sharp=24)
            s.ring((0, 1.24+.9*k, z), 1.7*k, .05, PAINT, 30, 6); s.drum((0, 1.2, z), 1.6*k, 3.2*k)
        s.box((1.86, 1.75, 0), (.05, .7, 1.5), PALE, .02); s.text("NOT A ROCKET", (1.9, 1.75, 0), .17, INK, yaw=90, depth=.02)
    for k in range(3): s.cyl((28.5+.9*k, 0, 40.5), .38, 1.15, [INK, PAINT, INK][k], seg=20, hit=True)
    for x, z in ((-28, 41), (-26.2, 41.6)): s.box((x, .7, z), (1.5, 1.4, 1.5), PALE, .06, hit=True, yaw=9 if x < -27 else -5); s.box((x, .7, z), (1.56, .3, 1.56), INK, .04, yaw=9 if x < -27 else -5)


def stage(s):
    """A rocket stage lying on its transport cradle, half dressed."""
    s.part("Stage")
    with s.push((-27, 0, -9)):
        for z in (-7.5, 7.5):                                  # cradle
            s.box((0, .5, z), (8.4, .5, 1.6), INK, .08); s.box((0, .78, z), (8.5, .1, 1.7), PAINT, .03)
            for x in (-3.7, 3.7):
                for q in (-.5, .5): s.cyl((x-.2, .3, z+q), .3, .4, RUBBER, roll=-90, seg=18)
            for a in (-52, -26, 0, 26, 52):
                with s.push((0, 4.7, z), roll=a): s.box((0, -3.5, 0), (1.5, .45, 1.2), IRON, .06)
            for x in (-2.9, 2.9): beam(s, (x, .8, z), (x*.86, 2.6, z), .4, .9, INK)
        for x in (-2.6, 2.6): s.box((x, .45, 0), (.4, .4, 14), INK, .05, grid=8)
        prof = [(0, 0), (2.6, .02), (3.05, .15), (3.1, .3), (3.1, 3.4), (3.16, 3.45), (3.16, 3.9), (3.1, 3.95), (3.1, 8.6), (3.16, 8.65), (3.16, 9.1), (3.1, 9.15), (3.1, 14.6), (3.16, 14.65), (3.16, 15.6), (2.95, 15.7), (2.95, 16.2), (0, 16.2)]
        band = [PALE]*5+[PAINT]*2+[PALE]*2+[TEAL_]*2+[PALE]*2+[INK]*2+[IRON]*3
        s.lathe((0, 4.7, -8.6), prof, PALE, 56, pitch=90, sharp=24, bands=band)
        for i in range(24):                                     # panel seams, bolts on the end ring
            a = i*math.pi/12
            if i % 3 == 0: s.box((3.1*math.sin(a), 4.7+3.1*math.cos(a), 2.6), (.05, .05, 5.0), SEAM, .01, grid=20)
            s.cyl((2.75*math.sin(a), 4.7+2.75*math.cos(a), 7.55), .07, .12, SILVER, pitch=90, seg=8)
        s.lathe((0, 4.7, 7.6), [(2.2, 0), (2.2, .1), (0, .5)], IRON, 40, pitch=90)          # dome of the tank behind the open end
        for k in range(3):                                      # open hatch with wiring
            s.box((-3.02+.1*k, 5.4-.25*k, -2.2), (.2, .16, 1.8), [DARK, PAINT, SILVER][k], .04)
        s.box((-3.1, 5.0, -2.2), (.12, 1.5, 2.2), DARK, .04); s.box((-4.3, 5.9, -2.2), (2.2, .1, 2.1), PALE, .03, roll=-18)
        for k, c in enumerate((PAINT, DARK, SILVER)): s.tube([(-3.1, 4.6, -1.6-.4*k), (-3.8, 3.4, -1.7-.4*k), (-4.2, 1.2, -1.4-.5*k), (-5.4, .08, -1.0-.6*k), (-6.6, .06, .4-.5*k)], .06, c, 7)
        s.text("STAGE 2", (3.2, 5.0, -2), 1.1, INK, yaw=90, depth=.06)
        s.drum((0, 0, 0), 0.1, .1); s.solid((0, 4.7, -.5), (4.6, 6.0, 16.2)); s.solid((0, 4.7, -.5), (6.2, 2.6, 16.2)); s.solid((0, .6, 0), (6, 1.0, 15))
        # work platform beside the hatch
        s.box((-5.4, 3.2, -5.6), (2.2, .14, 4.4), PLATE, .03, hit=True)
        for x in (-6.35, -4.45):
            for z in (-7.6, -3.6): s.tube([(x, 0, z), (x, 3.2, z)], .06, IRON, 7); s.cyl((x, 0, z), .12, .1, DARK, seg=10)
        beam(s, (-6.35, .2, -7.6), (-6.35, 3.1, -3.6), .06, .06, IRON); beam(s, (-6.35, .2, -3.6), (-6.35, 3.1, -7.6), .06, .06, IRON)
        railing(s, (-6.4, 3.27, -7.7), (-6.4, 3.27, -3.4), 1.1, PAINT, 2.1); railing(s, (-6.4, 3.27, -7.75), (-4.4, 3.27, -7.75), 1.1, PAINT, 2)
        n = 14
        for i in range(n): s.box((-5.4, 3.27*(i+1)/n-.03, .9-4.2*(i+.5)/n), (1.3, .06, .34), PLATE, .012)
        for q in (-.7, .7): beam(s, (-5.4+q, 0, .9), (-5.4+q, 3.2, -3.3), .08, .24, INK); beam(s, (-5.4+q, 1.0, .9), (-5.4+q, 4.2, -3.3), .05, .05, PAINT)
        w = s.world((-5.4, 0, .9)); v = s.world((-5.4, 3.27, -3.4)); s.data.setdefault("ramps", []).append([[float(x) for x in w], [float(x) for x in v], 1.3, .15])


def rack(s, at, yaw, bays=3, levels=5, seed=0):
    """High storage: steel uprights, orange beams, no two shelves alike."""
    g = np.random.default_rng(seed)
    with s.push(at, yaw):
        W, D, H = 4.6, 2.6, 3.1
        for i in range(bays+1):
            x = (i-bays/2)*W
            for z in (-D/2, D/2): s.box((x, levels*H/2, z), (.18, levels*H, .18), INK, .03, grid=9); s.box((x, .06, z), (.4, .12, .4), IRON, .02)
            for k in range(levels*2): beam(s, (x, k*H/2, -D/2*(-1)**k), (x, (k+1)*H/2, D/2*(-1)**k), .06, .06, IRON)
        for l in range(levels):
            y = .35+l*H if l else .2
            for z in (-D/2, D/2): s.box((0, y, z), (bays*W, .22, .1), PAINT, .02, grid=8)
            s.box((0, y+.12, 0), (bays*W-.1, .05, D), PLATE, .01, grid=6)
            for i in range(bays):
                x = (i-(bays-1)/2)*W; b = y+.15; kind = g.integers(0, 7)
                if kind == 0:
                    for q in (-1.3, 0, 1.3): c = [PALE, IRON, INK][g.integers(0, 3)]; h = g.uniform(1.0, 1.9); s.box((x+q, b+h/2, g.uniform(-.2, .2)), (1.15, h, 1.6), c, .05); s.box((x+q, b+h*.6, .84), (.5, .24, .04), PAINT, .01)
                elif kind == 1:
                    for q in (-1.1, 1.1): s.lathe((x+q, b, 0), [(0, 0), (.85, 0), (.95, .15), (.95, 1.8), (.8, 2.05), (.2, 2.15), (0, 2.15)], [PALE, SILVER][g.integers(0, 2)], 22); s.ring((x+q, b+1.0, 0), .96, .05, PAINT, 24, 6)
                elif kind == 2:
                    for q in (-1.2, .2, 1.5): s.ring((x+q, b+.95, 0), .62, .24, [DARK, PAINT, IRON][g.integers(0, 3)], 26, 9, pitch=90); s.cyl((x+q, b+.95, -.5), .3, 1.0, WOOD, pitch=90, seg=16)
                elif kind == 3:
                    for q in range(5):
                        for r in range(3-(q % 2)): s.cyl((x-1.9, b+.2+.36*r, -.8+.4*q), .17, 3.8, [SILVER, IRON, "#a8855c"][q % 3], roll=-90, seg=12)
                elif kind == 4:
                    s.box((x, b+.85, 0), (3.6, 1.7, 1.9), PALE, .07); s.box((x, b+.85, .96), (3.3, .1, .05), INK, .01); s.text(["TK-07", "PLATE", "SEALS", "HOSE", "VALVES"][g.integers(0, 5)], (x, b+1.2, .97), .34, INK, depth=.03)
                elif kind == 5:
                    for q in (-1.5, -.5, .5, 1.5):
                        for r in (-.5, .5): s.lathe((x+q, b, r), [(0, 0), (.38, 0), (.4, .05), (.4, 1.15), (.38, 1.2), (0, 1.2)], [TEAL_, PAINT, INK][g.integers(0, 3)], 16)
                else:
                    s.lathe((x-.9, b, 0), [(1.0, 0), (1.05, .05), (.8, .7), (.45, 1.4), (.35, 1.7), (.5, 2.0), (.5, 2.3), (0, 2.3)], "#a9805c", 24); s.box((x+1.2, b+.4, 0), (1.3, .8, 1.5), INK, .05)
        s.solid((0, levels*H/2, 0), (bays*W+.3, levels*H, D+.2))
        s.box((-bays*W/2, 1.6, D/2+.14), (.7, .5, .04), PALE, .01)


def trolley(s, at, yaw=0):
    with s.push(at, yaw):
        s.box((0, .72, 0), (1.5, .95, .8), PAINT, .06); s.box((0, 1.22, 0), (1.56, .06, .86), DARK, .02)
        for k in range(4): s.box((0, .4+.22*k, .41), (1.34, .18, .04), "#c9632a", .02); s.box((0, .43+.22*k, .45), (.6, .04, .03), SILVER, .01)
        for x in (-.6, .6):
            for z in (-.28, .28): s.cyl((x-.05, .12, z), .12, .1, RUBBER, roll=-90, seg=12)
        s.tube([(.8, 1.0, -.3), (.98, 1.05, -.3), (.98, 1.05, .3), (.8, 1.0, .3)], .03, SILVER, 6)
        s.box((-.35, 1.32, .05), (.5, .14, .3), INK, .03); s.cyl((.3, 1.25, 0), .09, .24, SILVER, seg=12); s.solid((0, .65, 0), (1.6, 1.3, .9))


def tripod(s, at, yaw=0):
    with s.push(at, yaw):
        for a in (0, 120, 240): c = math.radians(a); s.tube([(.75*math.sin(c), .03, .75*math.cos(c)), (0, 1.5, 0)], .035, DARK, 6)
        s.tube([(0, 1.3, 0), (0, 3.1, 0)], .04, SILVER, 7); s.box((0, 3.15, 0), (1.5, .08, .08), DARK, .02)
        for x in (-.48, .48): s.box((x, 3.25, .08), (.7, .5, .2), PAINT, .04, pitch=14); s.box((x, 3.23, .2), (.6, .4, .03), "#fff1cd", .01, pitch=14, glow="BeaconStrip")
        s.tube([(0, .5, 0), (.4, .05, -.4), (1.4, .03, -.9)], .025, DARK, 5)


def decor(s):
    s.part("Decor")
    rack(s, (-31.5, 0, 43.4), 180, 3, 5, 3); rack(s, (28.6, 0, 43.4), 180, 2, 5, 8)
    rack(s, (-27, 0, -43.6), 0, 5, 3, 5); rack(s, (27, 0, -43.6), 0, 5, 3, 12)
    # second crane with an engine bell on its hook, over the parts on show
    s.box((0, 50, -27), (HALF*2-3, 1.7, .5), PAINT, .06, grid=6); s.box((0, 50, -25.4), (HALF*2-3, 1.7, .5), PAINT, .06, grid=6); s.box((0, 50.9, -26.2), (HALF*2-3, .12, 2.2), INK, .02, grid=8)
    for sx in (-1, 1): s.box((sx*(HALF-1.6), 49.0, 0), (1.0, 1.0, HALF*2-2), IRON, .05, grid=8); s.box((sx*(HALF-2.0), 50, -26.2), (1.8, 2.2, 5), INK, .1)
    s.text("12 T", (-20, 50, -24.75+-.36), 1.1, INK, depth=.05)
    s.box((24, 51.4, -26.2), (3, 1.0, 2.6), INK, .12)
    for q in (-.3, .3): s.tube([(24+q, 50.8, -26.2), (24+q, 31.2, -26.2)], .045, DARK, 5)
    s.box((24, 30.8, -26.2), (1.1, 1.0, .7), PAINT, .08); s.ring((24, 29.9, -26.2), .3, .09, IRON, 18, 7, pitch=90)
    for a in range(3): c = a*2.094; s.tube([(24, 29.7, -26.2), (24+1.0*math.sin(c), 27.6, -26.2+1.0*math.cos(c))], .035, IRON, 5)
    s.lathe((24, 22.6, -26.2), [(2.1, 0), (2.16, .1), (1.75, 1.1), (1.2, 2.2), (.75, 2.9), (.62, 3.2), (.85, 3.6), (1.1, 4.0), (1.1, 4.9), (.8, 5.1), (0, 5.1)], "#a9805c", 40)
    for y, r in ((.4, 2.06), (1.0, 1.82), (1.6, 1.52), (2.2, 1.22)): s.ring((24, 22.6+y, -26.2), r, .05, SILVER, 40, 6)
    # tall cloth banners between the side windows
    for sx in (-1, 1):
        for z, c, txt in ((-23, INK, "TITAN"), (0, PAINT, "01"), (23, INK, "KRYOS")):
            with s.push((sx*(HALF-1.9), 31, z), yaw=-90*sx):
                s.box((0, 0, 0), (5.4, 19, .06), c, .02, grid=6); s.box((0, 9.6, 0), (6.0, .2, .2), IRON, .04); s.box((0, -9.55, 0), (5.6, .16, .16), IRON, .04)
                s.box((0, -7.6, .05), (5.4, .5, .03), PALE, .01, grid=9)
                with s.push((0, .6, .06), roll=90): s.text(txt, (0, 0, 0), 2.9, PALE, depth=.03)
    # engine on its test stand
    with s.push((30, 0, 2)):
        s.box((0, .12, 0), (6.4, .24, 5.4), IRON, .04); s.box((0, .25, 2.72), (6.4, .06, .1), PAINT, .01)
        for x in (-2.4, 2.4):
            for z in (-1.7, 1.7): s.box((x, 2.4, z), (.3, 4.4, .3), INK, .04); beam(s, (x, .4, z), (x*.45, 4.4, z*.5), .12, .12, IRON)
        s.box((0, 4.6, 0), (5.4, .4, 4.0), INK, .06); s.box((0, 4.84, 0), (5.5, .08, 4.1), PAINT, .02)
        s.lathe((0, .7, 0), [(1.3, 0), (1.34, .08), (1.1, .9), (.75, 1.8), (.45, 2.4), (.4, 2.6), (.6, 2.9), (.72, 3.2), (.72, 3.8), (0, 3.9)], "#a9805c", 36)
        for y, r in ((.35, 1.28), (.8, 1.14), (1.25, .97), (1.7, .8)): s.ring((0, .7+y, 0), r, .04, SILVER, 34, 6)
        for a in range(5): c = a*1.257; s.tube([(.7*math.sin(c), 4.0, .7*math.cos(c)), (1.1*math.sin(c), 3.6, 1.1*math.cos(c)), (.95*math.sin(c), 2.6, .95*math.cos(c)), (.5*math.sin(c), 2.9, .5*math.cos(c))], .07, [SILVER, PAINT, DARK][a % 3], 7)
        for k in range(3): s.tube([(2.4, 3.6-.4*k, 1.8), (3.4, 2.6-.4*k, 2.1), (4.2, .1, 2.0+.3*k), (5.2, .06, 3.0+.3*k)], .06, [DARK, PAINT, IRON][k], 7)
        s.box((3.9, .9, -1.6), (.9, 1.8, 1.4), PALE, .06); s.box((3.42, 1.25, -1.6), (.05, .7, 1.0), "#0b1c26", .02); s.box((3.4, 1.35, -1.6), (.03, .1, .7), "#8ff3ff", .01, glow="BeaconStrip"); s.solid((0, 2.4, 0), (5.2, 4.8, 3.8)); s.solid((3.9, .9, -1.6), (.9, 1.8, 1.4))
    # drawing board, desk and stool of whoever is responsible
    with s.push((13.4, 0, 31), yaw=242):
        s.box((0, 2.0, 0), (4.2, 2.3, .1), PALE, .03); s.box((0, 2.0, -.06), (4.4, 2.5, .06), INK, .02)
        for x in (-1.7, 1.7): s.tube([(x, 0, -.5), (x, .9, -.05), (x, 3.1, -.1)], .05, IRON, 6); s.tube([(x, 0, .5), (x, .9, -.05)], .05, IRON, 6)
        s.box((-.9, 2.05, .06), (1.9, 1.7, .012), "#24506b", .003)              # a rocket on blueprint paper
        s.lathe((-.9, 1.4, .07), [(.16, 0), (.16, .9), (.05, 1.25), (0, 1.3)], PALE, 12, squash=.08)
        for y in (1.5, 1.8, 2.1): s.box((-1.3, y, .072), (.4, .015, .006), PALE, .001); s.box((-.5, y+.1, .072), (.4, .015, .006), PALE, .001)
        for k in range(5): s.box((.95+.05*(k % 2), 2.75-.3*k, .06), (1.2-.16*(k % 3), .05, .012), INK, .002)
        s.text("STILL TOO TALL?", (.98, 1.25, .06), .12, RED, depth=.01); s.solid((0, 1.6, 0), (4.4, 3.2, .5))
    # rest corner
    with s.push((-38.5, 0, 37)):
        s.box((0, .02, 0), (6.4, .04, 5.0), "#39505e", .01, grid=3); s.box((0, .035, 0), (5.8, .03, 4.4), "#4b6472", .01, grid=3)
        s.box((-2.4, .38, 0), (1.3, .5, 3.6), PAINT, .14); s.box((-2.95, .95, 0), (.4, 1.0, 3.7), PAINT, .16)
        for z in (-1.75, 1.75): s.box((-2.4, .65, z), (1.4, .7, .4), PAINT, .14)
        s.box((0, .5, 0), (1.3, .1, 2.2), WOOD, .04); [s.tube([(x, 0, z), (x, .48, z)], .04, DARK, 6) for x in (-.5, .5) for z in (-.9, .9)]
        s.box((.1, .57, .4), (.5, .04, .7), PALE, .01); s.lathe((-.2, .55, -.5), [(.09, 0), (.1, .2), (.085, .2), (.07, .02)], PALE, 14)
        with s.push((1.9, 0, .6), yaw=-105): s.box((0, .42, 0), (1.2, .4, 1.1), INK, .12); s.box((0, .95, -.5), (1.2, .9, .3), INK, .12)
        s.box((0, .95, 2.1), (3.4, 1.9, .8), PALE, .05); s.box((0, 1.94, 2.1), (3.5, .08, .9), WOOD, .02); s.box((-.8, 2.35, 2.1), (.8, .75, .55), DARK, .06); s.box((-.8, 2.45, 1.8), (.5, .22, .04), SILVER, .02); s.box((-.8, 2.15, 1.78), (.3, .16, .2), IRON, .02)
        for k in range(4): s.lathe((.1+.24*k, 1.98, 2.0), [(.08, 0), (.09, .18), (.075, .18), (.06, .02)], [PALE, PAINT, INK, PALE][k], 12)
        s.tube([(2.9, 0, -1.9), (2.9, 3.2, -1.9), (2.2, 3.7, -1.4)], .05, DARK, 7); s.lathe((2.2, 3.3, -1.4), [(.5, 0), (.2, .42), (0, .42)], INK, 20); s.ball((2.2, 3.34, -1.4), .16, "#fff1cd", seg=12, rows=7, glow="BeaconStrip"); s.lamp((2.0, 3.0, -1.2), "#ffcf96", 10, 5.)
        plant(s, (-2.5, 0, -2.6), 1.5, INK, 3); plant(s, (2.9, 0, 2.1), 1.8, INK, 9)
    # welding post behind its screen
    with s.push((-36, 0, 6), yaw=90):
        s.box((0, .95, 0), (2.8, .16, 1.4), IRON, .03, hit=True); [s.box((x, .45, z), (.12, .9, .12), INK, .02) for x in (-1.2, 1.2) for z in (-.5, .5)]
        s.ring((.3, 1.4, 0), .55, .1, SILVER, 26, 8, pitch=70); s.box((-.8, 1.15, .1), (.5, .22, .4), DARK, .04)
        for x in (-2.3, 0, 2.3): s.box((x, 1.35, -1.5), (2.2, 2.3, .05), "#8f3d22", .01, yaw=(8 if x else 0)); s.tube([(x-1.12, 0, -1.5), (x-1.12, 2.6, -1.5)], .04, DARK, 6)
        for k, c in enumerate((PAINT, INK)): s.lathe((2.4+.42*k, 0, .2), [(.18, 0), (.18, 1.4), (.08, 1.55), (.05, 1.7), (0, 1.7)], c, 16)
        s.solid((0, 1.3, -1.5), (6.9, 2.6, .2))
    forklift(s, (12.5, 0, -19.5), 60, PAINT); forklift(s, (-20.5, 0, 37.0), -150, PAINT)
    for p, y in (((9.6, 0, 9.5), 20), ((-10.8, 0, -7.4), -60), ((25.3, 0, -1.6), 90), ((-22.3, 0, -1.0), 85), ((-33.8, 0, 2.6), 10)): trolley(s, p, y)
    for p, y in (((11.4, 0, 6.6), 235), ((-10.6, 0, 3.0), 110), ((-21.4, 0, -14.5), -70), ((24.6, 0, 5.2), 120)): tripod(s, p, y)
    s.lamp((9.6, 3.2, 5.6), "#fff0d0", 15, 5.); s.lamp((-22.4, 3.2, -14), "#fff0d0", 15, 5.)
    for x, z, k in ((20.5, -9.2, 0), (21.6, -9.9, 1), (20.9, -10.6, 2), (-12.4, 33.8, 0), (-13.3, 34.4, 1), (36.4, 8.6, 1), (37.2, 9.3, 0)): s.lathe((x, 0, z), [(0, 0), (.38, 0), (.4, .05), (.4, 1.15), (.38, 1.2), (0, 1.2)], [INK, PAINT, TEAL_][k], 18)
    for x, z in ((14.8, -10.5), (-15.6, -20.6), (31.5, 14.8)): s.ring((x, .2, z), .75, .17, DARK, 30, 8); s.ring((x, .5, z), .72, .16, DARK, 30, 8); s.ring((x+.05, .78, z), .68, .15, PAINT, 30, 8)
    for a, b in (((12.2, 13.5), (15.6, 11.8)), ((-12.2, -10.4), (-16.4, -12.0))):               # barriers
        for p in (a, b): s.tube([(p[0], 0, p[1]), (p[0], 1.0, p[1])], .05, INK, 7); s.cyl((p[0], 0, p[1]), .22, .06, DARK, seg=14)
        for y in (.62, .95): beam(s, (a[0], y, a[1]), (b[0], y, b[1]), .06, .16, PALE if y > .8 else PAINT)
    for x0, z0, x1, z1 in ((14, 3.6, 24.8, 5.2), (-14, 3.6, -20.6, -4)):                          # cable covers
        beam(s, (x0, .03, z0), (x1, .03, z1), .5, .07, DARK, .02); beam(s, (x0, .07, z0), (x1, .07, z1), .16, .02, PAINT, .005)
    # electrical cabinets, fans and pipework on the long walls
    for sx in (-1, 1):
        for k in range(5): s.box((sx*44.9, 1.7, 12.6+1.35*k), (.9, 3.3, 1.28), PALE if k % 4 else IRON, .05); s.box((sx*44.42, 2.5, 12.6+1.35*k), (.05, .5, .7), "#0b1c26", .02); s.box((sx*44.42, 1.6, 12.6+1.35*k), (.05, .08, .6), PAINT, .01)
        s.solid((sx*44.9, 1.7, 15.3), (1.0, 3.4, 6.8))
        for z in (-34.5, -11.5, 11.5, 34.5):
            with s.push((sx*(HALF-.5), 52.5, z), yaw=-90*sx):
                s.box((0, 0, 0), (5.2, 5.2, .5), INK, .08); s.ring((0, 0, .3), 2.1, .16, IRON, 36, 8, pitch=90)
                for a in range(5):
                    with s.push((0, 0, .25), roll=a*72+13*z): s.box((0, 1.05, 0), (.75, 1.8, .08), IRON, .04, taper=.7)
                s.cyl((0, 0, .15), .35, .3, PAINT, pitch=90, seg=18)
        for q, c in enumerate((PAINT, SILVER, INK)): s.tube([(sx*(HALF-1.2), 5.9+.4*q, -44), (sx*(HALF-1.2), 5.9+.4*q, -24.5), (sx*(HALF-1.2), 7.4+.2*q, -23.5), (sx*(HALF-1.2), 7.4+.2*q, 10)], .12, c, 8)


def hall():
    s = Site("hall")
    floor(s); walls(s); glazing(s); structure(s); crane(s); gallery(s); furniture(s); stage(s); decor(s)
    s.close_gaps(); s.save()


def console():
    """Assembly console: front is +z, the screen face lies at z = .12 (hall_console_panel.gd writes on it)."""
    s = Site("console")
    s.part("Console")
    s.box((0, .42, .1), (4.5, .84, 1.5), INK, .1); s.box((0, .06, .1), (4.7, .12, 1.7), IRON, .03)
    s.box((0, .98, .42), (4.7, .14, 1.25), PALE, .05, pitch=9); s.box((0, .9, 1.03), (4.7, .1, .1), PAINT, .03)
    s.box((0, 1.95, -.22), (4.6, 1.9, .5), INK, .12); s.box((0, 2.98, -.2), (4.64, .12, .56), PAINT, .04)
    s.box((0, 1.98, .05), (4.16, 1.42, .1), "#0b1c26", .04)
    for x in (-1.72, 1.72):
        for k in range(4):
            for j in range(2): s.box((x-.3+.2*k, 1.1-.045*j, .3+.25*j), (.13, .06, .13), [IRON, IRON, PAINT, IRON][(k+j) % 4], .02, pitch=9)
    s.box((0, 1.085, .42), (1.5, .05, .5), IRON, .02, pitch=9)
    for r in range(3):
        for k in range(11): s.box((-.63+.126*k, 1.135-.022*r, .27+.14*r), (.1, .04, .1), PALE if (k+r) % 7 else PAINT, .012, pitch=9)
    s.cyl((.98, 1.06, .42), .1, .16, DARK, seg=18); s.ball((.98, 1.3, .42), .09, PAINT, seg=16, rows=8); s.cyl((.98, 1.1, .42), .025, .2, SILVER, seg=8)
    s.lathe((-1.02, 1.07, .5), [(.1, 0), (.12, .2), (.105, .2), (.09, .02)], PALE, 18); s.ring((-.88, 1.17, .5), .055, .014, PALE, 14, 6, pitch=90)
    for x in (-2.1, 2.1): s.box((x, 1.95, .06), (.06, 1.3, .05), "#fff1cd", .01, glow="BeaconStrip")
    s.save()


def hoist():
    """Crane pendant on a post: the buttons sit at y 1.08, z .41, the readout above them."""
    s = Site("hoist")
    s.part("Hoist")
    s.lathe((0, 0, 0), [(.46, 0), (.46, .06), (.4, .12), (.14, .18)], INK, 30); s.box((0, .55, 0), (.26, .9, .26), IRON, .05)
    s.box((0, 1.14, .1), (.9, .74, .5), INK, .09); s.box((0, 1.14, .345), (.8, .64, .05), PALE, .03); s.box((0, 1.34, .36), (.66, .17, .04), "#0b1c26", .02)
    s.box((0, 1.55, .1), (.94, .08, .54), PAINT, .03)
    s.tube([(.3, 1.55, 0), (.3, 1.8, 0), (.3, 1.95, -.1)], .035, DARK, 8); s.ball((-.3, 1.66, .1), .09, "#ff9736", seg=14, glow="BeaconAmber", rows=8)
    s.save()


if __name__ == "__main__":
    hall(); console(); hoist()
