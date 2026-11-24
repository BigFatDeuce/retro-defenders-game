shader_type canvas_item;
// Zone shockwave (EX-200): instead of a thick drawn circle, the picture itself ripples outward in an isometric
// ellipse (the rect is twice as wide as tall), with only a faint tint on the crest. Drawn over the world.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float progress = 0.0;            // 0 -> 1 over the wave's life
uniform vec4 tint : source_color = vec4(1.0, 0.85, 0.4, 1.0);
uniform float strength = 9.0;            // max displacement in screen pixels
uniform float band = 0.16;               // crest width, share of the radius

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;             // -1..1, the ellipse becomes the unit circle
	float d = length(p);
	float e = 1.0 - pow(1.0 - progress, 3.0);
	float r = 0.25 + 0.75 * e;
	float x = (d - r) / band;
	float crest = exp(-x * x * 2.2);        // soft gaussian band, no hard edge
	float fade = (1.0 - progress) * (1.0 - progress);
	vec2 dir = d > 0.0001 ? p / d : vec2(0.0);
	dir.y *= 0.5;                           // isometric: the push is flatter vertically
	vec2 off = dir * strength * crest * fade * sign(-x) * SCREEN_PIXEL_SIZE * 1.0;
	vec3 c = texture(screen_tex, SCREEN_UV + off).rgb;
	c += tint.rgb * crest * fade * tint.a * 0.22;
	COLOR = vec4(c, step(0.02, crest * fade));
}
