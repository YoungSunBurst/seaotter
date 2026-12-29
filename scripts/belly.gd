class_name Belly
extends HBoxContainer
## How full the otter is: every bite of clam fills it, and a while after eating
## it slowly empties again. Nothing bad happens when it is empty; the otter is
## just hungry. Kept on the device; it does not empty while the game is closed,
## nor while a window is open.

const FILE := "user://belly.cfg"
## How much one whole clam fills.
const SMALL_CLAM := 0.12
const BIG_CLAM := 0.30
## Seconds after eating before it starts to empty, and how long from full to
## empty after that.
const SATED_FOR := 60.0
const EMPTIES_IN := 900.0
## At or below this the otter is hungry.
const HUNGRY := 0.25
## Where it starts the very first time.
const FIRST := 0.6
const BAR := Vector2(130.0, 10.0)
const FULL_COLOR := Color(0.55, 0.85, 0.55)
const HUNGRY_COLOR := Color(1.0, 0.62, 0.3)

@export var otter: SeaOtter
@export var camera: OrbitCamera

## 0 = empty, 1 = full.
var fullness: float = FIRST

var _sated: float = 0.0
var _keep_in: float = 10.0
var _label: Label
var _bar: Control
var _listening: Foraging


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 15)
	_label.add_theme_color_override("font_outline_color", Color(0.02, 0.08, 0.15, 0.6))
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	_bar = Control.new()
	_bar.custom_minimum_size = BAR
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	add_child(_bar)
	var file := ConfigFile.new()
	if file.load(FILE) == OK:
		var kept: Variant = file.get_value("belly", "fullness", FIRST)
		if kept is float or kept is int:
			fullness = clampf(kept, 0.0, 1.0)
	_show()


func _process(delta: float) -> void:
	if otter.foraging != _listening and otter.foraging != null:
		_listening = otter.foraging
		_listening.bitten.connect(_on_bitten)
	var resting := GameMenu.is_open or camera.dressing != OrbitCamera.Dressing.NO
	if not resting:
		_sated = maxf(_sated - delta, 0.0)
		if _sated <= 0.0 and fullness > 0.0:
			fullness = maxf(fullness - delta / EMPTIES_IN, 0.0)
			_show()
	_keep_in -= delta
	if _keep_in <= 0.0:
		_keep()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_EXIT_TREE]:
		_keep()


func is_hungry() -> bool:
	return fullness <= HUNGRY


func _on_bitten(share: float, big_clam: bool) -> void:
	fullness = minf(fullness + share * (BIG_CLAM if big_clam else SMALL_CLAM), 1.0)
	_sated = SATED_FOR
	_show()


func _show() -> void:
	_label.text = "배고파요" if is_hungry() else "배부름"
	_label.add_theme_color_override(
		"font_color", HUNGRY_COLOR if is_hungry() else Color(1.0, 1.0, 1.0, 0.9)
	)
	_bar.queue_redraw()


func _draw_bar() -> void:
	var size := _bar.size
	var radius := size.y * 0.5
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.02, 0.08, 0.15, 0.55)
	back.set_corner_radius_all(roundi(radius))
	back.border_color = Color(1.0, 1.0, 1.0, 0.35)
	back.set_border_width_all(1)
	_bar.draw_style_box(back, Rect2(Vector2.ZERO, size))
	if fullness <= 0.0:
		return
	var fill := StyleBoxFlat.new()
	fill.bg_color = HUNGRY_COLOR.lerp(FULL_COLOR, smoothstep(HUNGRY, HUNGRY + 0.25, fullness))
	fill.set_corner_radius_all(roundi(radius))
	_bar.draw_style_box(fill, Rect2(Vector2.ZERO, Vector2(maxf(size.x * fullness, size.y), size.y)))


func _keep() -> void:
	_keep_in = 10.0
	var file := ConfigFile.new()
	file.set_value("belly", "fullness", fullness)
	file.save(FILE)
