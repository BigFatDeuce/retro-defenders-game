"""Control sheet of the spell catalogue from the generated atlases: one row per spell used by the towers.
Columns: cast animation (3 frames) | each visual part (3 frames). Flags empty parts in red.

Usage: python tools/audit/spell_sheet.py <out.png> [class ...]
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
GEN = ROOT / "game" / "assets" / "gen"
sys.path.insert(0, str(ROOT / "tools" / "build"))
import build_assets as B  # noqa: E402

_pages = {}


def frame_img(atlas_path, anim, idx):
    meta = json.loads(atlas_path.read_text(encoding="utf-8"))
    a = meta["anims"].get(anim)
    if not a or not a["frames"]:
        return None
    f = a["frames"][min(idx, len(a["frames"]) - 1)]
    page = atlas_path.parent / meta["pages"][f["p"]]
    if page not in _pages:
        _pages[page] = Image.open(page).convert("RGBA")
    x, y, w, h = f["r"]
    return _pages[page].crop((x, y, x + w, y + h)), len(a["frames"])


def main():
    out = sys.argv[1]
    only = set(sys.argv[2:])
    cat = json.loads((B.DATA / "spell_catalog.json").read_text(encoding="utf-8"))["spells"]
    classes = json.loads((B.DATA / "classes.json").read_text(encoding="utf-8"))
    used = B.used_spell_ids()
    rows = []
    for key, ids in used.items():
        if only and key not in only:
            continue
        for sid in sorted(ids):
            rows.append((key, cat[str(sid)]))
    f = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 15)
    cw, ch = 150, 150
    im = Image.new("RGB", (330 + cw * 12, ch * len(rows)), (44, 48, 54))
    d = ImageDraw.Draw(im)
    for r, (key, e) in enumerate(rows):
        y = r * ch
        v = e["visual"]
        t = e.get("timing", {}).get("variants", {})
        d.text((6, y + 6), f"{e['class_name']} — {e['name']}\nsort {e['id']} · {v['raw']} · {v['kind']}\n"
                           f"lancement {e['cast'].get('anim')} (lâcher img {e['cast'].get('launch_frame')})\n"
                           f"clip {v['swf']} pièces {t.get('_parts')}", fill=(240, 225, 170), font=f)
        cells = []
        outfit = classes[key]["levels"][0]["outfit"]
        if e["cast"].get("anim"):
            ap = GEN / "characters" / f"{outfit}.json"
            for k in (0.2, 0.5, 0.85):
                res = frame_img(ap, e["cast"]["anim"] + "_R", int(k * 40)) if ap.exists() else None
                cells.append(("lanceur", res))
        if v.get("atlas"):
            ap = GEN / "fx" / f"{v['atlas']}.json"
            if ap.exists():
                meta = json.loads(ap.read_text(encoding="utf-8"))
                for anim, a in meta["anims"].items():
                    n = len(a["frames"])
                    for k in (0.15, 0.5, 0.85):
                        cells.append((anim, frame_img(ap, anim, int(k * n))))
        for c, (label, res) in enumerate(cells[:12]):
            x = 330 + c * cw
            d.rectangle([x, y + 2, x + cw - 4, y + ch - 4], fill=(60, 66, 74))
            if res is None:
                d.text((x + 4, y + 4), label + "\nABSENT", fill=(255, 90, 90), font=f)
                continue
            img, n = res
            if img.getbbox() is None:
                d.text((x + 4, y + 4), label + "\nVIDE", fill=(255, 90, 90), font=f)
                continue
            img = img.copy()
            img.thumbnail((cw - 10, ch - 26))
            im.paste(img, (x + (cw - img.width) // 2, y + ch - 6 - img.height), img)
            d.text((x + 4, y + 4), f"{label} ({n})", fill=(200, 200, 200), font=f)
    im.save(out)
    print(out, len(rows), "sorts")


if __name__ == "__main__":
    main()
