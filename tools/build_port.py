"""The spaceport: python3 tools/build_port.py [port kettle polar dune ridge volcano]  (pip install bpy)
Everything is placed in Godot coordinates around the pad centre."""
import sys
from site_props import *


def arch(w, h, n=14, base=0.0):
    """Barrel vault outline, feet at y = base."""
    return [(math.cos(math.radians(a))*w/2, base+math.sin(math.radians(a))*h) for a in np.linspace(0, 180, n+1)]


def pad(s):
    s.part("Pad")
    s.cyl((0, -.2, 0), 13.2, .204, CONCRETE, seg=72, b=.02)
    s.cyl((0, -.1, 0), 9.1, .112, STONE, seg=64, b=.01)
    s.cyl((0, -.1, 0), 7.9, .118, TARMAC, seg=64, b=.01)
    for i in range(24):                                   # slabs of the apron
        a = i*15
        with s.push(yaw=a):
            s.box((0, .006, 11.1), (.05, .008, 3.9), DARK, .003)
            if i % 2 == 0: s.box((0, .009, 12.6), (2.5, .012, .34), AMBER if i % 4 == 0 else NAVY, .003)
            if i % 2 == 0:
                s.box((1.35, .02, 9.9), (.5, .05, .22), NAVY, .015)
                s.box((1.35, .05, 9.9), (.36, .02, .11), "#8ff3ff", .006, glow="BeaconStrip")
    s.lathe((0, .02, 0), [(5.75, 0), (5.75, .006), (5.4, .006), (5.4, 0)], AMBER, 64)
    s.lathe((0, .02, 0), [(2.64, 0), (2.64, .006), (2.5, .006), (2.5, 0)], CREAM, 48)
    s.lathe((0, .02, 0), [(7.16, 0), (7.16, .006), (7.0, .006), (7.0, 0)], CREAM, 64)
    for yaw in (45, 135, 225, 315):                        # flame grates
        with s.push(yaw=yaw):
            s.box((0, .012, 4.1), (1.9, .02, 2.0), DARK, .006)
            for k in range(9): s.box((-.8+.2*k, .026, 4.1), (.08, .02, 1.86), STEEL, .006)
    s.text("01", (0, .03, 6.35), 1.0, CREAM, pitch=-90, depth=.012)
    s.text("PLEASE DO NOT LICK THE ROCKET", (0, .03, 8.5), .30, NAVY, pitch=-90, depth=.012)
    for x in (-1, 1):
        for z in (-1, 1):
            flood(s, (x*11.6, 0, z*10.4), 8.2, yaw=math.degrees(math.atan2(-x*11.6, -z*10.4)))
    # Blast walls: three curved shields with gaps for the road, the lift and the crates.
    for mid, half in ((150, 17), (210, 17), (270, 14)):
        for k in range(-3, 4):
            a = mid+k*half*2/7
            with s.push(yaw=a):
                s.prism((0, 0, 15.2), [(-.98, 0), (.98, 0), (.98, 1.5), (-.98, 1.5)], .5, CONCRETE)
                s.box((0, 1.5, 15.2), (2.02, .18, .66), AMBER if k % 2 else NAVY, .05)
                s.box((0, .5, 15.52), (.22, 1.0, .5), STONE, .06, pitch=-18)
                s.solid((0, .8, 15.2), (2, 1.6, .6))
    s.part("Tower")
    tower(s)


def tower(s):
    with s.push((-10.6, 0, -5.3)):
        s.box((0, .3, 0), (4.6, .6, 4.6), CONCRETE, .12)
        s.solid((0, 13, 0), (3.2, 26, 3.2))
        H = 25.0
        for x in (-1.35, 1.35):
            for z in (-1.35, 1.35):
                s.box((x, H/2+.4, z), (.42, H, .42), ORANGE, .08)
                for k in range(6): s.box((x, 2.4+k*4.1, z), (.5, .6, .5), CREAM, .06)
        for k in range(12):
            y0, y1 = .8+k*2.05, .8+(k+1)*2.05
            f = 1 if k % 2 else -1
            for sg in (-1, 1):
                s.tube([(-1.35*f, y0, sg*1.35), (1.35*f, y1, sg*1.35)], .075, CREAM, 6)
                s.tube([(sg*1.35, y0, -1.35*f), (sg*1.35, y1, 1.35*f)], .075, CREAM, 6)
        # Lift shaft with its cabin half way up.
        s.box((-.1, H/2+.5, -.1), (1.5, H-.4, 1.5), DARK, .05)
        s.box((0, 9.2, .72), (1.7, 2.3, .5), AMBER, .12)
        window(s, (0, 9.4, .95), .9, .9, bars=0, sill=False)
        for y, reach in ((6.5, 2.2), (13.2, 3.1), (20.2, 3.6)):
            s.box((0, y, 0), (4.4, .22, 4.4), NAVY, .07)
            for a, b in (((-2.1, y+.1, 2.1), (2.1, y+.1, 2.1)), ((-2.1, y+.1, -2.1), (2.1, y+.1, -2.1)), ((-2.1, y+.1, -2.1), (-2.1, y+.1, 2.1))):
                railing(s, a, b, .95)
            s.box((0, y-.2, 2.12), (3.6, .1, .12), "#fff1cd", .03, glow="BeaconStrip")
            # Service arm swung aside, hoses hanging from it.
            with s.push((2.0, y, -1.2), yaw=38):
                s.box((reach/2, .12, 0), (reach, .3, .55), ORANGE, .08)
                s.box((reach, .1, 0), (.4, .7, .9), CREAM, .1)
                for i in range(3):
                    x = reach*(.35+.25*i)
                    s.tube([(x-.35, -.05, .1), (x-.12, -.75, .12), (x+.12, -.75, .12), (x+.35, -.05, .1)], .06, [RUBBER, TEAL, RUBBER][i], 6)
        # Crown: crane jib, water tank, beacon.
        s.box((0, H+.6, 0), (4.6, .3, 4.6), NAVY, .08)
        s.lathe((-.6, H+.75, -.5), [(0, 0), (1.15, 0), (1.4, .3), (1.4, 1.7), (1.2, 2.0), (.1, 2.5), (0, 2.5)], TEAL, 28)
        s.lathe((-.6, H+1.35, -.5), [(1.41, 0), (1.43, .03), (1.43, .5), (1.41, .53)], CREAM, 28)
        s.text("WATER, PROBABLY", (-.6, H+1.62, .96), .22, NAVY, depth=.06)
        s.box((1.5, H+1.6, 1.2), (.5, 2.0, .5), ORANGE, .08)
        s.box((3.0, H+2.5, 1.2), (5.0, .35, .42), ORANGE, .08)
        s.box((.4, H+2.5, 1.2), (1.0, .7, .7), NAVY, .1)
        s.tube([(5.1, H+2.35, 1.2), (5.1, H-.6, 1.2)], .03, RUBBER, 5)
        s.box((5.1, H-.8, 1.2), (.3, .4, .2), AMBER, .06)
        antenna(s, (1.6, H+.7, -1.6), 4.6)
        s.lamp((0, 14.6, 3.2), "#ffd9a0", 18, 7.)
        door(s, (0, .6, 2.02), 0, 1.1, 1.7, TEAL)
        steps(s, (0, 0, 3.2), 3, 1.6)
        pipe(s, [(-2.2, .4, -1.6), (-2.2, 20, -1.6)], .13, TEAL)
        pipe(s, [(-2.2, .4, -1.2), (-2.2, 13, -1.2)], .1, SILVER)


