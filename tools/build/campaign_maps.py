"""Cartes 12 à 18 de la campagne : tracés, vagues calées sur le plan de difficulté, décor du client.

Usage : python tools/build/campaign_maps.py [--preview out.png] [carte…]
Écrit game/data/maps/<id>.json (à composer ensuite avec compose_map.py), règle les primes des monstres
de la carte sur le total prévu par le plan et marque la carte jouable dans campaign.json.

Tracés : une suite de segments sur les diagonales isométriques (NE, SE, SO, NO), longueurs en fractions
de la largeur du champ. Un chemin secondaire rejoint le principal à un coude et le suit jusqu'à la sortie.
Vagues : composition tirée du bestiaire de la zone (déblocage progressif, mini-boss, boss), effectifs mis à
l'échelle sur les PV effectifs visés par game/data/difficulty_plan.json (EX-241).
"""
import json
import math
import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "game" / "data"
GEN = ROOT / "game" / "assets" / "gen"
DIRS = {"NE": (1, -1), "SE": (1, 1), "SO": (-1, 1), "NO": (-1, -1)}
ALL_CLASSES = ["cra", "feca", "osamodas", "enutrof", "iop", "sram", "xelor", "ecaflip", "eniripsa", "sadida", "sacrieur", "pandawa"]


# ------------------------------------------------------------------ tracés
def trace(W, H, start, moves):
    """start = (u, v) en fractions du champ ; moves = [(direction, fraction de largeur)] ; la dernière
    longueur peut être None : le segment est alors prolongé jusqu'à 120 px hors du champ."""
    x, y = start[0] * W, start[1] * H
    pts = [[round(x), round(y)]]
    for d, f in moves:
        sx, sy = DIRS[d]
        if f is None:
            cands = []
            cands.append(((W + 120 - x) if sx > 0 else (x + 120)))
            cands.append(2 * ((H + 120 - y) if sy > 0 else (y + 120)))
            dx = min(cands)
        else:
            dx = f * W
        x, y = x + sx * dx, y + sy * dx / 2
        pts.append([round(x), round(y)])
    return pts


def entry(W, H, join, d):
    """Point d'entrée hors champ d'un chemin qui arrive sur `join` en allant dans la direction d."""
    sx, sy = DIRS[d]
    x, y = join
    # remonte la direction jusqu'à sortir du champ
    back = []
    back.append((x + 120) if sx > 0 else (W + 120 - x))
    back.append(2 * ((y + 120) if sy > 0 else (H + 120 - y)))
    dx = min(back)
    return [round(x - sx * dx), round(y - sy * dx / 2)]


def seg_d(px, py, a, b):
    (x0, y0), (x1, y1) = a[:2], b[:2]
    L = (x1 - x0) ** 2 + (y1 - y0) ** 2 or 1.0
    t = max(0.0, min(1.0, ((px - x0) * (x1 - x0) + (py - y0) * (y1 - y0)) / L))
    return math.hypot(px - x0 - t * (x1 - x0), py - y0 - t * (y1 - y0))


def build_paths(W, H, spec):
    main = trace(W, H, spec["start"], spec["moves"])
    paths = [{"id": spec["ids"][0], "width": 70, "points": main}]
    for pid, (join_i, d) in zip(spec["ids"][1:], spec.get("joins", [])):
        pts = [entry(W, H, main[join_i], d)] + [list(p) for p in main[join_i:]]
        paths.append({"id": pid, "width": 70, "points": pts})
    return paths


def check_paths(name, W, H, paths):
    """Coudes dans le champ, segments non voisins écartés d'au moins 330 px."""
    segs = []
    for p in paths:
        for a, b in zip(p["points"], p["points"][1:]):
            if (a, b) not in segs:
                segs.append((a, b))
    msgs = []
    for p in paths[:1]:
        for q in p["points"][1:-1]:
            if not (230 <= q[0] <= W - 230 and 250 <= q[1] <= H - 230):
                msgs.append(f"coude {q} près du bord")
    for i, (a, b) in enumerate(segs):
        for j, (c, d) in enumerate(segs):
            if j <= i or a in (c, d) or b in (c, d):
                continue
            for k in range(21):
                t = k / 20
                x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
                if not (0 <= x <= W and 0 <= y <= H):
                    continue
                dd = seg_d(x, y, c, d)
                if dd < 330:
                    msgs.append(f"segments {a}-{b} et {c}-{d} à {dd:.0f} px")
                    break
    total = sum(math.dist(a, b) for a, b in zip(paths[0]["points"], paths[0]["points"][1:]))
    print(f"{name}: chemin principal {total:.0f} px, {len(paths)} chemins", "; ".join(msgs) if msgs else "OK")
    return not msgs


# ------------------------------------------------------------------ vagues
def ehp(M, mid):
    v = M[mid]
    r = sum(v.get("res", [0] * 5)[:5]) / 5
    return v["hp"] / (1 - min(max(r, -50), 60) / 100)


def G(m, c, i, d, p):
    return {"monster": m, "count": c, "interval": i, "delay": d, "path": p}


ROLE = {  # effectif de base, intervalle, chemin préféré (0 principal, 1 secondaire)
    "swarm": (9, 0.55, 1), "fast": (6, 0.8, 1), "line": (4, 1.5, 0), "tank": (3, 2.0, 0), "support": (3, 1.8, 0),
    "runner": (2, 2.8, 0), "guard": (2, 3.0, 0),
}


