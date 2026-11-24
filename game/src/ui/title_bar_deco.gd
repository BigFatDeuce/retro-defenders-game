class_name TitleBarDeco
extends Control
## The dressing of a page's title bar (EX-341, EX-351, EX-381), drawn behind its content in the manner of RPG
## banners: a band in the section's colour, lit from above, a gold rim and its shadow, every edge antialiased.
## No weave of slanted lines and no gold blades beside the title any more (EX-381): the band is a cloth whose folds
## roll slowly along it by themselves, and the title shines (a gleam passes over it now and then, EX-382).
## Added by UITheme.decorate_title_bar.

var tint := Color(0.55, 0.42, 0.25)
var title: Control  ## the title's block: its labels get the gleam


## Cloth (EX-359, EX-381, after canvasui.dev's cloth): a height field of three slow waves crossing the band; each
## pixel is lit by the slope of the field under it (light from the upper left), so folds read as soft creases that
## travel along the band by themselves; the band's edges sway by a pixel or so. All in this shader, from TIME:
## nothing is computed or redrawn by the script.
const CLOTH := """
shader_type canvas_item;
uniform float width = 1000.0;
uniform float seed = 0.0;
varying vec2 local;
float field(vec2 p, float t) {
	float u = p.x / 160.0;
	float v = p.y / 60.0;
	return sin(u * 1.7 - t * 0.45 + sin(v * 1.3 + t * 0.35) * 0.9)
		+ 0.55 * sin(u * 3.1 + v * 0.8 + t * 0.62)
		+ 0.3 * sin(u * 5.3 - v * 1.7 - t * 0.9);
}
void vertex() {
	local = VERTEX;
	float t = TIME + seed;
	float edge = smoothstep(0.0, 120.0, VERTEX.x) * smoothstep(0.0, 120.0, width - VERTEX.x);
	VERTEX.y += sin(VERTEX.x / width * 6.2832 * 1.3 + t * 0.9) * 1.4 * edge;
}
void fragment() {
	float t = TIME + seed;
	float sx = (field(local + vec2(3.0, 0.0), t) - field(local - vec2(3.0, 0.0), t)) / 6.0 * 160.0;
	float sy = (field(local + vec2(0.0, 3.0), t) - field(local - vec2(0.0, 3.0), t)) / 6.0 * 60.0;
	float lit = -sx * 0.035 - sy * 0.02 + field(local, t) * 0.012;
	COLOR.rgb *= 1.0 + clamp(lit, -0.12, 0.12);
}
"""

## The title's gleam (EX-382): a soft diagonal band of light sweeps over the letters every few seconds, brightening
## the light fill and hardly the dark outline (it scales with the pixel's own brightness).
const SHINE := """
shader_type canvas_item;
uniform float width = 400.0;
uniform float height = 60.0;
uniform float seed = 0.0;
varying vec2 local;
void vertex() {
	local = VERTEX;
}
void fragment() {
	float lum = dot(COLOR.rgb, vec3(0.3, 0.59, 0.11));
	float fill = smoothstep(0.35, 0.9, lum);  // the letters' light fill, not their dark outline
	// enamel: white at the top of the letters, warm cream toward their foot
	float v = clamp(local.y / height, 0.0, 1.0);
	COLOR.rgb *= mix(vec3(1.0), mix(vec3(1.0), vec3(0.93, 0.80, 0.62), smoothstep(0.3, 0.85, v)), fill);
	// the gleam: a slanted band of light crossing the title in the first part of every 6 s
	float s = fract((TIME + seed) / 6.0);
	float pos = mix(-160.0, width + 160.0, clamp(s * 2.2, 0.0, 1.0));
	float d = abs(local.x + (local.y - height * 0.5) * 0.45 - pos);
	float band = smoothstep(40.0, 0.0, d) * 0.9 + smoothstep(100.0, 0.0, d) * 0.2;
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0, 1.0, 0.97), band * fill);
	COLOR.rgb += vec3(0.35, 0.28, 0.18) * band * (1.0 - fill) * COLOR.a;
}
"""

static var _shine: Shader


