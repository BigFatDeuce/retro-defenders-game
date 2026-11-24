"""Mesure de la difficulté réelle de la campagne (EX-257) : le robot joue chaque carte sans affichage, plusieurs
fois, et l'outil en tire une note par carte, puis dit si la suite des notes va crescendo.

    python tools/audit/campaign_difficulty.py [--runs 2] [--workers 6] [--speed 10] [carte...]
    python tools/audit/campaign_difficulty.py --ultimate [--seeds 3] [--stages 6]
    python tools/audit/campaign_difficulty.py --margin [carte...]     marge du robot par carte (voir margin())
    python tools/audit/campaign_difficulty.py --calibrate [--from 1.43] [--to 0.80]
    python tools/audit/campaign_difficulty.py --heroes [--level 5] carte...   marge avec chaque héros (D97)
    --hero <id|none> : le héros joué par le robot (par défaut : celui de la sauvegarde de test)

Calage (EX-257, D92) : chaque mesure de marge donne un seuil absolu, hp_mult de la carte x marge (la force des
monstres à laquelle le robot bascule). Les seuils de toutes les mesures sont gardés dans
audit/campaign_thresholds.json ; --calibrate en prend la moyenne géométrique par carte (le bruit d'une mesure à
deux parties par essai baisse à chaque nouvelle mesure) et réécrit le hp_mult de chaque carte pour que la marge
suive une courbe cible qui baisse régulièrement de la première carte (--from) à la dernière (--to).

Note d'une partie (0 = promenade, 2 = perdue dès la première vague) :
    gagnée : 1 - vies restantes / vies de départ      (0 à 1)
    perdue : 2 - vagues passées / nombre de vagues    (1 à 2)
Le robot (src/dev/autoplayer.gd) pose sept tours, les améliore et lance les sorts du joueur ; il n'utilise ni le
héros ni son sort spécial : un joueur fait mieux que lui, la note sert à comparer les cartes entre elles.
Résultat écrit dans audit/campaign_difficulty.json.
"""
import json
import math
import threading
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GODOT = ROOT / "tools" / "bin" / "godot" / "Godot_v4.7.2-stable_win64_console.exe"
GAME = ROOT / "game"


def play(args):
    label, extra, speed, limit = args
    cmd = [str(GODOT), "--path", ".", "--headless", "--"] + extra + ["--autoplay", f"--speed={speed}", f"--quit-after={limit}"]
    try:
        out = subprocess.run(cmd, cwd=GAME, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=1500).stdout
    except subprocess.TimeoutExpired:
        return label, []
    games = []
    cur = {"waves": 0, "total": 1, "lives0": None}
    for line in out.splitlines():
        m = re.search(r"\[autoplay\] wave (\d+)/(\d+)\s+kamas=\d+ lives=(\d+)", line)
        if m:
            cur["waves"], cur["total"] = int(m.group(1)), int(m.group(2))
            if cur["lives0"] is None:
                cur["lives0"] = int(m.group(3))
        m = re.search(r"\[autoplay\] END won=(\w+) stars=\d+ lives=(\d+) kills=(\d+) leaks=(\d+)", line)
        if m:
            won = m.group(1) == "true"
            lives0 = max(cur["lives0"] or 20, 1)
            note = 1.0 - int(m.group(2)) / lives0 if won else 2.0 - max(cur["waves"] - 1, 0) / max(cur["total"], 1)
            games.append({"won": won, "lives": int(m.group(2)), "lives0": lives0, "wave": cur["waves"], "waves": cur["total"],
                          "leaks": int(m.group(4)), "note": round(note, 3), "errors": out.count("SCRIPT ERROR")})
            cur = {"waves": 0, "total": 1, "lives0": None}
    if not games and "arrêt demandé" in out:
        games.append({"won": False, "lives": -1, "lives0": 20, "wave": cur["waves"], "waves": cur["total"], "leaks": -1, "note": 1.0,
                      "errors": out.count("SCRIPT ERROR"), "timeout": True})
    return label, games


def margin(args):
    """Marge du robot sur une carte : le multiplicateur de PV des monstres à partir duquel il perd (dichotomie,
    deux parties par essai). 1,30 = il tient encore avec des monstres 30 % plus résistants ; 0,80 = il lui faut des
    monstres 20 % plus faibles pour passer. C'est une mesure continue, là où « gagné / perdu » ne l'est pas."""
    m, speed, sem, steps = args[:4]
    extra = args[4] if len(args) > 4 else []
    lo, hi = 0.4, 2.6
    x = 1.0
    trace = []
    for _ in range(steps):
        with sem:
            with ThreadPoolExecutor(2) as ex:
                res = list(ex.map(play, [(m, [f"--map={m}", f"--hpmult={x:.3f}"] + extra, speed, 1500)] * 2))
        wins = sum(1 for _, g in res if g and g[0]["won"])
        trace.append((round(x, 3), wins))
        if wins == 2:
            lo = x
        elif wins == 0:
            hi = x
        else:
            lo, hi = max(lo, x / 1.06), min(hi, x * 1.06)
            break
        x = math.sqrt(lo * hi)
    return m, round(math.sqrt(lo * hi), 3), trace


