class_name SeaData
extends RefCounted
## How deep the sea is, how warm, and how much of it is ice, month by month.
## Made by tools/make_sea.py from NOAA ETOPO1 and OISST; see there for the layout.

const DEPTH_TEXTURE: Texture2D = preload("res://assets/map/world_sea_depth.png")
const MONTHS_TEXTURE: Texture2D = preload("res://assets/map/world_sea_months.png")
const DEPTH_PER_DEGREE := 5.0
const DEEPEST := 6000.0
const COLD := -2.0
const WARM := 32.0
const MONTH_SIZE := Vector2i(360, 180)
const ACROSS := 4
const YEAR := 365.2422 * 86400.0

## The month now, 0 = the middle of January .. 11 = the middle of December,
## with fractions between. Kept up to date by the ocean, from the game's clock.
static var month: float = month_of(Time.get_unix_time_from_system())

static var _depth: Image
static var _months: Image


## The month (see `month`) at a unix time.
static func month_of(unix: float) -> float:
	var date := Time.get_datetime_dict_from_unix_time(int(unix))
	var year_start := Time.get_unix_time_from_datetime_dict(
		{"year": date.year, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0}
	)
	return fposmod((unix - year_start) / YEAR * 12.0 - 0.5, 12.0)


## Metres down to the sea floor; 0 on land.
static func depth_m(lat: float, lon: float) -> float:
	if _depth == null:
		_depth = _image(DEPTH_TEXTURE)
	var x := fposmod((lon + 180.0) * DEPTH_PER_DEGREE, float(_depth.get_width() - 1))
	var y := clampf((90.0 - lat) * DEPTH_PER_DEGREE, 0.0, float(_depth.get_height() - 1))
	var v := _bilinear(_depth, x, y, 0)
	return v * v * DEEPEST


## (sea temperature in C, share of the sea under ice 0..1) here this month.
static func surface(lat: float, lon: float) -> Vector2:
	if _months == null:
		_months = _image(MONTHS_TEXTURE)
	var first := int(floorf(month)) % 12
	var later := month - floorf(month)
	var a := _in_month(first, lat, lon)
	var b := _in_month((first + 1) % 12, lat, lon)
	return a.lerp(b, later)


static func _in_month(index: int, lat: float, lon: float) -> Vector2:
	var corner := Vector2(index % ACROSS * MONTH_SIZE.x, index / ACROSS * MONTH_SIZE.y)
	var x := clampf(lon + 179.5, 0.0, MONTH_SIZE.x - 1.0) + corner.x
	var y := clampf(89.5 - lat, 0.0, MONTH_SIZE.y - 1.0) + corner.y
	var warmth := _bilinear(_months, x, y, 0)
	var ice := _bilinear(_months, x, y, 3)
	return Vector2(lerpf(COLD, WARM, warmth), ice)


static func _bilinear(image: Image, x: float, y: float, channel: int) -> float:
	var x0 := int(x)
	var y0 := int(y)
	var x1 := mini(x0 + 1, image.get_width() - 1)
	var y1 := mini(y0 + 1, image.get_height() - 1)
	var fx := x - x0
	var fy := y - y0
	var top := lerpf(image.get_pixel(x0, y0)[channel], image.get_pixel(x1, y0)[channel], fx)
	var bottom := lerpf(image.get_pixel(x0, y1)[channel], image.get_pixel(x1, y1)[channel], fx)
	return lerpf(top, bottom, fy)


static func _image(texture: Texture2D) -> Image:
	var image := texture.get_image()
	if image.is_compressed():
		image.decompress()
	return image
