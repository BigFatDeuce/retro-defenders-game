shader_type canvas_item;
// Cloud coverage of the menu's veil (EX-333): the expensive part of clouds.gdshader (domain-warped fBm), drawn in a
// small SubViewport (a quarter of the screen, every other frame) and read back by clouds.gdshader. The clouds are
// soft: at this size they look the same, for a sixteenth of the noise (and one field for both clouds and shadows).

uniform float aspect = 1.7778;  // screen width / height
uniform float scale = 1.0;
uniform float speed = 0.6;
uniform float cover = 0.1;
uniform float density = 2.5;
uniform float time_offset = 0.0;

vec3 permute(vec3 x) { return mod(((x * 34.0) + 1.0) * x, 289.0); }

float snoise(vec2 v) {
	const vec4 C = vec4(0.211324865405187, 0.366025403784439, -0.577350269189626, 0.024390243902439);
	vec2 i = floor(v + dot(v, C.yy));
	vec2 x0 = v - i + dot(i, C.xx);
	vec2 i1 = (x0.x > x0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
	vec4 x12 = x0.xyxy + C.xxzz;
	x12.xy -= i1;
	i = mod(i, 289.0);
	vec3 p = permute(permute(i.y + vec3(0.0, i1.y, 1.0)) + i.x + vec3(0.0, i1.x, 1.0));
	vec3 m = max(0.5 - vec3(dot(x0, x0), dot(x12.xy, x12.xy), dot(x12.zw, x12.zw)), 0.0);
	m = m * m;
	m = m * m;
	vec3 x = 2.0 * fract(p * C.www) - 1.0;
	vec3 h = abs(x) - 0.5;
	vec3 ox = floor(x + 0.5);
	vec3 a0 = x - ox;
	m *= 1.79284291400159 - 0.85373472095314 * (a0 * a0 + h * h);
	vec3 g;
	g.x = a0.x * x0.x + h.x * x0.y;
	g.yz = a0.yz * x12.xz + h.yz * x12.yw;
	return 130.0 * dot(m, g);
}

float fbm(vec2 p) {
	float f = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 6; i++) {
		f += a * snoise(p);
		p = rot * p * 2.03;
		a *= 0.5;
	}
	return f * 0.5 + 0.5;
}

float coverage(vec2 uv, float t) {
	float q = fbm(uv * scale * 0.5);
	uv -= q - t;
	float f = fbm(uv * scale);
	float r = fbm(uv * scale * 1.7 + t * 2.0);
	float c = (fbm(uv * scale * 3.1 + t * 3.0) - 0.5) * 0.35;
	float cov = clamp(cover + density * (f - 0.45) * (0.6 + 0.8 * r) + c, 0.0, 1.0);
	return smoothstep(0.04, 0.9, cov);
}

void fragment() {
	vec2 uv = vec2(UV.x * aspect, UV.y) * 1.3;  // aspect-correct domain: large, soft banks
	float t = (TIME + time_offset) * speed * 0.03;
	COLOR = vec4(vec3(coverage(uv, t)), 1.0);
}
