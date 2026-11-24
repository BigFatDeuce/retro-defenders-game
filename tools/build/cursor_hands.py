"""Four Dofus-style pointing-hand cursors (EX-330), drawn here (no client file): a tilted hand, index finger up,
thick dark-brown outline, warm gradients. The player picks one; tools/build/cursor.py then writes it as the game's
cursor. Preview sheet: python tools/build/cursor_hands.py --sheet <png> [--bg <screenshot>]"""
import argparse
import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

SS = 8           # supersampling
GRID = 64        # design grid (units)
TILT = 24        # degrees, the finger leans to the upper left
INK = (52, 28, 10, 255)

# parts of the hand on the 64-unit grid, pointing straight up; drawn back to front
PARTS = [
    ("palm", "rrect", (19, 27, 50, 52, 9)),
    ("ring", "rrect", (39, 24, 47.5, 38, 4.2)),
    ("pinky", "rrect", (46, 28, 53, 40, 3.6)),
    ("middle", "rrect", (31, 21, 40, 36, 4.4)),
    ("index", "rrect", (21.5, 3, 31.5, 36, 5)),
    ("thumb", "poly", [(23, 34), (14, 27), (10, 30), (12, 35), (20, 44), (26, 45)]),
    ("cuff", "rrect", (17, 49, 52, 61, 3.5)),
]
# the same hand closed, grabbing (EX-425): the index folded down beside the others, the thumb over them
GRAB_PARTS = [
    ("palm", "rrect", (19, 27, 50, 52, 9)),
    ("ring", "rrect", (39, 22, 47.5, 36, 4.2)),
    ("pinky", "rrect", (46, 26, 53, 38, 3.6)),
    ("middle", "rrect", (31, 20, 40, 35, 4.4)),
    ("index", "rrect", (22, 21, 31.5, 36, 4.6)),
    ("thumb", "poly", [(25, 37), (15, 33), (12, 37), (16, 42), (24, 46), (30, 44)]),
    ("cuff", "rrect", (17, 49, 52, 61, 3.5)),
]
TIP = (26.5, 3.4)  # hotspot before the tilt

STYLES = {
    # name: (hand top, hand bottom, cuff top, cuff bottom, gem or None, label)
    "gant": ((214, 150, 86), (150, 88, 40), (250, 214, 110), (190, 120, 30), None, "Gant d'aventurier"),
    "or": ((255, 236, 156), (214, 140, 34), (124, 70, 30), (82, 44, 18), (90, 200, 255), "Gantelet doré"),
    "iop": ((255, 222, 182), (226, 160, 112), (150, 196, 74), (84, 132, 40), None, "Main de l'Iop"),
    "tofu": ((255, 252, 240), (222, 210, 186), (255, 170, 60), (214, 104, 24), (255, 236, 120), "Gant blanc du Tofu"),
}


def _mask(kind, data, k, size):
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    if kind == "rrect":
        x0, y0, x1, y1, r = data
        d.rounded_rectangle([x0 * k, y0 * k, x1 * k, y1 * k], radius=r * k, fill=255)
    else:
        d.polygon([(x * k, y * k) for x, y in data], fill=255)
        m = m.filter(ImageFilter.GaussianBlur(1.6 * k)).point(lambda v: 255 if v > 110 else 0)
    return m


def _gradient(size, top, bot, y0, y1):
    g = Image.new("RGBA", (size, size))
    d = ImageDraw.Draw(g)
    for y in range(size):
        t = min(1.0, max(0.0, (y - y0) / max(1.0, y1 - y0)))
        d.line([(0, y), (size, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bot)) + (255,))
    return g


def _edge(mask, width):
    """A band of `width` px just inside the mask's border."""
    inner = mask.filter(ImageFilter.MinFilter(width | 1))
    return ImageChops.subtract(mask, inner)