def shell(s, w=12.0, h=5.2, d=14.0, wall=CREAM, band=TEAL):
    """Common body of the small halls: plinth, walls, belt, corner posts, eaves."""
    s.box((0, .3, 0), (w+.5, .7, d+.5), STONE, .1)
    s.box((0, h/2+.2, 0), (w, h, d), wall, .3, hit=True)
    s.box((0, 1.25, 0), (w+.1, .9, d+.1), band, .1)
    for x in (-1, 1):
        for z in (-1, 1):
            s.box((x*w/2, h/2+.2, z*d/2), (.7, h+.1, .7), NAVY, .14)
    s.box((0, h+.3, 0), (w+.7, .5, d+.7), NAVY, .16)


def control(s):
    """A-01 Mission Control, with the mascot looking over the pad."""
    s.part("Control")
    shell(s, 12, 4.2)
    s.box((0, 6.3, .4), (10.6, 3.6, 11.4), CREAM, .6)
    s.solid((0, 6.3, .4), (10.6, 3.6, 11.4))
    with s.push((0, 6.5, 6.15), pitch=-13):               # leaning panorama window
        s.box((0, 0, 0), (9.6, 2.5, .3), NAVY, .12)
        for i in range(5): s.box((-3.6+1.8*i, 0, .16), (1.6, 2.1, .06), GLASS, .06, glow="BeaconWindow")
    for x in (-1, 1):
        for z in (-3.2, 0, 3): porthole(s, (x*5.33, 6.4, z), .62, 90*x)
    s.box((0, 8.3, .4), (11.2, .5, 12), TEAL, .2)
    railing(s, (-5.2, 8.5, 6.1), (5.2, 8.5, 6.1), .9)
    s.lathe((0, 8.45, 1.4), [(3.3, 0), (3.3, .5), (2.9, .8), (2.7, .85), (0, .85)], NAVY, 36)
    chubz(s, (0, 10.1, 1.4), 2.5)
    dish(s, (3.8, 8.5, -3.6), 1.7, "DishControl", 2.2)
    antenna(s, (-4.2, 8.5, -3.8), 5)
    antenna(s, (-2.9, 8.5, -4.4), 3.4, 2)
    aircon(s, (0, 8.5, -3.9))
    door(s, (0, .55, 7.05), 0, 1.5, 2.1, ORANGE)
    for x in (-4, 4): window(s, (x, 2.9, 7.0), 2.4, 1.1, bars=2)
    s.text("MISSION CONTROL", (0, 4.05, 7.12), .62, ORANGE, depth=.16)
    s.box((0, 3.55, 7.5), (3.2, .14, 1.3), TEAL, .05)
    for x in (-1.4, 1.4): s.tube([(x, .4, 8.0), (x, 3.5, 8.0)], .06, NAVY, 7)
    steps(s, (0, 0, 7.95), 3, 2.2)
    s.lamp((0, 3.2, 9), "#ffd299", 14, 7.)
    for i, x in enumerate((-2.2, 2.2)): plant(s, (x, .1, 8.0), .9, [ORANGE, TEAL][i], i)


