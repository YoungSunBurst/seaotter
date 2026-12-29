class_name Minimap
extends Control
## Equal Earth world map showing where the otter is. Press M or tap it to enlarge.

@export var otter: SeaOtter
@export var small_width: float = 360.0
@export_range(0.3, 1.0) var large_width_fraction: float = 0.8
## Width next to the on-screen buttons, where space is short.
@export var touch_width: float = 214.0
@export var margin: float = 16.0
@export var large: bool = false

const PADDING := 10.0
const HEADER := 62.0
const CURRENT_COLOR := Color(0.55, 0.86, 1.0)
## Currents below this (m/s) are shown as calm.
const CALM := 0.02
const MARKER_COLOR := Color(1.0, 0.42, 0.28)

var _t: float = 0.0
var _map: Texture2D = WorldGeo.MAP_TEXTURE
var _panel := StyleBoxFlat.new()
# Current arrows for the enlarged map, rebuilt only when its size changes.
var _field_rect := Rect2()
var _field_lines := PackedVector2Array()
var _field_colors := PackedColorArray()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.bg_color = Color(0.03, 0.07, 0.12, 0.72)
	_panel.set_corner_radius_all(10)
	_panel.border_color = Color(0.55, 0.72, 0.85, 0.35)
	_panel.set_border_width_all(1)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_M:
			large = not large
			get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if touch == null or not touch.pressed or not TouchControls.active:
		return
	# Enlarged, the map covers the buttons, so a tap anywhere closes it.
	if large or get_rect().has_point(touch.position):
		large = not large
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
	draw_texture_rect(_map, map_rect, false)
	if large:
		_draw_current_field(map_rect)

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
	var hint := "%s %s" % [key, tr("작게") if large else tr("크게")]
	draw_string(font, Vector2(PADDING, PADDING + 36.0), hint, HORIZONTAL_ALIGNMENT_RIGHT,
		size.x - 2.0 * PADDING, 12, Color(0.6, 0.7, 0.8, 0.8))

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


## Arrows over the enlarged map: length and brightness follow the speed.
func _draw_current_field(map_rect: Rect2) -> void:
	if map_rect != _field_rect:
		_build_current_field(map_rect)
	draw_multiline_colors(_field_lines, _field_colors, 1.2, true)


func _build_current_field(map_rect: Rect2) -> void:
	_field_rect = map_rect
	_field_lines.clear()
	_field_colors.clear()
	for lat_i in range(-66, 73, 4):
		var lat := float(lat_i)
		for lon_i in range(-178, 180, 5):
			var lon := float(lon_i)
			var current := Currents.at(lat, lon)
			var speed := current.length()
			if speed < CALM or Elevation.value_at(lat, lon) > 0.0:
				continue
			# Project a short step so arrows follow the curved meridians.
			var step := current / speed
			var from := EqualEarth.to_uv(lat, lon)
			var to := EqualEarth.to_uv(lat + step.y, lon + step.x / cos(deg_to_rad(lat)))
			var dir := ((to - from) * map_rect.size).normalized()
			_field_lines.append_array(
				_arrow(map_rect.position + from * map_rect.size, dir * clampf(5.0 + speed * 18.0, 5.0, 16.0))
			)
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
