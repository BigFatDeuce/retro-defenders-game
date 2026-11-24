"""Police de symboles du jeu : game/assets/fonts/RDSymbols.ttf (EX-250, EX-258).

Nunito et Fredoka ne contiennent ni étoiles, ni flèches, ni pictogrammes : sous Windows le moteur les prenait dans
les polices du système, ce qui ne marche ni dans un navigateur ni de façon sûre sur Android. Cette police, dessinée
ici en polygones (aucune ressource externe), sert de police de secours aux deux autres : les symboles Unicode déjà
employés dans les textes (★ ☆ ▶ ◀ ▲ ▼ ♛ ✦ ✶ ◎ ♥ ✓ 🔒) et des pictogrammes d'interface en zone privée (U+E000…),
nommés dans game/src/ui/ui_theme.gd (UITheme.ICON).

    python tools/build/symbol_font.py
"""
import math
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "game" / "assets" / "fonts" / "RDSymbols.ttf"
EM, ASC, DESC = 1000, 820, -180
CX, CY = 500, 330  # centre des symboles : à mi-hauteur des capitales
# Centre optique visé à l'écran : chaque symbole est recalé sur le centre de son propre contour (EX-264). Mesuré
# dans un disque du jeu, un symbole centré à 330 tombait 2 px trop bas à 80 px : 354 le met au milieu de la ligne.
CY_INK = 354


def area(pts):
    return sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts))) / 2.0


def solid(pts):
    """Contour plein (sens horaire en TrueType)."""
    return list(pts) if area(pts) < 0 else list(reversed(pts))


def hole(pts):
    return list(reversed(solid(pts)))


def circle(cx, cy, r, n=40, a0=0.0, a1=math.tau):
    return [(cx + r * math.cos(a0 + (a1 - a0) * i / n), cy + r * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n)]


def star(cx, cy, r_out, r_in, points, rot=math.pi / 2):
    out = []
    for i in range(points * 2):
        r = r_out if i % 2 == 0 else r_in
        a = rot + math.pi * i / points
        out.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return out


def rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def rot(pts, ang, cx=CX, cy=CY):
    c, s = math.cos(ang), math.sin(ang)
    return [(cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c) for x, y in pts]


