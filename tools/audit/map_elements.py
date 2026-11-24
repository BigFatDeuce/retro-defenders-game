"""Contact sheet of every element a map composition uses (tiles rendered by compose_map in gen/decor).
Each cell: symbol id, frame, native size; the red cross is the registration point (where the element is placed).

Usage: python tools/audit/map_elements.py <map_id> <out.png>
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
GEN = ROOT / "game" / "assets" / "gen"


def used_symbols(c):
    out = {}
    for k in ("path", "splotches", "tufts", "details"):
        for s in c.get(k, []):
            out.setdefault((s, 0), k)
    for k, v in c.get("fringe", {}).items():
        out.setdefault((v, 0), "fringe")
    for k, v in c.get("scatter", {}).items():
        for s in v:
            out.setdefault((s, 0), k)
    for d in c.get("decor", []):
        out.setdefault((d["t"], d.get("frame", 0)), "decor")
    return out


def main():
    map_id, out = sys.argv[1], sys.argv[2]
    m = json.loads((ROOT / "game" / "data" / "maps" / f"{map_id}.json").read_text(encoding="utf-8"))
    syms = used_symbols(m["compose"])
    f = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 16)
    cw, ch, cols = 300, 300, 6
    rows = (len(syms) + cols - 1) // cols
    sheet = Image.new("RGB", (cw * cols, ch * rows), (40, 44, 50))
    d = ImageDraw.Draw(sheet)
    for i, ((s, fr), cat) in enumerate(sorted(syms.items(), key=lambda kv: (kv[1], kv[0]))):
        x, y = (i % cols) * cw, (i // cols) * ch
        d.rectangle([x + 2, y + 2, x + cw - 3, y + ch - 3], fill=(92, 120, 70))
        p = GEN / "decor" / f"{s}@{fr}.png"
        meta = GEN / "decor" / f"{s}@{fr}.json"
        if p.exists():
            im = Image.open(p).convert("RGBA")
            o = json.loads(meta.read_text())["o"] if meta.exists() else [im.width / 2, im.height]
            k = min((cw - 20) / im.width, (ch - 50) / im.height, 1.0)
            t = im.resize((max(1, int(im.width * k)), max(1, int(im.height * k))))
            px, py = x + (cw - t.width) // 2, y + 40 + (ch - 50 - t.height) // 2
            sheet.paste(t, (px, py), t)
            ox, oy = px + o[0] * k, py + o[1] * k
            d.line([ox - 8, oy, ox + 8, oy], fill=(255, 0, 0), width=2)
            d.line([ox, oy - 8, ox, oy + 8], fill=(255, 0, 0), width=2)
            info = f"{im.width}x{im.height}"
        else:
            info = "ABSENT"
        d.text((x + 6, y + 4), f"{s}@{fr}  [{cat}]\n{info}", fill=(255, 240, 180), font=f)
    sheet.save(out)
    print(out, len(syms), "éléments")


if __name__ == "__main__":
    main()
