"""Assemble the preview tool's autoshots (--preview --shots=DIR) into one review sheet per class.
Rows: spells; columns: 1_lancer, 2_lacher, 3_vol, 4_impact (cropped around the scene).

Usage: python tools/audit/spellseq_sheet.py <shots_dir> <out_dir>
"""
import json
import sys
from collections import defaultdict
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
STEPS = ["1_lancer", "2_lacher", "3_vol", "4_impact"]


def main():
    shots, out = Path(sys.argv[1]), Path(sys.argv[2])
    cat = json.loads((ROOT / "game" / "data" / "spell_catalog.json").read_text(encoding="utf-8"))["spells"]
    rows = defaultdict(list)
    for p in sorted(shots.glob("*_1_lancer.png")):
        cls, sid = p.stem.split("_")[:2]
        rows[cls].append(str(int(float(sid))))
    font = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 18)
    for cls, sids in rows.items():
        cw, ch, lw = 520, 380, 260
        sheet = Image.new("RGB", (lw + cw * 4, ch * len(sids)), (30, 33, 38))
        d = ImageDraw.Draw(sheet)
        for r, sid in enumerate(sids):
            e = cat.get(sid, {})
            v = e.get("visual", {})
            d.text((8, r * ch + 8), f"{e.get('name')}\nsort {sid}\n{e.get('cast', {}).get('anim')} · {v.get('kind')}\n"
                                    f"clip {v.get('swf')}\nlâcher img {e.get('cast', {}).get('launch_frame')}",
                   fill=(240, 225, 170), font=font)
            for c, st in enumerate(STEPS):
                f = next(shots.glob(f"{cls}_{sid}*_{st}.png"), None)
                if f is None:
                    continue
                im = Image.open(f).convert("RGB")
                w, h = im.size
                im = im.crop((int(w * 0.33), int(h * 0.25), int(w * 0.75), int(h * 0.85)))  # caster + target area
                im.thumbnail((cw - 6, ch - 6))
                sheet.paste(im, (lw + c * cw, r * ch))
        dst = out / f"spellseq_{cls}.png"
        sheet.save(dst)
        print(dst, len(sids))


if __name__ == "__main__":
    main()
