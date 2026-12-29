class_name EqualEarth
## Equal Earth map projection (Šavrič, Patterson & Jenny, 2018).
##
## Constants and MAP_SCALE must match tools/make_world_map.py, which renders
## assets/map/world_equal_earth.png with the same projection.

const A1 := 1.340264
const A2 := -0.081106
const A3 := 0.000893
const A4 := 0.003796
const M := 0.8660254037844386  # sqrt(3) / 2
const MAP_SCALE := 0.98

## Projected extent at lon = ±180° / lat = ±90°.
const X_MAX := 2.7066299836960743
const Y_MAX := 1.3173627591574133


## Latitude/longitude in degrees -> normalised map coords (0..1, v down).
static func to_uv(lat_deg: float, lon_deg: float) -> Vector2:
	var lam := deg_to_rad(clampf(lon_deg, -180.0, 180.0))
	var phi := deg_to_rad(clampf(lat_deg, -90.0, 90.0))
	var theta := asin(M * sin(phi))
	var t2 := theta * theta
	var t6 := t2 * t2 * t2
	var denom := 3.0 * (9.0 * A4 * t6 * t2 + 7.0 * A3 * t6 + 3.0 * A2 * t2 + A1)
	var x := 2.0 * sqrt(3.0) * lam * cos(theta) / denom
	var y := theta * (A1 + A2 * t2 + t6 * (A3 + A4 * t2))
	return Vector2(0.5 + 0.5 * MAP_SCALE * x / X_MAX, 0.5 - 0.5 * MAP_SCALE * y / Y_MAX)


## The other way round: (lat, lon) in degrees, or Vector2.INF beside the map.
static func from_uv(uv: Vector2) -> Vector2:
	var x := (uv.x - 0.5) * 2.0 / MAP_SCALE * X_MAX
	var y := (0.5 - uv.y) * 2.0 / MAP_SCALE * Y_MAX
	var theta := y / A1
	for i in 8:
		theta -= (_y_at(theta) - y) / _y_slope(theta)
	var s := sin(theta) / M
	var lam := M * x * _y_slope(theta) / cos(theta)
	if absf(s) > 1.0 or absf(lam) > PI:
		return Vector2.INF
	return Vector2(rad_to_deg(asin(s)), rad_to_deg(lam))


static func _y_at(theta: float) -> float:
	var t2 := theta * theta
	return theta * (A1 + A2 * t2 + t2 ** 3 * (A3 + A4 * t2))


static func _y_slope(theta: float) -> float:
	var t2 := theta * theta
	return A1 + 3.0 * A2 * t2 + t2 ** 3 * (7.0 * A3 + 9.0 * A4 * t2)
