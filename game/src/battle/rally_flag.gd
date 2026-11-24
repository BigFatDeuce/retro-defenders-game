class_name RallyFlag
extends Node2D
## Rally point of a tower's summons: a small banner on a pole with a pulsing ground ring, always shown
## (subtly), emphasised with a dashed link to its tower while the tower is selected.

var tower: Node2D
var color := Color("ffcf4a")
var emphasised := false:
	set(v):
		emphasised = v
		queue_redraw()
var preview := false  ## ghost flag that follows the pointer while the player places the rally point
var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var a := 1.0 if emphasised or preview else 0.55
	var pulse := 0.5 + 0.5 * sin(_t * 3.2)
	# ground ring (isometric)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
	var r := 34.0 + 6.0 * pulse
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 40, Color(color, 0.55 * a), 3.0, true)
	draw_arc(Vector2.ZERO, r * 0.55, 0.0, TAU, 32, Color(color, 0.3 * a), 2.0, true)
	draw_set_transform(Vector2.ZERO)
	if emphasised and tower and is_instance_valid(tower):
		# dashed link toward the tower
		var to := tower.position - position + Vector2(0, -20)
		var n := int(to.length() / 18.0)
		for i in n:
			if i % 2 == 0:
				draw_line(to * (float(i) / n), to * (float(i + 1) / n), Color(color, 0.6), 3.0, true)
	# pole and waving banner
	draw_line(Vector2(0, 0), Vector2(0, -64), Color(0.25, 0.16, 0.08, a), 4.0, true)
	draw_circle(Vector2(0, -66), 4.0, Color(0.95, 0.8, 0.4, a))
	var pts := PackedVector2Array()
	for i in 7:
		var u := float(i) / 6.0
		pts.append(Vector2(2.0 + u * 34.0, -60.0 + sin(_t * 6.0 - u * 3.0) * 3.0 * u))
	for i in range(6, -1, -1):
		var u := float(i) / 6.0
		pts.append(Vector2(2.0 + u * 34.0, -42.0 + sin(_t * 6.0 - u * 3.0) * 3.0 * u - u * 6.0))
	draw_colored_polygon(pts, Color(color, 0.9 * a))
	draw_polyline(pts, Color(0.35, 0.18, 0.05, 0.8 * a), 2.0, true)