def canteen(s):
    """A-02 Snack Bay: barrel roof and a doughnut nobody dared to eat."""
    s.part("Canteen")
    shell(s, 12, 3.6, wall="#f4d9a6", band=RED)
    s.prism((0, 3.9, 0), arch(12.3, 3.1), 14.2, RED, sharp=40, rows=5)
    for z in (-7.15, 7.15): s.prism((0, 3.9, z), arch(12.9, 3.5), .4, CREAM)
    for z in (-4.5, -1.5, 1.5, 4.5): s.prism((0, 3.9, z), arch(12.55, 3.25), .3, "#b93526", rows=1)
    with s.push((0, 9.0, 2.2), pitch=78, roll=0):
        s.ring((0, 0, 0), 1.75, .82, "#d99a52", 40, 16)
        s.ring((0, .22, 0), 1.75, .76, PINK, 40, 16)
        g = np.random.default_rng(4)
        for i in range(46):
            a, q = g.uniform(0, 2*math.pi), g.uniform(-1.0, 1.0)
            R = 1.75+.76*math.sin(q)
            s.box((math.sin(a)*R, .22+.77*math.cos(q), math.cos(a)*R), (.09, .07, .3), [CREAM, SKY, AMBER, TEAL, RED][i % 5], .03, yaw=g.uniform(0, 180))
    for x in (-1.1, 1.1): s.tube([(x, 6.4, 2.0), (x, 7.6, 2.1)], .12, NAVY, 8)
    s.box((0, 2.0, 7.05), (5.0, 1.7, .3), NAVY, .1)
    s.box((0, 2.0, 7.12), (4.6, 1.3, .2), "#ffd9a0", .03, glow="BeaconWindow")
    s.box((0, 1.15, 7.5), (5.2, .16, .9), WOOD, .05)
    for i in range(10):
        s.box((-2.7+.6*i, 3.15, 7.85), (.6, .08, 1.7), RED if i % 2 else CREAM, .02, pitch=20)
    for x in (-2.95, 2.95): s.tube([(x, .1, 8.6), (x, 2.85, 8.6)], .05, SILVER, 6)
    for i in range(3):                                    # mugs on the counter
        s.cyl((-1.6+.9*i, 1.23, 7.65), .1, .2, [TEAL, ORANGE, SKY][i], seg=12, b=.02)
    s.text("SNACK BAY", (0, 4.95, 7.4), 1.0, RED, depth=.2)
    door(s, (4.4, .55, 7.05), 0, 1.2, 1.9, TEAL)
    for x, z in ((-4.2, 11.4), (.4, 12.2)):               # tables under parasols
        s.cyl((x, 0, z), .09, 2.6, SILVER, seg=8)
        s.cyl((x, .78, z), .75, .08, CREAM, seg=22, b=.03)
        s.lathe((x, 2.0, z), [(1.55, 0), (1.5, .04), (0, .75)], TEAL if x < 0 else AMBER, 16, sharp=10)
        for a in (30, 150, 270):
            c = math.radians(a)
            s.cyl((x+math.sin(c)*1.15, 0, z+math.cos(c)*1.15), .24, .46, ORANGE, seg=14)
    vent(s, (-3.6, 6.3, -3), .4, 1.2)
    s.smoke((-3.6, 7.8, -3), "steam", .8)
    s.lamp((0, 3, 9.2), "#ffcf8a", 13, 7.)


def laundry(s):
    """A-03 Suit Wash."""
    s.part("Laundry")
    shell(s, 12, 5.0, wall="#bfe0e6", band=SKY)
    with s.push((-1.6, 2.95, 7.0)):                        # the washing machine
        s.ring((0, 0, .15), 1.75, .28, SILVER, 40, 12, pitch=90)
        s.ring((0, 0, .2), 1.4, .16, ORANGE, 40, 10, pitch=90)
        s.ball((0, 0, -.1), 1.34, GLASS, (1, 1, .55), 30, "BeaconWindow", 12)
    s.box((2.6, 4.1, 7.05), (3.2, .9, .2), NAVY, .08)
    for i in range(3): s.cyl((1.7+.6*i, 4.1, 7.1), .17, .14, [ORANGE, AMBER, TEAL][i], pitch=90, seg=16)
    s.box((3.75, 4.1, 7.17), (.6, .3, .05), "#8ff3ff", .02, glow="BeaconStrip")
    door(s, (2.9, .55, 7.05), 0, 1.2, 1.9, ORANGE)
    s.text("SUIT WASH", (0, 6.6, 6.6), 1.15, ORANGE, depth=.24)
    for x in (-3.4, 3.4): s.tube([(x, 5.4, 6.6), (x, 6.6, 6.6)], .06, NAVY, 6)
    s.box((0, 5.95, 6.6), (8.6, .1, .1), NAVY, .03)
    for i, (x, z, r) in enumerate(((-3.5, -2, 1.1), (-2.1, -3.4, .75), (-3.9, -4.1, .6), (-2.4, -1.0, .5))):   # soap bubbles
        s.ball((x, 5.5+r*.8, z), r, "#d9f3fa", seg=22, rows=12)
    vent(s, (3.6, 5.5, -3), .45, 1.1)
    s.smoke((3.6, 7.0, -3), "steam", .8)
    a, b = (7.4, 0, 5.5), (7.4, 0, -3.5)                   # the washing line
    for p in (a, b):
        s.tube([p, (p[0], 3.0, p[2])], .07, WOOD, 7)
        s.tube([(p[0]-.5, 2.85, p[2]), (p[0]+.5, 2.85, p[2])], .05, WOOD, 6)
    s.tube([(7.4, 2.85, 5.5), (7.4, 2.62, 1), (7.4, 2.85, -3.5)], .02, CREAM, 4)
    for i, z in enumerate((4.0, 2.0, 0, -2)):
        c = [TEAL, ORANGE, CREAM, PINK][i]
        s.box((7.4, 2.05, z), (.14, .95, .95), c, .06)
        for q in (-.62, .62): s.box((7.4, 2.15, z+q), (.13, .24, .5), c, .05, pitch=-35 if q > 0 else 35)
        for q in (-.24, .24): s.box((7.4, 1.4, z+q), (.14, .55, .34), c, .05)


