class_name StartMap
extends Control
## World map to pick a place on: tap a spot, drag to move the map, pinch,
## scroll or use the buttons to enlarge it. The enlarged minimap uses it too.

## lat_lon is at sea. from_land: land was tapped, and this is the coast nearest to it.
signal picked(lat_lon: Vector2, from_land: bool)

const MAP_SHADER := preload("res://shaders/start_map.gdshader")
const MOST_ZOOM := 20.0
## Moving further than this (UI units) is dragging, not tapping.
const TAP_SLACK := 9.0
const MARKER_COLOR := Color(1.0, 0.42, 0.28)

var otter: SeaOtter
## Called while the map is drawn, before the marker, to draw more on it.
var under: Callable
## Show which way the otter faces on its marker.
var heading: bool = false

var _map := ColorRect.new()
var _shader := ShaderMaterial.new()
var _zoom: float = 1.0
## Middle of what is shown, as map UV.
var _centre := Vector2(0.5, 0.5)
var _t: float = 0.0
var _pressed: bool = false
var _moved: float = 0.0
var _fingers: Dictionary[int, Vector2] = {}
## Two fingers have been down since the first touched; that is never a tap.
var _pinched: bool = false
var _buttons: VBoxContainer


func _init(for_otter: SeaOtter) -> void:
	otter = for_otter


func _ready() -> void:
	clip_contents = true
	_shader.shader = MAP_SHADER
	_shader.set_shader_parameter("picture", WorldGeo.MAP_TEXTURE)
	_shader.set_shader_parameter("elevation", Elevation.MAP_TEXTURE)
	_shader.set_shader_parameter("depth_map", SeaData.DEPTH_TEXTURE)
	_shader.set_shader_parameter("months", SeaData.MONTHS_TEXTURE)
	_map.material = _shader
	_map.show_behind_parent = true
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_map)

	_buttons = VBoxContainer.new()
	var buttons := _buttons
	buttons.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, roundi(8.0 * GameMenu.unit))
	buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	buttons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	for step: Array in [["+", 2.0], ["−", 0.5]]:
		var button := GameMenu.make_button(step[0], _zoom_at_middle.bind(step[1]))
		button.custom_minimum_size = Vector2(40.0, 40.0) * GameMenu.unit
		buttons.add_child(button)
	add_child(buttons)


func _process(delta: float) -> void:
	_t += delta
	_shader.set_shader_parameter("zoom", _zoom)
	_shader.set_shader_parameter("centre", _centre)
	_shader.set_shader_parameter("month", SeaData.month)
	queue_redraw()


## Whether it can be zoomed and moved, with its buttons; if not, the whole
## world is shown and clicks go past it.
func set_interactive(on: bool) -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	_buttons.visible = on
	if not on:
		show_whole()


## Height of the whole map relative to its width.
static func get_aspect() -> float:
	return float(WorldGeo.MAP_TEXTURE.get_height()) / WorldGeo.MAP_TEXTURE.get_width()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_fingers[touch.index] = touch.position
			_pinched = _fingers.size() > 1
		else:
			_fingers.erase(touch.index)
	elif event is InputEventScreenDrag:
		_on_finger_moved(event as InputEventScreenDrag)
	elif event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
	elif event is InputEventMagnifyGesture:
		var magnify := event as InputEventMagnifyGesture
		_zoom_by(magnify.factor, magnify.position)
	elif event is InputEventPanGesture:
		var pan := event as InputEventPanGesture
		_centre += pan.delta * 6.0 / (size * _zoom)
		_stay_on_map()
	elif event is InputEventMouseMotion and _pressed and not _pinched:
		var motion := event as InputEventMouseMotion
		_moved += motion.relative.length()
		if _moved > TAP_SLACK:
			_centre -= motion.relative / (size * _zoom)
			_stay_on_map()
	accept_event()


