class_name TouchControls
extends Control
## On-screen buttons for phones and tablets: a direction pad on the left and
## action buttons on the right. Hidden until needed: shown on mobile devices and
## after the first touch elsewhere, put away again when a key is pressed.
##
## Fingers are tracked one by one, so steering, sprinting and looking around
## work at the same time. Touches that miss every button are left to the camera.

## Height of the screen in UI units while these controls are shown, so buttons
## and text keep a comfortable size whatever the screen's resolution.
const UI_SIZE := Vector2i(960, 540)
const EDGE := 22.0
const PAD_RADIUS := 92.0
## Share of the pad's radius around its centre that does nothing.
const PAD_DEAD_ZONE := 0.24
## A direction counts from this share of the way toward it; below 0.7 leaves
## diagonals where two directions are pressed at once.
const PAD_DIAGONAL := 0.42
## Fingers may land this far outside a button and still count.
const SLACK := 10.0

const FILL := Color(0.05, 0.13, 0.22, 0.42)
const FILL_HELD := Color(0.45, 0.78, 0.95, 0.62)
const LINE := Color(0.80, 0.92, 1.0, 0.60)
const INK := Color(1.0, 1.0, 1.0, 0.95)
const FAINT := 0.35


class RoundButton:
	var label: String
	var radius: float
	var centre: Vector2
	var enabled: bool = true

	func _init(text: String, size: float) -> void:
		label = text
		radius = size

	func holds(at: Vector2) -> bool:
		return at.distance_to(centre) <= radius + SLACK


## True while the on-screen controls are in use; key hints make no sense then.
static var active: bool = false

@export var otter: SeaOtter
@export var pod: OtterPod
@export var minimap: Minimap
## Text lines that move out of the way of the buttons.
@export var hints: Control
## Show the buttons on a computer too and let the mouse act as a finger.
@export var try_with_mouse: bool = false

var _pad_centre: Vector2
var _steer: Vector2 = Vector2.ZERO
var _fast := RoundButton.new("빨리", 48.0)
var _dive := RoundButton.new("잠수", 40.0)
var _paw := RoundButton.new("손잡기", 40.0)
var _kelp := RoundButton.new("미역", 34.0)
var _fitted_window: Vector2i
var _fitted_screen: int = -1
## What each finger is holding: a RoundButton, or this node for the pad.
var _fingers: Dictionary[int, Object] = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if try_with_mouse:
		Input.emulate_touch_from_mouse = true
	set_active(try_with_mouse or Device.is_mobile())


func set_active(on: bool) -> void:
	active = on
	var window := get_window()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = UI_SIZE if on else Vector2i.ZERO
	_fit_to_screen()
	hints.set_anchors_and_offsets_preset(
		Control.PRESET_TOP_LEFT if on else Control.PRESET_BOTTOM_LEFT
	)
	if not on:
		hints.offset_left = 20.0
		hints.offset_bottom = -16.0
		hints.offset_top = -16.0
		_release_all()


