"""Dofus-style mouse cursor for the PC (EX-305): a golden arrow with a dark brown outline and a warm
highlight, drawn here (no client file), in three sizes for the screen's height; a brighter variant for
what can be clicked. Output: game/assets/gen/ui/cursor/{arrow,point}_<size>.png, size in SIZES (no metadata).
Also the four pointing hands of tools/build/cursor_hands.py (EX-330), chosen in the options:
game/assets/gen/ui/cursor/<style>_{arrow,point}_<size>.png, size in SIZES (the Tofu's white glove by default).
Click and drag (EX-425): <style>_press_<size>.png (and press_<size>.png for the arrow), the pointer pushed in while
the button is held (a little smaller around its hotspot, a touch darker), and <style>_grab_<size>.png, the closed
hand of a drag (the arrow style borrows the adventurer's glove)."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

from cursor_hands import STYLES, draw_hand

OUT = Path(__file__).resolve().parents[2] / "game" / "assets" / "gen" / "ui" / "cursor"
SS = 8  # supersampling
# arrow on a 32-unit grid, tip at (1,1)
ARROW = [(1, 1), (1, 25), (7, 19.5), (11.5, 29), (16, 27), (11.8, 17.8), (19.5, 17.8)]


def draw(size: int, bright: bool) -> Image.Image:
    k = size / 32 * SS
    big = Image.new("RGBA", (size * SS, size * SS), (0, 0, 0, 0))
    pts = [(x * k, y * k) for x, y in ARROW]
    # soft shadow
    sh = Image.new("RGBA", big.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).polygon([(x + 1.6 * k, y + 1.6 * k) for x, y in pts], fill=(0, 0, 0, 110))
    sh = sh.filter(ImageFilter.GaussianBlur(1.2 * k))
    big.alpha_composite(sh)
    grad = Image.new("RGBA", big.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    top, bot = ((255, 238, 160), (226, 152, 40)) if bright else ((246, 212, 116), (186, 112, 28))
    for y in range(big.size[1]):
        t = min(1.0, y / (28 * k))
        gd.line([(0, y), (big.size[0], y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bot)) + (255,))
    mask = Image.new("L", big.size, 0)
    ImageDraw.Draw(mask).polygon(pts, fill=255)
    big.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(big)
    # light along the left edge, then an even dark brown outline
    d.line([(pts[0][0] + 1.7 * k, pts[0][1] + 4 * k), (pts[1][0] + 1.7 * k, pts[1][1] - 5 * k)],
           fill=(255, 250, 225, 210), width=max(1, int(1.2 * k)))
    if bright:
        d.ellipse([pts[0][0] + 0.8 * k, pts[0][1] + 1.2 * k, pts[0][0] + 3.6 * k, pts[0][1] + 4 * k], fill=(255, 255, 240, 235))
    d.line(pts + [pts[0], pts[1]], fill=(52, 28, 10, 255), width=int(1.8 * k), joint="curve")
    return big.resize((size, size), Image.LANCZOS)


SIZES = (24, 32, 40, 48, 56, 64, 80, 96, 128)  # the cursor size option (EX-342) picks the nearest one


def pressed(img: Image.Image, hot) -> Image.Image:
    """The pointer pushed in: 86 % of its size around the hotspot (which stays put), a touch darker."""
    n = img.width
    k = 0.86
    small = ImageEnhance.Brightness(img).enhance(0.86).resize((round(n * k), round(n * k)), Image.LANCZOS)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.alpha_composite(small, (round(hot[0] * (1 - k)), round(hot[1] * (1 - k))))
    return out


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for size in SIZES:
        for name, bright in (("arrow", False), ("point", True)):
            img = draw(size, bright)
            img.save(OUT / f"{name}_{size}.png", optimize=True)
            if bright:
                pressed(img, (2 * size / 32, 2 * size / 32)).save(OUT / f"press_{size}.png", optimize=True)
            for style in STYLES:
                img, hot = draw_hand(style, size, bright)
                img.save(OUT / f"{style}_{name}_{size}.png", optimize=True)
                if bright:
                    pressed(img, hot).save(OUT / f"{style}_press_{size}.png", optimize=True)
                    draw_hand(style, size, True, grab=True)[0].save(OUT / f"{style}_grab_{size}.png", optimize=True)
    print("hotspot of the hands (fraction of the size):", tuple(round(v / size, 4) for v in hot))
    print("cursor ->", OUT)


if __name__ == "__main__":
    main()