def map_hp(m):
    return float(json.loads((GAME / "data" / "maps" / f"{m}.json").read_text(encoding="utf-8")).get("hp_mult", 1.0))


def calibrate(maps, t1, tn):
    hist = json.loads((ROOT / "audit" / "campaign_thresholds.json").read_text(encoding="utf-8"))
    n = len(maps)
    print(f"{'carte':28s} mesures  seuil   cible   hp_mult")
    for i, m in enumerate(maps):
        rows = hist.get(m, [])
        if not rows:
            print(f"{i + 1:2d} {m:25s} aucune mesure")
            continue
        seuil = math.exp(sum(math.log(h * g) for h, g in rows) / len(rows))
        target = t1 * (tn / t1) ** (i / max(n - 1, 1))
        new = round(seuil / target, 3)
        p = GAME / "data" / "maps" / f"{m}.json"
        raw = p.read_bytes().decode("utf-8")
        mm = re.search(r'"hp_mult": ([0-9.]+),', raw)
        old = float(mm.group(1))
        p.write_bytes((raw[:mm.start(1)] + f"{new:g}" + raw[mm.end(1):]).encode("utf-8"))
        print(f"{i + 1:2d} {m:25s} {len(rows):7d}  {seuil:5.3f}   {target:5.2f}   {old:.3f} -> {new:.3f}")


def opt(args, name, default):
    if name in args:
        i = args.index(name)
        v = args[i + 1]
        del args[i:i + 2]
        return type(default)(v)
    return default


