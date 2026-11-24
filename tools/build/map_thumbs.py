"""Thumbnails of the map grounds for the Campaign page (EX-355, D130).

The page showed each map as a 290x162 picture by loading its whole ground (up to 7104x3936, lossless, with
mipmaps): eighteen of them made the main menu take 4.4 s to build, at start-up and every time a battle was left.
Here each ground (game/assets/gen/maps/<id>.png) is cut the way the page shows it (centred, covering a 16:9
frame) and saved at 640x360 (sharp on a 4K screen) in game/assets/gen/map_thumbs/<id>.png, without metadata.

    python tools/build/map_thumbs.py          (only the missing or outdated ones)
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "game" / "assets" / "gen" / "maps"
OUT = ROOT / "game" / "assets" / "gen" / "map_thumbs"
SIZE = (640, 360)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    made = 0
    for src in sorted(SRC.glob("*.png")):
        dst = OUT / src.name
        if dst.exists() and dst.stat().st_mtime >= src.stat().st_mtime:
            continue
        im = Image.open(src).convert("RGB")
        k = max(SIZE[0] / im.width, SIZE[1] / im.height)  # cover, like STRETCH_KEEP_ASPECT_COVERED
        w, h = round(im.width * k), round(im.height * k)
        im = im.resize((w, h), Image.LANCZOS)
        x, y = (w - SIZE[0]) // 2, (h - SIZE[1]) // 2
        thumb = Image.new("RGB", SIZE)
        thumb.paste(im.crop((x, y, x + SIZE[0], y + SIZE[1])))
        thumb.save(dst, optimize=True)
        made += 1
    print(f"{made} vignette(s) de carte dans {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
