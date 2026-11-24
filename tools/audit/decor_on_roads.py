"""Contrôle : aucun élément de décor debout (occulteur) n'a le pied sur une route.

Usage : python tools/audit/decor_on_roads.py [--fix] [carte…]
--fix retire de la carte les occulteurs fautifs (et leurs entrées `compose.decor` / `obstacles`),
sans recomposer le fond : ces éléments sont des sprites du monde, pas de la peinture.
"""
import json
import math
import os
import sys

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
MAPS = os.path.join(ROOT, "game", "data", "maps")


def seg_d(px, py, a, b):
    (x0, y0), (x1, y1) = a[:2], b[:2]
    L = (x1 - x0) ** 2 + (y1 - y0) ** 2 or 1.0
    t = max(0.0, min(1.0, ((px - x0) * (x1 - x0) + (py - y0) * (y1 - y0)) / L))
    return math.hypot(px - x0 - t * (x1 - x0), py - y0 - t * (y1 - y0))


def foot_points(o, density):
    """Points du pied : le quart bas de son image, sur 60 % de sa largeur (origine et taille en pixels du fond)."""
    ox, oy = o.get("o", [0, 0])
    w, h = o.get("size", [0, 0])
    left, top = o["x"] - ox / density, o["y"] - oy / density
    w, h = w / density, h / density
    pts = [(o["x"], o["y"])]
    for fx in (0.2, 0.35, 0.5, 0.65, 0.8):
        for fy in (0.8, 0.9, 0.98):
            pts.append((left + w * fx, top + h * fy))
    return pts


def offenders(m):
    segs = [(a, b) for p in m.get("paths", []) for a, b in zip(p["points"], p["points"][1:])]
    half = float(m.get("compose", {}).get("road_half", 70)) * 0.85
    dens = float(m.get("background_density", 1.5))
    fw, fh = m.get("field", [2560, 1440])
    out = []
    for o in m.get("occluders", []) + m.get("extra_decor", []):
        # hors du champ de bataille (entrées et sorties des routes), le décor de bordure n'est pas vu
        pts = [(x, y) for (x, y) in foot_points(o, dens) if 0 <= x <= fw and 0 <= y <= fh]
        if not pts:
            continue
        d = min(seg_d(x, y, a, b) for (x, y) in pts for a, b in segs)
        if d < half:
            out.append((o, d))
    return out


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    fix = "--fix" in sys.argv
    names = args or sorted(f[:-5] for f in os.listdir(MAPS) if f.endswith(".json"))
    bad = 0
    for name in names:
        p = os.path.join(MAPS, name + ".json")
        raw = open(p, "rb").read().decode("utf-8")
        m = json.loads(raw)
        off = offenders(m)
        for o, d in off:
            print(f"{name}: {o['t']} en ({o['x']}, {o['y']}) a le pied sur une route (à {d:.0f} px de l'axe)")
        bad += len(off)
        if fix and off:
            gone = [o for o, _ in off]
            keys = {(o["t"], round(o["x"]), round(o["y"])) for o in gone}
            m["occluders"] = [o for o in m.get("occluders", []) if o not in gone]
            if "extra_decor" in m:
                m["extra_decor"] = [o for o in m["extra_decor"] if o not in gone]
            dec = m.get("compose", {}).get("decor")
            if dec is not None:
                m["compose"]["decor"] = [d for d in dec if (d["t"], round(d["x"]), round(d["y"])) not in keys]
            bases = {(round(o["x"]), round(o["y"])) for o in gone}
            m["obstacles"] = [b for b in m.get("obstacles", [])
                              if not any(b[4] == y and b[0] <= x <= b[2] for x, y in bases)]
            out = json.dumps(m, ensure_ascii=False, indent=1)
            open(p, "wb").write((out.replace("\n", "\r\n") if "\r\n" in raw else out).encode("utf-8"))
            print(f"{name}: {len(gone)} éléments retirés")
    print("OK" if bad == 0 else f"{bad} éléments sur une route")
    return 0 if bad == 0 or fix else 1


if __name__ == "__main__":
    sys.exit(main())