def main():
    args = sys.argv[1:]
    runs, workers, speed = opt(args, "--runs", 2), opt(args, "--workers", 6), opt(args, "--speed", 10)
    seeds, stages = opt(args, "--seeds", 3), opt(args, "--stages", 6)
    hero = opt(args, "--hero", "")
    hero_args = [f"--hero={hero}"] if hero else []
    if "--heroes" in args:
        # each hero at the same level on the same maps: what it adds to the bot's margin (D97)
        lv = opt(args, "--level", 5)
        hmaps = [a for a in args if not a.startswith("--")]
        ids = ["none"] + list(json.loads((GAME / "data" / "heroes.json").read_text(encoding="utf-8"))["order"])
        sem = threading.Semaphore(max(1, workers // 2))
        jobs = [(m, speed, sem, 6, [f"--hero={h}", f"--hero-level={lv}"]) for h in ids for m in hmaps]
        with ThreadPoolExecutor(len(jobs)) as ex:
            got = list(ex.map(margin, jobs))
        table = {}
        for (m, _, _, _, ex_), (_, v, t) in zip(jobs, got):
            table.setdefault(ex_[0][7:], {})[m] = v
        base = table["none"]
        print(f"héros niveau {lv} — marge par carte, et gain moyen sur le robot sans héros")
        out = {}
        for h in ids:
            gains = [table[h][m] / base[m] for m in hmaps if base.get(m)]
            g = math.exp(sum(math.log(x) for x in gains) / len(gains)) if gains else 0
            out[h] = {"margins": table[h], "gain": round(g, 3)}
            print(f"  {h:24s} " + "  ".join(f"{table[h][m]:5.2f}" for m in hmaps) + f"   gain x{g:.2f}")
        (ROOT / "audit").mkdir(exist_ok=True)
        (ROOT / "audit" / "hero_balance.json").write_text(json.dumps({"level": lv, "maps": hmaps, "heroes": out}, indent=1), encoding="utf-8")
        return
    if "--ultimate" in args:
        # each stage of a seed played on its own (same wealth rules for all): the note must rise with the stage
        jobs = [((f"graine{s}", st), [f"--ultimate=mesure{s}", f"--stage={st}"], speed, 1500) for s in range(seeds) for st in range(1, stages + 1)]
        res = {}
        with ThreadPoolExecutor(workers) as ex:
            for label, games in ex.map(play, jobs):
                res.setdefault(label[0], {})[label[1]] = games[0]["note"] if games else None
        print("Mode Ultime — note du robot par étape (une colonne par graine)")
        mean = []
        for st in range(1, stages + 1):
            row = [res[f"graine{s}"].get(st) for s in range(seeds)]
            ok = [r for r in row if r is not None]
            mean.append(sum(ok) / len(ok) if ok else None)
            print(f"  étape {st:2d} : " + "  ".join("  —  " if r is None else f"{r:5.2f}" for r in row) + f"   moyenne {mean[-1]:.2f}")
        (ROOT / "audit" / "ultimate_difficulty.json").write_text(json.dumps({"stages": mean, "seeds": res}, indent=1), encoding="utf-8")
        drops = [i + 2 for i in range(len(mean) - 1) if mean[i + 1] is not None and mean[i] is not None and mean[i + 1] < mean[i] - 0.05]
        print("crescendo étape par étape : " + ("oui" if not drops else "non, baisse à l'étape " + ", ".join(map(str, drops))))
        # each stage is another generated map: one game per seed is near 0 or above 1, so the pairwise test above
        # catches noise; the slope of the least-squares line says where the difficulty goes
        pts = [(i + 1, v) for i, v in enumerate(mean) if v is not None]
        if len(pts) > 1:
            mx = sum(x for x, _ in pts) / len(pts)
            my = sum(y for _, y in pts) / len(pts)
            slope = sum((x - mx) * (y - my) for x, y in pts) / sum((x - mx) ** 2 for x, _ in pts)
            print(f"tendance : {slope:+.3f} de note par étape (" + ("monte" if slope > 0 else "ne monte pas") + ")")
        return
    maps = [m["id"] for m in json.loads((GAME / "data" / "campaign.json").read_text(encoding="utf-8"))["maps"] if m.get("playable")]
    only = [a for a in args if not a.startswith("--")]
    if "--calibrate" in args:
        calibrate(maps, opt(args, "--from", 1.43), opt(args, "--to", 0.80))
        return
    if "--margin" in args:
        sem = threading.Semaphore(max(1, workers // 2))
        jobs = [(m, speed, sem, 6, hero_args) for m in maps if not only or m in only]
        out_p = ROOT / "audit" / "campaign_margin.json"
        known = json.loads(out_p.read_text(encoding="utf-8")) if out_p.exists() and only else {}
        print(f"{'carte':28s} marge   essais (multiplicateur de PV : victoires sur 2)")
        with ThreadPoolExecutor(len(jobs)) as ex:
            res = {m: (v, t) for m, v, t in ex.map(margin, jobs)}
        prev = None
        drops = []
        for i, m in enumerate(maps):
            if m in res:
                known[m] = res[m][0]
                print(f"{i + 1:2d} {m:25s} {res[m][0]:5.2f}   " + "  ".join(f"{x:.2f}:{w}" for x, w in res[m][1]))
            if m in known:
                if prev is not None and known[m] > prev + 0.03:
                    drops.append(m)
                prev = known[m]
        (ROOT / "audit").mkdir(exist_ok=True)
        out_p.write_text(json.dumps(known, indent=1), encoding="utf-8")
        hist_p = ROOT / "audit" / "campaign_thresholds.json"
        hist = json.loads(hist_p.read_text(encoding="utf-8")) if hist_p.exists() else {}
        for m in res:
            hist.setdefault(m, []).append([map_hp(m), res[m][0]])
        hist_p.write_text(json.dumps(hist, indent=1), encoding="utf-8")
        if not only:
            print("crescendo (la marge baisse de carte en carte) : " + ("oui" if not drops else "non — plus faciles que la carte d'avant : " + ", ".join(drops)))
        return
    jobs = [(m, [f"--map={m}"], speed, 1500) for m in maps if not only or m in only for _ in range(runs)]
    res = {}
    with ThreadPoolExecutor(workers) as ex:
        for label, games in ex.map(play, jobs):
            res.setdefault(label, []).extend(games)
    out = []
    print(f"{'carte':28s} note   parties")
    for i, m in enumerate(maps):
        if m not in res:
            continue
        g = res[m]
        note = sum(x["note"] for x in g) / len(g) if g else None
        desc = "  ".join(("gagnée %d/%d vies" % (x["lives"], x["lives0"])) if x["won"] else ("perdue vague %d/%d" % (x["wave"], x["waves"])) for x in g)
        err = sum(x.get("errors", 0) for x in g)
        print(f"{i + 1:2d} {m:25s} {note if note is None else round(note, 2)!s:5s}  {desc}" + (f"  ERREURS {err}" if err else ""))
        out.append({"map": m, "index": i + 1, "note": note, "games": g})
    notes = [o["note"] for o in out if o["note"] is not None]
    drops = [out[i + 1]["map"] for i in range(len(out) - 1) if out[i + 1]["note"] is not None and out[i]["note"] is not None
             and out[i + 1]["note"] < out[i]["note"] - 0.10]
    print("crescendo (tolérance 0,10) : " + ("oui" if not drops else "non — plus faciles que la carte d'avant : " + ", ".join(drops)))
    if not only:
        (ROOT / "audit").mkdir(exist_ok=True)
        (ROOT / "audit" / "campaign_difficulty.json").write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
