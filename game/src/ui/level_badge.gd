class_name LevelBadge
extends Control
## A hero's level, made to be seen (EX-297): a round gold-rimmed medal, "NIV." over a big number, laid over the
## hero's portrait (battle, preparation, hero list).

var level := 1
var diameter := 56.0


static func make(p_level: int, p_diameter := 56.0) -> LevelBadge:
	var b := LevelBadge.new()
	b.level = p_level
	b.diameter = p_diameter
	b.custom_minimum_size = Vector2.ONE * p_diameter
	b.size = b.custom_minimum_size
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _draw() -> void:
	var c := Vector2.ONE * diameter / 2.0
	var r := diameter / 2.0
	draw_circle(c + Vector2(0, 3), r, Color(0, 0, 0, 0.45))           # shadow
	draw_circle(c, r, Color("6b4718"))                                 # bronze rim
	draw_circle(c, r - 3.0, UITheme.BRIGHT_GOLD)
	draw_circle(c, r - 6.0, Color("3a2410"))                           # dark face
	draw_arc(c, r - 7.0, PI * 1.1, PI * 1.9, 24, Color(1, 1, 1, 0.18), 3.0, true)  # light on the rim
	var f := UITheme.font(true)
	var small := int(diameter * 0.2)
	var big := int(diameter * (0.46 if level < 10 else 0.4))
	var tag := I18n.t("NIV.")
	var tw := f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	draw_string(f, Vector2(c.x - tw / 2.0, c.y - r * 0.28), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, small, UITheme.GOLD)
	var txt := str(level)
	var nw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
	var base := Vector2(c.x - nw / 2.0, c.y + r * 0.55)
	draw_string_outline(f, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big, 5, Color("1c1006"))
	draw_string(f, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big, UITheme.BRIGHT_GOLD)
