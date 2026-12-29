class_name Elevation
## Real-world land elevation, read from assets/map/world_elevation.png.
##
## Layout and encoding must match tools/make_elevation.py and
## shaders/land_skyline.gdshader.

const MAP_TEXTURE: Texture2D = preload("res://assets/map/world_elevation.png")
const PIXELS_PER_DEGREE := 20.0
const MAX_HEIGHT_KM := 6.5
const KM_PER_DEGREE := 111.32
const EFFECTIVE_RADIUS_KM := 7433.0
## No place on land is further than this from the sea.
const SEARCH_KM := 3500.0

static var _data: PackedByteArray
static var _width: int
static var _height: int


## Encoded elevation 0..1 (0 = sea), bilinearly filtered.
static func value_at(lat: float, lon: float) -> float:
	_load()
	var x := fposmod((lon + 180.0) * PIXELS_PER_DEGREE, float(_width))
	var y := clampf((90.0 - lat) * PIXELS_PER_DEGREE, 0.0, float(_height - 1))
	var x0 := int(x) % _width
	var y0 := int(y)
	var x1 := (x0 + 1) % _width
	var y1 := mini(y0 + 1, _height - 1)
	var fx := x - floorf(x)
	var top := lerpf(_data[y0 * _width + x0], _data[y0 * _width + x1], fx)
	var bottom := lerpf(_data[y1 * _width + x0], _data[y1 * _width + x1], fx)
	return lerpf(top, bottom, y - float(y0)) / 255.0


static func height_km(lat: float, lon: float) -> float:
	var v := value_at(lat, lon)
	return v * v * MAX_HEIGHT_KM


## How much land lies at or around a point: 0 = open water within radius_km.
static func land_near(lat: float, lon: float, radius_km: float) -> float:
	var sum := value_at(lat, lon)
	for i in 12:
		var p := _step(lat, lon, TAU * i / 12.0, radius_km)
		sum += value_at(p.x, p.y)
	return sum


## The point at sea nearest to a place, at least shore_km from any land:
## (lat, lon), or Vector2.INF if there is none. At sea that is the place itself.
static func nearest_sea(lat: float, lon: float, shore_km: float) -> Vector2:
	if land_near(lat, lon, shore_km) == 0.0:
		return Vector2(lat, lon)
	# Rings that widen a little each time: exact near the coast, and about 2%
	# off far inland, where nobody can tell.
	var radius := 2.0
	while radius < SEARCH_KM:
		var count := clampi(ceili(TAU * radius / 3.0), 12, 300)
		for i in count:
			var p := _step(lat, lon, TAU * i / count, radius)
			p = Vector2(clampf(p.x, -89.0, 89.0), wrapf(p.y, -180.0, 180.0))
			if value_at(p.x, p.y) == 0.0 and land_near(p.x, p.y, shore_km) == 0.0:
				return p
		radius += maxf(2.0, radius * 0.02)
	return Vector2.INF


## Most prominent land on the horizon: (slope of the peak, azimuth in radians
## clockwise from north). The slope is 0 when no land is in sight.
static func skyline(lat: float, lon: float) -> Vector2:
	var best := Vector2.ZERO
	for i in 24:
		var azimuth := TAU * i / 24.0
		for d: float in [10.0, 15.0, 22.0, 32.0, 45.0, 60.0]:
			var p := _step(lat, lon, azimuth, d)
			var slope := height_km(p.x, p.y) / d - d / (2.0 * EFFECTIVE_RADIUS_KM)
			if slope > best.x:
				best = Vector2(slope, azimuth)
	return best


static func _step(lat: float, lon: float, azimuth: float, km: float) -> Vector2:
	var cos_lat := maxf(cos(deg_to_rad(lat)), 0.02)
	return Vector2(
		lat + cos(azimuth) * km / KM_PER_DEGREE,
		lon + sin(azimuth) * km / (KM_PER_DEGREE * cos_lat)
	)


static func _load() -> void:
	if not _data.is_empty():
		return
	var img := MAP_TEXTURE.get_image()
	if img.is_compressed():
		img.decompress()
	if img.get_format() != Image.FORMAT_L8:
		img.convert(Image.FORMAT_L8)
	_width = img.get_width()
	_height = img.get_height()
	_data = img.get_data().slice(0, _width * _height)