def make_waves(spec, plan, M, paths, rng):
    n = plan["waves"]
    tg = plan["wave_ehp"]
    pids = [p["id"] for p in paths]
    best = spec["bestiary"]  # [(id, rôle, vague de déblocage en fraction)]
    mini, boss = spec["mini"], spec["boss"]
    waves = []
    mini_at = {round((n - 1) * f): c for f, c in ((0.36, 1), (0.56, 1), (0.74, 1), (0.9, 2))}
    for i in range(n - 1):
        prog = i / max(1, n - 2)
        avail = [b for b in best if b[2] <= prog + 1e-9]
        fresh = [b for b in avail if round(b[2] * (n - 2)) == i]
        k = 2 + (1 if prog > 0.3 else 0) + (1 if prog > 0.72 else 0)
        pick = list(fresh)
        pool = [b for b in avail if b not in pick]
        rng.shuffle(pool)
        # variété : pas deux fois de suite le même trio
        last = {g["monster"] for g in waves[-1]["groups"]} if waves else set()
        pool.sort(key=lambda b: b[0] in last)
        pick += pool[:max(0, k - len(pick))]
        groups = []
        delay = 0.0
        if i in mini_at and ehp(M, mini) * mini_at[i] <= tg[i] * 0.62:
            groups.append(G(mini, mini_at[i], 7, 0, pids[0]))
            delay = 4.0
        for (mid, role, _u) in pick:
            cnt, itv, pref = ROLE[role]
            pth = pids[0]
            if pref == 1 and len(pids) > 1 and (i + len(groups)) % 2 == 0:
                pth = pids[1 + (i // 2 + len(groups)) % (len(pids) - 1)]
            elif role in ("line", "support") and len(pids) > 2 and (i + len(groups)) % 3 == 0:
                pth = pids[2]
            groups.append(G(mid, cnt, round(max(0.4, itv * (1.0 - 0.25 * prog)), 2), round(delay, 1), pth))
            delay += 4.0
        waves.append({"groups": groups, "next_after": round(16 + i * 0.6)})
    # vague du boss : lui, puis une escorte de toute la zone
    esc = [b for b in best if b[1] in ("line", "tank", "support", "swarm")]
    rng.shuffle(esc)
    groups = [G(boss, 1, 1, 0, pids[0])]
    delay = 4.0
    for (mid, role, _u) in esc[:4]:
        cnt, itv, pref = ROLE[role]
        groups.append(G(mid, cnt, round(itv * 0.8, 2), delay, pids[1 + len(groups) % (len(pids) - 1)] if pref == 1 and len(pids) > 1 else pids[0]))
        delay += 4.5
    waves.append({"groups": groups, "boss": True})
    # mise à l'échelle sur les cibles du plan : boss, mini-boss, coureurs et gardiens gardent leur nombre
    fixed_ids = {mini, boss} | {b[0] for b in best if b[1] in ("runner", "guard")}
    for w, t in zip(waves, tg):
        fixed = sum(ehp(M, g["monster"]) * g["count"] for g in w["groups"] if g["monster"] in fixed_ids)
        free = sum(ehp(M, g["monster"]) * g["count"] for g in w["groups"] if g["monster"] not in fixed_ids)
        # les coureurs et gardiens ne dépassent pas la moitié de la vague
        while fixed > t * 0.5 and any(g["monster"] in fixed_ids and g["monster"] not in (mini, boss) and g["count"] > 1 for g in w["groups"]):
            for g in w["groups"]:
                if g["monster"] in fixed_ids and g["monster"] not in (mini, boss) and g["count"] > 1:
                    g["count"] -= 1
            fixed = sum(ehp(M, g["monster"]) * g["count"] for g in w["groups"] if g["monster"] in fixed_ids)
        if not w.get("boss") and fixed > t * 0.6:
            w["groups"] = [g for g in w["groups"] if g["monster"] not in fixed_ids or g["monster"] == mini]
            fixed = sum(ehp(M, g["monster"]) * g["count"] for g in w["groups"] if g["monster"] in fixed_ids)
        f = max(t - fixed, t * 0.25) / max(free, 1.0)
        for g in w["groups"]:
            if g["monster"] not in fixed_ids:
                g["count"] = max(1, round(g["count"] * f))
    raw = [sum(ehp(M, g["monster"]) * g["count"] for g in w["groups"]) for w in waves]
    hp_mult = round(sum(tg) / sum(raw), 2)
    return waves, hp_mult, raw


# ------------------------------------------------------------------ décor
class Decor:
    def __init__(self, W, H, paths, seed):
        self.W, self.H = W, H
        self.rng = random.Random(seed)
        self.segs = [(a, b) for p in paths for a, b in zip(p["points"], p["points"][1:])]
        self.items = []
        self.zones = []  # (x, y, rayon) gardés libres de semis (hameaux, monuments)

    def road(self, x, y):
        return min(seg_d(x, y, a, b) for a, b in self.segs)

    _sizes = {}

    @classmethod
    def size(cls, t):
        if t not in cls._sizes:
            from PIL import Image
            p = GEN / "decor" / f"{t}@0.png"
            if not p.exists() or not p.with_suffix(".json").exists():
                sys.path.insert(0, str(ROOT / "tools" / "build"))
                import compose_map as C
                C.job_tile((t, 0))
            cls._sizes[t] = Image.open(p).size
        return cls._sizes[t]

    # Tuiles écartées (EX-249) : arbres morts tronqués à sommet noir, troncs couchés
    # coupés net, champignons-entonnoirs sombres, pilier rouge à sommet noir, colonnes et piliers de mur, éclats de
    # roche blanche, arches, escalier et portail prévus pour être raccordés à un bâtiment, roches et pitons noirs
    BANNED = ({f"o7_{i}" for i in (3257, 3258, 3277, 3278, 3279, 3280, 3117, 3246, 3247, 3248, 3249, 3150, 3151, 3156, 3157, 3159)}
              | {f"o7_{i}" for i in range(3126, 3149) if i != 3130} | {f"o10_{i}" for i in (4526, 4527, 4528, 4529, 4530, 4231, 4545, 4546)}
              | {f"o11_{i}" for i in (4751, 4752, 4753, 4754, 4755, 4756, 4812, 4758, 4760, 4762, 4798, 4800, 4802, 4804, 4809)}
              | {f"o12_{i}" for i in list(range(6583, 6592)) + [6614]} | {f"o6_{i}" for i in (2442, 2443, 2444, 2445, 2459)}
              # entrecoupés : tour ouverte, façade de dojo, tête de démon murale, frondaisons sans tronc
              | {"o12_6648", "o12_6660", "o6_2426", "o7_3113", "o10_4543", "o10_4544", "o10_4547", "o10_4548"})
    # vérifiées à l'œil, entières, malgré une mesure hors seuil (tige de bambou qui touche le bord de son image,
    # souches et maisons ancrées à leur coin, pentacle peint au sol)
    TRUSTED = {"o6_7552", "o6_7553", "o6_7554", "o11_4797", "o11_4799",
               "o11_4801", "o11_4817", "o11_4811", "o7_3130", "o6_2384", "o6_2385",
               # déjà en place et validées sur les cartes 7 et 9 : grilles et lampadaire en fer forgé (traits noirs),
               # croix sombre, cailloux, lianes et buissons de Sidimote
               "o2_678", "o2_674", "o2_679", "o2_680", "o2_681", "o2_682", "o2_683", "o2_577", "o3_1220", "o3_1221", "o6_2411", "o6_2412", "o6_2413", "o6_2414", "o6_2415", "o6_2457", "o6_2461"}
    _checked = {}

    @classmethod
    def check(cls, t):
        """Refuse une tuile douteuse : forte part de noir, bord coupé net, ou ancrée ailleurs qu'à son pied."""
        if t in cls._checked:
            return cls._checked[t]
        why = None
        if t in cls.BANNED:
            why = "écartée (EX-249)"
        elif t not in cls.TRUSTED:
            import numpy as np
            from PIL import Image
            cls.size(t)
            im = np.asarray(Image.open(GEN / "decor" / f"{t}@0.png").convert("RGBA")).astype(np.float32)
            op = im[:, :, 3] > 128
            black = float(((im[:, :, :3].max(axis=2) < 26) & op).sum()) / max(1.0, float(op.sum()))
            h, w = op.shape
            cut = max(op[1, :].sum() / w, op[:, 1].sum() / h, op[:, -2].sum() / h)
            o = json.loads((GEN / "decor" / f"{t}@0.json").read_text())["o"]
            if black > 0.10:
                why = f"{black:.0%} de noir"
            elif cut > 0.18:
                why = f"bord coupé net ({cut:.0%} d'un côté)"
            elif not 0.6 <= o[1] / h <= 1.05:
                why = f"ancrée à {o[1] / h:.0%} de sa hauteur"
        cls._checked[t] = why
        if why:
            print(f"  tuile refusée {t} : {why}")
        return why

    def covers_road(self, t, ww, x, y):
        """Vrai si l'image de l'élément, posée en (x, y), passerait devant une chaussée : un élément haut planté
        sous une route la barre à l'écran même si son pied en est loin."""
        w, h = self.size(t)
        k = (ww * 1.5 / w) if ww else 1.0
        hw, hh = w * k / 1.5 * 0.4, h * k / 1.5
        return any(self.road(x + dx, y - hh * f) < 95 for f in (0.0, 0.2, 0.4, 0.6, 0.8, 0.97) for dx in (-hw, 0.0, hw))

    def clearance(self, t, ww):
        """Distance minimale à la route : l'image d'un élément large ou haut ne doit pas couvrir les dalles."""
        w, h = self.size(t)
        k = (ww * 1.5 / w) if ww else 1.0
        return 215 + 0.45 * (w * k / 1.5) + 0.3 * (h * k / 1.5)

    def scale_for(self, t, world_w):
        """Échelle donnant à la tuile la largeur voulue dans le monde (images à 1,5 px par px de monde)."""
        return round(min(1.6, world_w * 1.5 / self.size(t)[0]), 3)

    def put(self, t, x, y, w=None, flip=None, **kw):
        if self.check(t):
            return
        d = {"t": t, "x": round(x), "y": round(y), "flip": self.rng.random() < 0.5 if flip is None else flip}
        if w:
            sc = self.scale_for(t, w)
            if abs(sc - 1.0) > 0.03:
                d["scale"] = sc
        d.update(kw)
        self.items.append(d)

    def near(self, x, y, r):
        return any(math.hypot(x - d["x"], (y - d["y"]) * 1.5) < r for d in self.items)

    def widest(self, margin=320, avoid=()):
        best = None
        for gx in range(margin, self.W - margin, 60):
            for gy in range(margin + 100, self.H - margin + 60, 60):
                d = self.road(gx, gy)
                if any(math.hypot(gx - ax, gy - ay) < ar for ax, ay, ar in avoid):
                    continue
                if best is None or d > best[0]:
                    best = (d, gx, gy)
        return best[1], best[2], best[0]

    def group(self, parts, r=480, avoid=None):
        """Un ensemble (hameau, sanctuaire) sur le plus large terrain libre : parts = [(dx, dy, tuile, largeur monde)]."""
        gx, gy, d = self.widest(avoid=avoid or self.zones)
        k = min(1.0, max(0.6, (d - 150) / 330))  # resserré si le terrain est étroit
        for dx, dy, t, w in parts:
            x, y = gx + dx * k, gy + dy * k
            if self.road(x, y) > 215:
                self.put(t, x, y, w * k if w else None, flip=False)
        self.zones.append((gx, gy, r * k))
        return gx, gy

    def sprinkle(self, tiles, n, lo, hi, w=None, spacing=170, wj=0.15, field_only=True):
        """n éléments isolés à une distance de la route entre lo et hi."""
        done = 0
        for _ in range(n * 300):
            if done >= n:
                break
            x = self.rng.uniform(140, self.W - 140) if field_only else self.rng.uniform(-220, self.W + 220)
            y = self.rng.uniform(230, self.H - 150) if field_only else self.rng.uniform(40, self.H + 120)
            if not (lo < self.road(x, y) < hi) or self.near(x, y, spacing) or any(math.hypot(x - a, y - b) < r for a, b, r in self.zones):
                continue
            t = self.rng.choice(tiles)
            ww = w.get(t, w.get("*")) if isinstance(w, dict) else w
            if self.road(x, y) < self.clearance(t, ww) or self.covers_road(t, ww, x, y):
                continue
            self.put(t, x, y, ww * self.rng.uniform(1 - wj, 1 + wj) if ww else None)
            done += 1
        return done

    def clumps(self, tiles, n, per, lo, w=None, spread=(95, 48), wj=0.2):
        """n bosquets de `per` éléments, à plus de `lo` px des routes (débordent hors champ)."""
        done = 0
        for _ in range(n * 200):
            if done >= n:
                break
            x, y = self.rng.uniform(-200, self.W + 200), self.rng.uniform(40, self.H + 120)
            if self.road(x, y) < lo or any(math.hypot(x - a, y - b) < r for a, b, r in self.zones):
                continue
            for _k in range(self.rng.randint(*per)):
                t = self.rng.choice(tiles)
                ww = w.get(t, w.get("*")) if isinstance(w, dict) else w
                px, py = x + self.rng.uniform(-spread[0], spread[0]), y + self.rng.uniform(-spread[1], spread[1])
                # une haute tige plantée sous une route la barrerait à l'image : même dégagement que le reste
                if self.road(px, py) < self.clearance(t, ww) or self.covers_road(t, ww * 1.2 if ww else None, px, py):
                    continue
                self.put(t, px, py, ww * self.rng.uniform(1 - wj, 1 + wj) if ww else None)
            done += 1

    def rows(self, tiles, n_rows, per, lo, w, step=120):
        """Rangées sur les diagonales isométriques (tombes, colonnes)."""
        done = 0
        for _ in range(n_rows * 300):
            if done >= n_rows:
                break
            x, y = self.rng.uniform(200, self.W - 200), self.rng.uniform(280, self.H - 200)
            sx = self.rng.choice((1, -1))
            pts = [(x + sx * k * step, y + k * step / 2) for k in range(per)]
            if any(self.road(px, py) < max(lo, self.clearance(tiles[0], w)) or self.covers_road(tiles[0], w, px, py) or self.near(px, py, 100) or not (100 < px < self.W - 100 and 220 < py < self.H - 120)
                   or any(math.hypot(px - a, py - b) < r for a, b, r in self.zones) for px, py in pts):
                continue
            for px, py in pts:
                self.put(self.rng.choice(tiles), px, py, w, flip=sx < 0)
            done += 1

    def result(self):
        # jamais rien sur une route
        return [d for d in self.items if self.road(d["x"], d["y"]) > 215]


BAMBOO = ["o6_7552", "o6_7552", "o6_7553", "o6_7554"]
BAMBOO_W = {"o6_7552": 150, "*": 80}


def decor_kitsounes(D):
    # le dojo des Kitsounes : mur au yin-yang, portique, écrans, autel, armes et bannières
    D.group([(0, -60, "o6_2425", 330), (-330, 120, "o6_2395", 260), (330, 130, "o6_2396", 260), (0, 170, "o6_2394", 250),
             (-170, 260, "o6_2397", 80), (170, 260, "o6_2398", 80), (-90, 330, "o6_2440", 95), (90, 330, "o6_2440", 95),
             (-420, 300, "o6_2512", 85), (420, 300, "o6_2513", 85)])
    D.group([(0, 0, "o6_2401", 280), (-230, 110, "o6_2434", 150), (230, 120, "o6_2425", 260), (0, 190, "o6_2452", 110),
             (-150, 240, "o6_2511", 80), (150, 240, "o6_2514", 70)], r=400)
    D.sprinkle(["o6_2440", "o6_2637", "o6_2638", "o6_2446"], 8, 240, 400, {"o6_2637": 110, "o6_2638": 60, "*": 95}, 380)
    D.sprinkle(["o6_2628", "o6_2645", "o6_2434"], 8, 240, 380, {"o6_2434": 150, "o6_2645": 90, "*": 65}, 420)
    D.sprinkle(["o6_2397", "o6_2398"], 8, 235, 330, 80, 420)
    D.sprinkle(["o6_2419", "o6_2420", "o6_2421", "o6_2422"], 8, 250, 520, 90, 300)
    D.clumps(BAMBOO, 16, (3, 6), 340, BAMBOO_W)


def decor_jungle(D):
    D.group([(0, 0, "o10_4532", 330), (-250, 130, "o11_4807", 240), (240, 150, "o11_4811", 300), (0, 230, "o10_4225", 150)], r=420)
    D.sprinkle(["o11_4797", "o11_4799", "o11_4801", "o11_4807", "o11_4811"], 18, 240, 620, {"o11_4807": 230, "o11_4811": 280, "*": 170}, 300)
    D.sprinkle(["o10_4223", "o10_4226", "o10_4224"], 10, 260, 800, {"o10_4223": 300, "o10_4224": 110, "*": 190}, 400, field_only=False)
    D.sprinkle(["o10_4308", "o10_4309", "o10_4310", "o10_4311"], 8, 250, 560, {"o10_4308": 250, "*": 170}, 420)
    D.sprinkle(["o10_4312", "o10_4313", "o10_4314", "o10_4316", "o10_4317", "o10_4318"], 20, 235, 520, 120, 260)
    D.sprinkle(["o11_4739", "o11_4740", "o11_4741", "o11_4742", "o11_4743"], 18, 235, 560, 100, 260)
    D.sprinkle(["o10_4227", "o10_4228", "o10_4229", "o11_4803", "o11_4805"], 20, 235, 560, {"o11_4805": 150, "*": 100}, 240)
    D.sprinkle(["o10_4246", "o10_4247"], 7, 260, 640, {"o10_4247": 300, "*": 190}, 420)


GRAVES = ["o2_689", "o2_690", "o2_691", "o2_672", "o2_673", "o2_674", "o2_675", "o2_687", "o2_688"]


def decor_tortures(D):
    D.group([(0, 0, "o2_671", None), (-260, 150, "o2_678", None), (260, 150, "o2_678", None), (-150, 240, "o2_689", None), (150, 250, "o2_690", None)], r=430)
    gx, gy, _d = D.widest(avoid=D.zones)
    D.put("o2_670", gx, gy, None, flip=False, scale=0.55)
    D.zones.append((gx, gy, 330))
    D.rows(GRAVES, 14, 4, 240, None, step=125)
    D.sprinkle(["o2_692", "o2_693", "o2_686"], 14, 245, 560, None, 330)
    D.sprinkle(["o2_679", "o2_680", "o2_681", "o2_682", "o2_683"], 14, 240, 460, None, 330)
    D.sprinkle(["o2_678"], 8, 235, 300, None, 480)
    D.sprinkle(GRAVES, 30, 240, 660, None, 150)


def decor_peki(D):
    # l'antre de la bête au cœur de la bambouseraie : tanière grillagée, portique, gongs de feu, stèles
    D.group([(0, -30, "o6_2423", 330), (-290, 110, "o6_2394", 230), (290, 120, "o6_2401", 240), (0, 190, "o6_2452", 120),
             (-170, 260, "o6_2434", 150), (170, 260, "o6_2645", 90), (0, 320, "o6_2446", 100)], r=460)
    D.sprinkle(["o6_2419", "o6_2420", "o6_2421", "o6_2422"], 16, 245, 600, 90, 260)
    D.sprinkle(["o6_2452"], 4, 240, 340, 110, 600)
    D.sprinkle(["o6_2397", "o6_2398"], 10, 235, 330, 80, 420)
    D.sprinkle(["o6_2645", "o6_2628", "o6_2434"], 8, 240, 420, {"o6_2645": 90, "o6_2434": 150, "*": 65}, 460)
    D.sprinkle(["o6_2384", "o6_2385", "o6_2446"], 6, 245, 460, 100, 480)
    D.clumps(BAMBOO, 30, (3, 6), 340, BAMBOO_W)


def decor_grobe(D):
    # le village englouti par les herbes : maisons pandawas en ruine, cages, stèles et tombes
    D.group([(0, -40, "o6_2411", 430), (-360, 120, "o6_2413", 330), (360, 130, "o6_2412", 360), (0, 210, "o6_2384", 100),
             (-170, 280, "o6_2398", 80), (170, 280, "o6_2397", 80)], r=500)
    D.group([(0, 0, "o6_2414", 380), (-280, 130, "o6_2457", 300), (280, 140, "o6_2461", 290), (0, 220, "o6_2385", 110)], r=430)
    D.sprinkle(["o6_2415", "o6_2413"], 3, 330, 800, 350, 700)
    D.rows(["o6_2419", "o6_2420", "o6_2421", "o6_2422"], 8, 4, 245, 90, step=125)
    D.rows(GRAVES, 7, 4, 240, None, step=125)
    D.sprinkle(["o6_2419", "o6_2420", "o6_2421", "o6_2422"] + GRAVES, 26, 240, 620, {"o6_2419": 90, "o6_2420": 90, "o6_2421": 90, "o6_2422": 90, "*": None}, 160)
    D.sprinkle(["o6_2384", "o6_2385"], 6, 245, 420, 105, 480)
    D.sprinkle(["o6_2397", "o6_2398"], 10, 235, 320, 80, 420)
    D.clumps(BAMBOO, 14, (3, 6), 340, BAMBOO_W)


def decor_qutan(D):
    # le sanctuaire : tête de démon, autel sanglant, statues, pentacles, bannières
    D.group([(0, -40, "o12_6659", 230), (0, 150, "o7_3115", 250), (-260, 180, "o7_3118", 190), (260, 180, "o11_4808", 115),
             (-150, 280, "o7_3154", 75), (150, 280, "o7_3155", 75), (0, 340, "o11_4817", 300)], r=500)
    D.group([(0, 0, "o7_3115", 240), (-220, 100, "o11_4808", 115), (220, 100, "o7_3118", 190), (0, 190, "o11_4817", 280)], r=380)
    D.sprinkle(["o7_3118", "o11_4808"], 16, 250, 620, {"o7_3118": 190, "*": 115}, 400)
    D.sprinkle(["o7_3115"], 4, 260, 600, 230, 700)
    D.sprinkle(["o11_4817"], 6, 260, 560, 280, 600)
    D.sprinkle(["o12_6659"], 4, 260, 560, 210, 700)
    D.sprinkle(["o7_3154", "o7_3155"], 12, 235, 340, 75, 380)
    D.sprinkle(["o7_3293", "o7_3295", "o7_3297"], 24, 240, 620, 90, 260)


def decor_belvedere(D):
    # le belvédère : rotonde, tours, balustrades blanches, blocs de marbre, arbres de cristal
    D.group([(0, -40, "o7_3130", 320), (-300, 150, "o7_3163", 110), (300, 150, "o7_3164", 110), (-180, 240, "o7_3162", 100),
             (180, 240, "o7_3161", 110), (0, 300, "o12_6599", 110)], r=480)
    D.group([(0, 0, "o7_3130", 280), (-230, 140, "o7_3163", 110), (230, 140, "o7_3164", 110), (0, 220, "o7_3162", 100)], r=400)
    D.group([(0, 0, "o7_3123", 300), (-230, 130, "o12_6658", 190), (230, 130, "o12_6656", 190)], r=380)
    D.sprinkle(["o12_6658", "o12_6656"], 5, 260, 560, 190, 650)
    D.rows(["o7_3163", "o7_3164"], 10, 4, 245, 110, step=135)
    D.sprinkle(["o7_3161", "o7_3162"], 14, 245, 520, 105, 320)
    D.sprinkle(["o7_3154", "o7_3155"], 10, 235, 340, 75, 400)
    D.sprinkle(["o12_6599"], 8, 250, 520, 110, 480)


# ------------------------------------------------------------------ les sept cartes
GRASS = {"background": "g1_222", "path": ["g1_99", "g1_101", "g1_102"], "road_fill": "g1_253"}
DARK = {"background": "g1_284", "path": ["g1_99", "g1_101", "g1_102"], "road_fill": "g1_252"}
MAPS = {
    "kitsounes": {
        "name": "Donjon des Kitsounes", "region": "Pandala Terre", "subarea": 133, "seed": 1212, "music": ("pandala", "pandala_boss"),
        "desc": "Le dojo des Kitsounes, en bordure de Terrdala : cours dallées, maison rouge, portiques et enseignes. Les quatre Kitsous — Nakwa, Nae, Nere, Nufeu — sont chacun insensibles à leur élément ; Tanukouï San et ses Tanuki Chan tiennent la dernière salle.",
        "start": (-0.032, 0.80), "moves": [("NE", 0.24), ("SE", 0.15), ("NE", 0.30), ("NO", 0.15), ("NE", 0.17), ("SE", None)],
        "ids": ["cour", "galerie"], "joins": [(4, "SE")],
        "bestiary": [("kitsou_nakwa", "swarm", 0.0), ("kitsou_nae", "fast", 0.0), ("kitsou_nufeu", "line", 0.12), ("kitsou_nere", "tank", 0.28), ("tanuki_chan", "line", 0.5)],
        "mini": "kitsoufre", "boss": "tanukoui_san", "decor": decor_kitsounes,
        "ground": dict(GRASS, ground="paved", pave_fill="g1_106", grass_cell=3, grass_threshold=0.56, grass_road_clear=125, grass_tint=[0.86, 0.95, 0.7], road_tint=[0.6, 0.52, 0.44]),
        "scatter": {"trees": ["o1_40", "o1_41", "o1_211"], "bushes": ["o6_2369", "o6_2370", "o6_2371", "o5_284"], "rocks": ["o6_2364", "o6_2366", "o6_2367", "o6_2368"], "props": []},
        "budgets": {"trees": [8, 240, 120], "bushes": [30, 150, 60], "rocks": [18, 180, 80], "props": [0, 200, 80]},
        "details": ["o6_2386", "o6_2389", "o6_2390", "o2_543"], "meadow": 60,
        "ambient": {"pollen": 22, "leaves": 1.8, "butterflies": 3}, "critters": ["piou_rouge", "piou_jaune"],
        "interactive": {"id": "statue", "type": "slow_zone", "name": "Illusion du Kitsoune", "glyph": "≈", "decor": "o6_2440", "radius": 290, "pct": 60, "dur": 5, "cd": 45,
                        "color": "d8c890", "desc": "Réveiller la statue du Kitsoune : une illusion égare les monstres de la zone, ralentis 5 s."},
        "note": "Donjon des Kitsounes (sous-zone 133, type « souterrain », teintes 7b2519 / dcd9ba / 62251e / 897236). Dallage clair du client (g1_106) et îlots d'herbe ; décor de Pandala (o6) : portique (o6_2394), écrans (o6_2395–2396), maison rouge (o6_2425), auvent (o6_2401), statues de Kitsoune (o6_2440), statues (o6_2637–2638, o6_2446), râtelier d'armes (o6_2514), enseignes (o6_2434), lanternes (o6_2397–2398), stèles (o6_2419–2422), bambous.",
    },
    "jungle_obscure": {
        "name": "Jungle Obscure", "region": "Île d'Otomaï", "subarea": 455, "seed": 1313, "music": ("otomai", "otomai_boss"),
        "desc": "Le cœur noir de l'île d'Otomaï : arbres tordus, palmiers, souches à champignons, lianes et fleurs grimpantes. Chiendents, Nerbes, Broutures, Floribondes, Fécorces et Bitoufs Sombres gardent les sentiers ; l'Abrakleur Sombre règne sur la jungle.",
        "start": (-0.032, 0.25), "moves": [("SE", 0.24), ("NE", 0.14), ("SE", 0.32), ("SO", 0.13), ("SE", 0.12), ("NE", None)],
        "ids": ["sentier", "marais"], "joins": [(4, "NE")],
        "bestiary": [("chiendent", "swarm", 0.0), ("nerbe", "line", 0.0), ("brouture", "support", 0.1), ("floribonde", "line", 0.22), ("bitouf_sombre", "runner", 0.36), ("fecorce", "tank", 0.48)],
        "mini": "floanna", "boss": "abrakleur_sombre", "decor": decor_jungle,
        "ground": dict(GRASS, grass_tint=[0.5, 0.7, 0.42]),
        "scatter": {"trees": ["o10_4221", "o10_4222", "o10_4226", "o9_3935", "o9_3936", "o9_3937", "o9_3938", "o8_4209", "o8_4212"],
                    "bushes": ["o11_4772", "o11_4773", "o11_4774", "o11_4775", "o10_4677", "o11_4706", "o11_4707"],
                    "rocks": ["o10_4245", "o10_4246", "o11_4757", "o11_4759", "o11_4761"], "props": []},
        "budgets": {"trees": [34, 230, 110], "bushes": [60, 140, 55], "rocks": [22, 170, 75], "props": [0, 200, 80]},
        "details": ["o11_4704", "o11_4705", "o11_4736", "o11_4737", "o10_4680", "o11_4806"], "meadow": 130,
        "ambient": {"pollen": 50, "leaves": 3.0, "butterflies": 5}, "critters": ["piou_bleu", "piou_jaune"],
        "interactive": {"id": "lianes", "type": "slow_zone", "name": "Lianes étrangleuses", "glyph": "≈", "decor": "o10_4225", "radius": 290, "pct": 60, "dur": 5, "cd": 45,
                        "color": "7fc96a", "sound": "interact_roots", "desc": "Réveiller les lianes : elles s'enroulent autour des monstres de la zone, ralentis 5 s."},
        "note": "Jungle Obscure (sous-zone 455, type « forêt », teintes a37e2b / 7a5919 / 3f601e / 5e6938). Décor du client pour la jungle d'Otomaï (o10, o11) : arbres tordus (o10_4221–4226), palmiers et arbres d'Otomaï (o9_3935–3938, o8_4209, o8_4212), souches à champignons claires (o11_4757, 4759, 4761, 4797, 4799, 4801, 4807, 4811), lianes turquoise (o10_4312–4318), fleurs grimpantes (o11_4739–4743), amas visqueux (o10_4308–4311), hutte de feuilles (o10_4532).",
    },
    "cimetiere_tortures": {
        "name": "Cimetière des Torturés", "region": "Lande de Sidimote", "subarea": 61, "seed": 1414, "music": ("sidimote", "sidimote_boss"),
        "desc": "Le cimetière maudit de la Lande de Sidimote : tombes en rangées, grilles tordues, chapelle et vieil arbre noueux. Vampires, Chafers Lanciers, Archers et d'élite y marchent avec les Fantômes des aventuriers torturés ; Jorbak le fossoyeur veille sur ses morts.",
        "start": (1.032, 0.30), "moves": [("SO", 0.25), ("NO", 0.15), ("SO", 0.30), ("SE", 0.14), ("SO", None)],
        "ids": ["allee", "crypte"], "joins": [(2, "SE")],
        "bestiary": [("vampire", "swarm", 0.0), ("chafer_archer", "line", 0.0), ("chafer_lancier", "line", 0.1), ("fantome_ardent", "tank", 0.22), ("fantome_brave", "tank", 0.34),
                     ("chafer_elite", "tank", 0.46), ("fantome_arepo", "support", 0.58)],
        "mini": "qil_bil", "boss": "jorbak", "decor": decor_tortures,
        "ground": dict(DARK, grass_tint=[0.72, 0.76, 0.66], tint={"bordure_upper": [0.6, 0.6, 0.45], "bordure_lower": [0.6, 0.6, 0.45], "detail_prairie": [0.7, 0.68, 0.5], "bushes": [0.75, 0.72, 0.55]}),
        "scatter": {"trees": ["o3_1083", "o3_1084", "o3_1085"], "bushes": ["o3_1221", "o3_1220", "o2_545"], "rocks": ["o2_577", "o2_580", "o3_1226"], "props": []},
        "budgets": {"trees": [14, 240, 120], "bushes": [26, 160, 70], "rocks": [24, 170, 75], "props": [0, 200, 80]},
        "details": ["o2_577", "o1_204", "o1_221"], "meadow": 50, "slot_tint": [0.74, 0.72, 0.66],
        "ambient": {"pollen": 0, "leaves": 1.6, "butterflies": 0}, "critters": ["piou_rouge"],
        "interactive": {"id": "arbre_mort", "type": "block", "name": "Arbre des pendus", "glyph": "⚒", "decor": "o2_670", "decor_scale": 0.4, "radius": 190, "dur": 4, "dmg": 150, "cd": 50,
                        "desc": "Abattre l'arbre des pendus en travers de l'allée : les monstres dessous sont assommés 4 s."},
        "note": "Cimetière des Torturés (sous-zone 61, type « cimetière », teintes 757c75 / 2e2c11 / 904c0c / 414618). Sol sombre de la Lande de Sidimote (g1_284) ; tombes, croix et stèles du client (o2_672–676, 687–691), grilles (o2_679–683), lampadaires (o2_678), murets (o2_692–693), tertres (o2_686), chapelle (o2_671), grand arbre noueux (o2_670), végétation de Sidimote (o3).",
    },
    "antre_peki_garou": {
        "name": "Antre du Péki Garou", "region": "Pandala", "subarea": 105, "seed": 1515, "music": ("pandala", "pandala_boss"),
        "desc": "Pandala, une nuit de pleine lune : bambous bleuis, stèles et lanternes autour de la tanière. La meute — Léopardos et Pandikazes — court avec les premiers Fantômes de Pandala, Tanuki Chan, Pandikazes et Léopardos ; le spectre de Tanukouï San les mène, et au fond de l'antre attend le Péki Garou.",
        "start": (-0.032, 0.50), "moves": [("NE", 0.20), ("SE", 0.30), ("NE", 0.25), ("NO", 0.11), ("NE", 0.14), ("SE", None)],
        "ids": ["piste", "crete", "ravin"], "joins": [(1, "SE"), (2, "NO")],
        "bestiary": [("pandikaze", "swarm", 0.0), ("leopardo", "fast", 0.0), ("fantome_tanuki", "swarm", 0.1), ("fantome_pandikaze", "line", 0.22), ("fantome_leopardo", "runner", 0.4)],
        "mini": "fantome_tanukoui", "boss": "peki_garou", "decor": decor_peki,
        "ground": dict(GRASS, grass_tint=[0.6, 0.78, 0.7]),
        "light": [0.74, 0.82, 1.0],
        "scatter": {"trees": ["o1_40", "o1_41", "o1_43", "o1_211"], "bushes": ["o6_2369", "o6_2370", "o5_284", "o2_545"], "rocks": ["o6_2364", "o6_2366", "o6_2367", "o6_2368", "o2_580"], "props": []},
        "budgets": {"trees": [12, 240, 120], "bushes": [30, 150, 60], "rocks": [26, 180, 80], "props": [0, 200, 80]},
        "details": ["o6_2386", "o6_2389", "o6_2390", "o1_204"], "meadow": 90, "slot_tint": [0.7, 0.76, 0.88],
        "ambient": {"pollen": 14, "leaves": 1.4, "butterflies": 0}, "critters": ["piou_bleu"],
        "interactive": {"id": "idole", "type": "scare", "name": "Idole de la meute", "glyph": "!", "decor": "o6_2446", "decor_scale": 0.9, "radius": 280, "dist": 170, "cd": 40,
                        "desc": "Renverser l'idole : la meute de la zone prend peur et recule."},
        "note": "Antre du Péki Garou : création (D10), le Péki Garou n'a ni sous-zone ni donjon dans le client. Pandala de nuit à la pleine lune : herbe de la forêt de Pandala bleuie, bambous, stèles à tête de panda (o6_2419–2422) ; l'antre : tanière grillagée (o6_2423), portique (o6_2394), auvent (o6_2401), lanternes, enseignes (o6_2434), statues (o6_2384–2385, o6_2446).",
    },
    "sanctuaire_pandala": {
        "name": "Île de Grobe — Sanctuaire de Pandala", "region": "Pandala", "subarea": 540, "seed": 1616, "music": ("pandala", "pandala_boss"),
        "desc": "L'île des morts de Pandala : un village pandawa en ruine envahi par les herbes, des rangées de stèles, des cages vides. Les Fantômes de Pandala — Bamboutos, Kitsous Nae, Pandules, Firefoux — y errent derrière le Fantôme Bulbig ; le Fantôme Maître Pandore garde le sanctuaire.",
        "start": (-0.032, 0.20), "moves": [("SE", 0.28), ("NE", 0.12), ("SE", 0.25), ("SO", 0.14), ("SE", 0.13), ("NE", None)],
        "ids": ["chemin", "greve", "falaise"], "joins": [(4, "NE"), (2, "SO")],
        "bestiary": [("fantome_bambouto", "swarm", 0.0), ("fantome_pandule", "line", 0.0), ("fantome_kitsou_nae", "fast", 0.1),
                     ("fantome_maho", "support", 0.24), ("fantome_yokai", "tank", 0.42)],
        "mini": "fantome_bulbig", "boss": "maitre_pandore", "decor": decor_grobe,
        "ground": dict(GRASS, grass_tint=[0.72, 0.9, 0.78]),
        "scatter": {"trees": ["o1_40", "o1_43", "o1_232"], "bushes": ["o2_545", "o6_2370", "o1_207"], "rocks": ["o6_2364", "o6_2366", "o6_2367", "o6_2368", "o2_544"], "props": []},
        "budgets": {"trees": [8, 240, 120], "bushes": [28, 150, 60], "rocks": [22, 180, 80], "props": [0, 200, 80]},
        "details": ["o6_2389", "o6_2390", "o2_543", "o1_204"], "meadow": 90, "slot_tint": [0.86, 0.94, 0.9],
        "ambient": {"pollen": 30, "leaves": 1.2, "butterflies": 0}, "critters": ["piou_bleu"],
        "interactive": {"id": "lanterne", "type": "slow_zone", "name": "Lanterne des esprits", "glyph": "≈", "decor": "o6_2398", "decor_scale": 0.6, "radius": 290, "pct": 60, "dur": 5, "cd": 45,
                        "color": "9fe0d0", "desc": "Allumer la lanterne des esprits : les fantômes de la zone s'y attardent, ralentis 5 s."},
        "note": "Île de Grobe et Sanctuaire de Pandala (sous-zones 152 et 540, types « cimetière » et « montagne », teintes 966f31 / f4ffdb / b0e3aa / a4ad4c). Herbe pâle ; maisons pandawas en ruine envahies par les herbes (o6_2411–2415), cages (o6_2457, o6_2461), stèles à tête de panda (o6_2419–2422) en rangées, tombes et croix (o2), statues de panda (o6_2384–2385), lanternes, bambous.",
    },
    "sanctuaire_kutan": {
        "name": "Sanctuaire de Qu'Tan", "region": "Lande de Sidimote", "subarea": 496, "seed": 1717, "music": ("kutan", "kutan_boss"),
        "desc": "Le sanctuaire du démon du Dofus Ébène : terre rouge, autels sanglants, pentacles et statues autour d'un portail rouge. Chafers Maudits, Petits Démons, Sorciers, Envoyés des Abysses et Sbires précèdent le Chafer Lamicel ; Qu'Tan lui-même ferme la marche.",
        "start": (1.032, 0.72), "moves": [("NO", 0.26), ("SO", 0.14), ("NO", 0.30), ("NE", 0.14), ("NO", None)],
        "ids": ["voie", "faille", "gouffre"], "joins": [(1, "SO"), (2, "NE")],
        "bestiary": [("petit_demon", "swarm", 0.0), ("chafer_maudit", "line", 0.0), ("chafer_archer_maudit", "line", 0.1), ("sorcier_demon", "support", 0.2),
                     ("sbire_qutan", "tank", 0.34), ("envoye_abysses", "tank", 0.5)],
        "mini": "chafer_lamicel", "boss": "qutan", "decor": decor_qutan,
        "ground": dict(DARK, grass_tint=[0.86, 0.5, 0.42], tint={"bordure_upper": [0.7, 0.32, 0.22], "bordure_lower": [0.7, 0.32, 0.22], "detail_prairie": [0.75, 0.4, 0.3], "bushes": [0.8, 0.45, 0.32]}),
        "scatter": {"trees": ["o3_1083", "o3_1084", "o3_1085"], "bushes": ["o3_1220", "o2_545"], "rocks": ["o2_577", "o2_580", "o3_1226"], "props": []},
        "budgets": {"trees": [8, 240, 120], "bushes": [16, 160, 70], "rocks": [30, 170, 75], "props": [0, 200, 80]},
        "details": ["o2_577"], "meadow": 30, "slot_tint": [0.78, 0.6, 0.55],
        "ambient": {"pollen": 0, "leaves": 0.6, "butterflies": 0}, "critters": [],
        "interactive": {"id": "autel", "type": "block", "name": "Autel sanglant", "glyph": "⚒", "decor": "o7_3115", "decor_scale": 0.45, "radius": 200, "dur": 4, "dmg": 220, "cd": 50,
                        "desc": "Briser l'autel sanglant : son éclat frappe la voie, les monstres dessous sont assommés 4 s."},
        "note": "Sanctuaire de Qu'Tan (sous-zone 496, type « temple », teintes 82450c / 854835 / 850204 / 6a5a1e). Sol sombre (g1_284) teinté de rouge ; portails de pierre rouge (o12_6659), autels sanglants (o7_3115), statues de démon (o7_3118), statues drapées (o11_4808), pentacles (o11_4817), bannières rouges (o7_3154–3155), palissades brûlées (o7_3293–3297), végétation de Sidimote (o3).",
    },
    "belvedere": {
        "name": "Belvédère d'Ilyzaelle", "region": "Cimes de Cania", "subarea": 497, "seed": 1818, "music": ("ilyzaelle", "ilyzaelle_boss"),
        "desc": "Au sommet des Cimes de Cania, le belvédère de l'ange du Dofus Ivoire : herbe claire, balustrades blanches, tours et kiosque. Disciples, Gardes Havou, Tireurs d'Élite, Mages et Craqueleurs Célestes, puis les gardiens Yllib et Haras et Palidane le Platiné ; Ilyzaelle livre le dernier combat de la campagne.",
        "start": (-0.032, 0.75), "moves": [("NE", 0.22), ("SE", 0.13), ("NE", 0.28), ("NO", 0.14), ("NE", 0.16), ("SE", 0.24), ("SO", 0.12), ("SE", None)],
        "ids": ["parvis", "terrasse", "jardin"], "joins": [(4, "SE"), (2, "NO")],
        "bestiary": [("disciple_turorte", "swarm", 0.0), ("garde_havou", "line", 0.0), ("tireur_elite", "line", 0.08), ("mage_celeste", "support", 0.18),
                     ("craqueleur_celeste", "tank", 0.3), ("yllib", "guard", 0.5), ("haras", "guard", 0.66)],
        "mini": "palidane", "boss": "ilyzaelle", "decor": decor_belvedere,
        "ground": dict(background="g1_222", path=["g1_100", "g1_101", "g1_103"], road_fill="g1_1", grass_tint=[0.92, 1.04, 0.98]),
        "scatter": {"trees": ["o7_3220", "o7_3222", "o7_3224", "o7_3225", "o7_3228", "o7_3231", "o7_3232"], "bushes": ["o1_207", "o1_216", "o1_220"], "rocks": ["o2_544", "o2_550", "o2_556"], "props": []},
        "budgets": {"trees": [20, 230, 110], "bushes": [26, 150, 60], "rocks": [16, 180, 80], "props": [0, 200, 80]},
        "details": ["o2_543", "o1_204", "o1_221"], "meadow": 100,
        "ambient": {"pollen": 40, "leaves": 0.6, "butterflies": 4}, "critters": ["piou_bleu", "piou_jaune"],
        "interactive": {"id": "cristal", "type": "stun_all", "name": "Cristal céleste", "glyph": "♪", "decor": "o12_6599", "decor_scale": 0.6, "dur": 2.0, "cd": 75, "first_ready": 20,
                        "desc": "Faire chanter le cristal céleste : tous les monstres de la carte sont étourdis 2 s."},
        "note": "Belvédère d'Ilyzaelle (sous-zone 497, type « temple », teintes 5d720d / cfd7eb / f0efea / a3b2bf). Herbe claire d'altitude et sentier pâle (g1_1) ; pierre blanche du client : balustrades et blocs (o7_3161–3164), bannières (o7_3154–3155), tours (o7_3130), kiosque (o7_3123), portails de pierre (o12_6656, o12_6658), arbres de cristal (o12_6599), arbres ronds de Cania (o7_3220–3236).",
    },
}


def build(mid, write=True):
    spec = MAPS[mid]
    camp = json.loads((DATA / "campaign.json").read_text(encoding="utf-8"))
    row = [e for e in camp["maps"] if e["id"] == mid][0]
    W, H = round(2560 * row["size"]), round(1440 * row["size"])
    paths = build_paths(W, H, spec)
    ok = check_paths(mid, W, H, paths)
    if not write:
        return W, H, paths, ok
    mons_p = DATA / "monsters.json"
    raw_m = mons_p.read_bytes().decode("utf-8")
    mons = json.loads(raw_m)
    M = mons["monsters"]
    plan = [r for r in json.loads((DATA / "difficulty_plan.json").read_text(encoding="utf-8"))["maps"] if r["id"] == mid][0]
    rng = random.Random(spec["seed"])
    waves, hp_mult, raw = make_waves(spec, plan, M, paths, rng)
    # primes : le total de la carte est celui du plan, réparti selon les PV effectifs
    tot = sum(ehp(M, g["monster"]) * g["count"] for w in waves for g in w["groups"])
    k = plan["bounty_total"] / tot
    own = {b[0] for b in spec["bestiary"]} | {spec["mini"], spec["boss"]}
    for m_id in own:
        M[m_id]["bounty"] = max(2, round(k * ehp(M, m_id)))
    out = json.dumps(mons, ensure_ascii=False, indent=1)
    mons_p.write_bytes((out.replace("\n", "\r\n") if "\r\n" in raw_m else out).encode("utf-8"))
    bt = sum(M[g["monster"]]["bounty"] * g["count"] for w in waves for g in w["groups"])
    D = Decor(W, H, paths, spec["seed"])
    for cat, tiles in spec["scatter"].items():
        kept = [t for t in tiles if not Decor.check(t)]
        assert kept or not tiles, f"{mid}: plus aucune tuile pour {cat}"
        spec["scatter"][cat] = kept
    assert not Decor.check(spec["interactive"]["decor"]), f"{mid}: élément de carte refusé"
    spec["decor"](D)
    decor = D.result()
    # élément de carte : au bord du chemin principal, vers son milieu
    it = dict(spec["interactive"])
    it["at_path"] = [paths[0]["id"], 0.52, 160]
    g = spec["ground"]
    compose = {"seed": spec["seed"], "path": g["path"], "scatter": spec["scatter"], "decor": decor, "auto_slots": True, "background": g["background"],
               "fringe": {"upper": "o1_87", "lower": "o1_86"}, "splotches": [], "tufts": [], "details": spec["details"], "meadow_details": spec["meadow"],
               "road_half": 70, "road_fill": g["road_fill"], "splotch_rate": 0.0, "budgets": spec["budgets"], "ground_texture": True, "slot_spacing": 230,
               "_note": spec["note"]}
    for key in ("ground", "pave_fill", "grass_cell", "grass_threshold", "grass_road_clear", "grass_tint", "tint", "pave_joints", "road_style", "road_tint"):
        if key in g:
            compose[key] = g[key]
    m = {"id": mid, "name": spec["name"], "region": spec["region"], "subarea": spec["subarea"], "desc": spec["desc"],
         "music": spec["music"][0], "music_boss": spec["music"][1], "background": f"res://assets/gen/maps/{mid}.png", "background_density": 1.5,
         "start_kamas": plan["start_kamas"], "lives": 20, "hp_mult": hp_mult, "classes": ALL_CLASSES, "paths": paths, "slots": "auto", "waves": waves,
         "critters": {"pool": spec["critters"] or ["piou_rouge"], "max": 2 if spec["critters"] else 0, "every": [20, 38]}, "ambient": spec["ambient"],
         "interactives": [it], "compose": compose, "field": [W, H], "background_origin": [-320, -160]}
    for key in ("slot_tint", "light"):
        if key in spec:
            m[key] = spec[key]
    (DATA / "maps" / f"{mid}.json").write_text(json.dumps(m, ensure_ascii=False, indent=1), encoding="utf-8", newline="\n")
    cp = DATA / "campaign.json"
    raw_c = cp.read_bytes().decode("utf-8")
    c = json.loads(raw_c)
    for e in c["maps"]:
        if e["id"] == mid:
            e["playable"] = True
    out = json.dumps(c, ensure_ascii=False, indent=1)
    cp.write_bytes((out.replace("\n", "\r\n") if "\r\n" in raw_c else out).encode("utf-8"))
    print(f"  {len(waves)} vagues, hp_mult {hp_mult}, décor {len(decor)}, primes {bt} (plan {plan['bounty_total']}), "
          f"monstres par vague {[sum(g['count'] for g in w['groups']) for w in waves]}")
    print("  cibles", plan["wave_ehp"][:3], "…", plan["wave_ehp"][-2:], "| réel", [round(r * hp_mult) for r in raw[:3]], "…", [round(r * hp_mult) for r in raw[-2:]])
    return W, H, paths, ok


def place_element(mid):
    """Après compose_map : pose l'élément de carte au bord du chemin principal, vers son milieu, là où il est le
    plus loin des dalles et hors de toute route."""
    p = DATA / "maps" / f"{mid}.json"
    m = json.loads(p.read_text(encoding="utf-8"))
    W, H = m["field"]
    pts = m["paths"][0]["points"]
    segs = [(a, b) for pth in m["paths"] for a, b in zip(pth["points"], pth["points"][1:])]
    best = None
    for a, b in zip(pts, pts[1:]):
        L = math.dist(a, b)
        for k in range(1, 20):
            t = k / 20
            x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            if not (0.3 * W < x < 0.7 * W and 0.25 * H < y < 0.78 * H):
                continue
            dx, dy = (b[0] - a[0]) / L, (b[1] - a[1]) / L
            n = (-dy, dx * 0.5)
            nl = math.hypot(*n)
            for side in (195, -195):
                qx, qy = x + n[0] / nl * side, y + n[1] / nl * side
                if min(seg_d(qx, qy, c, d) for c, d in segs) < 125:
                    continue
                gap = min(math.hypot(qx - s[0], (qy - s[1]) * 1.6) for s in m["slots"])
                if best is None or gap > best[0]:
                    best = (gap, round(qx), round(qy))
    it = m["interactives"][0]
    it.pop("at_path", None)
    it["x"], it["y"] = best[1], best[2]
    p.write_text(json.dumps(m, ensure_ascii=False, indent=1), encoding="utf-8", newline="\n")
    print(f"{mid}: élément de carte en ({best[1]}, {best[2]}), à {best[0]:.0f} px de la dalle la plus proche ; {len(m['slots'])} dalles")


def preview(out, ids):
    from PIL import Image, ImageDraw
    cols = 3
    cw, ch = 640, 380
    im = Image.new("RGB", (cols * cw, ((len(ids) + cols - 1) // cols) * ch), (40, 60, 40))
    dr = ImageDraw.Draw(im)
    colors = [(240, 220, 150), (150, 220, 240), (240, 160, 160)]
    for i, mid in enumerate(ids):
        W, H, paths, ok = build(mid, write=False)
        ox, oy = (i % cols) * cw + 40, (i // cols) * ch + 40
        k = (cw - 80) / W
        dr.rectangle([ox, oy, ox + W * k, oy + H * k], outline=(200, 200, 200))
        for p, col in reversed(list(zip(paths, colors))):
            dr.line([(ox + x * k, oy + y * k) for x, y in p["points"]], fill=col, width=7 if p is paths[0] else 4)
            x, y = p["points"][0]
            dr.ellipse([ox + x * k - 6, oy + y * k - 6, ox + x * k + 6, oy + y * k + 6], fill=(80, 255, 80))
        dr.text((ox, oy - 14), mid + ("" if ok else "  !!"), fill=(255, 255, 255))
    im.save(out)


if __name__ == "__main__":
    args = sys.argv[1:]
    if args and args[0] == "--preview":
        preview(args[1], args[2:] or list(MAPS))
    elif args and args[0] == "--place":
        for mid in (args[1:] or list(MAPS)):
            place_element(mid)
    else:
        for mid in (args or list(MAPS)):
            build(mid)
