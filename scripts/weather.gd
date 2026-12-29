class_name Weather
extends Node3D
## Rain and snow. Both fall when they really do at the otter's place on Earth:
## the server knows (see /weather there). Without an answer the sky stays clear.
##
## What falls is one mesh full of small quads that the shader drops through a box
## around the camera, so it costs the same wherever the otter swims.

const ASK_EVERY := 600.0
const ASK_AGAIN := 60.0
const TIME := 8.0
## Having moved further than this (degrees) means other weather.
const ELSEWHERE := 0.5
## What was told last is believed for so many seconds without news.
const BELIEVED := 7200.0
## Seconds for the weather to turn.
const TURNING := 25.0

const DROPS := 3400
const FLAKES := 5000
const RAIN_BOX := Vector3(18.0, 9.0, 18.0)
const SNOW_BOX := Vector3(12.0, 7.0, 12.0)
const RAIN_SPEED := 8.5
## A storm would blow everything past sideways.
const MOST_WIND := 4.0
## After this many seconds the shaders' clock starts over; all that moves by it
## is then back where it began.
const CLOCK := 1024.0

@export var otter: SeaOtter
@export var camera: OrbitCamera
@export var ocean: Ocean
@export var online: Online

## How hard it falls now, 0..1.
var rain: float = 0.0
var snow: float = 0.0
## Grey of the sky, 0..1.
var overcast: float = 0.0

## Dev helper: weather to show instead of the real one, as (rain, snow).
var fixed := Vector2(NAN, NAN)

var _rain_goal: float = 0.0
var _snow_goal: float = 0.0
var _wind := Vector2(1.0, 0.4)
var _request: HTTPRequest
var _ask_in: float = 0.0
var _asked_at := Vector2.INF
var _since_told: float = INF
## The first answer, and one after a jump, do not need time to turn.
var _at_once: bool = true
var _clock: float = 0.0
var _rain_fallen := Vector3.ZERO
var _rain_drops: MultiMeshInstance3D
var _snow_flakes: MultiMeshInstance3D


func _ready() -> void:
	process_priority = 6  # after the camera has moved
	_rain_drops = _make_falling(preload("res://shaders/rain.gdshader"), DROPS, RAIN_BOX)
	_snow_flakes = _make_falling(preload("res://shaders/snow.gdshader"), FLAKES, SNOW_BOX)
	_request = HTTPRequest.new()
	_request.timeout = TIME
	_request.body_size_limit = 4096
	_request.request_completed.connect(_on_answer)
	add_child(_request)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		_ask_in = 0.0
		_at_once = true


func _process(delta: float) -> void:
	_ask_in -= delta
	_since_told += delta
	var moved := otter.get_lat_lon().distance_to(_asked_at)
	if _ask_in <= 0.0 or moved > ELSEWHERE:
		_ask(moved > ELSEWHERE * 4.0)
	if _since_told > BELIEVED:
		_rain_goal = 0.0
		_snow_goal = 0.0
	_turn(delta)
	_clock = fmod(_clock + delta, CLOCK)
	_show(delta)


func _ask(far_away: bool) -> void:
	_ask_in = ASK_AGAIN
	_asked_at = otter.get_lat_lon()
	if far_away:
		_since_told = INF  # that was about somewhere else
		_at_once = true
	var url := online.web_address("/weather")
	_request.cancel_request()
	if url != "" and is_nan(fixed.x):
		_request.request("%s?lat=%.2f&lon=%.2f" % [url, _asked_at.x, _asked_at.y])


func _on_answer(
	result: int, code: int, _headers: PackedStringArray, body: PackedByteArray
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parser := JSON.new()
	if parser.parse(body.get_string_from_utf8()) != OK or not parser.data is Dictionary:
		return
	var told: Dictionary = parser.data
	for key: String in ["rain", "snow", "wind", "wind_from"]:
		if not told.get(key) is float:
			return
	_ask_in = ASK_EVERY
	_since_told = 0.0
	_rain_goal = _strength(told["rain"], 0.1)
	_snow_goal = _strength(told["snow"], 0.07)
	# East is +X and south is +Z; wind is called after where it comes from.
	var from := deg_to_rad(told["wind_from"])
	var speed := minf(float(told["wind"]) * 0.4, MOST_WIND)
	_wind = Vector2(-sin(from), cos(from)) * speed
	if _at_once:
		_at_once = false
		rain = _rain_goal
		snow = _snow_goal


## 0..1 for an amount in an hour. `little` is hardly any; a hundred times that is
## a downpour.
static func _strength(amount: float, little: float) -> float:
	if amount < little * 0.5:
		return 0.0
	return clampf(0.3 + 0.35 * log(amount / little) / log(10.0), 0.2, 1.0)


func _turn(delta: float) -> void:
	if not is_nan(fixed.x):
		rain = fixed.x
		snow = fixed.y
	else:
		rain = move_toward(rain, _rain_goal, delta / TURNING)
		snow = move_toward(snow, _snow_goal, delta / TURNING)
	# Even a little rain needs a cloud to fall from.
	overcast = smoothstep(0.0, 0.25, maxf(rain, snow)) * lerpf(0.8, 1.0, maxf(rain, snow))


func _show(delta: float) -> void:
	# The otter is dressed in fair weather.
	var fair := camera.dressing != OrbitCamera.Dressing.NO
	var falling := Vector3(_wind.x, -RAIN_SPEED, _wind.y)
	_rain_fallen = (_rain_fallen + falling * delta).posmodv(RAIN_BOX)
	_fall(_rain_drops, 0.0 if fair else rain)
	_fall(_snow_flakes, 0.0 if fair else snow)
	if _rain_drops.visible:
		var drops := _rain_drops.material_override as ShaderMaterial
		drops.set_shader_parameter("fallen", _rain_fallen)
		drops.set_shader_parameter("velocity", falling)
	if _snow_flakes.visible:
		var flakes := _snow_flakes.material_override as ShaderMaterial
		flakes.set_shader_parameter("clock", _clock)
		flakes.set_shader_parameter("wind", _wind * 0.5)
	ocean.set_rain(0.0 if fair else rain, _clock)


func _fall(what: MultiMeshInstance3D, strength: float) -> void:
	what.visible = strength > 0.0
	if what.visible:
		what.multimesh.visible_instance_count = ceili(what.multimesh.instance_count * strength)
		what.global_position = camera.global_position


func _make_falling(shader: Shader, count: int, box: Vector3) -> MultiMeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("box", box)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = QuadMesh.new()
	many.instance_count = count
	var random := RandomNumberGenerator.new()
	random.seed = count
	for i in count:
		many.set_instance_transform(i, Transform3D.IDENTITY)
		# Where in the box it begins, and one number to tell them apart.
		many.set_instance_custom_data(
			i, Color(random.randf(), random.randf(), random.randf(), random.randf())
		)
	var falling := MultiMeshInstance3D.new()
	falling.multimesh = many
	falling.material_override = material
	falling.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	falling.custom_aabb = AABB(-box * 0.5, box)
	falling.visible = false
	add_child(falling)
	return falling