## Gives a label the title's gleam (EX-382).
static func shine(l: Label) -> void:
	if _shine == null:
		_shine = Shader.new()
		_shine.code = SHINE
	var m := ShaderMaterial.new()
	m.shader = _shine
	m.set_shader_parameter("seed", randf() * 6.0)
	l.material = m
	var fit := func():
		m.set_shader_parameter("width", maxf(l.size.x, 1.0))
		m.set_shader_parameter("height", maxf(l.size.y, 1.0))
	l.resized.connect(fit)
	fit.call()


static var _cloth: Shader


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _cloth == null:
		_cloth = Shader.new()
		_cloth.code = CLOTH
	var m := ShaderMaterial.new()
	m.shader = _cloth
	m.set_shader_parameter("seed", randf() * 100.0)
	material = m
	resized.connect(func(): m.set_shader_parameter("width", maxf(size.x, 1.0)))
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	if title:
		for l in ([title] if title is Label else title.find_children("*", "Label", true, false)):
			shine(l)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if r.size.x < 40.0 or r.size.y < 20.0:
		return
	var top := Color("2a231c").lerp(tint, 0.62).lightened(0.10)
	var bottom := Color("1c1612").lerp(tint, 0.30)
	var rad := minf(12.0, r.size.y * 0.25)
	# band: vertical light, top to bottom; its outline drawn smooth (a filled polygon has no antialiasing)
	var pts := _rounded(r.grow(-2.0), rad)
	var cols := PackedColorArray()
	for p in pts:
		cols.append(top.lerp(bottom, clampf(p.y / r.size.y, 0.0, 1.0)))
	draw_polygon(pts, cols)
	var ring := pts.duplicate()
	ring.append(pts[0])
	var ring_cols := cols.duplicate()
	ring_cols.append(cols[0])
	draw_polyline_colors(ring, ring_cols, 1.5, true)
	# light from above, then the gold rim at the bottom and its shadow (no rivets: EX-351)
	var sheen := PackedVector2Array()  # the light from above, in steps too
	for sx in [rad] + Array(_steps(rad, r.size.x - rad)) + [r.size.x - rad]:
		sheen.append(Vector2(sx, 3.0))
	for sx in [r.size.x - rad] + Array(_steps(r.size.x - rad, rad)) + [rad]:
		sheen.append(Vector2(sx, 3.0 + r.size.y * 0.32))
	draw_colored_polygon(sheen, Color(1, 1, 1, 0.06))
	_hline(3.0, rad, r.size.x - rad, Color(1, 1, 1, 0.2), 1.5)
	var gold := Color("f2c46b")
	_hline(r.size.y - 3.0, rad * 0.6, r.size.x - rad * 0.6, Color(gold, 0.85), 2.5)
	_hline(r.size.y - 7.5, rad, r.size.x - rad, Color(gold, 0.25), 1.0)


static func _rounded(r: Rect2, rad: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var corners := [[r.end.x - rad, r.position.y + rad, -PI / 2.0], [r.end.x - rad, r.end.y - rad, 0.0],
		[r.position.x + rad, r.end.y - rad, PI / 2.0], [r.position.x + rad, r.position.y + rad, PI]]
	for k in corners.size():
		var c: Array = corners[k]
		for i in 7:
			var ang: float = c[2] + PI / 2.0 * i / 6.0
			pts.append(Vector2(c[0], c[1]) + Vector2(cos(ang), sin(ang)) * rad)
		if k == 1:  # the bottom edge, right to left, in steps: the cloth shader bends it (EX-359)
			for x in _steps(r.end.x - rad, r.position.x + rad):
				pts.append(Vector2(x, r.end.y))
		elif k == 3:  # the top edge, left to right
			for x in _steps(r.position.x + rad, r.end.x - rad):
				pts.append(Vector2(x, r.position.y))
	return pts


## The x between a and b (both left out) every 40 px or so: vertices for the cloth shader to bend.
static func _steps(a: float, b: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(absf(b - a) / 40.0)
	for i in range(1, n):
		out.append(lerpf(a, b, float(i) / float(n)))
	return out


## A straight horizontal line drawn in steps, so that it waves with the band.
func _hline(y: float, x0: float, x1: float, col: Color, w: float) -> void:
	var pts := PackedVector2Array([Vector2(x0, y)])
	for x in _steps(x0, x1):
		pts.append(Vector2(x, y))
	pts.append(Vector2(x1, y))
	draw_polyline(pts, col, w, true)
