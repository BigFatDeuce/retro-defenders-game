class_name Combat
extends RefCounted
## Damage maths shared by towers, summons, traps and player spells.

const RES_MIN := -50.0
const RES_MAX := 75.0
## Game pace (EX-172, EX-265, EX-288, EX-289): the data files hold the real figures (attacks per second,
## damage per hit, recharges in seconds, walking speeds); no global multiplier is layered on them (EX-321).
## Blockers (summons, hero) against the map's difficulty: a monster hits them harder where it is tougher, by the
## square root of its HP multiplier (the late maps' monsters no longer fight like the first maps' ones).
const MONSTER_DMG_HP_EXP := 0.5
const BOSS_CLEAVE := 130.0       ## a boss's blow also lands on every blocker this close to it
const BOSS_HOLD := 4.0           ## seconds a boss can be held in a row before it breaks through
const BOSS_CHARGE := 2.5         ## seconds a boss cannot be blocked after breaking through


## Final damage after resistances and vulnerabilities.
## res: Array of 5 percentages [neutre, terre, feu, eau, air]; vuln: element -> extra % taken.
static func resolve(amount: float, element: String, res: Array, vuln: Dictionary) -> float:
	var idx := DB.element_index(element)
	var r := float(res[idx]) if idx < res.size() else 0.0
	r -= float(vuln.get(element, 0.0)) + float(vuln.get("all", 0.0))
	r = clampf(r, RES_MIN, RES_MAX)
	return maxf(1.0, amount * (1.0 - r / 100.0))


static func roll(dmg: Array) -> float:
	if dmg.is_empty():
		return 0.0
	return randf_range(float(dmg[0]), float(dmg[1]))


## Chance (0..1) that a monster shrugs off a slow (MP) or a delay (AP), from its Dofus dodge values.
## Normal monsters (dodge < 20) are barely affected; bosses (200+) resist ~75 %.
static func resist_chance(dodge: float) -> float:
	return clampf(dodge / (dodge + 70.0), 0.0, 0.85)


## Element whose resistance is the highest (used by Pandawa "auto" vulnerability).
static func best_resist_element(res: Array) -> String:
	var best := 0
	for i in res.size():
		if float(res[i]) > float(res[best]):
			best = i
	return DB.ELEMENTS[best]
