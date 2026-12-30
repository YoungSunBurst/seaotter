class_name Minimap
extends Control
## Equal Earth world map showing where the otter is. Press M, click or tap it to
## enlarge; enlarged, it can be zoomed and moved like the start map, and a click
## or tap beside it makes it small again.

@export var otter: SeaOtter
@export var small_width: float = 360.0
@export_range(0.3, 1.0) var large_width_fraction: float = 0.8
## Width next to the on-screen buttons, where space is short.
@export var touch_width: float = 214.0
@export var margin: float = 16.0
@export var large: bool = false:
	set(value):
		if value and not large and _view:
			_view.show_whole()
		large = value

const PADDING := 10.0
const HEADER := 62.0
const CURRENT_COLOR := Color(0.55, 0.86, 1.0)
## Currents below this (m/s) are shown as calm.
const CALM := 0.02
## Space between current arrows on the enlarged map (pixels).
const ARROW_SPACING := 30.0
const MARKER_COLOR := Color(1.0, 0.42, 0.28)

var _t: float = 0.0
var _map: Texture2D = WorldGeo.MAP_TEXTURE
var _panel := StyleBoxFlat.new()
## The enlarged map, which can be zoomed and moved.
var _view: StartMap
## The frame large or small changed; a touch and the click made from it both come.
var _toggled_frame := -1
# Current arrows for the enlarged map, rebuilt only when what it shows changes.
var _field_key := Vector4()
var _field_lines := PackedVector2Array()
var _field_colors := PackedColorArray()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.bg_color = Color(0.03, 0.07, 0.12, 0.72)
	_panel.set_corner_radius_all(10)
	_panel.border_color = Color(0.55, 0.72, 0.85, 0.35)
	_panel.set_border_width_all(1)
	_view = StartMap.new(otter)
	_view.under = _draw_current_field
	_view.hide()
	add_child(_view)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_M:
			large = not large
			get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	var at := Vector2.INF
	var touch := event as InputEventScreenTouch
	var click := event as InputEventMouseButton
	if touch and touch.pressed:
		at = touch.position
	elif click and click.pressed and click.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		at = click.position
	if at == Vector2.INF or not is_visible_in_tree():
		return
	var inside := get_global_rect().has_point(at)
	# Small, a click on it enlarges it; enlarged, one beside it makes it small.
	if inside == large or Engine.get_process_frames() == _toggled_frame:
		return
	if click and click.button_index != MOUSE_BUTTON_LEFT and not large:
		return
	large = not large
	_toggled_frame = Engine.get_process_frames()
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_t += delta
	_layout()
	queue_redraw()


func _layout() -> void:
	var view := get_viewport_rect().size
	var aspect := float(_map.get_height()) / float(_map.get_width())
	var safe := Device.safe_margins(get_viewport())
	var width := touch_width if TouchControls.active else minf(small_width, view.x * 0.3)
	var map_w := view.x * large_width_fraction if large else width
	map_w = minf(map_w, (view.y - 2.0 * margin - HEADER - 2.0 * PADDING) / aspect)
	var panel_size := Vector2(map_w + 2.0 * PADDING, map_w * aspect + HEADER + 2.0 * PADDING)
	size = panel_size
	_view.visible = large
	_view.position = Vector2(PADDING, PADDING + HEADER)
	_view.size = panel_size - Vector2(2.0 * PADDING, 2.0 * PADDING + HEADER)
	if large:
		position = (view - panel_size) * 0.5
	elif TouchControls.active:
		position = Vector2(view.x - panel_size.x - margin - safe.z, margin + safe.y)
	else:
		position = view - panel_size - Vector2(margin, margin)


