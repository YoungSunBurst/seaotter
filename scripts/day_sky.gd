class_name DaySky
extends Node
## Day and night. The sun stands where it really does now, seen from the otter's
## place on Earth; at night a moon and stars take over. Colours of the sky, the
## haze, the far land and all light follow from how high the sun is, and from
## the clouds that rain and snow bring.

## Seconds between updates; the sun moves by a pixel in twenty.
const REFRESH := 5.0
## Having moved further than this (degrees) is like arriving somewhere else.
const JUMP := 0.5
## Between updates while clouds gather or leave.
const CLOUDS_REFRESH := 0.4
## While the otter is being dressed it is day, so colours look as they are.
const STUDIO_ALTITUDE := 32.0
const STUDIO_AZIMUTH := 150.0

## Altitudes of the sun (degrees) and the colours that belong to them.
const AT: Array[float] = [-16.0, -8.0, -3.0, 1.0, 7.0, 18.0]
const TOP: Array[Color] = [
	Color(0.045, 0.080, 0.185),
	Color(0.080, 0.125, 0.270),
	Color(0.150, 0.210, 0.420),
	Color(0.210, 0.320, 0.580),
	Color(0.220, 0.410, 0.710),
	Color(0.220, 0.450, 0.780),
]
const HORIZON: Array[Color] = [
	Color(0.135, 0.195, 0.320),
	Color(0.215, 0.250, 0.390),
	Color(0.450, 0.410, 0.500),
	Color(0.680, 0.610, 0.640),
	Color(0.700, 0.740, 0.800),
	Color(0.680, 0.800, 0.900),
]
const GROUND_NIGHT := Color(0.012, 0.030, 0.065)
const GROUND_DAY := Color(0.030, 0.100, 0.180)
const SUN_LOW := Color(1.0, 0.56, 0.28)
const SUN_HIGH := Color(1.0, 0.96, 0.88)
const SUN_ENERGY := 1.2
const MOON_COLOR := Color(0.66, 0.78, 1.0)
const MOON_ENERGY := 0.9
const DUSK_EARLY := Color(1.0, 0.56, 0.26)
const DUSK_LATE := Color(0.80, 0.34, 0.26)
## Light from nowhere in particular, so that nights are never too dark to play.
const NIGHT_AMBIENT := Color(0.56, 0.66, 0.88)
const NIGHT_AMBIENT_ENERGY := 1.5
const NIGHT_LAND := Color(0.13, 0.18, 0.30)
## Under cloud: what is left of the sun's and the moon's light, how grey and how
## dim things become, and how the haze thickens.
const CLOUDED_SUN := 0.35
const CLOUDED_MOON := 0.6
const CLOUD_GREY := 0.85
const CLOUD_DIM := 0.80
## At night the moon lights up the clouds, so they are paler than a clear sky.
const CLOUD_NIGHT := Color(0.215, 0.255, 0.345)
const CLOUD_NIGHT_DARK := Color(0.125, 0.155, 0.225)
const FOG_CLEAR := 0.006
const FOG_RAIN := 0.016
const FOG_SNOW := 0.024
const FALLING_DAY := Color(0.93, 0.95, 0.98)
const FALLING_NIGHT := Color(0.50, 0.58, 0.74)
## Far land fades to this share of the horizon's colour.
const LAND_HAZE := Color(0.62, 0.69, 0.77)

@export var otter: SeaOtter
@export var camera: OrbitCamera
@export var light: DirectionalLight3D
@export var world: WorldEnvironment
@export var skyline: LandSkyline
@export var dokdo: Dokdo
@export var weather: Weather

## Dev helper: the moment (Unix time) to show instead of now.
var fixed_time: float = NAN
## How high the sun is, in degrees.
var sun_altitude: float = 0.0

var _sky: ShaderMaterial
var _refresh_in: float = 0.0
var _seen_from := Vector2.INF
var _studio: bool = false
var _overcast: float = 0.0
var _clouds_in: float = 0.0


func _ready() -> void:
	process_priority = 5  # after the otter and the camera's owner have settled
	_sky = world.environment.sky.sky_material as ShaderMaterial
	update()


func _process(delta: float) -> void:
	_refresh_in -= delta
	_clouds_in -= delta
	var clouds := _clouds_in <= 0.0 and absf(weather.overcast - _overcast) > 0.002
	var studio := camera.dressing != OrbitCamera.Dressing.NO
	var moved := otter.get_lat_lon().distance_to(_seen_from) > JUMP
	if _refresh_in <= 0.0 or moved or clouds or studio != _studio:
		update()


func now() -> float:
	return Time.get_unix_time_from_system() if is_nan(fixed_time) else fixed_time


