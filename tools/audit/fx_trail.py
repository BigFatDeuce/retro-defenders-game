"""Composite every Nth frame of one atlas animation at its registration point, to see a clip's trajectory.
The red dot is the clip origin (the caster's cell for spell clips).

Usage: python tools/audit/fx_trail.py <atlas.json> <anim> <out.png> [step]
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw


def main():
    atlas, anim, out = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
    step = int(sys.argv[4]) if len(sys.argv) > 4 else 3
    m = json.loads(atlas.read_text(encoding="utf-8"))
    pages = [Image.open(atlas.parent / p).convert("RGBA") for p in m["pages"]]
    frames = m["anims"][anim]["frames"]
    w, h, ox, oy = 1800, 1100, 300, 850
    canvas = Image.new("RGBA", (w, h), (60, 90, 50, 255))
    d = ImageDraw.Draw(canvas)
    d.ellipse([ox - 6, oy - 6, ox + 6, oy + 6], fill=(255, 0, 0, 255))
    for i in range(0, len(frames), step):
        f = frames[i]
        x, y, fw, fh = f["r"]
        if fw <= 1:
            continue
        im = pages[f["p"]].crop((x, y, x + fw, y + fh))
        px, py = ox - int(f["o"][0]), oy - int(f["o"][1])
        canvas.alpha_composite(im, (px, py))
        d.text((px, py - 12), str(i), fill=(255, 255, 0, 255))
    canvas.save(out)
    print(out, len(frames), "images")


if __name__ == "__main__":
    main()