def rescue(s):
    """A-04 Oops Squad."""
    s.part("Rescue")
    shell(s, 12, 5.0, wall="#e7674f", band=CREAM)
    garage(s, (-1.9, .3, 7.0), 5.6, 3.6, 0, CREAM, .55)
    truck(s, (-1.9, .1, 10.2), 0, RED, "tank")
    door(s, (3.9, .55, 7.05), 0, 1.2, 1.9, NAVY)
    s.text("OOPS SQUAD", (0, 4.85, 7.15), .74, CREAM, depth=.18)
    s.box((3.6, 8.0, -3.6), (3.4, 6.2, 3.4), "#e7674f", .25)     # hose tower
    s.box((3.6, 11.3, -3.6), (4.0, .5, 4.0), NAVY, .14)
    for yaw in (0, 90, 180, 270):
        with s.push((3.6, 9.6, -3.6), yaw):
            window(s, (0, 0, 1.7), 1.3, 1.6, bars=1)
    s.lathe((3.6, 11.5, -3.6), [(2.0, 0), (1.9, .1), (.1, 1.7), (0, 1.7)], NAVY, 4, yaw=45)
    s.cyl((3.6, 13.1, -3.6), .32, .5, RED, seg=14, glow="BeaconAmber")
    with s.push((-3, 5.7, 2)):                              # siren horns
        for yaw in (0, 180):
            s.lathe((0, .5, 0), [(.12, 0), (.16, .7), (.5, 1.2), (.52, 1.22), (.44, 1.2), (.1, .7)], AMBER, 18, yaw=yaw, pitch=78)
        s.cyl((0, 0, 0), .3, .7, NAVY)
    s.lamp((0, 3, 9.2), "#ff9a7a", 12, 6.)
    for x in (4.6, 5.3): barrel(s, (x, 0, 8.2), RED)


def workshop(s):
    """B-01 Bang & Sons, engines."""
    s.part("Workshop")
    shell(s, 12, 4.6, wall="#d8d2c2", band=ORANGE)
    for i in range(4):                                      # saw-tooth roof with north lights
        z = 5.1-3.4*i
        s.prism((0, 4.95, z), [(-1.7, 0), (1.7, 0), (1.7, .5), (-1.7, 2.1)], 12.2, TEAL, yaw=90)
        s.box((0, 6.0, z-1.72), (10.6, 1.3, .12), GLASS, .04, glow="BeaconWindow")
    garage(s, (0, .3, 7.0), 6.4, 3.4, 0, ORANGE, .72)
    s.text("BANG & SONS  ENGINES", (0, 4.62, 7.36), .5, CREAM, depth=.12)
    with s.push((8.6, 0, 3.4)):                             # an engine bell on a stand
        s.box((0, .3, 0), (2.6, .6, 2.6), CONCRETE, .1, hit=True)
        for a in (0, 90, 180, 270):
            c = math.radians(a+45)
            s.tube([(math.sin(c)*1.35, .5, math.cos(c)*1.35), (math.sin(c)*.72, 2.5, math.cos(c)*.72)], .09, AMBER, 7)
        s.lathe((0, .8, 0), [(1.2, 0), (1.24, .05), (1.02, .55), (.74, 1.1), (.45, 1.55), (.36, 1.75), (.5, 1.95), (.62, 2.2), (.62, 2.7), (.4, 2.9), (0, 2.9)], "#c98a5a", 30)
        for y, r in ((.95, 1.17), (1.3, 1.0), (1.65, .81), (2.0, .62)): s.ring((0, y, 0), r, .035, SILVER, 30, 6)
        s.ring((0, 3.1, 0), .8, .1, SILVER, 28, 8)
    with s.push((-7.2, 0, -2)):                             # little gantry crane
        for z in (-2.4, 2.4):
            s.tube([(-.8, 0, z), (0, 4.2, z)], .12, AMBER, 7); s.tube([(.8, 0, z), (0, 4.2, z)], .12, AMBER, 7)
        s.box((0, 4.3, 0), (.4, .4, 5.8), AMBER, .08)
        s.tube([(0, 4.2, .6), (0, 2.2, .6)], .03, RUBBER, 5)
        s.box((0, 1.6, .6), (.9, 1.1, .9), NAVY, .14)
    vent(s, (4.6, 6.4, -4.8), .4, 1.2)
    for i, p in enumerate(((5.2, 8.6), (5.9, 8.9), (5.5, 9.5))): barrel(s, (p[0], 0, p[1]), [TEAL, ORANGE, TEAL][i])
    barrel(s, (4.3, 0, 9.8), AMBER, 60)
    s.lamp((0, 3, 9.2), "#ffcf8a", 14, 7.)


def fuel(s):
    """B-02 The fuel kitchen."""
    s.part("Kitchen")
    s.box((0, .15, 0), (13, .4, 15), CONCRETE, .08)
    for x, z, r, c in ((-3.2, 2.2, 2.5, ORANGE), (3.4, -2.6, 2.2, TEAL)): sphere_tank(s, (x, .3, z), r, c, 6, "FIZZ" if c == ORANGE else "ZOOM")
    s.box((3.6, 2.2, 3.7), (4.4, 3.9, 4.2), CREAM, .3, hit=True)
    s.box((3.6, 4.35, 3.7), (5, .4, 4.8), NAVY, .14)
    door(s, (4.6, .3, 5.85), 0, 1.1, 1.8, ORANGE)
    window(s, (2.7, 2.2, 5.85), 1.5, 1.1)
    s.text("FUEL KITCHEN", (3.6, 3.6, 5.95), .42, NAVY, depth=.12)
    for i, y in enumerate((1.0, 1.4, 1.8)):
        pipe(s, [(-.6, y, 1.8-.4*i), (.8, y, 1.8-.4*i), (.8, y, -2.2+.3*i), (1.4, y, -2.2+.3*i)], .11, [TEAL, ORANGE, SILVER][i])
    for z in (0.2, -1.2):
        s.cyl((.8, 1.8, z), .07, .5, SILVER, seg=8)
        s.ring((.8, 2.35, z), .34, .05, RED, 20, 6)
        s.tube([(.46, 2.35, z), (1.14, 2.35, z)], .03, RED, 5); s.tube([(.8, 2.35, z-.34), (.8, 2.35, z+.34)], .03, RED, 5)
    with s.push((-4.4, .3, -4.6)):                          # distillation column
        s.lathe((0, 0, 0), [(0, 0), (.8, 0), (.8, 5.4), (.95, 5.6), (.95, 6.4), (.5, 7.1), (.3, 7.3), (.3, 8.6), (.42, 8.7), (.42, 8.9), (0, 8.9)], SILVER, 24)
        for y in (1.2, 2.6, 4.0): s.cyl((0, y, 0), .86, .24, ORANGE, seg=24, b=.03)
        ladder(s, (0, 0, .86), 6.4)
        s.drum((0, 0, 0), .9, 7)
    s.smoke((-4.4, 9.3, -4.6), "steam", 1.0)
    s.lamp((2.4, 3.6, 7.5), "#ffd9a0", 12, 6.)
    s.box((-4.6, .75, 6.6), (3.6, .9, .1), AMBER, .03)
    s.text("NO SPARKS. NO SPARKLERS.", (-4.6, .78, 6.68), .17, NAVY, depth=.03)
    for x in (-6.2, -3): s.tube([(x, .3, 6.6), (x, 1.2, 6.6)], .05, NAVY, 6)


