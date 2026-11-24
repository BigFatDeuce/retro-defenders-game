class_name ButtonRipple
extends ColorRect
## A soft wave from the point a button is pressed (EX-357, D130), after canvasui.dev's ripple but lighter: a faint
## warm disc that spreads to the button's far corner and fades, clipped by a shader to the pill's rounded shape.
## One per press, an internal child of the button (its children lists and the tests do not see it), freed after
## half a second. Game connects it to every Button's button_down.

const DURATION := 0.5
const STRENGTH := 0.16  ## peak opacity: much lighter than the reference, the button's own skin stays in front

static var _shader: Shader


static func spawn(b: Button) -> void:
	if b.disabled or not b.is_visible_in_tree() or b.size.x < 8.0 or b.size.y < 8.0:
		return
	var r := ButtonRipple.new()
	r._setup(b)
	b.add_child(r, false, Node.INTERNAL_MODE_FRONT)
	r._play(b)


func _setup(b: Button) -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = """
shader_type canvas_item;
uniform vec2 rect_size = vec2(100.0);
uniform vec2 center = vec2(0.0);
uniform float radius = 0.0;
uniform float strength = 0.0;
uniform float corner = 12.0;
void fragment() {
	vec2 p = UV * rect_size;
	vec2 q = abs(p - rect_size * 0.5) - (rect_size * 0.5 - corner);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
	float inside = 1.0 - smoothstep(-1.5, 0.5, d);
	float dc = distance(p, center);
	float disc = 1.0 - smoothstep(radius - 8.0, radius, dc);
	float edge = 0.6 + 0.4 * smoothstep(radius * 0.4, radius, dc);
	COLOR = vec4(1.0, 0.96, 0.85, disc * edge * inside * strength);
}
"""
	var m := ShaderMaterial.new()
	m.shader = _shader
	material = m
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	color = Color.WHITE
	position = Vector2.ZERO
	size = b.size
	var corner := 22.0
	var sb := b.get_theme_stylebox("normal")
	if sb is StyleBoxFlat:
		corner = float((sb as StyleBoxFlat).corner_radius_top_left)
	m.set_shader_parameter("rect_size", b.size)
	m.set_shader_parameter("corner", clampf(corner, 0.0, minf(b.size.x, b.size.y) / 2.0))


func _play(b: Button) -> void:
	var at := b.get_local_mouse_position()
	if not Rect2(Vector2.ZERO, b.size).has_point(at):
		at = b.size / 2.0  # pressed from the keyboard or the controller: from the middle
	var far := 0.0
	for c in [Vector2.ZERO, Vector2(b.size.x, 0), Vector2(0, b.size.y), b.size]:
		far = maxf(far, at.distance_to(c))
	var m := material as ShaderMaterial
	m.set_shader_parameter("center", at)
	var tw := create_tween().set_parallel()
	tw.tween_method(func(v: float): m.set_shader_parameter("radius", v), 0.0, far + 8.0, DURATION) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float): m.set_shader_parameter("strength", v), STRENGTH, 0.0, DURATION) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(queue_free)
