class_name Device
## What the game is running on, and how much to draw there.

## How much of the fur is drawn. Set by Quality.
static var fur_share: float = 1.0


## A phone or tablet, as an app or in its browser.
static func is_mobile() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")


## How many screen pixels make one pixel of buttons and text, so that they come
## out about as large on every screen: 2 on a Retina display, 1.5 for Windows
## set to 150 %, the browser's own ratio in a browser. Never so much that the
## window holds less than `least` of those pixels. `--ui-scale=` tries one.
static func ui_scale(window: Window, least: Vector2) -> float:
	var scale := 0.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ui-scale="):
			scale = arg.trim_prefix("--ui-scale=").to_float()
	if scale <= 0.0:
		var screen := window.current_screen
		scale = DisplayServer.screen_get_scale(screen)
		if OS.get_name() in ["Windows", "Linux", "FreeBSD"]:
			scale = DisplayServer.screen_get_dpi(screen) / 96.0
	var room := Vector2(window.size) / least
	scale = minf(scale, minf(room.x, room.y))
	return clampf(snappedf(scale, 0.25), 1.0, 4.0) if scale >= 1.0 else 1.0


static func fur_shells(wanted: int) -> int:
	return ceili(wanted * fur_share)


## Space (left, top, right, bottom) to keep clear of notches and rounded
## corners, in the viewport's own units.
static func safe_margins(viewport: Viewport) -> Vector4:
	if not is_mobile():
		return Vector4.ZERO
	var window := Vector2(DisplayServer.window_get_size())
	var safe := DisplayServer.get_display_safe_area()
	if window.x <= 0.0 or window.y <= 0.0 or not safe.has_area():
		return Vector4.ZERO
	var unit := viewport.get_visible_rect().size / window
	return Vector4(
		maxf(safe.position.x, 0.0) * unit.x,
		maxf(safe.position.y, 0.0) * unit.y,
		maxf(window.x - safe.end.x, 0.0) * unit.x,
		maxf(window.y - safe.end.y, 0.0) * unit.y
	)
