class_name ScreenFx
extends CanvasLayer
## Full-screen post effects chosen in the options (EX-114): CRT scanlines,
## vignette. Off by default; the layer is hidden when nothing is enabled (no cost).

var _rect: ColorRect
var _mat: ShaderMaterial
## The instance drawn inside a Stage, at the scene's resolution; the root's own instance then stays hidden
## (one pass, not two) and only serves the browser version, which has no Stage.
var in_stage := false


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://src/render/shaders/screen_fx.gdshader")
	_rect.material = _mat
	add_child(_rect)
	Settings.display_changed.connect(apply)
	Settings.performance_changed.connect(apply)
	apply()


## Retro filters offered in the options (one at a time): index = shader "mode". Only CRT and VHS are offered
## (EX-261); the shader's other modes (Game Boy, sépia, 16 couleurs, Doom) are no longer reachable.
const FILTERS := ["Aucun", "Écran cathodique (CRT)", "Cassette VHS"]


func apply() -> void:
	var fx: Dictionary = Settings.screen_fx
	_mat.set_shader_parameter("mode", Settings.retro_filter)
	_mat.set_shader_parameter("glitch", 0.0)  # no glitch bursts any more (EX-344)
	# low quality of the effects (EX-281): no vignette nor glitches (a full-screen pass); a retro filter chosen on
	# purpose stays
	var soft := Settings.fx(1)
	_mat.set_shader_parameter("vignette", 1.0 if fx.get("vignette", false) and soft else 0.0)
	visible = (in_stage or Stage.current == null) and (Settings.retro_filter > 0 or (soft and fx.get("vignette", false)))


func _process(_delta: float) -> void:
	if not visible:
		return
	_mat.set_shader_parameter("time", Time.get_ticks_msec() / 1000.0)