def greenhouse(s):
    """B-03 Space Salad."""
    s.part("Greenhouse")
    s.box((0, .3, 0), (11.5, .7, 14.4), STONE, .1)
    s.box((0, .9, 0), (11, .8, 14), WOOD, .1)
    for i in range(8):
        z = -6.9+13.8/7*i
        pts = [(x, 1.2+y, z) for x, y in arch(10.8, 5.0, 16)]
        s.tube(pts, .11, CREAM, 7)
    for a in (25, 58, 90, 122, 155):
        c = math.radians(a)
        s.tube([(math.cos(c)*5.4, 1.2+math.sin(c)*5.0, -6.9), (math.cos(c)*5.4, 1.2+math.sin(c)*5.0, 6.9)], .07, CREAM, 6)
    s.prism((0, 1.2, 0), arch(10.5, 4.8, 18), 13.7, "#8fd0dc", sharp=60, rows=1, glow="Glass")
    g = np.random.default_rng(11)
    for x in (-3.4, 0, 3.4):
        s.box((x, 1.35, 0), (1.9, .5, 12.4), "#6b4630", .06)
        for i in range(8):
            z = -5.6+1.6*i
            k = g.integers(0, 3)
            if k == 0:
                s.ball((x, 2.1, z), .62, LEAF, (1, .85, 1), 16, rows=9)
                s.ball((x+.1, 2.35, z), .42, "#8ecf6a", (1, .8, 1), 14, rows=8)
            elif k == 1:
                for a in range(6):
                    with s.push((x, 1.5, z), yaw=a*60+20, pitch=g.uniform(14, 40)): s.ball((0, .8, 0), .85, "#4f9a4c", (.22, 1, .08), 10, rows=7)
            else:
                s.tube([(x, 1.5, z), (x+.1, 3.0, z)], .06, LEAF, 6)
                for q in range(4): s.ball((x+.28*math.sin(q*2), 1.9+.3*q, z+.28*math.cos(q*2)), .17, [RED, ORANGE][q % 2], seg=12, rows=7)
    for z in (-7.0, 7.0): s.prism((0, 1.2, z), arch(11.2, 5.2, 16), .16, CREAM if z < 0 else "#8fd0dc", glow=None if z < 0 else "Glass")
    door(s, (0, .6, 7.1), 0, 1.3, 2.0, LEAF)
    s.box((0, 6.6, 7.0), (7.4, 1.2, .25), LEAF, .12)
    s.text("SPACE SALAD", (0, 6.6, 7.18), .72, CREAM, depth=.12)
    s.solid((0, 3, 0), (10.8, 6, 13.8))
    for i, x in enumerate((-4.4, -3.6, 3.6, 4.4)): plant(s, (x, 0, 8.0+.3*(i % 2)), .8, [ORANGE, TEAL, PINK, AMBER][i], 20+i)
    s.lamp((0, 3.4, 0), "#ffb7e6", 13, 5.)


