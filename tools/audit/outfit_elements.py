"""Contrôle : chaque voie d'une classe porte une panoplie de son élément (EX-269, D98).

L'élément d'une panoplie est lu dans les données du client : somme des bonus de caractéristique de ses objets et
de son bonus complet (Force -> Terre, Intelligence -> Feu, Chance -> Eau, Agilité -> Air), l'élément le plus
fort l'emporte. La coiffe et la cape de chaque tenue de voie (niveaux 4 et 5, tenues *_3X / *_4X) doivent venir
d'une panoplie de l'élément de la voie ; une voie Neutre se joue en Force, donc en Terre. Les tenues des niveaux
1 à 3, communes aux deux voies, ne sont pas contrôlées.

    python tools/audit/outfit_elements.py          code de sortie 1 si une voie porte une panoplie d'un autre élément
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LANG = ROOT / "extract" / "lang" / "json"
DATA = ROOT / "game" / "data"
STAT_EL = {0x76: "terre", 0x7E: "feu", 0x7B: "eau", 0x77: "air"}


def parse(effects: str, acc: dict) -> None:
    for part in effects.split(","):
        f = part.split("#")
        if len(f) < 2 or not f[0]:
            continue
        eid = int(f[0], 16)
        if eid in STAT_EL:
            a = int(f[1], 16) if f[1] else 0
            b = int(f[2], 16) if len(f) > 2 and f[2] else 0
            acc[STAT_EL[eid]] = acc.get(STAT_EL[eid], 0) + max(a, b)


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    sets = json.loads((LANG / "itemsets.json").read_text(encoding="utf-8"))["IS"]
    stats = json.loads((LANG / "itemstats.json").read_text(encoding="utf-8"))["ISTA"]
    items = json.loads((LANG / "items.json").read_text(encoding="utf-8"))["I"]["u"]
    outfits = json.loads((DATA / "outfits.json").read_text(encoding="utf-8"))["outfits"]
    classes = json.loads((DATA / "classes.json").read_text(encoding="utf-8"))
    item_set = {str(i): sid for sid, s in sets.items() for i in s["i"]}
    set_el = {}
    for sid, s in sets.items():
        acc = {}
        for i in s["i"]:
            if i < len(stats) and isinstance(stats[i], str):
                parse(stats[i], acc)
        if s.get("b"):
            parse(s["b"][max(s["b"], key=lambda k: int(k[1:]))], acc)
        set_el[sid] = max(acc, key=acc.get) if acc else None
    gfx_items = {}
    for iid, u in items.items():
        if u.get("t") in (16, 17):
            gfx_items.setdefault(f"{u['t']}_{u.get('g')}", []).append(iid)
    bad = 0
    for ck, c in classes.items():
        if not isinstance(c, dict) or "branches" not in c:
            continue
        for b in "AB":
            br = c["branches"][b]
            want = "terre" if br.get("element") == "neutre" else br.get("element")
            for lv in br["levels"]:
                o = outfits[lv["outfit"]]
                for slot in ("hat", "cape"):
                    sids = {item_set[i] for i in gfx_items.get(o.get(slot), []) if i in item_set}
                    els = {set_el[s] for s in sids}
                    ok = want in els
                    bad += 0 if ok else 1
                    names = ", ".join(sets[s]["n"] for s in sids) or "objet hors panoplie"
                    if not ok:
                        print(f"ÉCHEC {lv['outfit']:8s} voie {br['name']} ({br['element']}) : {slot} de {names} ({', '.join(e or '?' for e in els)})")
    print(f"panoplies des voies : {'toutes de leur élément' if bad == 0 else str(bad) + ' pièce(s) d’un autre élément'}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