def glyphs():
    g = {}
    g[0x2605] = [solid(star(CX, CY, 430, 185, 5))]
    g[0x2606] = [solid(star(CX, CY, 430, 185, 5)), hole(star(CX, CY - 4, 290, 122, 5))]
    g[0x25B6] = [solid([(230, CY - 330), (230, CY + 330), (820, CY)])]
    g[0x25C0] = [solid([(770, CY - 330), (770, CY + 330), (180, CY)])]
    g[0x25B2] = [solid([(CX - 340, CY - 270), (CX + 340, CY - 270), (CX, CY + 330)])]
    g[0x25BC] = [solid([(CX - 340, CY + 270), (CX + 340, CY + 270), (CX, CY - 330)])]
    # couronne
    g[0x265B] = [solid([(150, 60), (850, 60), (850, 160), (150, 160)]),
                 solid([(150, 210), (90, 620), (300, 420), (500, 720), (700, 420), (910, 620), (850, 210)])]
    g[0x2726] = [solid(star(CX, CY, 440, 120, 4))]
    g[0x2736] = [solid(star(CX, CY, 420, 190, 6))]
    g[0x25CE] = [solid(circle(CX, CY, 400)), hole(circle(CX, CY, 290)), solid(circle(CX, CY, 150))]
    # cœur : deux lobes et une pointe
    heart = []
    for i in range(60):
        t = math.tau * i / 60
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        heart.append((CX + x * 25, CY + 30 + y * 25))
    g[0x2665] = [solid(heart)]
    g[0x2713] = [solid([(140, 330), (250, 440), (420, 270), (760, 640), (870, 530), (420, 50)])]
    lock = [solid(rect(220, 20, 780, 430)),
            solid(circle(CX, 430, 230, 30, 0, math.pi) + [(CX - 230, 430)]),
            hole(circle(CX, 430, 130, 30, 0, math.pi) + [(CX - 130, 430)]),
            hole(circle(CX, 250, 60, 20))]
    g[0x1F512] = lock
    g[0xE00A] = lock
    # épée (campagne) : lame en diagonale, garde, pommeau
    blade = [(CX - 50, CY - 150), (CX + 50, CY - 150), (CX + 50, CY + 330), (CX, CY + 430), (CX - 50, CY + 330)]
    guard = rect(CX - 210, CY - 210, CX + 210, CY - 140)
    grip = rect(CX - 34, CY - 370, CX + 34, CY - 210)
    pommel = circle(CX, CY - 390, 62, 20)
    g[0xE000] = [solid(rot(p, -math.pi / 4)) for p in (blade, guard, grip, pommel)]
    # drapeau (ralliement)
    g[0xE001] = [solid(rect(230, 0, 300, 740)), solid([(300, 740), (820, 590), (300, 400)]), solid(rect(150, 0, 380, 60))]
    # engrenage (options)
    teeth = []
    for i in range(8):
        a = math.tau * i / 8
        for da, r in ((-0.20, 300), (-0.13, 420), (0.13, 420), (0.20, 300)):
            teeth.append((CX + r * math.cos(a + da), CY + r * math.sin(a + da)))
    g[0xE002] = [solid(teeth), hole(circle(CX, CY, 140, 30))]
    # coupe (succès)
    g[0xE003] = [solid([(260, 720), (740, 720), (700, 420), (560, 300), (560, 150), (700, 150), (700, 60), (300, 60), (300, 150), (440, 150), (440, 300), (300, 420)]),
                 solid(rect(120, 520, 290, 700)), hole(rect(190, 580, 262, 640)),
                 solid(rect(710, 520, 880, 700)), hole(rect(738, 580, 810, 640))]
    # patte (bestiaire)
    g[0xE004] = [solid(circle(CX, CY - 110, 210, 30)), solid(circle(CX - 290, CY + 110, 105, 20)), solid(circle(CX - 110, CY + 290, 110, 20)),
                 solid(circle(CX + 110, CY + 290, 110, 20)), solid(circle(CX + 290, CY + 110, 105, 20))]
    # bouclier (classes)
    g[0xE005] = [solid([(180, 700), (820, 700), (820, 360), (500, -40), (180, 360)]), hole([(270, 620), (730, 620), (730, 390), (500, 100), (270, 390)]),
                 solid([(360, 540), (640, 540), (640, 410), (500, 240), (360, 410)])]
    # infini (Mode Ultime) : deux anneaux
    g[0xE006] = [solid(circle(CX - 205, CY, 250, 36)), hole(circle(CX - 205, CY, 140, 30)),
                 solid(circle(CX + 205, CY, 250, 36)), hole(circle(CX + 205, CY, 140, 30))]
    # sortie (quitter) : cadre ouvert et flèche
    g[0xE007] = [solid(rect(140, 20, 560, 110)), solid(rect(140, 20, 230, 660)), solid(rect(140, 570, 560, 660)),
                 solid([(400, 290), (650, 290), (650, 170), (900, 340), (650, 510), (650, 390), (400, 390)])]
    # cible (ciblage)
    g[0xE008] = [solid(circle(CX, CY, 360)), hole(circle(CX, CY, 270)), solid(circle(CX, CY, 110, 24)),
                 solid(rect(CX - 36, CY + 300, CX + 36, CY + 460)), solid(rect(CX - 36, CY - 460, CX + 36, CY - 300)),
                 solid(rect(CX + 300, CY - 36, CX + 460, CY + 36)), solid(rect(CX - 460, CY - 36, CX - 300, CY + 36))]
    # pièce (vente, kamas)
    g[0xE009] = [solid(circle(CX, CY, 400)), hole(circle(CX, CY, 310)), solid(rect(CX - 60, CY - 200, CX + 60, CY + 200))]
    # éclair (sorts)
    g[0xE00C] = [solid([(560, 780), (240, 300), (470, 300), (400, -120), (760, 420), (520, 420)])]
    # pause
    g[0xE00D] = [solid(rect(250, 20, 420, 640)), solid(rect(580, 20, 750, 640))]
    # livre (évolutions, bestiaire)
    g[0xE00E] = [solid([(90, 620), (460, 680), (460, 60), (90, 120)]), solid([(540, 680), (910, 620), (910, 120), (540, 60)])]
    # flèche vers le haut (amélioration)
    g[0xE00F] = [solid([(500, 760), (860, 400), (640, 400), (640, 0), (360, 0), (360, 400), (140, 400)])]
    # crâne (difficulté)
    g[0xE010] = [solid(circle(CX, CY + 110, 330, 36)), solid(rect(CX - 190, CY - 330, CX + 190, CY - 60)),
                 hole(circle(CX - 135, CY + 110, 85, 20)), hole(circle(CX + 135, CY + 110, 85, 20)),
                 hole([(CX, CY - 20), (CX - 45, CY - 110), (CX + 45, CY - 110)]),
                 hole(rect(CX - 95, CY - 330, CX - 55, CY - 190)), hole(rect(CX + 55, CY - 330, CX + 95, CY - 190)),
                 hole(rect(CX - 20, CY - 330, CX + 20, CY - 190))]
    # sablier (recharge)
    g[0xE011] = [solid(rect(200, 660, 800, 740)), solid(rect(200, -80, 800, 0)),
                 solid([(250, 660), (750, 660), (540, 330), (750, 0), (250, 0), (460, 330)])]
    # bulle de dialogue (Discord du jeu, EX-284) : coins arrondis, une queue en bas à gauche, trois points
    def rounded(x0, y0, x1, y1, r):
        pts = []
        for cx, cy, a0 in ((x1 - r, y1 - r, 0.0), (x0 + r, y1 - r, math.pi / 2), (x0 + r, y0 + r, math.pi), (x1 - r, y0 + r, 3 * math.pi / 2)):
            pts += [(cx + r * math.cos(a0 + math.pi / 2 * i / 8), cy + r * math.sin(a0 + math.pi / 2 * i / 8)) for i in range(9)]
        return pts
    bubble = rounded(80, 120, 920, 740, 170)
    g[0xE012] = [solid(bubble), solid([(220, 160), (420, 160), (170, -60)])]         + [hole(circle(x, 430, 75, 20)) for x in (300, 500, 700)]
    # anneau serti d'une gemme (collection d'objets, EX-328)
    g[0xE013] = [solid(circle(CX, CY - 120, 330, 40)), hole(circle(CX, CY - 120, 230, 36)),
                 solid([(CX, CY + 470), (CX + 190, CY + 300), (CX, CY + 140), (CX - 190, CY + 300)])]
    # buste (profils de joueur, EX-337) : une tête ronde au-dessus d'épaules en demi-disque
    g[0xE014] = [solid(circle(CX, CY + 240, 175, 36)), solid(circle(CX, -70, 390, 40, 0.0, math.pi))]
    # ---- symboles des éléments de carte et des options
    wave = lambda y: ([(120 + 760 * i / 24, y + 70 * math.sin(math.tau * i / 12) + 45) for i in range(25)]
                      + [(880 - 760 * i / 24, y + 70 * math.sin(math.tau * (24 - i) / 12) - 45) for i in range(25)])
    g[0x2248] = [solid(wave(CY + 150)), solid(wave(CY - 150))]
    # note de musique
    g[0x266A] = [solid(circle(360, 120, 150, 30)), solid(rect(440, 120, 510, 720)), solid([(510, 720), (780, 560), (780, 420), (510, 580)])]
    # marteau et pioche croisés, réduits à un marteau
    g[0x2692] = [solid(rot(rect(CX - 45, CY - 420, CX + 45, CY + 260), -math.pi / 4)), solid(rot(rect(CX - 230, CY + 200, CX + 230, CY + 400), -math.pi / 4))]
    # fleur
    g[0x273F] = [solid(circle(CX + 250 * math.cos(math.tau * i / 5 + math.pi / 2), CY + 250 * math.sin(math.tau * i / 5 + math.pi / 2), 170, 24)) for i in range(5)] \
        + [solid(circle(CX, CY, 150, 24))]
    cross = rect(CX - 60, CY - 380, CX + 60, CY + 380)
    g[0x2715] = [solid(rot(cross, math.pi / 4)), solid(rot(cross, -math.pi / 4))]
    g[0x2714] = g[0x2713]
    g[0x25A3] = [solid(rect(140, -30, 860, 690)), hole(rect(220, 50, 780, 610)), solid(rect(330, 160, 670, 500))]
    g[0x221A] = [solid([(100, 330), (220, 400), (360, 150), (620, 760), (900, 760), (900, 680), (680, 680), (380, -60), (300, -60), (150, 280)])]
    g[0x1D65] = [solid([(260, 420), (380, 420), (500, 160), (620, 420), (740, 420), (560, 20), (440, 20)])]
    # flèche à droite (« Options → Code ») et flèche vers une barre (carte Sauvegarde des options)
    g[0x2192] = [solid(rect(110, CY - 65, 620, CY + 65)), solid([(540, CY + 260), (890, CY), (540, CY - 260)])]
    g[0x2913] = [solid(rect(430, 330, 570, 760)), solid([(200, 380), (800, 380), (500, 70)]), solid(rect(180, -70, 820, 20))]
    return g


