"""Items dropped by mini-bosses (EX-162): the client's real equipment, with tower-defense bonuses derived
from their actual characteristics. Writes game/data/items.json and renders the icons
(clips/items/<type>/<gfx>.swf) to game/assets/gen/icons/items/<id>.png.

Characteristic codes of items.json "ef" (deduced from the client's own items, see DESIGN_DECISIONS D63):
c1 PA, c10 Force, c11 Vitalité, c12 Sagesse, c13 Chance, c14 Agilité, c15 Intelligence, c17 % dommages,
c18 coups critiques, c19 portée, c23 PM, c26 invocations, c33-c37 % résistance (terre, feu, eau, air, neutre),
c48 prospection, c49 soins, c50 renvoi de dommages, c80 dommages.
Usage: python items.py"""
from __future__ import annotations

import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "swf"))
sys.path.insert(0, str(ROOT / "tools" / "build"))
import build_assets as B  # noqa: E402

LANG = ROOT / "extract" / "lang" / "json"
# hats and cloaks are left out: the tower already wears a whole outfit (player request)
SLOTS = {1: "Amulette", 9: "Anneau", 10: "Ceinture", 11: "Bottes"}


def td_bonus(ef: dict) -> dict:
    """Client characteristics -> tower bonuses (all additive, per item)."""
    b = {}
    g = lambda k: float(ef.get(k, 0))
    for code, el in (("c10", "terre"), ("c15", "feu"), ("c13", "eau"), ("c14", "air")):
        if g(code):
            b["dmg_" + el] = round(g(code) * 0.5)        # 1 point ~ +1 % in Dofus; halved for the tower scale
    if g("c10"):
        b["dmg_neutre"] = round(g("c10") * 0.5)           # Force also boosts neutral damage
    if g("c17"):
        b["dmg_pct"] = round(g("c17") * 0.5)
    if g("c80"):
        b["dmg_flat"] = int(g("c80") * 2)
    if g("c1"):
        b["rate_pct"] = int(g("c1") * 15)
    if g("c23"):
        b["rate_pct"] = b.get("rate_pct", 0) + int(g("c23") * 8)
    if g("c19"):
        b["range"] = int(g("c19") * 35)
    if g("c18"):
        b["crit"] = int(g("c18"))
    if g("c48"):
        b["kamas_pct"] = int(g("c48") * 1.5)
    if g("c12"):
        b["cooldown_pct"] = round(g("c12") * 0.4)
    # Vitalité, soins and résistances only help the summons: they count only on an item with no other
    # bonus (EX-327: most items were summon items; the towers' own stats come first)
    combat = bool(b)
    if g("c26"):
        b["summons"] = int(g("c26"))
    if g("c50"):
        b["reflect_pct"] = int(g("c50") * 5)
    if not combat:
        if g("c11"):
            b["summon_hp_pct"] = round(g("c11") * 0.6)
        if g("c49"):
            b["summon_regen"] = int(g("c49"))
        res = sum(g(c) for c in ("c33", "c34", "c35", "c36", "c37"))
        if res:
            b["summon_res"] = int(res)
    # a bonus that rounds to nothing (+1 Force -> 0 %) is not one: "+0 % dégâts" was shown on two items
    return {k: v for k, v in b.items() if v}


COMBAT = ("dmg_terre", "dmg_feu", "dmg_eau", "dmg_air", "dmg_neutre", "dmg_pct", "dmg_flat", "rate_pct", "range", "crit")
EXTRA = 60          ## client items added as loot of any map (EX-327): no monster of the game drops them
EXTRA_MAX_LEVEL = 120


def job_icon(args):
    """Item icons are drawn inside the movie's stage (frame rect, 550x400 px), not around the origin:
    render that whole stage, then crop to the drawing."""
    src, out = args
    from PIL import Image
    s = B.get_swf(src)
    lib = B.R.Library()
    lib.add(s)
    x0, x1, y0, y1 = s.frame_rect
    w, h = (x1 - x0) / 20.0, (y1 - y0) / 20.0
    k = 6.0
    ra = B.R.render_symbol(lib, (s, 0), None, scale=k, canvas_size=(int(w * k) + 4, int(h * k) + 4),
                           origin=(int(-x0 / 20.0 * k) + 2, int(-y0 / 20.0 * k) + 2), max_frames=1, supersample=2)
    fr, _, _ = B.R.crop_frames(ra.frames, ra.origin, pad=2)
    im = Image.fromarray(fr[0], "RGBA")
    im.thumbnail((128, 128), Image.LANCZOS)
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    im.save(out)
    return out


def main():
    I = json.loads((LANG / "items.json").read_text(encoding="utf-8"))["I"]["u"]
    mons = B.jload(B.DATA / "monsters.json")["monsters"]
    by_dofus = {}
    for key, m in mons.items():
        by_dofus.setdefault(int(m["dofus"]), []).append(key)
    # also the client's other grades of the same monster (Tofu 43/98, Sanglier 40/104...)
    M = json.loads((LANG / "monsters.json").read_text(encoding="utf-8"))["M"]
    names = {m["name"]: key for key, m in mons.items()}
    for mid, mv in M.items():
        if mv.get("n") in names:
            by_dofus.setdefault(int(mid), []).append(names[mv["n"]])
    items, jobs = {}, []
    extra, extras = [], {}
    for iid, it in I.items():
        if not isinstance(it, dict) or it.get("t") not in SLOTS or not it.get("ef"):
            continue
        droppers = sorted({k for d in it.get("drop", []) for k in by_dofus.get(int(d), [])})
        bonus = td_bonus(it["ef"])
        if not bonus:
            continue
        if not droppers:
            # loot of any map: kept when it brings at least two of the towers' own stats
            if int(it.get("l", 1)) <= EXTRA_MAX_LEVEL and sum(1 for k in COMBAT if k in bonus) >= 2:
                extra.append(iid)
                extras[iid] = (it, bonus)
            continue
        src = B.CLIPS / "items" / str(it["t"]) / f"{it['g']}.swf"
        if not src.exists():
            continue
        items[iid] = {"name": it["n"], "slot": SLOTS[it["t"]], "level": it.get("l", 1), "stats": it["ef"],
                      "bonus": bonus, "droppers": droppers, "desc": it.get("d", "")}
        jobs.append((str(src), str(B.GEN / "icons" / "items" / f"{iid}.png")))
    # an even spread over the levels: every k-th of the candidates sorted by level
    extra.sort(key=lambda i: (int(extras[i][0].get("l", 1)), int(i)))
    step = max(1.0, len(extra) / EXTRA)
    for n in range(min(EXTRA, len(extra))):
        iid = extra[int(n * step)]
        it, bonus = extras[iid]
        src = B.CLIPS / "items" / str(it["t"]) / f"{it['g']}.swf"
        if not src.exists():
            continue
        items[iid] = {"name": it["n"], "slot": SLOTS[it["t"]], "level": it.get("l", 1), "stats": it["ef"],
                      "bonus": bonus, "droppers": [], "desc": it.get("d", "")}
        jobs.append((str(src), str(B.GEN / "icons" / "items" / f"{iid}.png")))
    with ProcessPoolExecutor(8) as ex:
        list(ex.map(job_icon, jobs))
    out = {"_doc": "Objets du client lâchés par les mini-boss (EX-162). stats = caractéristiques d'origine (codes cNN, voir tools/build/items.py) ; bonus = traduction en défense de tours.",
           "items": items}
    (B.DATA / "items.json").write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    print(len(items), "objets")


if __name__ == "__main__":
    main()
