class_name Stage
extends SubViewportContainer
## Resolution of the game (EX-281, D103). Godot draws 2D at the window's own size: a 4K screen meant 4K drawing
## whatever the player wanted. The scene (menu, battle) lives in this container's SubViewport, drawn at the
## chosen resolution (Settings.render_size(), 720p to 4K) and stretched to the window. The SubViewport keeps the
## game's coordinates (size_2d_override = the root's visible size, 2560x1440 widened to the screen's shape), so
## the scenes, their layout and their inputs are the same as when they sat in the root.
## The browser version does not use it: there the canvas itself is drawn at the chosen size (export_game.py).

static var current: Stage  ## the Stage on screen (none in the browser)

var view: SubViewport
var scene: Node
var _fx: ScreenFx


func _init(p_scene: Node) -> void:
	name = "Stage"
	scene = p_scene
	stretch = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	focus_mode = Control.FOCUS_NONE
	# a paused container no longer hands the keys to its scene: Escape could not leave the pause (EX-291, D107).
	# The container always runs, the scene inside pauses as before
	process_mode = Node.PROCESS_MODE_ALWAYS
	view = SubViewport.new()
	view.name = "View"
	view.process_mode = Node.PROCESS_MODE_PAUSABLE
	view.handle_input_locally = false
	view.gui_embed_subwindows = true  # menus and tooltips of the scene are drawn inside it, at its resolution
	view.size_2d_override_stretch = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	view.snap_2d_transforms_to_pixel = bool(ProjectSettings.get_setting("rendering/2d/snap/snap_2d_transforms_to_pixel", false))
	view.audio_listener_enable_2d = true
	add_child(view)
	view.add_child(scene)
	_fx = ScreenFx.new()  # the post effects follow the scene into its resolution
	_fx.in_stage = true
	view.add_child(_fx)


func _enter_tree() -> void:
	current = self
	Settings.display_changed.emit.call_deferred()  # the root's post effects step aside


func _exit_tree() -> void:
	if current == self:
		current = null
		Settings.display_changed.emit.call_deferred()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	get_tree().root.size_changed.connect(fit)
	Settings.performance_changed.connect(fit)
	fit()


func fit() -> void:
	var logical := get_tree().root.get_visible_rect().size
	var render := Settings.render_size()
	view.size = render
	view.size_2d_override = Vector2i(roundi(logical.x), roundi(logical.y))
	position = Vector2.ZERO
	size = Vector2(render)
	scale = logical / Vector2(render)
