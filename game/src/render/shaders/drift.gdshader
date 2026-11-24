shader_type canvas_item;
// Sub-pixel camera drift for menu images (EX-148): offset/zoom applied in UV space, so the motion
// stays smooth even with 2D pixel snapping (moving the node itself stepped by whole pixels).
uniform vec2 offset = vec2(0.0);  // in UV units
uniform float zoom = 1.0;
uniform float angle = 0.0;

void fragment() {
	vec2 p = (UV - 0.5) / zoom;
	float c = cos(angle), s = sin(angle);
	p = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
	vec2 uv = p + 0.5 - offset;
	COLOR = texture(TEXTURE, uv);
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) COLOR.a = 0.0;
}
