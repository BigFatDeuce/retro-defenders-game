class_name SpellText
extends RefCounted
## Spells told in words, from their own figures (spells.json): the tower panel's tooltips and the class sheets of
## the main menu (EX-426) say the same thing.

const KIND := {
	"projectile": "Projectile", "instant": "Frappe directe", "line": "Ligne", "aoe": "Zone", "self_aoe": "Zone autour de soi",
	"debuff_aoe": "Malus de zone", "glyph": "Glyphe au sol", "trap": "Piège", "push": "Poussée",
	"heal_allies": "Soin des alliés", "shield_allies": "Bouclier des alliés", "buff_self": "Bonus personnel",
	"buff_towers": "Bonus des tours proches", "buff_summons": "Bonus des invocations", "passive": "Passif",
}
const TARGET := {
	"densest": "vise le groupe le plus serré", "strongest": "vise le monstre le plus robuste",
	"first": "vise le monstre le plus avancé", "path_ahead": "posé sur le chemin, devant les monstres",
}
const BUFF := {"rate": "cadence", "dmg": "dégâts", "range": "portée", "crit": "critiques"}


## One line: damage and element, area, cooldown, effects, the spell's own description.
static func spell_text(sp: Dictionary, sep := "  ·  ") -> String:
	var parts: Array = []
	if sp.has("dmg") and float(sp["dmg"][1]) > 0:
		parts.append("%d–%d %s" % [sp["dmg"][0], sp["dmg"][1], UITheme.element_name(String(sp.get("el", "neutre")))])
	if int(sp.get("multishot", 0)) > 1:
		parts.append(I18n.t("%d tirs") % int(sp["multishot"]))
	if sp.has("radius"):
		parts.append(I18n.t("zone %d") % int(sp["radius"]))
	if sp.has("length"):
		parts.append(I18n.t("ligne de %d") % int(sp["length"]))
	if int(sp.get("max", 0)) > 0:
		parts.append(I18n.t("%d à la fois") % int(sp["max"]))
	if sp.has("cd"):
		parts.append(I18n.t("recharge %ds") % int(sp["cd"]))
	for e in sp.get("effects", []):
		var et := effect_text(e)
		if et != "":
			parts.append(et)
	if sp.has("desc"):
		parts.append(String(sp["desc"]))
	return sep.join(parts)


static func effect_text(e: Dictionary) -> String:
	match String(e.get("type", "")):
		"slow": return I18n.t("ralentit %d%% (%ss)") % [e["pct"], e["dur"]]
		"dot": return I18n.t("poison %d/s (%ss)") % [e["dmg"], e["dur"]]
		"vuln": return I18n.t("vulnérabilité %d%%") % e["pct"]
		"stun": return I18n.t("étourdit %ss") % e["dur"]
		"ap_delay": return I18n.t("retrait de PA %ss") % e["dur"]
		"weaken": return I18n.t("affaiblit %d%%") % e["pct"]
		"push": return I18n.t("repousse")
		"gold": return I18n.t("+%d kamas") % e["amount"]
		"heal": return I18n.t("soigne %d") % e["amount"]
		"shield": return I18n.t("bouclier %d") % e["amount"]
		"execute": return I18n.t("achève sous %d%% PV") % e["below"]
		"gamble": return I18n.t("dégâts ×%.1f à ×%.1f") % [e["min"], e["max"]]
		"crit": return I18n.t("+%d%% critiques") % e["chance"]
		"rate_buff": return I18n.t("+%d%% cadence alliée") % e["pct"]
		"lifesteal": return I18n.t("vol de vie %d%%") % e["pct"]
		"thorns": return I18n.t("renvoie %d dégâts") % int(e["dmg"])
		"summon_dmg": return I18n.t("+%d%% dégâts des invocations") % int(e["pct"])
		"dmg_buff": return I18n.t("+%d%% dégâts") % int(e["pct"])
		"revive": return I18n.t("relève une invocation tombée")
		"random_buff":
			var names: Array = []
			for k in e.get("pool", []):
				names.append(I18n.t(String(BUFF.get(k, k))))
			return I18n.t("bonus au hasard : %s") % ", ".join(names)
	return ""


## What kind of spell it is ("Zone", "Piège"...), and whom it aims at when it says so.
static func kind_text(sp: Dictionary) -> String:
	var t := I18n.t(String(KIND.get(String(sp.get("kind", "")), sp.get("kind", ""))))
	if TARGET.has(String(sp.get("target", ""))):
		t += ", " + I18n.t(String(TARGET[sp["target"]]))
	return t
