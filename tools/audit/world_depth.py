"""Contrôle de l'ordre d'affichage du décor (EX-272, D99).

Les éléments peints dans le sol sont toujours dessinés sous les sprites du monde trié en profondeur (occultants,
objets des éléments interactifs, acteurs). Un élément peint qui se tient plus bas à l'écran (donc plus près) qu'un
sprite du monde et dont l'image le recouvre serait dessiné derrière lui : c'est l'autel de Qu'Tan devant la statue.
compose_map.py fait passer ces éléments dans le monde ; ce contrôle relit l'inventaire de chaque carte composée
(audit/maps/<carte>_inventaire.json) et signale ceux qui restent peints.

    python tools/audit/world_depth.py [cartes…]     code de sortie 1 si une carte doit être recomposée
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "build"))
from compose_map import interactive_position  # noqa: E402

GEN = ROOT / "game" / "assets" / "gen" / "decor"
D = 1.5


def overlap(a, b, k=0.12):
    wa, ha = (a[2] - a[0]) * k, (a[3] - a[1]) * k
    return a[0] + wa < b[2] and b[0] < a[2] - wa and a[1] + ha < b[3] and b[1] < a[3] - ha


def world_boxes(m: dict, inv: dict) -> list:
    out = [(e["boite"], e["y"], e["id"]) for e in inv["elements"] if e["calque"] == "monde (occultant)"]
    for it in m.get("interactives", []):
        pos = interactive_position(m, it)
        if "decor" not in it or pos is None or not (GEN / f"{it['decor']}@0.json").exists():
            continue
        o = json.loads((GEN / f"{it['decor']}@0.json").read_text(encoding="utf-8"))["o"]
        from PIL import Image
        with Image.open(GEN / f"{it['decor']}@0.png") as im:
            w, h = im.size
        k = float(it.get("decor_scale", 1.0)) / D
        x, y = pos
        out.append(((x - o[0] * k, y - o[1] * k, x + (w - o[0]) * k, y + (h - o[1]) * k), y, f"interactif {it.get('id')}"))
    return out


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    ids = sys.argv[1:] or sorted(p.stem for p in (ROOT / "game" / "data" / "maps").glob("*.json"))
    bad = []
    for mid in ids:
        ip = ROOT / "audit" / "maps" / f"{mid}_inventaire.json"
        if not ip.exists():
            continue
        m = json.loads((ROOT / "game" / "data" / "maps" / f"{mid}.json").read_text(encoding="utf-8"))
        inv = json.loads(ip.read_text(encoding="utf-8"))
        world = world_boxes(m, inv)
        for e in inv["elements"]:
            if e["calque"] != 5 or e["categorie"] in ("cliff", "lip") or e.get("moitie"):
                continue
            for box, y, name in world:
                if e["y"] > y and overlap(e["boite"], box):
                    bad.append(mid)
                    print(f"{mid}: {e['id']} ({e['x']:.0f},{e['y']:.0f}) peint mais devant {name} : dessiné derrière")
                    break
    print("ordre du décor :", "juste sur toutes les cartes" if not bad else "à recomposer : " + ", ".join(sorted(set(bad))))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
