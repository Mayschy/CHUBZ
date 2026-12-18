"""Generate CHUBZ brand images (pillow only).

    python3 tools/build_brand.py

Writes assets/brand/icon.png (256), icon.ico (16..256, small sizes drawn
simplified), logo.png (~1200 px, transparent) and splash.png (1920x1080, black).
Everything is drawn supersampled 4x and downscaled for smooth edges.
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "brand"
SS = 4

OUTLINE = (10, 26, 31, 255)
INK = (20, 22, 29, 255)
YELLOW = (255, 201, 53, 255)
YELLOW_SH = (236, 156, 30, 255)
ORANGE = (243, 146, 48, 255)
ORANGE_SH = (207, 92, 28, 255)
TEAL = (66, 211, 196, 255)
SUIT = (39, 178, 172, 255)
SUIT_SH = (15, 122, 120, 255)
DARK = (16, 38, 45, 255)
GRAPHITE = (42, 52, 56, 255)
IVORY = (239, 227, 200, 255)
BLUSH = (255, 115, 82, 150)
WHITE = (255, 255, 255, 255)

FONTS = [
    "/usr/share/fonts/truetype/google-fonts/ofl/montserrat/Montserrat[wght].ttf",
    "/usr/share/fonts/truetype/google-fonts/Poppins-Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]


def font(size):
    for path in FONTS:
        if Path(path).exists():
            f = ImageFont.truetype(path, size)
            try:
                f.set_variation_by_name("Black")
            except Exception:
                pass
            return f
    return ImageFont.load_default()


def ell(d, cx, cy, rx, ry, fill, outline=None, width=0):
    d.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=fill, outline=outline, width=int(width))


def head(img, cx, cy, r, simple=False):
    """Chubz face in a bubble helmet, centred at (cx, cy), helmet radius r."""
    d = ImageDraw.Draw(img, "RGBA")
    ow = max(2, r * 0.075)
    # headsets
    for s in (-1, 1):
        ell(d, cx + s * r * 0.95, cy + r * 0.05, r * 0.2, r * 0.27, GRAPHITE, OUTLINE, ow * 0.7)
        if not simple:
            ell(d, cx + s * r * 0.95, cy + r * 0.05, r * 0.11, r * 0.16, TEAL)
    # aerial
    if not simple:
        d.line((cx - r * 0.78, cy - r * 0.5, cx - r * 0.98, cy - r * 1.22), fill=OUTLINE, width=int(r * 0.11))
        d.line((cx - r * 0.78, cy - r * 0.5, cx - r * 0.98, cy - r * 1.22), fill=(174, 187, 190, 255), width=int(r * 0.05))
        ell(d, cx - r * 0.98, cy - r * 1.22, r * 0.12, r * 0.12, ORANGE, OUTLINE, ow * 0.6)
    # collar
    ell(d, cx, cy + r * 0.86, r * 0.8, r * 0.2, ORANGE, OUTLINE, ow)
    # helmet back + face
    ell(d, cx, cy, r, r, (150, 220, 255, 60))
    ell(d, cx, cy + r * 0.07, r * 0.86, r * 0.8, YELLOW_SH)
    ell(d, cx - r * 0.06, cy - r * 0.01, r * 0.78, r * 0.7, YELLOW)
    ell(d, cx, cy + r * 0.07, r * 0.86, r * 0.8, None, OUTLINE, ow)
    # eyes
    ex, ey = r * 0.27, cy + r * 0.0
    for s in (-1, 1):
        ell(d, cx + s * ex, ey, r * (0.12 if simple else 0.095), r * (0.16 if simple else 0.14), INK)
        if not simple:
            ell(d, cx + s * ex - r * 0.03, ey - r * 0.055, r * 0.038, r * 0.038, WHITE)
            ell(d, cx + s * (ex + r * 0.17), ey + r * 0.2, r * 0.12, r * 0.07, BLUSH)
            # brows
            d.line((cx + s * ex - r * 0.09, ey - r * 0.25 + s * 0.0, cx + s * ex + r * 0.09, ey - r * 0.27),
                   fill=INK, width=int(r * 0.055))
    # mouth: open happy grin
    if simple:
        d.arc((cx - r * 0.16, ey + r * 0.05, cx + r * 0.16, ey + r * 0.34), 20, 160, fill=INK, width=int(r * 0.09))
    else:
        d.chord((cx - r * 0.16, ey + r * 0.08, cx + r * 0.16, ey + r * 0.42), 0, 180, fill=(74, 24, 32, 255), outline=INK, width=int(r * 0.04))
        ell(d, cx, ey + r * 0.33, r * 0.08, r * 0.05, (255, 122, 122, 255))
    # glass rim + highlight
    ell(d, cx, cy, r, r, None, OUTLINE, ow)
    ell(d, cx, cy, r - ow, r - ow, None, (200, 245, 255, 170), max(1, ow * 0.5))
    if not simple:
        d.arc((cx - r * 0.8, cy - r * 0.8, cx + r * 0.8, cy + r * 0.8), 200, 245, fill=(255, 255, 255, 170), width=int(r * 0.09))
        ell(d, cx - r * 0.16, cy - r * 0.79, r * 0.05, r * 0.05, (255, 255, 255, 190))


def rounded_bg(size, radius_k=0.23):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    m = size * 0.02
    rad = size * radius_k
    d.rounded_rectangle((m, m, size - m, size - m), rad, fill=OUTLINE)
    d.rounded_rectangle((m + size * 0.025, m + size * 0.025, size - m - size * 0.025, size - m - size * 0.025), rad * 0.9, fill=ORANGE)
    # teal lower half "suit"
    d.pieslice((size * 0.05, size * 0.55, size * 0.95, size * 1.45), 180, 360, fill=SUIT)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((m + size * 0.025,) * 2 + (size - m - size * 0.025,) * 2, rad * 0.9, fill=255)
    bg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    bg.paste(img, (0, 0))
    inner = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    inner.paste(img, (0, 0), mask)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(out).rounded_rectangle((m, m, size - m, size - m), rad, fill=OUTLINE)
    out.alpha_composite(inner)
    return out


def icon(size):
    simple = size <= 32
    big = size * SS
    img = rounded_bg(big)
    head(img, big * 0.5, big * (0.47 if not simple else 0.5), big * (0.33 if not simple else 0.4), simple)
    return img.resize((size, size), Image.LANCZOS)


def logo():
    h = 380 * SS // 2
    w = h * 7   # wide canvas, cropped to content below
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    head(img, h * 0.5, h * 0.5, h * 0.33)
    f = font(int(h * 0.62))
    text = "CHUBZ"
    d = ImageDraw.Draw(img)
    x0, y0 = h * 1.0, h * 0.14
    # per-letter bounce for a cartoon feel
    x = x0
    offs = [0.0, -0.05, 0.03, -0.04, 0.02]
    rots = [-5, 3, -3, 4, -2]
    for ch, oy, rot in zip(text, offs, rots):
        bbox = f.getbbox(ch)
        cw = bbox[2] - bbox[0]
        tile = Image.new("RGBA", (int(cw + h * 0.4), int(h * 1.1)), (0, 0, 0, 0))
        td = ImageDraw.Draw(tile)
        pos = (h * 0.2 - bbox[0], h * 0.12)
        sw = int(h * 0.05)
        td.text((pos[0] + h * 0.03, pos[1] + h * 0.05), ch, font=f, fill=SUIT_SH, stroke_width=sw, stroke_fill=OUTLINE)
        td.text(pos, ch, font=f, fill=ORANGE, stroke_width=sw, stroke_fill=OUTLINE)
        # top highlight band
        hl = Image.new("RGBA", tile.size, (0, 0, 0, 0))
        ImageDraw.Draw(hl).text(pos, ch, font=f, fill=(255, 214, 140, 255))
        band = Image.new("L", tile.size, 0)
        ImageDraw.Draw(band).rectangle((0, 0, tile.size[0], pos[1] + bbox[1] + (bbox[3] - bbox[1]) * 0.38), fill=255)
        hl.putalpha(Image.composite(hl.getchannel("A"), Image.new("L", tile.size, 0), band))
        tile.alpha_composite(hl)
        tile = tile.rotate(rot, resample=Image.BICUBIC, expand=False)
        img.alpha_composite(tile, (int(x - h * 0.2), int(y0 + oy * h - h * 0.12)))
        x += cw + h * 0.05
    bbox = img.getbbox()
    img = img.crop(bbox)
    scale = 1200 / img.width
    return img.resize((1200, int(img.height * scale)), Image.LANCZOS)


def splash(lg):
    img = Image.new("RGBA", (1920, 1080), (0, 0, 0, 255))
    glow = Image.new("RGBA", (1920, 1080), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse((560, 330, 1360, 750), fill=(66, 211, 196, 40))
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(120)))
    l2 = lg.resize((900, int(lg.height * 900 / lg.width)), Image.LANCZOS)
    img.alpha_composite(l2, ((1920 - l2.width) // 2, (1080 - l2.height) // 2 - 20))
    return img.convert("RGB")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    sizes = [16, 24, 32, 48, 64, 128, 256]
    frames = {s: icon(s) for s in sizes}
    frames[256].save(OUT / "icon.png")
    frames[256].save(OUT / "icon.ico", sizes=[(s, s) for s in sizes],
                     append_images=[frames[s] for s in sizes[:-1]])
    lg = logo()
    lg.save(OUT / "logo.png")
    splash(lg).save(OUT / "splash.png")
    # preview sheet of the small sizes (not part of the game)
    prev = Image.new("RGBA", (420, 140), (30, 30, 30, 255))
    x = 8
    for s in sizes[:-1]:
        prev.alpha_composite(frames[s], (x, 8))
        x += s + 8
    prev.save(ROOT / "builds" / "brand_preview.png") if (ROOT / "builds").exists() else None
    print("brand written to", OUT)


if __name__ == "__main__":
    main()
