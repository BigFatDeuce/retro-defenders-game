"""Icônes des Dofus du mode Ultime (EX-319) : rendues depuis les clips du client (clips/items/23/<gfx>.swf),
même méthode que les objets (items.py). Écrit game/assets/gen/icons/dofus/<clé>.png.

Usage : python tools/build/dofus_icons.py
"""
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import items as IT  # noqa: E402

B = IT.B
# clé du jeu -> nom dans le client (lang items.json, type 23)
DOFUS = {
    "emeraude": "Dofus Emeraude", "pourpre": "Dofus Pourpre", "turquoise": "Dofus Turquoise", "ocre": "Dofus Ocre",
    "ivoire": "Dofus Ivoire", "ebene": "Dofus Ebène", "vulbis": "Dofus Vulbis", "tachete": "Dofus Tacheté",
    "kaliptus": "Dofus Kaliptus", "cawotte": "Dofus Cawotte", "dofawa": "Dofawa", "jyfus": "Jyfus",
}


def main():
    I = json.loads((IT.LANG / "items.json").read_text(encoding="utf-8"))["I"]["u"]
    by_name = {it["n"]: it for it in I.values() if isinstance(it, dict) and it.get("t") == 23}
    jobs = []
    for key, name in DOFUS.items():
        it = by_name[name]
        src = B.CLIPS / "items" / "23" / f"{it['g']}.swf"
        jobs.append((str(src), str(B.GEN / "icons" / "dofus" / f"{key}.png")))
    with ProcessPoolExecutor(8) as ex:
        for out in ex.map(IT.job_icon, jobs):
            print(out)


if __name__ == "__main__":
    main()
