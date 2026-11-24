shader_type canvas_item;
// Soft drifting cloud veil over the menu backdrop (after canvasui.dev "Clouds"): the coverage comes from
// clouds_field.gdshader, rendered small (EX-333); here the backdrop is blurred under thick mist, the clouds cast
// offset shadows, and a clearing follows the pointer.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D field : filter_linear, repeat_disable;
uniform float shading = 0.12;
uniform float opacity = 0.64;
uniform vec3 tint : source_color = vec3(0.97, 0.96, 0.92);
uniform float shadow = 0.08;
uniform vec2 shadow_offset = vec2(200.0, -10.0);  // screen px
uniform float fog_blur = 3.0;                     // mip levels under the thickest mist
uniform vec2 wind_pos = vec2(-9999.0);            // pointer, screen px
uniform float wind_strength = 0.0;
uniform float wind_radius = 350.0;

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 px = SCREEN_UV * res;
	float cov = texture(field, SCREEN_UV).r;
	// the pointer pushes the mist aside
	float d = length(px - wind_pos) / wind_radius;
	cov = max(cov - wind_strength * exp(-d * d * 3.0), 0.0);
	// clouds cast a soft shadow, offset like a low sun
	float sh = texture(field, SCREEN_UV - shadow_offset * SCREEN_PIXEL_SIZE).r;
	vec3 base = textureLod(screen_tex, SCREEN_UV, cov * fog_blur).rgb;
	base *= 1.0 - shadow * sh;
	vec3 cloud = tint * (1.0 - shading * (1.0 - cov));
	COLOR = vec4(mix(base, cloud, cov * opacity), 1.0);
}
