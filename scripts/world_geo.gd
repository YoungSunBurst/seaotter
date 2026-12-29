class_name WorldGeo
## Earth geography helpers: land/sea lookup from the world map image, random
## ocean spawn points, ocean names, and coordinate formatting.

const MAP_TEXTURE: Texture2D = preload("res://assets/map/world_equal_earth.png")
const METERS_PER_DEGREE := 111_320.0
## Spawn away from the polar ice.
const SPAWN_MAX_LAT := 70.0
const COASTAL_MAX_LAT := 62.0
## Least prominent skyline (rise / distance) that counts as "land in sight".
const COASTAL_MIN_SLOPE := 0.015

static var _map_image: Image


static func is_ocean(lat: float, lon: float) -> bool:
	var img := _image()
	var uv := EqualEarth.to_uv(lat, lon)
	var px := Vector2i(int(uv.x * img.get_width()), int(uv.y * img.get_height()))
	# Require open water around the point too, so we don't spawn on a coast.
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var p := px + Vector2i(dx, dy)
			if p.x < 0 or p.y < 0 or p.x >= img.get_width() or p.y >= img.get_height():
				return false
			var c := img.get_pixelv(p)
			if c.a < 0.5 or c.r > c.b:
				return false
	return true


## Uniformly random point on the sphere that lies in open ocean. (lat, lon)
static func random_ocean_point(rng: RandomNumberGenerator) -> Vector2:
	var max_sin := sin(deg_to_rad(SPAWN_MAX_LAT))
	for i in 2000:
		var lat := rad_to_deg(asin(rng.randf_range(-max_sin, max_sin)))
		var lon := rng.randf_range(-180.0, 180.0)
		if is_ocean(lat, lon):
			return Vector2(lat, lon)
	return Vector2(0.0, -150.0)  # middle of the Pacific


## Random spot at sea with mountains or cliffs in sight. (lat, lon)
static func random_coastal_point(rng: RandomNumberGenerator) -> Vector2:
	var max_sin := sin(deg_to_rad(COASTAL_MAX_LAT))
	for i in 5000:
		var lat := rad_to_deg(asin(rng.randf_range(-max_sin, max_sin)))
		var lon := rng.randf_range(-180.0, 180.0)
		if Elevation.value_at(lat, lon) > 0.0:
			continue
		if Elevation.skyline(lat, lon).x < COASTAL_MIN_SLOPE:
			continue
		if Elevation.land_near(lat, lon, 8.0) == 0.0:
			return Vector2(lat, lon)
	return random_ocean_point(rng)


## Rough ocean basin name for a point at sea.
static func ocean_name(lat: float, lon: float) -> String:
	if Dokdo.distance_km(lat, lon) < Dokdo.NEARBY_KM:
		return Dokdo.NAME
	if lat <= -60.0:
		return "남극해"
	if lat >= 66.0:
		return "북극해"
	if lon >= 20.0 and lon <= 147.0 and lat < 25.0:
		if lon > 100.0 and lat > -8.0:
			return "태평양"
		return "인도양"
	if lat >= 15.0 and lon >= -100.0 and lon <= 45.0:
		return "대서양"
	if lat < 15.0 and lon >= -70.0 and lon <= 20.0:
		return "대서양"
	return "태평양"


static func format_lat_lon(lat: float, lon: float) -> String:
	var ns := "N" if lat >= 0.0 else "S"
	var ew := "E" if lon >= 0.0 else "W"
	return "%.2f°%s  %.2f°%s" % [absf(lat), ns, absf(lon), ew]


static func _image() -> Image:
	if _map_image == null:
		_map_image = MAP_TEXTURE.get_image()
		if _map_image.is_compressed():
			_map_image.decompress()
	return _map_image
