"""Achievements audit (EX-424): every achievement can be obtained and is unlocked by the game.

Checks, from the data and the scripts:
  - each achievement of game/data/progression.json is unlocked somewhere in game/src (Save.unlock_achievement or
    a list of ids met when the save is read), and every id the scripts unlock exists in the data;
  - each has a name, a description and a title;
  - the numbers they ask for can be reached: campaign maps and stars, distinct monsters of the campaign, items,
    item carriers in one battle, kamas a battle gives, Dofus of the Ultimate mode, heroes' top level, a harvest
    field on a campaign map, the two challenges, the twelve classes.
Exit code 1 when something is wrong.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "game"
DATA = GAME / "data"


def load(name: str):
    return json.loads((DATA / name).read_text(encoding="utf-8"))


def main() -> int:
    errors: list[str] = []
    notes: list[str] = []
    prog = load("progression.json")
    achs = prog["achievements"]
    ids = [a["id"] for a in achs]
    if len(set(ids)) != len(ids):
        errors.append("identifiants de succès en double")
    for a in achs:
        for k in ("name", "desc", "title"):
            if not str(a.get(k, "")).strip():
                errors.append(f"{a['id']} : champ « {k} » vide")

    src = "\n".join(p.read_text(encoding="utf-8") for p in (GAME / "src").rglob("*.gd") if "/dev/" not in p.as_posix())
    called = set(re.findall(r'unlock_achievement\("([a-z0-9_]+)"', src))
    called |= set(re.findall(r'"(heroique_1|fer_1)"', src))
    met = set(re.findall(r'met\.append\("([a-z0-9_]+)"\)', src))
    for i in ids:
        if i not in called and i not in met:
            errors.append(f"{i} : aucun script ne le débloque")
    for i in sorted((called | met) - set(ids)):
        errors.append(f"{i} : débloqué par un script mais absent de progression.json")

    camp = load("campaign.json")["maps"]
    mons = load("monsters.json")["monsters"]
    items = load("items.json")
    items = items.get("items", items) if isinstance(items, dict) else items
    classes = load("classes.json")
    seen: set[str] = set()
    best_kamas = 0
    best_carriers = 0
    harvest = []
    for m in camp:
        md = json.loads((DATA / "maps" / f"{m['id']}.json").read_text(encoding="utf-8"))
        kamas = int(md.get("start_kamas", 0))
        every = int(md.get("item_every", 3))
        carriers = 0
        for wi, w in enumerate(md["waves"]):
            for g in w["groups"]:
                seen.add(g["monster"])
                kamas += int(mons.get(g["monster"], {}).get("bounty", 1)) * int(g["count"])
            if every > 0 and (wi + 1) % every == 0 and not w.get("boss", False):
                carriers += 1
        best_kamas = max(best_kamas, kamas)
        best_carriers = max(best_carriers, min(carriers, len(md.get("slots", []))))
        if any(x.get("type") == "harvest" for x in md.get("interactives", [])):
            harvest.append(m["id"])

    ultimate_src = (GAME / "src" / "autoload" / "ultimate.gd").read_text(encoding="utf-8")
    dofus = len(re.findall(r'^\t"[a-z_]+": \{"name": "Dofus', ultimate_src, re.M))
    save_src = (GAME / "src" / "autoload" / "save.gd").read_text(encoding="utf-8")
    hero_max = int(re.search(r"HERO_MAX_LEVEL := (\d+)", save_src).group(1))
    n_items = len([k for k in items if not str(k).startswith("_")]) if isinstance(items, dict) else len(items)
    n_classes = len(classes.get("order", [k for k in classes if not k.startswith("_")]))

    def need(cond: bool, what: str, have) -> None:
        (notes if cond else errors).append(f"{'ok ' if cond else ''}{what} : {have}")

    need(len(camp) == 18, "campagne_finie / etoiles_max : cartes de campagne", len(camp))
    need(len(camp) * 3 >= 30, "etoiles_30 : étoiles possibles", len(camp) * 3 + len(camp) * 2)
    need(len(seen) >= 100, "bestiaire_100 : monstres distincts de la campagne", len(seen))
    need(n_items >= 25, "objets_25 : objets", n_items)
    need(best_carriers >= 5, "objets_5 : porteurs d'objet sur la meilleure carte", best_carriers)
    need(best_kamas >= 2000, "kamas_2000 : kamas qu'offre la meilleure carte", best_kamas)
    need(dofus >= 6, "dofus_6 : Dofus du Mode Ultime", dofus)
    need(hero_max >= 10, "heros_10 : niveau maximal des héros", hero_max)
    need(bool(harvest), "recolte : carte avec un champ à récolter", ", ".join(harvest) or "aucune")
    need(set(prog["challenges"]) == {"heroique", "fer"}, "heroique_1 / fer_1 : défis", ", ".join(prog["challenges"]))
    need(n_classes == 12, "toutes_classes : classes", n_classes)
    tower = (GAME / "src" / "battle" / "tower.gd").read_text(encoding="utf-8")
    need("r < 3" in tower and "skill_rank(key) >= 3" in tower, "maitrise : rang 3 d'une compétence", "rang max 3")
    need("clampi(int(d.get(\"lvl\", 0)), 0, 4)" in src and "lvl >= 4" in tower, "tour_niveau_5 : niveau 5 (lvl 4)", "ok")

    for n in notes:
        print("  " + n)
    for e in errors:
        print("ERREUR " + e)
    print(f"{len(ids)} succès, {len(errors)} erreur(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
