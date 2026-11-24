"""Plan de difficulté de la campagne (EX-241, D81).

Calcule, de la première carte à la dernière carte prévue (data/campaign.json en liste 18), une progression
lisse et strictement croissante, puis l'écrit dans game/data/difficulty_plan.json. Les cartes qui restent à
composer prennent leurs cibles dans ce fichier au lieu de recopier la carte d'avant (ce qui propageait ses
écarts), et le Mode Ultime y lit sur quelle carte se caler (EX-242).

Méthode (unité : PV effectifs, comme la règle EX-174 : PV / (1 - résistance moyenne))
  1. Chaque carte existante est mesurée : PV effectifs de chaque vague, primes, kamas de départ.
  2. L'indice de difficulté d'une carte est le total des PV effectifs qu'elle envoie rapporté au total des
     kamas qu'elle donne (départ + primes) : ce que chaque kama dépensé doit abattre. Il ne dépend ni de la
     longueur de la carte ni de son bestiaire.
  3. L'indice, les primes par vague et les kamas de départ sont ajustés sur les cartes existantes (loi
     géométrique du rang pour les deux premiers, droite pour les kamas) et prolongés jusqu'à la dernière
     carte. L'indice du plan est donc strictement croissant par construction. Le nombre de vagues est celui
     de campaign.json.
  4. Le total de PV effectifs d'une carte (indice x kamas) est réparti entre ses vagues selon une forme
     commune : de la première à la dernière vague ordinaire en puissance de l'avancement, puis la vague du
     boss ; les trois paramètres de la forme (rapport dernière/première, rapport boss/dernière, exposant)
     sont ceux des cartes existantes. Les pointes des vagues de mini-boss restent au choix de la carte.

Usage
  python tools/build/difficulty_plan.py            écrit le plan et affiche le tableau (plan / réel / écart)
  python tools/build/difficulty_plan.py --check    n'écrit rien ; code 1 si le plan n'est pas croissant
  python tools/build/difficulty_plan.py --growth 1.04   impose la croissance de l'indice par carte (par défaut :
                                                         celle mesurée sur les cartes existantes)
"""
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "game" / "data"
OUT = DATA / "difficulty_plan.json"

# Calage du Mode Ultime (EX-242) : ses réglages ont été faits sur cette carte (data/ultimate.json "stage"), où une
# étape 1 envoie 1,10 fois ce que la carte envoie à richesse égale (mesuré par --ultimatetest). Quand la campagne
# s'allonge, ils suivent le plan dans le rapport de la nouvelle dernière carte à celle-ci.
CALIBRATION = {"map": "plage_corail", "wave_ref_ehp": 1450.0, "start_kamas": 820.0, "bounty_total": 4300.0}


def load(name):
    return json.loads((DATA / name).read_text(encoding="utf-8"))


def ehp(m):
    res = m.get("res", [0] * 5)
    mean = sum(res) / max(len(res), 1)
    return m["hp"] / (1 - min(max(mean, -50), 60) / 100)


def measure_ehp(m, monsters):
    """(PV effectifs, primes, boss ?) de chaque vague d'une carte existante."""
    out = []
    for w in m["waves"]:
        e = sum(ehp(monsters[g["monster"]]) * g["count"] for g in w["groups"])
        b = sum(monsters[g["monster"]].get("bounty", 1) * g["count"] for g in w["groups"])
        out.append((e * m.get("hp_mult", 1.0) * w.get("hp_mult", 1.0), b, bool(w.get("boss"))))
    return out


def fit_geometric(xs, ys):
    """ys ~ a * g ** x (moindres carrés sur le logarithme). Renvoie (a, g)."""
    n = len(xs)
    ly = [math.log(y) for y in ys]
    mx, my = sum(xs) / n, sum(ly) / n
    sxx = sum((x - mx) ** 2 for x in xs)
    b = sum((x - mx) * (y - my) for x, y in zip(xs, ly)) / sxx
    return math.exp(my - b * mx), math.exp(b)