def depot(s):
    """B-04 parts depot: containers, a gantry and the loader."""
    s.part("Depot")
    s.box((0, .1, 0), (14, .3, 15), CONCRETE, .08)
    boxes = [(-3.6, 0, -3.5, TEAL, 0), (-3.6, 0, 0, ORANGE, 0), (-3.6, 0, 3.4, CREAM, 3), (-3.6, 2.7, -3.4, AMBER, -4), (-3.5, 2.7, .1, SKY, 2), (3.0, 0, -4.6, RED, 90), (3.2, 2.7, -4.5, TEAL, 87), (-3.5, 5.4, -1.6, PINK, 6)]
    for x, y, z, c, yaw in boxes:
        with s.push((x, .25+y, z), yaw):
            s.box((0, 1.3, 0), (6.4, 2.6, 2.7), c, .1, hit=True)
            for i in range(11):
                for q in (-1, 1): s.box((-2.8+.56*i, 1.3, q*1.36), (.22, 2.1, .1), c, .035)
            for q in (-1, 1):
                s.box((q*3.2, 1.3, 0), (.16, 2.66, 2.76), NAVY, .05)
                s.tube([(q*3.32, .4, -.5), (q*3.32, 2.2, -.5)], .035, SILVER, 5); s.tube([(q*3.32, .4, .5), (q*3.32, 2.2, .5)], .035, SILVER, 5)
    s.text("PARTS", (-3.6, 1.6, 4.85), .9, NAVY, yaw=3, depth=.1)
    s.text("MORE PARTS", (-3.5, 4.3, 1.55), .7, CREAM, yaw=2, depth=.1)
    s.text("?", (-3.5, 7.0, -.15), 1.4, CREAM, yaw=6, depth=.1)
    with s.push((3.6, .25, 2.6), yaw=-28):                 # fork lift
        s.box((0, .8, -.3), (1.4, .9, 2.0), AMBER, .16)
        s.box((0, 1.0, -1.15), (1.3, 1.0, .5), NAVY, .14)
        for x in (-.6, .6): s.tube([(x, 1.1, .5), (x, 2.5, .35), (x, 2.5, -.95), (x, 1.3, -1.1)], .05, NAVY, 6)
        s.box((0, 2.55, -.3), (1.4, .1, 1.6), NAVY, .04)
        for x in (-.35, .35):
            s.box((x, 1.6, .95), (.14, 3.0, .16), STEEL, .04)
            s.box((x, .55, 1.6), (.18, .08, 1.3), SILVER, .02)
        crate(s, (0, .6, 1.8), 1.1, WOOD, 0, False)
        for x in (-.7, .7):
            for z in (-1, .45):
                with s.push((x, .38, z), roll=90): s.cyl((0, -.14, 0), .38, .28, RUBBER, seg=16, b=.07)
        s.solid((0, 1.2, .2), (1.6, 2.4, 3.4))
    for i in range(5): crate(s, (5.4+.2*(i % 2), .25+1.05*(i//3), 5.6-1.2*(i % 3)), 1.0-.12*(i//3), [WOOD, TEAL, WOOD, ORANGE, WOOD][i], 8*i)
    s.lamp((2, 4, 4), "#ffd9a0", 13, 6.)


def hangar(s):
    """The assembly hall: an arched shed with one enormous door."""
    s.part("Hangar")
    W, H, D = 34, 23, 34
    out = [(W/2, 0), (W/2, 9)]+[(math.cos(a)*W/2, 9+math.sin(a)*(H-9)) for a in np.radians(np.linspace(8, 172, 19))]+[(-W/2, 9), (-W/2, 0)]
    s.prism((0, 0, 0), out, D, "#8ea3a8", sharp=38, rows=12)
    for i in range(9):                                      # ribs
        z = -16+4*i
        big = [(x*1.022, y*1.012+.05) for x, y in out]
        s.prism((0, 0, z), big, .9, CREAM if i in (0, 8) else NAVY if i % 2 else TEAL, sharp=38)
    s.box((0, .6, 0), (W+1.6, 1.2, D+.6), STONE, .15)
    for x in (-1, 1):                                       # buttresses, windows, pipes down the flanks
        for i in range(8):
            z = -14+4*i
            s.prism((x*(W/2+1.1), 1.0, z), [(-1.1, 0), (1.1, 0), (-.9, 7)] if x > 0 else [(-1.1, 0), (1.1, 0), (.9, 7)], 1.0, CONCRETE)
            for y in (5.0, 9.6): window(s, (x*(W/2+.03), y, z), 2.6, 2.2, 90*x, NAVY, True, 2)
        for y, c in ((2.4, ORANGE), (2.9, SILVER), (3.4, TEAL)): pipe(s, [(x*(W/2+.5), y, -16), (x*(W/2+.5), y, 16)], .16, c)
        s.solid((x*W/2, 9, 0), (1.4, 18, D))
    s.solid((0, 9, -D/2), (W, 18, 1)); s.solid((0, 9, D/2-.6), (W, 18, 1)); s.solid((0, 18, 0), (24, 9, D))
    z = D/2+.35                                             # the door
    s.box((0, 8.6, z), (21.5, 17.6, .7), NAVY, .3)
    for i in range(6):
        x = -8.6+3.44*i
        s.box((x, 8.3, z+.4), (3.3, 16.2, .5), CREAM if i % 2 else "#dcd5c2", .12)
        for y in (2.2, 5.6, 13.4): s.box((x, y, z+.68), (2.6, .28, .14), STEEL, .05)
    s.box((0, 9.6, z+.7), (20.6, 3.4, .14), TEAL, .04)
    s.text("CHUBZ", (0, 9.6, z+.86), 2.6, CREAM, depth=.24)
    for i in range(12): s.box((-9.5+1.73*i, .8, z+.72), (.86, .9, .12), AMBER if i % 2 else NAVY, .03)
    for x in (-11.4, 11.4):
        s.box((x, 8.8, z+.1), (1.3, 17.8, 1.3), ORANGE, .2)
        for y in (3, 8, 13): s.box((x, y, z+.8), (.5, 1.5, .14), "#fff1cd", .05, glow="BeaconStrip")
        s.cyl((x, 17.7, z+.1), .42, .7, RED, seg=16, glow="BeaconAmber")
    s.box((0, 18.2, z+.2), (24.4, 1.1, 1.5), ORANGE, .25)
    chubz(s, (0, 20.0, z-.4), 1.55, collar=True)
    door(s, (14.2, .9, D/2), 0, 1.4, 2.1, TEAL)
    for z2 in (-10, -3, 4, 11):                             # roof furniture
        s.box((0, H+.25, z2), (3.4, 1.0, 3.6), NAVY, .2)
        s.box((0, H+.85, z2), (4.2, .3, 4.4), CREAM, .12)
    antenna(s, (3.4, H-.2, -14), 6)
    dish(s, (-6.5, H-2.0, 7), 2.0, "DishHangar", -1.4)
    s.lamp((0, 13, D/2+7), "#ffe0b0", 26, 10.)
    crate(s, (-15.0, 0, D/2+2.2), 1.5, WOOD, 12); crate(s, (-13.3, 0, D/2+2.5), 1.2, TEAL, -8); crate(s, (-14.6, 1.5, D/2+2.2), 1.0, AMBER, 30, False)


def farm(s):
    """Tank farm with its pipe bridge to the pad."""
    s.part("Farm")
    s.box((35.5, .06, -57.5), (27, .2, 12), CONCRETE, .06)
    for i, (x, c, t) in enumerate(((26.8, TEAL, "COLD"), (35.5, ORANGE, "COLDER"), (44.2, SKY, "BRRR"))): sphere_tank(s, (x, .1, -58.6), 3.6, c, 8, t)
    s.part("Bridge")
    for i in range(6):
        z = -52+7.4*i
        for x in (8.2, 9.8): s.tube([(x, 0, z), (x, 4.4, z)], .11, AMBER, 7)
        s.box((9, 4.4, z), (2.3, .22, .3), NAVY, .06)
        for x in (8.2, 9.8): s.solid((x, 2.2, z), (.3, 4.4, .3))
    for i, c in enumerate((TEAL, SILVER, ORANGE)): pipe(s, [(8.4+.6*i, 4.65, -52.4), (8.4+.6*i, 4.65, -14.2), (8.4+.6*i, .5, -13.4)], .17, c)
    pipe(s, [(9, 4.65, -52.4), (9, 4.65, -54.6), (26.6, 4.65, -54.6)], .17, SILVER)
    for x in (14, 20): s.tube([(x, 0, -54.6), (x, 4.6, -54.6)], .11, AMBER, 7)


def water_tower(s, at):
    s.part("WaterTower")
    with s.push(at):
        for i in range(6):
            a = i*math.pi/3
            s.tube([(math.sin(a)*3.0, 0, math.cos(a)*3.0), (math.sin(a)*2.0, 10.5, math.cos(a)*2.0)], .17, SILVER, 8)
            b = a+math.pi/3
            for y0, y1 in ((.4, 5), (5, 10)):
                k0, k1 = 3-y0/10.5, 3-y1/10.5
                s.tube([(math.sin(a)*k0, y0, math.cos(a)*k0), (math.sin(b)*k1, y1, math.cos(b)*k1)], .05, SILVER, 5)
        s.cyl((0, 0, 0), .45, 11, CREAM, seg=16)
        s.lathe((0, 10.2, 0), [(.5, 0), (2.4, .7), (4.0, 2.0), (4.2, 3.4), (4.0, 4.6), (2.6, 5.8), (.4, 6.5), (0, 6.5)], "#ffbf2e", 44, sharp=60)
        s.lathe((0, 12.0, 0), [(4.08, 0), (4.24, .1), (4.3, .5), (4.24, .9), (4.1, 1.0)], ORANGE, 44)
        for x in (-1, 1):
            with s.push((0, 14.1, 0), yaw=x*17): s.ball((0, 0, 4.08), .5, NAVY, (.7, 1.05, .3), 16, rows=10); s.ball((.12, .2, 4.2), .15, "#ffffff", (1, 1, .4), 8, rows=5)
            with s.push((0, 13.5, 0), yaw=x*33): s.ball((0, 0, 4.1), .42, PINK, (1, .7, .25), 14, rows=8)
        s.tube([(math.sin(math.radians(a))*4.2, 13.45-.35*math.cos(math.radians(a*6)), math.cos(math.radians(a))*4.2) for a in np.linspace(-9, 9, 9)], .09, NAVY, 7)
        antenna(s, (0, 16.6, 0), 2.6, 1)
        s.drum((0, 0, 0), 3.0, 10)


def yard(s):
    """Roads, tracks, signs, fences and everything parked around the pad."""
    s.part("Roads")
    s.box((0, -.09, -51), (8.4, .2, 78), TARMAC, .03, grid=6)
    s.box((0, -.095, -42), (166, .2, 7.4), TARMAC, .03, grid=6)
    for x in (-1, 1):
        s.box((x*3.85, .012, -51), (.16, .012, 76), CREAM, .003, grid=20)
        s.box((x*45, -.06, -35.2), (74, .2, 6.6), CONCRETE, .03, grid=6)
        for z in (-38.5, -45.5): s.box((x*43.6, .012, z), (79, .012, .14), CREAM, .003, grid=20)
        for i in range(16): s.box((x*(7+4.8*i), .012, -42), (2.2, .012, .14), AMBER, .003)
        for z in range(-86, -15, 9): lampost(s, (x*5.0, 0, z), -90*x)
        for z in range(-88, -14, 4):
            s.box((x*4.35, .1, z), (.24, .22, .8), CREAM if z % 8 else ORANGE, .05)
    for i in range(13): s.box((0, .012, -17-5.6*i), (.16, .012, 2.6), CREAM, .003)
    for i in range(7): s.box((-3.0+1.0*i, .014, -36.6), (.55, .012, 2.0), CREAM, .003)   # crossing
    s.box((-48, -.08, -47.6), (24, .2, 6.5), CONCRETE, .03, grid=5)
    for x in (-52.5, -43.5): s.box((x, .02, -46.5), (1.4, .06, 8.6), "#8d7c62", .02)      # crawler tracks
    s.part("Yard")
    # Countdown board by the road.
    with s.push((8.6, 0, -9.6), yaw=-38):
        for x in (-2.2, 2.2): s.box((x, 1.5, 0), (.28, 3.0, .28), NAVY, .06)
        s.box((0, 3.1, 0), (5.6, 2.6, .5), NAVY, .18, hit=True)
        s.box((0, 3.75, .27), (5.1, .95, .08), "#08141b", .03)
        s.text("T - 00:10", (0, 3.75, .33), .62, AMBER, glow="BeaconStrip", depth=.03)
        s.text("DAYS SINCE LAST OOPS", (0, 2.85, .27), .26, CREAM, depth=.04)
        s.text("0", (0, 2.3, .27), .5, ORANGE, glow="BeaconAmber", depth=.04)
        for x in (-2.4, 2.4): s.cyl((x, 4.4, 0), .16, .28, RED, seg=12, glow="BeaconAmber")
    # Grandstand with bunting, looking at the pad.
    with s.push((-21.5, 0, 14.5), yaw=124):
        for i in range(5):
            s.box((0, .28+.42*i, -.9*i), (9.6, .56+.0*i, .95), CONCRETE if i % 2 else STONE, .06)
            s.box((0, .28+.42*i, -.9*i-.02), (9.6, .5+.84*0, .9), CONCRETE, .06)
            for k in range(8): s.box((-4.1+1.17*k, .66+.42*i, -.9*i+.05), (.72, .2, .5), [ORANGE, TEAL, AMBER, SKY, PINK][(k+i) % 5], .07)
            s.box((0, .2*i, -.9*i-.3), (9.4, .42*i+.02, .5), STONE, .02) if i else None
        s.solid((0, 1, -1.9), (9.6, 2, 4.8))
        for i in range(12): s.box((-4.4+.8*i, 1.0, -4.12), (.8, 2.0, .16), [TEAL, CREAM][i % 2], .03)      # painted back
        s.box((0, 1.12, -4.22), (6.4, .95, .1), NAVY, .05); s.text("BEST SEATS IN SPACE", (0, 1.12, -4.29), .4, AMBER, yaw=180, depth=.06)
        for x in (-4.7, 4.7):
            s.tube([(x, 0, .6), (x, 4.6, .6)], .07, CREAM, 7); s.tube([(x, 0, -4.4), (x, 5.4, -4.4)], .07, CREAM, 7)
            bunting(s, (x, 4.5, .6), (x, 5.3, -4.4), 6, .5)
        bunting(s, (-4.7, 4.5, .6), (4.7, 4.5, .6), 13, .9); bunting(s, (-4.7, 5.3, -4.4), (4.7, 5.3, -4.4), 13, .8)
    # The big ear.
    s.part("Ear")
    with s.push((44, 0, 4)):
        s.box((0, .3, 0), (9, .6, 9), CONCRETE, .12, hit=True)
        s.cyl((0, .5, 0), 2.4, 4.6, CREAM, r2=1.7, seg=30, hit=True)
        for y in (1.4, 3.2): s.cyl((0, y, 0), 2.33-.14*y, .4, TEAL, seg=30, b=.03)
        door(s, (0, .6, 2.3), 0, 1.1, 1.8, ORANGE)
        dish(s, (0, 5.0, 0), 5.6, "DishEar", .5, 48, 1.4)
    s.part("Yard")
    truck(s, (17.5, 0, -39.8), 90, TEAL, "crates")
    truck(s, (-23, 0, -43.6), -90, ORANGE, "tank")
    buggy(s, (15.6, 0, 5.5), 205, ORANGE); buggy(s, (18.2, 0, 7.2), 190, TEAL); buggy(s, (-15.2, 0, -12.5), 30, AMBER)
    for p in ((13.9, 3.2), (14.6, 2.0), (-14.2, 8.6), (-13.4, 9.9), (6.6, -15.6), (-6.4, -15.4)): cone(s, (p[0], 0, p[1]))
    for i, p in enumerate(((16.9, 1.0), (17.7, 1.3), (17.2, 1.9))): barrel(s, (p[0], 0, p[1]), [ORANGE, TEAL, AMBER][i])
    crate(s, (19.2, 0, 2.2), 1.2, WOOD, 15); crate(s, (20.4, 0, 3.0), 1.0, TEAL, -10); crate(s, (19.4, 1.2, 2.3), .9, WOOD, 40, False)
    with s.push((13.6, 0, 13.0)):                           # windsock
        s.cyl((0, 0, 0), .3, .4, CONCRETE, seg=14); s.tube([(0, .2, 0), (0, 6.2, 0)], .07, CREAM, 7)
        for i in range(4): s.lathe((.15+.55*i, 6.0-.06*i, 0), [(.42-.07*i, 0), (.35-.07*i, .56)], ORANGE if i % 2 == 0 else CREAM, 16, roll=-96)
    # Direction post.
    with s.push((-7.6, 0, 13.4), yaw=160):
        s.tube([(0, 0, 0), (0, 3.6, 0)], .09, WOOD, 8)
        for i, (t, c) in enumerate((("KRYOS", SKY), ("SNACKS", AMBER), ("HOME (LATER)", TEAL))):
            with s.push((0, 3.2-.62*i, 0), yaw=[24, -30, 8][i]):
                s.prism((.75, 0, 0), [(-1.0, -.24), (.9, -.24), (1.25, 0), (.9, .24), (-1.0, .24)], .1, c)
                s.text(t, (.7, 0, .07), .22, NAVY, depth=.03)
    s.part("Fence")
    for a in range(20, 341, 10):                            # low rail around the apron, open at the road and the crates
        if 160 < a < 200 or 75 < a < 118: continue
        c, d = math.radians(a), math.radians(a+10)
        if 160 < a+10 < 200: continue
        railing(s, (math.sin(c)*18.6, 0, math.cos(c)*18.6), (math.sin(d)*18.6, 0, math.cos(d)*18.6), .8, AMBER if a % 20 else CREAM, 3.3)


def port():
    s = Site("port")
    pad(s)
    for i, build in enumerate((control, canteen, laundry, rescue)):
        with s.push((-(25+14*i), 0, -26)): build(s)
    for i, build in enumerate((workshop, fuel, greenhouse, depot)):
        with s.push((25+14*i, 0, -26)): build(s)
    with s.push((-48, 0, -68)): hangar(s)
    farm(s)
    water_tower(s, (62, 0, -58))
    yard(s)
    s.save()


if __name__ == "__main__":
    import build_stations as stations
    wanted = sys.argv[1:] or ["port"]+list(stations.ALL)
    for name in wanted:
        port() if name == "port" else stations.ALL[name]()