func _on_button(button: InputEventMouseButton) -> void:
	match button.button_index:
		MOUSE_BUTTON_LEFT:
			if button.pressed:
				_moved = 0.0
				_pinched = _fingers.size() > 1
			elif _pressed and _moved <= TAP_SLACK and not _pinched:
				_pick(button.position)
			_pressed = button.pressed
		MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(1.15, button.position)
		MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(1.0 / 1.15, button.position)


func _on_finger_moved(drag: InputEventScreenDrag) -> void:
	if not _fingers.has(drag.index) or _fingers.size() != 2:
		_fingers[drag.index] = drag.position
		return
	var before: Array[Vector2] = _fingers.values()
	_fingers[drag.index] = drag.position
	var after: Array[Vector2] = _fingers.values()
	var middle := (after[0] + after[1]) * 0.5
	_centre -= (middle - (before[0] + before[1]) * 0.5) / (size * _zoom)
	_zoom_by(after[0].distance_to(after[1]) / maxf(before[0].distance_to(before[1]), 1.0), middle)


func _zoom_at_middle(factor: float) -> void:
	# Onto the chosen place if it is in view, since that is what one looks for.
	var place := otter.get_lat_lon()
	var marker := EqualEarth.to_uv(place.x, place.y)
	if factor > 1.0 and Rect2(Vector2.ZERO, size).has_point(_to_screen(marker)):
		_centre = marker
	_zoom_by(factor, size * 0.5)


## Enlarge, keeping the place at a point of the screen where it is.
func _zoom_by(factor: float, at: Vector2) -> void:
	var there := _to_uv(at)
	_zoom = clampf(_zoom * factor, 1.0, MOST_ZOOM)
	_centre = there - (at / size - Vector2(0.5, 0.5)) / _zoom
	_stay_on_map()


func _stay_on_map() -> void:
	var half := 0.5 / _zoom
	_centre = _centre.clampf(half, 1.0 - half)


func _to_screen(uv: Vector2) -> Vector2:
	return ((uv - _centre) * _zoom + Vector2(0.5, 0.5)) * size


func _to_uv(at: Vector2) -> Vector2:
	return _centre + (at / size - Vector2(0.5, 0.5)) / _zoom


## Show the whole world again.
func show_whole() -> void:
	_zoom = 1.0
	_centre = Vector2(0.5, 0.5)


## Where a point of the map (UV) is on this control.
func to_screen(uv: Vector2) -> Vector2:
	return _to_screen(uv)


## The point of the map (UV) at a point of this control.
func to_uv(at: Vector2) -> Vector2:
	return _to_uv(at)


## What is shown: how far enlarged, and the middle as map UV.
func get_view() -> Vector3:
	return Vector3(_zoom, _centre.x, _centre.y)


func _pick(at: Vector2) -> void:
	var place := EqualEarth.from_uv(_to_uv(at))
	if place == Vector2.INF:
		return  # beside the world
	if Dokdo.distance_km(place.x, place.y) < Dokdo.NEARBY_KM:
		picked.emit(Dokdo.START, false)  # where both islets can be seen well
		return
	var sea := Elevation.nearest_sea(place.x, place.y, otter.shore_distance_km)
	if sea != Vector2.INF:
		picked.emit(sea, Elevation.value_at(place.x, place.y) > 0.0)


func _draw() -> void:
	if under.is_valid():
		under.call()
	var place := otter.get_lat_lon()
	var at := _to_screen(EqualEarth.to_uv(place.x, place.y))
	var pulse := fmod(_t, 1.6) / 1.6
	draw_arc(at, 5.0 + pulse * 15.0, 0.0, TAU, 32, Color(MARKER_COLOR, 1.0 - pulse), 2.0, true)
	if heading:
		var ahead := Vector2.UP.rotated(otter.get_heading())
		var side := ahead.orthogonal()
		draw_colored_polygon(
			PackedVector2Array([at + ahead * 13.0, at + side * 5.0, at - side * 5.0]), Color.WHITE
		)
	draw_circle(at, 6.0, Color.WHITE, true, -1.0, true)
	draw_circle(at, 4.3, MARKER_COLOR, true, -1.0, true)
