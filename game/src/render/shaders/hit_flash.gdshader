shader_type canvas_item;
// White hit flash + optional tint used for status effects (poison, slow, freeze).
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);

void fragment() {
	vec4 c = COLOR;  // already texture × modulate in Godot 4 (sampling again squared the alpha: hard, dark edges)
	c.rgb = mix(c.rgb, tint.rgb, tint.a);
	c.rgb = mix(c.rgb, vec3(1.0), flash);
	COLOR = c;
}
