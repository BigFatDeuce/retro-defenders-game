class_name HealthPill
extends RefCounted
## Small rounded health bar drawn above units: dark rim, fill from green to red by remaining health
## (allies stay green), a white trail for recent damage, a soft top highlight.


static func draw(ci: CanvasItem, center: Vector2, w: float, ratio: float, trail: float, ally := false, color := Color(0, 0, 0, 0)) -> void:
	ratio = clampf(ratio, 0.0, 1.0)
	var h := 8.0
	var r := Rect2(center.x - w / 2.0, center.y, w, h)
	_pill(ci, r.grow(2.0), Color(0.06, 0.04, 0.03, 0.85))
	_pill(ci, r, Color(0.2, 0.12, 0.1, 0.9))
	# recent damage: a short warm trail (a long white one on a nearly empty bar read as a stray dash)
	if trail > ratio + 0.01 and ratio > 0.0:
		_pill(ci, Rect2(r.position, Vector2(w * clampf(trail, 0.0, 1.0), h)), Color(1.0, 0.72, 0.45, 0.6))
	var c := color
	if c.a == 0.0:
		# full in green (blue in the colour-blind mode, EX-368), half in yellow, nearly dead in red (vermilion)
		var full := Color("4aa8f0") if UITheme.colorblind else Color("7ad04a")
		var low := Color("e2551b") if UITheme.colorblind else Color("e8452f")
		c = (Color("4aa8f0") if UITheme.colorblind else Color("6fd24a")) if ally else (low.lerp(Color("f2c12e"), clampf(ratio * 2.0, 0.0, 1.0)) if ratio < 0.5 else Color("f2c12e").lerp(full, (ratio - 0.5) * 2.0))
	if ratio > 0.0:
		var fw := maxf(w * ratio, h)  # a nearly dead monster still shows a red cap, never an empty bar
		_pill(ci, Rect2(r.position, Vector2(fw, h)), c)
		_pill(ci, Rect2(r.position + Vector2(1, 1), Vector2(fw - 2, h * 0.4)), Color(1, 1, 1, 0.22))


static func _pill(ci: CanvasItem, r: Rect2, c: Color) -> void:
	if r.size.x <= 0.5:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(int(minf(r.size.y, r.size.x) / 2.0))
	sb.anti_aliasing = true
	ci.draw_style_box(sb, r)
