"""Contrôle automatique des animations de lancer de sort (EX-225).

Pour chaque classe, chaque niveau (tronc et branches A/B) et chaque sort que la tour peut lancer à ce
niveau, vérifie que :
  1. le sort a une entrée dans le catalogue du client (data/spell_catalog.json) avec une animation de lanceur ;
  2. cette animation existe réellement dans l'atlas de la tenue portée à ce niveau, dans les deux jeux de
     sprites (4K et 1x) — sinon la tour resterait figée dans sa pose d'attente pendant le sort ;
  3. l'animation n'est jamais la pose d'attente (« static »), la marche ou l'animation de coup reçu ;
  4. un sort à distance n'utilise l'animation de corps à corps (anim0) que si le client lui-même la désigne
     (champ cast.source du catalogue, tiré des données du client).

Usage : python tools/audit/cast_anims.py [--verbose]
Code de sortie : 0 si tout est conforme, 1 sinon.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "game"
DATA = ROOT / "data"
GEN = ROOT / "assets" / "gen"
FORBIDDEN = ("static", "walk", "run", "hit", "die", "bonus")


def load(name):
    return json.loads((DATA / name).read_text(encoding="utf-8"))


def main():
    verbose = "--verbose" in sys.argv
    classes = load("classes.json")
    spells = load("spells.json")["spells"]
    catalog = load("spell_catalog.json")["spells"]
    atlases = {}

    def anims(kind, outfit):
        key = (kind, outfit)
        if key not in atlases:
            p = GEN / kind / f"{outfit}.json"
            atlases[key] = set(json.loads(p.read_text(encoding="utf-8"))["anims"]) if p.exists() else None
        return atlases[key]

    errors, notes, checked = [], [], 0
    by_anim = {}
    for ck, c in classes.items():
        if ck.startswith("_"):
            continue
        levels = [("tronc", lv) for lv in c.get("levels", [])]
        for br in ("A", "B"):
            levels += [("branche " + br, lv) for lv in c.get("branches", {}).get(br, {}).get("levels", [])]
        for where, lv in levels:
            outfit = str(lv.get("outfit", ""))
            for sk in [lv.get("attack", "")] + list(lv.get("spells", [])):
                if not sk:
                    continue
                sp = spells.get(sk)
                tag = f"{ck} {where} ({outfit}) · {sk}"
                if sp is None:
                    errors.append(f"{tag} : sort absent de spells.json")
                    continue
                if sp.get("kind") == "passive":
                    continue
                checked += 1
                entry = catalog.get(str(int(sp.get("dofus", -1))))
                if not entry:
                    errors.append(f"{tag} : pas d'entrée de catalogue (sort Dofus {sp.get('dofus')})")
                    continue
                cast = entry.get("cast", {})
                anim = str(cast.get("anim", ""))
                if not anim or not cast.get("exists"):
                    errors.append(f"{tag} : aucune animation de lanceur ({cast})")
                    continue
                # a held posture is the one exception: Karcham carries its target over the head ("static_C" is the
                # client's porter stance, kept for cast.hold seconds), it is not the idle pose
                if any(anim.startswith(f) for f in FORBIDDEN) and not (cast.get("hold") and anim != "static"):
                    errors.append(f"{tag} : animation sans rapport avec un sort ({anim})")
                by_anim.setdefault(anim, set()).add(sk)
                for kind in ("characters", "characters_1x"):
                    have = anims(kind, outfit)
                    if have is None:
                        errors.append(f"{tag} : atlas {kind}/{outfit} introuvable")
                    elif anim + "_R" not in have:
                        errors.append(f"{tag} : {anim}_R absent de {kind}/{outfit} (la tour resterait immobile)")
                    elif anim + "_L" not in have:
                        notes.append(f"{tag} : {anim}_L absent de {kind}/{outfit} (le dessin _R sert de repli)")
                if anim == "anim0" and sp.get("kind") not in ("melee",) and not str(cast.get("source", "")):
                    errors.append(f"{tag} : anim0 (corps à corps) sans justification du client")
    print(f"{checked} lancers contrôlés (classe × niveau × sort), {len(errors)} erreur(s), {len(notes)} remarque(s)")
    for anim in sorted(by_anim):
        print(f"  {anim:8s} {len(by_anim[anim]):3d} sort(s)" + (" : " + ", ".join(sorted(by_anim[anim])) if verbose else ""))
    for e in errors:
        print("ERREUR  " + e)
    if verbose:
        for n in notes:
            print("note    " + n)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
