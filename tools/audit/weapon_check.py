"""Check sheet: weapon melee animations per outfit + Iop hair with/without hat."""
import sys, json
from pathlib import Path
from concurrent.futures import ProcessPoolExecutor
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build"))
import build_assets as B
import render as R
from PIL import Image, ImageDraw, ImageFont

def strip(args):
    cls, oid, anim = args
    classes = B.jload(B.DATA / "classes.json"); outfits = B.jload(B.DATA / "outfits.json")
    app = B.outfit_appearance(classes[cls], outfits["outfits"][oid], outfits["element_palettes"])
    lib = B.sprite_library(classes[cls]["gfx"])
    ra = B.render_anim(lib, anim, app, 2.4, max_frames=60)
    fr, _, _ = R.crop_frames(ra.frames, ra.origin)
    n = len(fr)
    return oid, anim, [fr[min(n - 1, int(i * n / 6))] for i in range(6)], n

if __name__ == "__main__":
    outfits = B.jload(B.DATA / "outfits.json")["outfits"]
    jobs = [("iop", "iop_0", "staticR"), ("iop", "iop_1", "staticR"), ("iop", "iop_0", "staticL"), ("iop", "iop_1", "staticL")]
    seen = set()
    for cls, oid in B.class_outfits():
        wa = B.weapon_anim(outfits[oid].get("weapon"))
        w = outfits[oid].get("weapon")
        if wa and (cls, w) not in seen:
            seen.add((cls, w)); jobs.append((cls, oid, wa + "R"))
    jobs = [j for j in jobs if j[0] in sys.argv[1:] or not sys.argv[1:] or j[0] == "iop"]
    with ProcessPoolExecutor(14) as ex: res = list(ex.map(strip, jobs))
    f = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 15)
    cw, ch = 170, 200
    im = Image.new("RGB", (220 + cw * 6, ch * len(res)), (46, 50, 56)); d = ImageDraw.Draw(im)
    for r, (oid, anim, frs, n) in enumerate(res):
        w = outfits[oid].get("weapon") or ""
        d.text((8, r * ch + 10), f"{oid}\n{anim} ({n}f)\n{w}", fill=(240, 220, 160), font=f)
        for k, a in enumerate(frs):
            t = Image.fromarray(a, "RGBA"); t.thumbnail((cw - 10, ch - 10))
            im.paste(t, (220 + k * cw, r * ch + ch - 5 - t.height), t)
    out = B.ROOT / "audit" / "previews" / "weapons_and_hair.png"
    im.save(out); print(out)