func update() -> void:
	_refresh_in = REFRESH
	_studio = camera.dressing != OrbitCamera.Dressing.NO
	_seen_from = otter.get_lat_lon()
	_clouds_in = CLOUDS_REFRESH
	_overcast = weather.overcast
	var overcast := 0.0 if _studio else _overcast
	var time := now()
	var sun := Almanac.sun(time, _seen_from.x, _seen_from.y)
	if _studio:
		sun = Vector2(deg_to_rad(STUDIO_ALTITUDE), deg_to_rad(STUDIO_AZIMUTH))
	var moon := Almanac.moon(time, _seen_from.x, _seen_from.y)
	sun_altitude = rad_to_deg(sun.x)
	var h := sun_altitude
	var day := smoothstep(-12.0, 8.0, h)
	var night := 1.0 - smoothstep(-12.0, -3.0, h)
	var top := _blend(TOP, h)
	top = _cloud(top, overcast).lerp(CLOUD_NIGHT_DARK, overcast * night)
	var horizon := _blend(HORIZON, h)
	horizon = _cloud(horizon, overcast).lerp(CLOUD_NIGHT, overcast * night)
	var dusk := smoothstep(-10.0, -1.0, h) * (1.0 - smoothstep(3.0, 14.0, h)) * (1.0 - overcast)
	var sun_color := SUN_LOW.lerp(SUN_HIGH, smoothstep(0.0, 18.0, h))
	sun_color = sun_color.lerp(Color(0.92, 0.95, 1.0), overcast * 0.8)
	var sun_strength := SUN_ENERGY * smoothstep(-2.0, 9.0, h) * lerpf(1.0, CLOUDED_SUN, overcast)
	var moon_strength := MOON_ENERGY * smoothstep(-4.0, -11.0, h)
	moon_strength *= lerpf(1.0, CLOUDED_MOON, overcast)
	var sun_direction := Almanac.direction(sun.x, sun.y)
	var moon_direction := Almanac.direction(moon.x, moon.y)

	_sky.set_shader_parameter("top_color", top)
	_sky.set_shader_parameter("overcast", overcast)
	_sky.set_shader_parameter("cloud_color", horizon.lerp(top, 0.25))
	_sky.set_shader_parameter("cloud_dark", horizon.lerp(top, 0.8))
	_sky.set_shader_parameter("horizon_color", horizon)
	_sky.set_shader_parameter("ground_color", GROUND_NIGHT.lerp(GROUND_DAY, day))
	var shine := sun_color.srgb_to_linear() * SUN_ENERGY * smoothstep(-3.0, 1.0, h)
	_sky.set_shader_parameter("sun_color", Vector3(shine.r, shine.g, shine.b))
	_sky.set_shader_parameter("sun_direction", sun_direction)
	_sky.set_shader_parameter("sun_disc", smoothstep(-3.0, 0.0, h))
	_sky.set_shader_parameter("dusk_color", DUSK_LATE.lerp(DUSK_EARLY, smoothstep(-7.0, 1.0, h)))
	_sky.set_shader_parameter("dusk", dusk * 0.85)
	_sky.set_shader_parameter("moon_direction", moon_direction)
	_sky.set_shader_parameter("moon", 0.0 if _studio else smoothstep(3.0, -6.0, h))
	_sky.set_shader_parameter("stars", smoothstep(-5.0, -13.0, h))
	var to_stars := Almanac.stars(time, _seen_from.x, _seen_from.y).transposed()
	_sky.set_shader_parameter("to_stars", to_stars)

	# One lamp for both: in between neither casts a shadow.
	var by_sun := h > -3.0
	light.light_color = sun_color if by_sun else MOON_COLOR
	light.light_energy = sun_strength if by_sun else moon_strength
	# A broad glitter hides the otter, and clouds leave little of it.
	light.light_specular = (1.0 if by_sun else 0.5) * lerpf(1.0, 0.2, overcast)
	light.shadow_opacity = 1.0 - 0.7 * overcast
	light.visible = light.light_energy > 0.001
	light.look_at_from_position(Vector3.ZERO, -(sun_direction if by_sun else moon_direction))

	var env := world.environment
	env.fog_light_color = horizon
	var thick := 0.0 if _studio else maxf(weather.rain * FOG_RAIN, weather.snow * FOG_SNOW)
	env.fog_density = FOG_CLEAR + thick
	env.fog_aerial_perspective = dusk * 0.8  # the haze glows on the sun's side only
	env.ambient_light_color = NIGHT_AMBIENT
	env.ambient_light_energy = NIGHT_AMBIENT_ENERGY
	env.ambient_light_sky_contribution = lerpf(0.3, 1.0, smoothstep(-6.0, 12.0, h))
	skyline.set_light(_cloud(NIGHT_LAND.lerp(Color.WHITE, day), overcast), horizon * LAND_HAZE, thick)
	RenderingServer.global_shader_parameter_set("falling_light", FALLING_NIGHT.lerp(FALLING_DAY, day))
	dokdo.haze_color = horizon
	SadFace.daylight = lerpf(0.15, 1.0, day)


func _cloud(color: Color, overcast: float) -> Color:
	var grey := color.get_luminance() * Color(0.96, 1.0, 1.05)
	return color.lerp(color.lerp(grey, CLOUD_GREY) * CLOUD_DIM, overcast)


func _blend(colors: Array[Color], altitude: float) -> Color:
	for i in range(1, AT.size()):
		if altitude < AT[i]:
			return colors[i - 1].lerp(colors[i], clampf(inverse_lerp(AT[i - 1], AT[i], altitude), 0.0, 1.0))
	return colors[-1]
