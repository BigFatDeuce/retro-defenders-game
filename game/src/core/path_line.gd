class_name PathLine
extends RefCounted
## A monster route: polyline with arc-length parameterisation.

var id := ""
var points: PackedVector2Array
var cum: PackedFloat32Array  ## cumulative length at each point
var length := 0.0
var width := 60.0  ## lateral spread of monsters across the road
var exit_offset := INF  ## offset where a monster leaves the battlefield (a life is lost there)


func _init(p_id: String, pts: PackedVector2Array, p_width := 60.0) -> void:
	id = p_id
	points = pts
	width = p_width
	cum.resize(pts.size())
	cum[0] = 0.0
	for i in range(1, pts.size()):
		cum[i] = cum[i - 1] + pts[i - 1].distance_to(pts[i])
	length = cum[cum.size() - 1]


func _segment(s: float) -> int:
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if cum[mid] <= s:
			lo = mid
		else:
			hi = mid
	return lo


func point_at(s: float) -> Vector2:
	s = clampf(s, 0.0, length)
	var i := _segment(s)
	var seg := cum[i + 1] - cum[i]
	var t := 0.0 if seg <= 0.0 else (s - cum[i]) / seg
	return points[i].lerp(points[i + 1], t)


func direction_at(s: float) -> Vector2:
	var i := _segment(clampf(s, 0.0, length))
	return (points[i + 1] - points[i]).normalized()


## Position with a lateral offset (-1..1) across the road width.
func lane_point(s: float, lane: float) -> Vector2:
	var d := direction_at(s)
	return point_at(s) + Vector2(-d.y, d.x) * lane * width * 0.5


## Closest arc-length to a world position (used to snap glyphs, traps and rally points).
func closest_offset(pos: Vector2) -> float:
	var best := 0.0
	var best_d := INF
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var ab := b - a
		var t := clampf((pos - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var d := pos.distance_squared_to(a + ab * t)
		if d < best_d:
			best_d = d
			best = cum[i] + t * (cum[i + 1] - cum[i])
	return best