func _notification(what: int) -> void:
	# The system may swallow the release when a call or another app comes up.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_release_all()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_on_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _fingers.has(drag.index):
			if _fingers[drag.index] == self:
				_steer = _pad_direction(drag.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed:
		if active and not try_with_mouse and not Device.is_mobile():
			set_active(false)


func _on_touch(touch: InputEventScreenTouch) -> void:
	if not active:
		# The layout is about to change, so this touch only brings the buttons up.
		set_active(true)
		return
	if not touch.pressed:
		if _fingers.has(touch.index):
			if _fingers[touch.index] == self:
				_steer = Vector2.ZERO
			_fingers.erase(touch.index)
			get_viewport().set_input_as_handled()
		return
	if not visible:
		return
	if touch.position.distance_to(_pad_centre) <= PAD_RADIUS + SLACK * 2.0:
		_fingers[touch.index] = self
		_steer = _pad_direction(touch.position)
		get_viewport().set_input_as_handled()
		return
	for button: RoundButton in [_fast, _dive, _paw, _kelp]:
		if button.holds(touch.position):
			_fingers[touch.index] = button
			get_viewport().set_input_as_handled()
			if button.enabled:
				_press(button)
			return


func _press(button: RoundButton) -> void:
	if button == _dive:
		otter.foraging.start()
	elif button == _paw:
		pod.toggle_hold()
	elif button == _kelp and otter.kelp:
		otter.kelp.toggle()


## Pad position as (turn right, forward), eight ways.
func _pad_direction(at: Vector2) -> Vector2:
	var offset := at - _pad_centre
	if offset.length() < PAD_RADIUS * PAD_DEAD_ZONE:
		return Vector2.ZERO
	var toward := offset.normalized()
	return Vector2(
		signf(toward.x) if absf(toward.x) > PAD_DIAGONAL else 0.0,
		-signf(toward.y) if absf(toward.y) > PAD_DIAGONAL else 0.0
	)


func _is_held(button: RoundButton) -> bool:
	return _fingers.values().has(button)


func _release_all() -> void:
	_fingers.clear()
	_steer = Vector2.ZERO
	if otter:
		otter.touch_steer = Vector2.ZERO
		otter.touch_fast = false


## With a mouse, text and buttons keep their size on the screen however finely
## it is made; see Device.ui_scale(). (With touch the whole layout is stretched
## to the screen instead.)
func _fit_to_screen() -> void:
	var window := get_window()
	_fitted_window = window.size
	_fitted_screen = window.current_screen
	window.content_scale_factor = 1.0 if active else Device.ui_scale(window, Vector2(UI_SIZE))


func _process(_delta: float) -> void:
	var window := get_window()
	if window.size != _fitted_window or window.current_screen != _fitted_screen:
		_fit_to_screen()
	var show_buttons := active and not minimap.large and not GameMenu.is_open
	if visible and not show_buttons:
		_release_all()
	visible = show_buttons
	if not active:
		return
	_layout()
	_fast.enabled = not otter.is_foraging() and not otter.holding_paws
	_dive.enabled = not otter.is_foraging() and not otter.is_in_kelp()
	if otter.kelp:
		_kelp.enabled = otter.kelp.can_start() or otter.kelp.is_wrapped()
		_kelp.label = "풀기" if otter.kelp.is_busy() else "미역"
	_paw.enabled = pod.can_toggle()
	_paw.label = pod.get_label()

	var fast := _is_held(_fast)
	otter.touch_fast = fast
	otter.touch_steer = _steer
	if fast and _steer.y == 0.0:
		otter.touch_steer.y = 1.0  # sprinting needs no second finger
	queue_redraw()


func _layout() -> void:
	var safe := Device.safe_margins(get_viewport())
	var view := get_viewport_rect().size
	var bottom := view.y - safe.w - EDGE
	_pad_centre = Vector2(safe.x + EDGE + PAD_RADIUS, bottom - PAD_RADIUS)
	var corner := Vector2(view.x - safe.z - EDGE, bottom)
	_fast.centre = corner - Vector2(48.0, 48.0)
	_dive.centre = corner - Vector2(150.0, 42.0)
	_paw.centre = corner - Vector2(46.0, 150.0)
	_kelp.centre = corner - Vector2(138.0, 130.0)
	hints.position = Vector2(safe.x + EDGE, safe.y + 16.0)


func _draw() -> void:
	_draw_pad()
	for button: RoundButton in [_fast, _dive, _paw, _kelp]:
		_draw_button(button)


func _draw_pad() -> void:
	draw_circle(_pad_centre, PAD_RADIUS, FILL, true, -1.0, true)
	draw_arc(_pad_centre, PAD_RADIUS, 0.0, TAU, 64, LINE, 1.5, true)
	# Curved arrows left and right, because those turn instead of moving sideways.
	for way: Vector2 in [Vector2(0, 1), Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0)]:
		var held := (way.x != 0.0 and _steer.x == way.x) or (way.y != 0.0 and _steer.y == way.y)
		var out := Vector2(way.x, -way.y)
		var at := _pad_centre + out * PAD_RADIUS * 0.64
		if held:
			draw_circle(at, PAD_RADIUS * 0.30, FILL_HELD, true, -1.0, true)
		if way.x == 0.0:
			_draw_arrow_head(at + out * 11.0, out, 22.0)
		else:
			var start := -PI * 0.5 - way.x * 1.9
			var end := -PI * 0.5 + way.x * 1.15
			draw_arc(at, 13.0, start, end, 20, INK, 3.5, true)
			var tip := at + Vector2.from_angle(end) * 13.0
			var heading := Vector2.from_angle(end + way.x * PI * 0.5)
			_draw_arrow_head(tip + heading * 8.0, heading, 13.0)


## Filled triangle with its point at tip.
func _draw_arrow_head(tip: Vector2, toward: Vector2, size_: float) -> void:
	var back := tip - toward * size_
	var side := toward.orthogonal() * size_ * 0.62
	draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), INK)


func _draw_button(button: RoundButton) -> void:
	var fade := 1.0 if button.enabled else FAINT
	var fill := FILL_HELD if button.enabled and _is_held(button) else FILL
	var line := LINE
	var ink := INK
	line.a *= fade
	ink.a *= fade
	draw_circle(button.centre, button.radius, fill, true, -1.0, true)
	draw_arc(button.centre, button.radius, 0.0, TAU, 48, line, 1.5, true)
	var font := get_theme_default_font()
	var font_size := 19
	var label := tr(button.label)
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	# Some languages need more letters.
	var room := button.radius * 1.75
	if width > room:
		font_size = floori(font_size * room / width)
		width = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var baseline := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	draw_string(font, button.centre + Vector2(-width * 0.5, baseline), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
