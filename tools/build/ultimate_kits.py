"""Terrains du Mode Ultime (EX-233, D80).

Les cartes du Mode Ultime sont tracées en jeu à partir d'une graine : il n'existe donc pas de fond peint
par carte. Cet outil fabrique, pour chaque biome de game/data/ultimate.json, ce que le jeu assemble ensuite :

  assets/gen/ultimate/<biome>_ground.png  le sol nu du biome (peinture du client passe-bas, teinte de zone,
                                          matière vectorielle de texture_ground), sans route ni décor, à la
                                          taille du plus grand champ de bataille + marges ;
  assets/gen/ultimate/<biome>_road.png    une dalle de route (terre du client + grain), répétée en miroir par
                                          le shader de route du jeu (game/src/ultimate/ultimate_terrain.gd) ;
  assets/gen/decor/<tuile>@0.png (+ .json) toutes les tuiles de décor du biome (arbres, buissons, rochers,
                                          détails, bordures), rendues par compose_map.job_tile.

Ce sont exactement les fonctions du compositeur de cartes (compose_map.py) : mêmes peintures, même densité,
même matière ; seule la découpe de la route par cellule isométrique est faite en jeu.

Usage : python tools/build/ultimate_kits.py [biome ...] [--workers 8] [--force]
"""
import json
import random
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_assets as B  # noqa: E402
import compose_map as C  # noqa: E402

OUT = B.GEN / "ultimate"
FRINGE = ("o1_86", "o1_87")


def bake_ground(name: str, bake: dict, field) -> Path:
    C.set_field(*field)
    D = C.D
    W, H = int((C.FULL[2] - C.FULL[0]) * D), int((C.FULL[3] - C.FULL[1]) * D)
    rng = random.Random("sol-" + name)
    none = Image.new("L", (W, H), 0)
    if bake.get("sand"):
        # beach: the pale sand painting (as on the Calanques and the Plage de Corail), light and shade only
        canvas = C.low_pass(C.render_background(bake["sand"], W, H), 48 * D)
        out = C.texture_ground(canvas, none, [], rng, 0, 0, grass_mask=none, road_grain=False)
    else:
        canvas = C.render_background(bake["background"], W, H, bake.get("background_exclude", []))
        canvas = C.low_pass(canvas, 48 * D)
        if bake.get("grass_tint"):
            ga = np.asarray(canvas.convert("RGBA"), dtype=np.float32)
            ga[:, :, :3] *= np.array(bake["grass_tint"], dtype=np.float32)
            canvas = Image.fromarray(np.clip(ga, 0, 255).astype(np.uint8), "RGBA")
        out = C.texture_ground(canvas, none, [], rng, 0, 0)
    path = OUT / f"{name}_ground.png"
    out.convert("RGB").save(path)
    return path


def bake_road(name: str, bake: dict, size) -> Path:
    D = C.D
    W, H = size
    rng = random.Random("route-" + name)
    dirt = C.low_pass(C.render_background(bake["road_fill"], W, H), 40 * D)
    full = Image.new("L", (W, H), 255)
    # road grain everywhere (specks, pebbles, light and shade); no ruts: the tile is not tied to a path
    out = C.texture_ground(dirt, full, [], rng, 0, 0)
    path = OUT / f"{name}_road.png"
    out.convert("RGB").save(path)
    return path


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    workers = 8
    if "--workers" in sys.argv:
        workers = int(sys.argv[sys.argv.index("--workers") + 1])
        args = [a for a in args if a != str(workers)]
    force = "--force" in sys.argv
    data = json.loads((B.DATA / "ultimate.json").read_text(encoding="utf-8"))
    OUT.mkdir(parents=True, exist_ok=True)
    tiles = set(FRINGE)
    for name, biome in data["biomes"].items():
        for cat in biome["decor"].values():
            tiles.update(cat["tiles"])
    with ProcessPoolExecutor(workers) as ex:
        metas = list(ex.map(C.job_tile, [(t, 0) for t in sorted(tiles)]))
    print(f"{len(metas)} tuiles de décor prêtes")
    for name, biome in data["biomes"].items():
        if args and name not in args:
            continue
        g, r = OUT / f"{name}_ground.png", OUT / f"{name}_road.png"
        if force or not g.exists():
            g = bake_ground(name, biome["bake"], data["ground_field"])
        if force or not r.exists():
            r = bake_road(name, biome["bake"], data["road_tile"])
        print(f"{name}: {g.name} {Image.open(g).size}, {r.name} {Image.open(r).size}")


if __name__ == "__main__":
    main()