def fit_line(xs, ys):
    n = len(xs)
    mx, my = sum(xs) / n, sum(ys) / n
    b = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sum((x - mx) ** 2 for x in xs)
    return my - b * mx, b


def shape(first, last, n, gamma):
    """Forces des n vagues ordinaires, de `first` à `last`, en puissance de l'avancement."""
    return [first + (last - first) * (i / max(n - 1, 1)) ** gamma for i in range(n)]


def median(v):
    v = sorted(v)
    n = len(v)
    return v[n // 2] if n % 2 else (v[n // 2 - 1] + v[n // 2]) / 2.0


def main():
    check = "--check" in sys.argv
    growth = None
    if "--growth" in sys.argv:
        growth = float(sys.argv[sys.argv.index("--growth") + 1])
    campaign = load("campaign.json")["maps"]
    monsters = load("monsters.json")["monsters"]
    real = {}
    for rank, entry in enumerate(campaign):
        if entry.get("playable") and (DATA / "maps" / f"{entry['id']}.json").exists():
            m = load(f"maps/{entry['id']}.json")
            real[rank] = (m, measure_ehp(m, monsters))
    ranks = sorted(real)

    def facts(rank):
        m, waves = real[rank]
        reg = [w[0] for w in waves if not w[2]]
        boss = [w[0] for w in waves if w[2]]
        total = sum(w[0] for w in waves)
        bounty = sum(w[1] for w in waves)
        return {"waves": len(waves), "start_kamas": m["start_kamas"], "bounty_total": int(bounty), "ehp_total": round(total),
                "first_wave": round(reg[0]), "last_wave": round(reg[-1]), "boss_wave": round(boss[-1] if boss else reg[-1]),
                "index": total / (m["start_kamas"] + bounty), "_reg": reg}

    act = {r: facts(r) for r in ranks}
    i_a, i_g = fit_geometric(ranks, [act[r]["index"] for r in ranks])
    b_a, b_g = fit_geometric(ranks, [act[r]["bounty_total"] / act[r]["waves"] for r in ranks])
    k0, k1 = fit_line(ranks, [act[r]["start_kamas"] for r in ranks])
    if growth is not None:
        i_g = growth
    # forme commune : exposant qui colle le mieux aux vagues ordinaires, rapports médians
    best = (1e30, 1.0)
    for k in range(8, 41):
        gamma = k / 10.0
        err = 0.0
        for r in ranks:
            reg = act[r]["_reg"]
            fit = shape(reg[0], reg[-1], len(reg), gamma)
            err += sum((math.log(a) - math.log(b)) ** 2 for a, b in zip(reg, fit)) / len(reg)
        if err < best[0]:
            best = (err, gamma)
    gamma = best[1]
    rho = median([act[r]["last_wave"] / act[r]["first_wave"] for r in ranks])
    beta = median([act[r]["boss_wave"] / act[r]["last_wave"] for r in ranks])

    def planned(rank):
        n = int(campaign[rank].get("waves", 10))
        start = int(round((k0 + k1 * rank) / 10.0) * 10)
        bounty = int(round(b_a * b_g ** rank * n))
        index = i_a * i_g ** rank
        total = index * (start + bounty)
        unit = shape(1.0, rho, n - 1, gamma) + [rho * beta]   # la forme, première vague = 1
        first = total / sum(unit)
        return {"waves": n, "start_kamas": start, "bounty_total": bounty, "ehp_total": round(total),
                "first_wave": round(first), "last_wave": round(first * rho), "boss_wave": round(first * rho * beta),
                "index": round(index, 3), "wave_ehp": [round(first * u) for u in unit]}

    plan = [planned(r) for r in range(len(campaign))]
    cal_rank = next(i for i, e in enumerate(campaign) if e["id"] == CALIBRATION["map"])
    cal = act.get(cal_rank, plan[cal_rank])  # the calibration map as it really is
    rows = []
    ok = True
    for rank, entry in enumerate(campaign):
        p = plan[rank]
        if rank > 0 and p["index"] <= plan[rank - 1]["index"]:
            ok = False
        row = {"id": entry["id"], "name": entry["name"], "rank": rank + 1, "playable": bool(entry.get("playable"))}
        row.update(p)
        # réglages du Mode Ultime si cette carte est la dernière de la campagne : la carte telle qu'elle existe
        # (ou, tant qu'elle n'est pas composée, telle que le plan la prévoit) rapportée à la carte de calage réelle
        x = act.get(rank, p)
        row["ultimate"] = {
            "wave_ref_ehp": round(CALIBRATION["wave_ref_ehp"] * (x["ehp_total"] / x["waves"]) / (cal["ehp_total"] / cal["waves"]), 1),
            "start_kamas": int(round(CALIBRATION["start_kamas"] * x["start_kamas"] / cal["start_kamas"] / 10.0) * 10),
            "bounty_total": int(round(CALIBRATION["bounty_total"] * x["bounty_total"] / cal["bounty_total"] / 10.0) * 10),
        }
        if rank in act:
            a = {k: v for k, v in act[rank].items() if not k.startswith("_")}
            a["index"] = round(a["index"], 3)
            a["index_gap_pct"] = round((a["index"] / p["index"] - 1) * 100, 1)
            row["actual"] = a
        rows.append(row)
    out = {
        "_doc": "Plan de difficulté de la campagne (EX-241, D81), produit par tools/build/difficulty_plan.py : ne pas modifier à la main. "
                "PV effectifs = PV / (1 - résistance moyenne). index = PV effectifs envoyés par kama donné (départ + primes). "
                "wave_ehp = cibles des vagues (la dernière est celle du boss). ultimate = réglages du Mode Ultime si la carte est la dernière.",
        "laws": {"index": {"at_rank_1": round(i_a, 3), "per_map": round(i_g, 4)},
                 "bounty_per_wave": {"at_rank_1": round(b_a, 1), "per_map": round(b_g, 4)},
                 "start_kamas": {"at_rank_1": round(k0, 1), "per_map": round(k1, 1)},
                 "shape": {"last_over_first": round(rho, 2), "boss_over_last": round(beta, 2), "gamma": gamma}},
        "forced_growth": growth, "calibration": CALIBRATION,
        "maps": rows,
    }
    print(f"indice : {i_a:.2f} à la carte 1, x{i_g:.4f} par carte ; primes par vague : {b_a:.0f}, x{b_g:.4f} ; kamas : {k0:.0f} +{k1:.1f} par carte")
    print(f"forme : dernière vague = {rho:.2f} x la première, boss = {beta:.2f} x la dernière, exposant {gamma}")
    print(f"{'carte':28s} {'vagues':>6s} {'kamas':>6s} {'primes':>7s} {'1re':>6s} {'dern.':>6s} {'boss':>6s} {'total':>7s} {'indice':>7s} | {'réel':>6s} {'écart':>7s}")
    for r in rows:
        a = r.get("actual")
        print(f"{r['rank']:2d} {r['id']:25s} {r['waves']:6d} {r['start_kamas']:6d} {r['bounty_total']:7d} {r['first_wave']:6d} {r['last_wave']:6d} "
              f"{r['boss_wave']:6d} {r['ehp_total']:7d} {r['index']:7.3f} | " + (f"{a['index']:6.3f} {a['index_gap_pct']:+6.1f}%" if a else "   à composer"))
    last = rows[-1]
    print(f"Mode Ultime calé sur {rows[max(ranks)]['id']} aujourd'hui : {rows[max(ranks)]['ultimate']}")
    print(f"Mode Ultime calé sur {last['id']} quand la campagne sera complète : {last['ultimate']}")
    print("plan strictement croissant :", "oui" if ok else "NON")
    if not check:
        OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")
        print("écrit :", OUT)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
