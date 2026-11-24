shader_type canvas_item;
// Optional screen effects (EX-114, EX-141): one retro filter at a time (mode), subtle glitch bursts,
// vignette. Driven by ScreenFx (src/render/screen_fx.gd).
// mode: 0 none, 1 CRT (scanlines + RGB mask), 2 VHS (chroma bleed, noise, tracking line),
//       3 Game Boy (four greens), 4 sépia (old photo grain), 5 16 couleurs (EGA-like posterize + dither)

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform int mode = 0;
uniform float glitch = 0.0;
uniform float vignette = 0.0;
uniform float burst = 0.0;  // 1 -> 0 during a glitch burst
uniform float seed = 0.0;
uniform float time = 0.0;

float hash(float n) {
	return fract(sin(n) * 43758.5453);
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	if (mode == 6) {
		// "vision Doom": 320-pixel-wide resolution, slight barrel bulge
		vec2 c = uv - 0.5;
		uv = 0.5 + c * (1.0 + 0.06 * dot(c, c));
		vec2 res = vec2(320.0, 320.0 * SCREEN_PIXEL_SIZE.x / SCREEN_PIXEL_SIZE.y);
		uv = (floor(uv * res) + 0.5) / res;
	}
	float g = glitch * burst;
	if (g > 0.0) {
		float band = floor(uv.y * 22.0 + seed * 13.0);
		if (hash(band + seed) > 0.72) {
			uv.x += (hash(band * 1.7 + seed) - 0.5) * 0.045 * g;
		}
		if (hash(seed * 3.1) > 0.6) {
			uv.y += (hash(seed) - 0.5) * 0.012 * g;  // short vertical jolt
		}
	}
	float split = g * 0.006;
	if (mode == 1) split += 0.0004;
	if (mode == 2) split += 0.0008;  // slight chroma bleed: text stays readable
	vec3 col;
	col.r = texture(screen_tex, uv + vec2(split, 0.0)).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - vec2(split, 0.0)).b;
	if (g > 0.0 && hash2(floor(FRAGCOORD.xy / 6.0) + seed) > 0.995) {
		col = vec3(hash(seed), hash(seed + 1.0), hash(seed + 2.0));  // a few dead blocks
	}
	if (mode == 1) {
		float scan = 0.5 + 0.5 * cos(FRAGCOORD.y * 6.2831853 / 3.0);
		col *= 1.0 - 0.07 * scan;
		float m = mod(FRAGCOORD.x, 3.0);
		vec3 mask = vec3(m < 1.0 ? 1.0 : 0.97, (m >= 1.0 && m < 2.0) ? 1.0 : 0.97, m >= 2.0 ? 1.0 : 0.97);
		col *= mask * 1.045;
	} else if (mode == 2) {
		float n = hash2(FRAGCOORD.xy + time * 60.0);
		col += (n - 0.5) * 0.035;
		float track = smoothstep(0.012, 0.0, abs(fract(uv.y * 0.6 - time * 0.07) - 0.5));
		col = mix(col, col * 1.06 + 0.02, track * 0.4);
		col = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, 0.72) * vec3(1.02, 0.99, 0.94);  // muted, warm tape colours
	} else if (mode == 3) {
		float l = dot(col, vec3(0.3, 0.59, 0.11));
		vec3 c0 = vec3(0.06, 0.22, 0.06), c1 = vec3(0.19, 0.38, 0.19), c2 = vec3(0.55, 0.67, 0.06), c3 = vec3(0.61, 0.74, 0.06);
		col = l < 0.25 ? c0 : (l < 0.5 ? c1 : (l < 0.75 ? c2 : c3));
	} else if (mode == 4) {
		float l = dot(col, vec3(0.3, 0.59, 0.11));
		col = vec3(l * 1.07, l * 0.88, l * 0.66) + (hash2(FRAGCOORD.xy + time) - 0.5) * 0.05;
	} else if (mode == 6) {
		// 1993 palette: few levels per channel, warm and contrasted, ordered dither
		vec2 cell = floor(FRAGCOORD.xy / 4.0);
		float bayer = mod(cell.x + cell.y * 2.0, 4.0) / 4.0 - 0.375;
		col = pow(col, vec3(1.15)) * vec3(1.08, 0.98, 0.88);
		col = floor(col * 6.0 + 0.5 + bayer * 0.6) / 6.0;
	} else if (mode == 5) {
		float d = hash2(floor(FRAGCOORD.xy / 2.0)) - 0.5;
		col = floor(col * 3.0 + 0.5 + d * 0.5) / 3.0;
	}
	if (vignette > 0.0) {
		vec2 dd = (SCREEN_UV - 0.5) * vec2(1.0, 1.2);
		float v = smoothstep(0.82, 0.3, length(dd));
		col *= mix(1.0, 0.62 + 0.38 * v, vignette);
	}
	COLOR = vec4(col, 1.0);
}
