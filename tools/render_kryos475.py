"""Pictures of the rest of the base (v0.0.47.5): python3 tools/render_kryos475.py <folder> [melter] [shed] [lights] [boxes] [decor]"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
SHOTS = [a for a in sys.argv[2:] if not a.startswith("-")]
sys.argv = [sys.argv[0], sys.argv[1]]+[a for a in sys.argv[2:] if a.startswith("-")]
import render_kryos47 as r47
from render_kryos47 import *
r47.GLOWS["LED ice"] = .5


def s_melter():
    dusk((-140, 20), 3.6, .7); load("base_melter", path=RAWP % "base_melter"); finish()
    chubz("point", (-1.75, -.9, 0), 150)
    shoot("a_melter", (-1.9, -4.9, 1.7), (-.05, 0, .80), 40)


def s_shed():
    dusk((-140, 20), 3.6, .7); load("base_shed", path=RAWP % "base_shed")
    for x in (-1, 1): load("puffin", (x*.96, .1, .2), 0)
    finish()
    for y in (-1, 0, 1): bulb((0, y, 1.6), 40, (1, .84, .62))
    chubz("cheer", (-2.6, -2.7, 0), 160)
    shoot("b_shed", (-3.6, -8.2, 1.75), (0, 0, .95), 36)


def s_lights():
    dusk((-140, 12), 2.4, .5); load("base_lights", path=RAWP % "base_lights"); finish()
    chubz("point", (-2.6, -8.6, 0), 160)
    shoot("c_lights", (-7.5, -16.5, 5.2), (0, 0, .5), 34)


def s_boxes():
    studio(tone=(.10, .115, .135))
    for i, n in enumerate(("base_melter_box", "base_shed_box", "base_lights_box")): load(n, (-.95+.86*i, .05*i, .31), (20, 0, -18)[i], path=RAWP % n)
    finish()
    area((-2, -2, 2.5), (0, 0, .3), (1.5, 1.5), 190); area((2, -1, 1.5), (0, 0, .3), (1, 1), 80, (.7, .85, 1)); area((0, 2, 1.8), (0, 0, .4), (1.5, .5), 100)
    chubz("point", (1.60, .1, 0), 200)
    shoot("d_boxes", (.1, -3.5, 1.3), (.24, 0, .38), 40)


def s_decor():
    studio(tone=(.10, .115, .135))
    spots = {"Shelf": (-.72, 0, .62), "Frame": (.10, 0, .95), "Plant0": (.42, -.35, 0), "Plant1": (.72, -.35, 0), "Plant2": (1.02, -.35, 0)}
    q = load("base_decor", path=RAWP % "base_decor")
    for n, p in spots.items(): q[n].location = p
    finish()
    area((-1.5, -2, 2), (0, 0, .5), (1.2, 1.2), 110); area((2, -1, 1.5), (0, 0, .3), (1, 1), 50, (.7, .85, 1))
    shoot("e_decor", (.1, -2.9, .95), (.12, 0, .62), 44)


for s in SHOTS: globals()["s_"+s]()
