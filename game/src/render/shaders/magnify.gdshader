shader_type canvas_item;
// Targeting lens for the player's spells (after canvasui.dev "Magnify"): a circular magnifier that
// follows the pointer, linear zoom, chromatic aberration growing toward the rim, a light haze, a HUD
// reticle (ring, 45° ticks, crosshair, corner brackets, centre dot) in the Dofus gold, the spell's real
// area drawn on the ground (isometric ellipse), and ripples that bend the picture when a spell lands.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 center = vec2(-9999.0);  // window px
uniform float radius = 150.0;         // lens radius, window px
uniform float show = 0.0;             // 0..1 (eased in/out)
uniform float zoom = 1.3;
uniform float aberration = 0.8;
uniform float haze = 0.18;
uniform float hud = 0.85;
uniform vec3 accent : source_color = vec3(1.0, 0.83, 0.35);
uniform vec3 area_color : source_color = vec3(1.0, 0.45, 0.1);
uniform float area_radius = 0.0;      // spell area on the ground, window px (unmagnified, x axis)
uniform vec4 ripples[6];              // xy = window px, z = age (s), w = 1 when alive
uniform float ripple_speed = 900.0;
uniform float ripple_band = 100.0;
uniform float ripple_bend = 20.0;
uniform float ripple_life = 1.4;

float aa(float d, float w) { return 1.0 - smoothstep(w - 1.5, w + 1.5, d); }

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 px = SCREEN_UV * res;
	vec2 sample_px = px;
	vec3 add = vec3(0.0);
	float add_a = 0.0;
	// ripples: radial bend of the picture and a glowing ring
	for (int i = 0; i < 6; i++) {
		vec4 rp = ripples[i];
		if (rp.w < 0.5) continue;
		float rr = rp.z * ripple_speed;
		vec2 dv = px - rp.xy;
		float dist = length(dv);
		float life = 1.0 - clamp(rp.z / ripple_life, 0.0, 1.0);
		float fade = life * life;
		float band = 1.0 - clamp(abs(dist - rr) / ripple_band, 0.0, 1.0);
		if (dist > 0.001) sample_px -= normalize(dv) * ripple_bend * band * band * fade;
		float line = aa(abs(dist - rr), 2.0) * fade;
		add += accent * line;
		add_a = max(add_a, line);
	}
	vec2 d = px - center;
	float r = length(d);
	float R = radius * show;
	vec3 col;
	if (R > 1.0 && r < R) {
		float k = r / R;
		vec2 dir = r > 0.001 ? d / r : vec2(0.0);
		vec2 base = center + d / zoom;
		float ab = aberration * 5.0 * k * k;
		col.r = textureLod(screen_tex, (base + dir * ab) / res, 0.0).r;
		col.g = textureLod(screen_tex, base / res, 0.0).g;
		col.b = textureLod(screen_tex, (base - dir * ab) / res, 0.0).b;
		vec3 blurred = textureLod(screen_tex, base / res, 1.0 + 2.0 * k).rgb;
		col = mix(col, blurred * 1.08 + accent * 0.05, haze * k);
		// spell area (isometric ellipse on the ground), magnified like the picture
		if (area_radius > 0.0) {
			vec2 e = d / zoom;
			float ed = length(vec2(e.x, e.y * 2.0));
			float edge = aa(abs(ed - area_radius), 2.5);
			col = mix(col, area_color, edge * 0.9);
			col = mix(col, area_color, (1.0 - smoothstep(area_radius - 2.0, area_radius, ed)) * 0.12);
		}
		// reticle
		float cross_v = aa(abs(d.x), 0.8) * step(R * 0.18, abs(d.y));
		float cross_h = aa(abs(d.y), 0.8) * step(R * 0.18, abs(d.x));
		float dot = aa(r, 2.5);
		vec2 q = abs(d);
		float br = R * 0.64;
		float brackets = (aa(abs(q.x - br), 1.2) * step(br - R * 0.16, q.y) * step(q.y, br))
			+ (aa(abs(q.y - br), 1.2) * step(br - R * 0.16, q.x) * step(q.x, br));
		float reticle = clamp((cross_v + cross_h) * 0.55 + dot + brackets, 0.0, 1.0) * hud;
		col = mix(col, accent, reticle);
	} else {
		col = textureLod(screen_tex, sample_px / res, 0.0).rgb;
	}
	// rim and ticks every 45°
	if (R > 1.0) {
		float ring = aa(abs(r - R), 1.6);
		float ang = atan(d.y, d.x);
		float tick_ang = abs(mod(ang + 3.14159265 / 8.0, 3.14159265 / 4.0) - 3.14159265 / 8.0) * r;
		float ticks = aa(tick_ang, 1.4) * step(R + 4.0, r) * step(r, R + 14.0);
		float shade = (1.0 - smoothstep(R, R + 18.0, r)) * step(R, r) * 0.35;
		col *= 1.0 - shade;
		col = mix(col, accent, clamp(ring + ticks, 0.0, 1.0) * hud);
	}
	col = mix(col, col + add, add_a);
	COLOR = vec4(col, 1.0);
}
