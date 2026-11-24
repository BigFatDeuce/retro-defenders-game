shader_type canvas_item;
// Upgrade transformation (EX-187, after canvasui "Displacement"): the outfit ripples under a moving
// wave of distortion, a bright band sweeps up the body and fringes split the colours, then all settles.
uniform float progress = 0.0;   // 0 -> 1 over the effect
uniform vec4 glow : source_color = vec4(1.0, 0.85, 0.4, 1.0);

void fragment() {
	float k = 1.0 - progress;
	float band = 1.0 - progress * 1.2;                     // sweeps from the feet (UV.y 1) to the head
	float near = 1.0 - smoothstep(0.0, 0.12, abs(UV.y - band));
	vec2 off = vec2(sin(UV.y * 46.0 - TIME * 24.0) * 0.018 * k + near * 0.02 * sin(TIME * 60.0), 0.0);
	vec4 c = texture(TEXTURE, UV + off);
	float r = texture(TEXTURE, UV + off + vec2(0.01 * k, 0.0)).r;
	float b = texture(TEXTURE, UV + off - vec2(0.01 * k, 0.0)).b;
	c.rgb = mix(c.rgb, vec3(r, c.g, b), k);
	c.rgb += glow.rgb * near * 0.9 * c.a;
	COLOR = c * COLOR;
}