def draw_hand(style: str, size: int, bright=False, grab=False) -> tuple:
    """The cursor image at `size` px and its hotspot (`grab`: the closed hand of a drag, same frame and hotspot)."""
    top, bot, ctop, cbot, gem, _ = STYLES[style]
    if bright:
        top = tuple(min(255, int(c * 1.08 + 12)) for c in top)
        bot = tuple(min(255, int(c * 1.08 + 12)) for c in bot)
    big = GRID * SS
    k = SS
    canvas = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    union = Image.new("L", (big, big), 0)
    line_w = int(1.5 * k) | 1
    for name, kind, data in (GRAB_PARTS if grab else PARTS):
        m = _mask(kind, data, k, big)
        union = ImageChops.lighter(union, m)
        if name == "cuff":
            fill = _gradient(big, ctop, cbot, 49 * k, 61 * k)
        else:
            fill = _gradient(big, top, bot, 4 * k, 52 * k)
        canvas.paste(fill, (0, 0), m)
        # a soft highlight on the upper left of each part, a shade on its lower right
        hl = ImageChops.subtract(m, ImageChops.offset(m, int(1.6 * k), int(1.6 * k)))
        canvas.paste(Image.new("RGBA", (big, big), (255, 250, 230, 255)), (0, 0), hl.point(lambda v: v * 150 // 255))
        sh = ImageChops.subtract(m, ImageChops.offset(m, -int(1.8 * k), -int(1.8 * k)))
        canvas.paste(Image.new("RGBA", (big, big), (60, 30, 10, 255)), (0, 0), sh.point(lambda v: v * 70 // 255))
        canvas.paste(Image.new("RGBA", (big, big), INK), (0, 0), _edge(m, line_w))
    d = ImageDraw.Draw(canvas)
    # fingernail on the index, knuckle creases
    if style in ("iop",) and not grab:
        d.rounded_rectangle([24 * k, 5 * k, 29 * k, 10 * k], radius=2 * k, fill=(255, 238, 222, 255), outline=(150, 90, 60, 255), width=int(0.7 * k))
    if gem:
        cx, cy, r = 34.5 * k, 55 * k, 3.6 * k
        d.ellipse([cx - r, cy - r * 1.15, cx + r, cy + r * 1.15], fill=gem + (255,), outline=INK, width=int(1.0 * k))
        d.ellipse([cx - r * 0.45, cy - r * 0.8, cx + r * 0.05, cy - r * 0.25], fill=(255, 255, 255, 220))
    else:
        for x in (24, 31, 38, 45):  # stitches on the cuff
            d.line([(x * k, 52 * k), ((x + 2) * k, 52 * k)], fill=(255, 246, 210, 170), width=int(0.8 * k))
    # outer outline + shadow
    outer = ImageChops.subtract(union.filter(ImageFilter.MaxFilter(int(2.2 * k) | 1)), union)
    out = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    shadow = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    shadow.paste(Image.new("RGBA", (big, big), (0, 0, 0, 120)), (int(2 * k), int(2.4 * k)),
                 union.filter(ImageFilter.MaxFilter(int(2.2 * k) | 1)))
    out.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(1.4 * k)))
    out.alpha_composite(canvas)
    out.paste(Image.new("RGBA", (big, big), INK), (0, 0), outer)
    # tilt around the fingertip's column, then fit
    out = out.rotate(TILT, resample=Image.BICUBIC, center=(big / 2, big / 2), expand=False)
    a = math.radians(TILT)
    cx = cy = big / 2
    tx, ty = TIP[0] * k - cx, TIP[1] * k - cy
    hx = cx + tx * math.cos(a) + ty * math.sin(a)
    hy = cy - tx * math.sin(a) + ty * math.cos(a)
    if not grab:
        _FRAMES[(style, bright)] = out.getbbox()
    bbox = _frame(style, bright) if grab else out.getbbox()  # the open hand's frame: no jump between the two
    x0 = min(bbox[0], int(hx) - 2 * k)
    y0 = min(bbox[1], int(hy) - 2 * k)
    side = max(bbox[2] - x0, bbox[3] - y0)
    crop = out.crop((x0, y0, x0 + side, y0 + side))
    img = crop.resize((size, size), Image.LANCZOS)
    hot = ((hx - x0) / side * size, (hy - y0) / side * size)
    return img, hot


_FRAMES: dict = {}


def _frame(style, bright):
    """Bounding box of the open hand before cropping (the grabbing hand is cut in the same square)."""
    key = (style, bright)
    if key not in _FRAMES:
        draw_hand(style, 8, bright)
    return _FRAMES[key]


def sheet(path: Path, bg: Path | None) -> None:
    W, H = 1600, 760
    base = Image.open(bg).convert("RGBA").resize((W, H)) if bg and bg.exists() else Image.new("RGBA", (W, H), (60, 90, 50, 255))
    base.alpha_composite(Image.new("RGBA", (W, H), (0, 0, 0, 70)))
    d = ImageDraw.Draw(base)
    try:
        from PIL import ImageFont
        font = ImageFont.truetype(str(Path(__file__).resolve().parents[2] / "game/assets/fonts/Fredoka-SemiBold.ttf"), 40)
        small = ImageFont.truetype(str(Path(__file__).resolve().parents[2] / "game/assets/fonts/Fredoka-SemiBold.ttf"), 26)
    except Exception:
        font = small = None
    for i, st in enumerate(STYLES):
        x = 40 + i * 390
        d.rounded_rectangle([x, 30, x + 360, 730], radius=24, fill=(30, 20, 12, 200), outline=(240, 200, 110, 255), width=3)
        d.text((x + 180, 75), f"{i + 1}. {STYLES[st][5]}", fill=(255, 226, 140), font=small, anchor="mm")
        big, _ = draw_hand(st, 256)
        base.alpha_composite(big, (x + 52, 120))
        for j, sz in enumerate((32, 48, 64)):
            im, _ = draw_hand(st, sz)
            base.alpha_composite(im, (x + 40 + j * 100, 470 + (64 - sz)))
            d.text((x + 40 + j * 100 + sz / 2, 560), f"{sz}px", fill=(220, 200, 170), font=small, anchor="mm")
        im, _ = draw_hand(st, 64, bright=True)
        base.alpha_composite(im, (x + 150, 610))
        d.text((x + 120, 642), "survol", fill=(220, 200, 170), font=small, anchor="rm")
    base.convert("RGB").save(path)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--sheet", type=Path, required=True)
    ap.add_argument("--bg", type=Path)
    a = ap.parse_args()
    sheet(a.sheet, a.bg)
    print("planche ->", a.sheet)
