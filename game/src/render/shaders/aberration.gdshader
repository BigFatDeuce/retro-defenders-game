shader_type canvas_item;
// Item drop moment (EX-164): chromatic aberration growing toward the edges, a slight zoom pulse and
// a dark vignette, faded in and out by ItemUI ("amount").
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float amount = 0.0;

void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	float d = length(c);
	vec2 uv = 0.5 + c * (1.0 - 0.015 * amount);
	vec2 off = c * d * 0.035 * amount;
	vec3 col;
	col.r = texture(screen_tex, uv + off).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - off).b;
	col *= 1.0 - amount * 0.45 * smoothstep(0.25, 0.75, d);
	COLOR = vec4(col, 1.0);
}
