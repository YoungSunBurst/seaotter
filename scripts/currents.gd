class_name Currents
## Average ocean surface currents measured by drifting buoys, read from assets/map/world_currents.png.
##
## Layout and encoding must match tools/make_currents.py.

const MAP_TEXTURE: Texture2D = preload("res://assets/map/world_currents.png")
const PIXELS_PER_DEGREE := 4.0
const MAX_SPEED := 2.5
const DIRECTION_NAMES: Array[String] = [
	"북쪽", "북동쪽", "동쪽", "남동쪽", "남쪽", "남서쪽", "서쪽", "북서쪽"
]

## Encoded (east, north) speeds, row by row from the north. Decoded as they are
## read: decoding the whole map up front held up the start of the game.
static var _data: PackedByteArray
static var _width: int
static var _height: int


## Current at a point as (east, north) in m/s.
static func at(lat: float, lon: float) -> Vector2:
	_load()
	var x := fposmod((lon + 180.0) * PIXELS_PER_DEGREE - 0.5, float(_width))
	var y := clampf((90.0 - lat) * PIXELS_PER_DEGREE - 0.5, 0.0, float(_height - 1))
	var x0 := int(x) % _width
	var x1 := (x0 + 1) % _width
	var y0 := int(y) * _width
	var y1 := mini(int(y) + 1, _height - 1) * _width
	var fx := x - floorf(x)
	var top := _pixel(y0 + x0).lerp(_pixel(y0 + x1), fx)
	var bottom := _pixel(y1 + x0).lerp(_pixel(y1 + x1), fx)
	return top.lerp(bottom, y - floorf(y))


## Compass name of the direction a current flows toward.
static func direction_name(current: Vector2) -> String:
	var azimuth := atan2(current.x, current.y)
	return DIRECTION_NAMES[posmod(roundi(azimuth / (TAU / 8.0)), 8)]


static func _load() -> void:
	if not _data.is_empty():
		return
	var img := MAP_TEXTURE.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGB8)
	_data = img.get_data()
	_width = img.get_width()
	_height = img.get_height()


static func _pixel(index: int) -> Vector2:
	return Vector2(_decode(_data[index * 3]), _decode(_data[index * 3 + 1]))


static func _decode(value: int) -> float:
	var s := (value - 128) / 127.0
	return signf(s) * s * s * MAX_SPEED
