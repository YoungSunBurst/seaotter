class_name OtterFinder
extends Control
## Shows where the other players are when they are far off or out of view,
## and their names over those in view.

## Anyone in view and closer than this (metres) needs no marker.
const NEAR := 14.0
const EDGE := 46.0
const INK := Color(1.0, 0.93, 0.78, 0.95)
const NAME_INK := Color(1.0, 1.0, 1.0, 0.92)
## Names are left out for otters further than this (metres): too small to tell.
const NAME_DISTANCE := 120.0
const OUTLINE := Color(0.02, 0.08, 0.15, 0.7)

@export var online: Online


func _process(_delta: float) -> void:
	visible = not online.others.is_empty() and not GameMenu.is_open
	queue_redraw()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var safe := Device.safe_margins(get_viewport())
	var inside := Rect2(
		Vector2(safe.x + EDGE, safe.y + EDGE),
		size - Vector2(safe.x + safe.z + 2.0 * EDGE, safe.y + safe.w + 2.0 * EDGE)
	)
	if not inside.has_area() or inside.size.x < 0.0:
		return  # window too small for markers
	for id: int in online.others:
		var otter: RemoteOtter = online.others[id]
		var above := otter.global_position + Vector3.UP * 0.7
		var distance := otter.get_distance()
		var asking := online.paws.is_asking(otter)
		var text := tr("손잡을까요?") if asking else _describe(distance)
		var at := camera.unproject_position(above)
		var behind := camera.is_position_behind(above)
		if not behind and inside.has_point(at):
			var name_at := at - Vector2(0.0, 4.0)
			if asking:
				_draw_text(at, text, 17)
				name_at.y -= 18.0
			elif distance > NEAR:
				_draw_marker(at, Vector2.DOWN, text)
				name_at.y -= 22.0
			if distance < NAME_DISTANCE:
				_draw_text(name_at, online.name_of(id), 15, NAME_INK)
			continue
		# Out of view: an arrow at the edge, pointing the shorter way round.
		var local := camera.global_transform.affine_inverse() * above
		var toward := Vector2(local.x, maxf(local.z, 0.0)).normalized()
		_draw_marker(_to_edge(inside, toward), toward, text)


func _describe(metres: float) -> String:
	if metres < 1000.0:
		return "%dm" % roundi(metres)
	var km := metres / 1000.0
	return "%.1fkm" % km if km < 10.0 else "%dkm" % roundi(km)


func _to_edge(area: Rect2, toward: Vector2) -> Vector2:
	var half := area.size * 0.5
	var reach := minf(
		half.x / maxf(absf(toward.x), 0.001), half.y / maxf(absf(toward.y), 0.001)
	)
	return area.get_center() + toward * reach


func _draw_marker(at: Vector2, toward: Vector2, text: String) -> void:
	var side := toward.orthogonal()
	var tip := at + toward * 12.0
	draw_colored_polygon(PackedVector2Array([tip, at + side * 8.0, at - side * 8.0]), INK)
	# Longer words reach further inward, so they stay on the screen.
	var width := get_theme_default_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var inward := toward * (14.0 + absf(toward.x) * (width * 0.5 - 8.0))
	_draw_text(at - inward + Vector2(0.0, 5.0), text, 14)


func _draw_text(at: Vector2, text: String, font_size: int, ink: Color = INK) -> void:
	var font := get_theme_default_font()
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var where := at - Vector2(width * 0.5, 0.0)
	draw_string_outline(font, where, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, OUTLINE)
	draw_string(font, where, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
