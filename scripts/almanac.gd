class_name Almanac
## Where the sun, the moon and the stars stand, for a moment (Unix time) and a
## place on Earth (degrees). Altitudes and azimuths are in radians, azimuths
## clockwise from north.

## 1 January 2000, 12:00 UTC, which the formulas count days from.
const J2000 := 946_728_000.0
const DAY := 86_400.0

## The moon is higher the lower the sun, but never out of view above the camera.
const MOON_RISES_AT := 6.0
const MOON_CLIMB := 0.25


## (altitude, azimuth) of the sun, right to about a hundredth of a degree.
static func sun(unix: float, lat: float, lon: float) -> Vector2:
	var place := _sun_place(unix)
	var hour := _sidereal(unix, lon) - place.x
	var phi := deg_to_rad(lat)
	var altitude := asin(sin(phi) * sin(place.y) + cos(phi) * cos(place.y) * cos(hour))
	var azimuth := atan2(-sin(hour), tan(place.y) * cos(phi) - sin(phi) * cos(hour))
	return Vector2(altitude, fposmod(azimuth, TAU))


## (altitude, azimuth) of the moon. Not the real one, which is missing on half of
## all nights: this one is full, rises when the sun sets, and crosses the sky low
## enough to be seen over the sea.
static func moon(unix: float, lat: float, lon: float) -> Vector2:
	var depth := -rad_to_deg(sun(unix, lat, lon).x)
	var altitude := MOON_RISES_AT + depth * (MOON_CLIMB if depth > 0.0 else 1.0)
	var hour := wrapf(_sidereal(unix, lon) - _sun_place(unix).x + PI, -PI, PI)
	# By way of the south, or of the north when seen from the southern half.
	var azimuth := PI + hour if lat >= 0.0 else -hour
	return Vector2(deg_to_rad(altitude), fposmod(azimuth, TAU))


## Turns a direction among the stars (X to the spring point, Z to the celestial
## north pole) into one in the world.
static func stars(unix: float, lat: float, lon: float) -> Basis:
	var phi := deg_to_rad(lat)
	var turned := _sidereal(unix, lon)
	var up_the_meridian := Vector3(0.0, cos(phi), sin(phi))
	var pole := Vector3(0.0, sin(phi), -cos(phi))
	var spring := up_the_meridian * cos(turned) + Vector3.LEFT * sin(turned)
	return Basis(spring, pole.cross(spring), pole)


## Direction in the world: east is +X, north is -Z.
static func direction(altitude: float, azimuth: float) -> Vector3:
	var flat := cos(altitude)
	return Vector3(sin(azimuth) * flat, sin(altitude), -cos(azimuth) * flat)


## Right ascension and declination of the sun.
static func _sun_place(unix: float) -> Vector2:
	var days := (unix - J2000) / DAY
	var anomaly := deg_to_rad(fmod(357.528 + 0.9856003 * days, 360.0))
	var along := deg_to_rad(
		fmod(280.460 + 0.9856474 * days, 360.0) + 1.915 * sin(anomaly) + 0.020 * sin(2.0 * anomaly)
	)
	var tilt := deg_to_rad(23.439 - 0.0000004 * days)
	return Vector2(atan2(cos(tilt) * sin(along), cos(along)), asin(sin(tilt) * sin(along)))


## How far the stars have turned above this longitude.
static func _sidereal(unix: float, lon: float) -> float:
	var days := (unix - J2000) / DAY
	return deg_to_rad(fposmod(280.46062 + 360.98564737 * days + lon, 360.0))