func _draw() -> void:
	draw_style_box(_panel, Rect2(Vector2.ZERO, size))
	var map_rect := Rect2(
		Vector2(PADDING, PADDING + HEADER),
		Vector2(size.x - 2.0 * PADDING, size.y - 2.0 * PADDING - HEADER)
	)
	if not large:
		draw_texture_rect(_map, map_rect, false)

	var font := get_theme_default_font()
	if otter == null:
		return
	var geo := otter.get_lat_lon()
	var title := tr("현재 위치 · %s") % tr(WorldGeo.ocean_name(geo.x, geo.y))
	draw_string(font, Vector2(PADDING, PADDING + 16.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	var coords := WorldGeo.format_lat_lon(geo.x, geo.y)
	draw_string(font, Vector2(PADDING, PADDING + 36.0), coords, HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
		Color(0.75, 0.85, 0.95))
	_draw_current_readout(font, Vector2(PADDING, PADDING + 54.0))
	var key := tr("탭:") if TouchControls.active else tr("M: 지도")
	var hint := "%s %s" % [key, tr("크게")]
	if large:
		hint = tr("지도 밖을 누르면 작게") if TouchControls.active else tr("M 또는 지도 밖 클릭: 작게")
	draw_string(font, Vector2(PADDING, PADDING + 36.0), hint, HORIZONTAL_ALIGNMENT_RIGHT,
		size.x - 2.0 * PADDING, 12, Color(0.6, 0.7, 0.8, 0.8))

	if large:
		return  # the enlarged map shows where the otter is itself
	var uv := EqualEarth.to_uv(geo.x, geo.y)
	var p := map_rect.position + uv * map_rect.size
	var pulse := fmod(_t, 1.6) / 1.6
	var ring := MARKER_COLOR
	ring.a = 1.0 - pulse
	draw_arc(p, 4.0 + pulse * 14.0, 0.0, TAU, 32, ring, 2.0, true)
	# Arrow tip showing which way the head points.
	var ahead := Vector2.UP.rotated(otter.get_heading())
	var side := ahead.orthogonal()
	draw_colored_polygon(
		PackedVector2Array([p + ahead * 13.0, p + side * 5.0, p - side * 5.0]), Color(1, 1, 1)
	)
	draw_circle(p, 5.0, Color(1, 1, 1))
	draw_circle(p, 3.6, MARKER_COLOR)


func _draw_current_readout(font: Font, at: Vector2) -> void:
	var current := otter.get_current()
	var speed := current.length()
	var text := tr("해류: 잔잔함")
	if speed >= CALM:
		text = tr("해류: %s으로 %.2f m/s") % [tr(Currents.direction_name(current)), speed]
		var arrow := _arrow(at + Vector2(7.0, -5.0), Vector2(current.x, -current.y) / speed * 13.0)
		draw_multiline(arrow, CURRENT_COLOR, 2.0, true)
		at.x += 20.0
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, CURRENT_COLOR)


## Arrows over the enlarged map, evenly spaced on screen however far it is
## zoomed: length and brightness follow the speed. Drawn on the map itself.
func _draw_current_field() -> void:
	var view := _view.get_view()
	var key := Vector4(_view.size.x, view.x, view.y, view.z)
	if key != _field_key:
		_field_key = key
		_build_current_field()
	_view.draw_multiline_colors(_field_lines, _field_colors, 1.2, true)


func _build_current_field() -> void:
	_field_lines.clear()
	_field_colors.clear()
	var area := _view.size
	var y := ARROW_SPACING * 0.5
	while y < area.y:
		var x := ARROW_SPACING * 0.5
		while x < area.x:
			_add_current_arrow(Vector2(x, y))
			x += ARROW_SPACING
		y += ARROW_SPACING


func _add_current_arrow(at: Vector2) -> void:
	var place := EqualEarth.from_uv(_view.to_uv(at))
	if place == Vector2.INF or absf(place.x) > 80.0:
		return
	var current := Currents.at(place.x, place.y)
	var speed := current.length()
	if speed < CALM or Elevation.value_at(place.x, place.y) > 0.0:
		return
	# Project a short step so arrows follow the curved meridians.
	var step := current / speed * 0.1
	var to := EqualEarth.to_uv(place.x + step.y, place.y + step.x / cos(deg_to_rad(place.x)))
	var dir := (_view.to_screen(to) - at).normalized()
	_field_lines.append_array(_arrow(at, dir * clampf(5.0 + speed * 18.0, 5.0, 16.0)))
	var color := CURRENT_COLOR
	color.a = clampf(0.25 + speed * 1.6, 0.0, 0.95)
	for i in 3:
		_field_colors.append(color)


## Line segments of an arrow centred on a point.
func _arrow(centre: Vector2, span: Vector2) -> PackedVector2Array:
	var tip := centre + span * 0.5
	var barb := span * 0.4
	return PackedVector2Array([
		centre - span * 0.5, tip, tip, tip - barb.rotated(0.5), tip, tip - barb.rotated(-0.5)
	])