def main():
    gl = glyphs()
    names = {cp: "uni%04X" % cp if cp <= 0xFFFF else "u%05X" % cp for cp in gl}
    order = [".notdef", "space"] + [names[cp] for cp in gl]
    fb = FontBuilder(EM, isTTF=True)
    fb.setupGlyphOrder(order)
    cmap = {0x20: "space"}
    cmap.update({cp: names[cp] for cp in gl})
    fb.setupCharacterMap(cmap)
    glyf = {}
    lsb = {}
    for n in (".notdef", "space"):
        glyf[n] = TTGlyphPen(None).glyph()
        lsb[n] = 0
    for cp, contours in gl.items():
        # the symbol's outline centred on (CX, CY_INK): a drawing that leaned to one side (sword, flag, bolt)
        # sits in the middle of its disc or line like the others (EX-264)
        xs = [p[0] for c in contours for p in c]
        ys = [p[1] for c in contours for p in c]
        dx = CX - (min(xs) + max(xs)) / 2.0
        dy = CY_INK - (min(ys) + max(ys)) / 2.0
        contours = [[(p[0] + dx, p[1] + dy) for p in c] for c in contours]
        lsb[names[cp]] = round(min(xs) + dx)
        pen = TTGlyphPen(None)
        for c in contours:
            pen.moveTo((round(c[0][0]), round(c[0][1])))
            for p in c[1:]:
                pen.lineTo((round(p[0]), round(p[1])))
            pen.closePath()
        glyf[names[cp]] = pen.glyph()
    fb.setupGlyf(glyf)
    # the left side bearing must be the outline's real left edge: with 0 everywhere the engine drew every symbol
    # flush left in its advance, narrow ones up to 20 px off centre in a 160 px disc (EX-264)
    fb.setupHorizontalMetrics({n: (EM if n not in (".notdef", "space") else 300, lsb[n]) for n in order})
    fb.setupHorizontalHeader(ascent=ASC, descent=DESC)
    fb.setupNameTable({"familyName": "RD Symbols", "styleName": "Regular"})
    fb.setupOS2(sTypoAscender=ASC, sTypoDescender=DESC, usWinAscent=ASC, usWinDescent=-DESC)
    fb.setupPost()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    fb.save(str(OUT))
    print("écrit :", OUT, "—", len(gl), "symboles")


if __name__ == "__main__":
    main()
