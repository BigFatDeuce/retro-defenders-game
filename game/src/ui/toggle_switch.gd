class_name ToggleSwitch
extends BaseButton
## Large on/off switch (options): a pill track, orange when on, with a cream knob that slides.

const BASE := Vector2(92, 48)
var SIZE := BASE * (1.3 if UITheme.is_touch() else 1.0)  ## bigger under a finger (EX-290)

var _k := 0.0  ## knob position 0 (off) .. 1 (on), eased


func _init() -> void:
	toggle_mode = true
	custom_minimum_size = SIZE
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _ready() -> void:
	_k = 1.0 if button_pressed else 0.0


func _process(delta: float) -> void:
	var target := 1.0 if button_pressed else 0.0
	if not is_equal_approx(_k, target):
		_k = move_toward(_k, target, delta * 7.0)
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, SIZE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.08, 0.06).lerp(UITheme.ORANGE, _k)
	sb.border_color = UITheme.RIM_LIGHT if is_hovered() else Color(UITheme.RIM, 0.8)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(int(SIZE.y / 2))
	sb.anti_aliasing = true
	draw_style_box(sb, r)
	var cx := lerpf(SIZE.y / 2.0, SIZE.x - SIZE.y / 2.0, _k)
	draw_circle(Vector2(cx, SIZE.y / 2.0 + 2.0), SIZE.y / 2.0 - 6.0, Color(0, 0, 0, 0.25))
	draw_circle(Vector2(cx, SIZE.y / 2.0), SIZE.y / 2.0 - 6.0, Color("fff3d6"))
