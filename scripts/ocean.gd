class_name Ocean
extends MeshInstance3D
## Gerstner-wave ocean surface.
##
## Drives the ocean shader and mirrors its wave math on the CPU so floating
## bodies can query the exact surface height / normal at any world position.
## The mesh follows [member follow_target] (snapped to the vertex grid) so the
## sea looks endless.

const WAVE_COUNT := 4
const GRAVITY := 9.8
## Must match WAKE_POINTS in ocean.gdshader.
const WAKE_POINTS := 40
const WAKE_SPACING := 0.22

## Each wave: (dir.x, dir.y, steepness 0..1, wavelength in metres).
## Keep the sum of steepness below 1 to avoid looping crests.
@export var waves: Array[Vector4] = [
	Vector4(1.0, 0.35, 0.07, 24.0),
	Vector4(0.6, 1.0, 0.06, 14.0),
	Vector4(-0.4, 0.9, 0.05, 8.0),
	Vector4(0.9, -0.6, 0.04, 4.5),
]
@export var follow_target: Node3D
## The game's clock, for the month's sea temperature and ice.
@export var day_sky: DaySky

## Water colours (deep, shallow) for the sea where the otter is, as it looks:
## open sea cold and warm, cold shallow water greener, warm shallows turquoise,
## and greyer among sea ice. Mixed by SeaData's depth, temperature and ice.
const OPEN_COLD: Array[Color] = [Color(0.018, 0.08, 0.11), Color(0.05, 0.27, 0.30)]
const OPEN_WARM: Array[Color] = [Color(0.012, 0.07, 0.18), Color(0.03, 0.29, 0.46)]
const SHELF_COLD: Array[Color] = [Color(0.02, 0.10, 0.10), Color(0.07, 0.32, 0.27)]
const SHELF_WARM: Array[Color] = [Color(0.03, 0.28, 0.33), Color(0.12, 0.58, 0.57)]
const ICY: Array[Color] = [Color(0.03, 0.07, 0.09), Color(0.10, 0.20, 0.24)]
## Seconds between looks at the sea where the otter is, and to change colour.
const LOOK_EVERY := 0.5
const COLOUR_TIME := 2.0

var time: float = 0.0
## Seconds the waves have been rolling. Players in the same sea share this
## clock (see Online), so they see the same waves.
var wave_clock: float = 0.0

var _material: ShaderMaterial
var _grid_step: float = 1.0
var _phases: Vector4 = Vector4.ZERO
## Recent swim path: (x, z, time dropped, strength), reused as a ring buffer.
var _wake := PackedVector4Array()
var _wake_next: int = 0
## Last point dropped by each swimmer, keyed by instance id.
var _wake_last: Dictionary[int, Vector2] = {}
var _look_in: float = 0.0
## (deep, shallow) wanted and shown; shown follows wanted slowly.
var _wanted: Array[Color] = []
var _shown: Array[Color] = []


func _ready() -> void:
	process_priority = -10
	_material = material_override as ShaderMaterial
	var plane := mesh as PlaneMesh
	if plane:
		_grid_step = plane.size.x / float(plane.subdivide_width + 1)
	_push_waves()
	_roll_waves()
	_wake.resize(WAKE_POINTS)
	_material.set_shader_parameter("wake", _wake)


## How finely the surface is drawn, as the number of squares along each side.
func set_squares(count: int) -> void:
	var plane := mesh as PlaneMesh
	if plane.subdivide_width == count - 1:
		return
	plane.subdivide_width = count - 1
	plane.subdivide_depth = count - 1
	_grid_step = plane.size.x / count


## Rings where raindrops land. strength 0..1; see Weather.CLOCK for the clock.
func set_rain(strength: float, clock: float) -> void:
	_material.set_shader_parameter("rain", strength)
	if strength > 0.0:
		_material.set_shader_parameter("rain_clock", clock)


## Leave foam behind a swimmer. strength 0..1; weak strokes leave no trace.
func add_wake(swimmer: Node, at: Vector3, strength: float) -> void:
	var p := Vector2(at.x, at.z)
	var id := swimmer.get_instance_id()
	if strength < 0.1 or p.distance_to(_wake_last.get(id, Vector2.INF)) < WAKE_SPACING:
		return
	_wake_last[id] = p
	add_foam(at, strength)


## Drop a single patch of foam that spreads and fades.
func add_foam(at: Vector3, strength: float) -> void:
	_wake[_wake_next] = Vector4(at.x, at.z, time, strength)
	_wake_next = (_wake_next + 1) % WAKE_POINTS
	_material.set_shader_parameter("wake", _wake)


func _process(delta: float) -> void:
	time += delta
	wave_clock += delta
	_material.set_shader_parameter("wave_time", time)
	_roll_waves()
	if follow_target:
		var p := follow_target.global_position
		global_position = Vector3(snappedf(p.x, _grid_step), 0.0, snappedf(p.z, _grid_step))
	_follow_colours(delta)


## Colour the water like the real sea where the otter is.
func _follow_colours(delta: float) -> void:
	var otter := follow_target as SeaOtter
	if otter == null:
		return
	_look_in -= delta
	if _look_in <= 0.0:
		_look_in = LOOK_EVERY
		if day_sky:
			SeaData.month = SeaData.month_of(day_sky.now())
		var at := otter.get_lat_lon()
		_wanted = water_colours(SeaData.depth_m(at.x, at.y), SeaData.surface(at.x, at.y))
		if _shown.is_empty():
			_shown = _wanted.duplicate()
	var weight := 1.0 - exp(-delta / COLOUR_TIME)
	for i in 2:
		_shown[i] = _shown[i].lerp(_wanted[i], weight)
	_material.set_shader_parameter("deep_color", _shown[0])
	_material.set_shader_parameter("shallow_color", _shown[1])


## (deep, shallow) water colours for a depth (m) and (temperature C, ice 0..1).
static func water_colours(depth: float, surface: Vector2) -> Array[Color]:
	var warm := smoothstep(6.0, 26.0, surface.x)
	var shelf := 1.0 - smoothstep(12.0, 120.0, depth)
	var ice := smoothstep(0.15, 0.8, surface.y)
	var colours: Array[Color] = []
	for i in 2:
		var open := OPEN_COLD[i].lerp(OPEN_WARM[i], warm)
		var shallow := SHELF_COLD[i].lerp(SHELF_WARM[i], warm)
		colours.append(open.lerp(shallow, shelf).lerp(ICY[i], ice))
	return colours


## Water surface height at world (x, z).
func get_height(x: float, z: float) -> float:
	return _surface(Vector2(x, z))[0].y


## Water surface normal at world (x, z).
func get_normal(x: float, z: float) -> Vector3:
	return _surface(Vector2(x, z))[1]


## Gerstner waves also move water sideways, so find the undisplaced grid point
## that lands on (x, z) with a few fixed-point iterations.
func _surface(target: Vector2) -> Array:
	var p := target
	var result: Array = []
	for i in 4:
		result = _displace(p)
		var off: Vector3 = result[0]
		p = target - Vector2(off.x, off.z)
	return [Vector3(target.x, result[0].y, target.y), result[1]]


func _displace(p: Vector2) -> Array:
	var offset := Vector3.ZERO
	var tangent := Vector3(1.0, 0.0, 0.0)
	var binormal := Vector3(0.0, 0.0, 1.0)
	for i in WAVE_COUNT:
		var wave := waves[i]
		var steepness := wave.z
		var k := TAU / wave.w
		var d := Vector2(wave.x, wave.y).normalized()
		var f := k * d.dot(p) - _phases[i]
		var a := steepness / k
		var s := steepness * sin(f)
		var co := steepness * cos(f)
		tangent += Vector3(-d.x * d.x * s, d.x * co, -d.x * d.y * s)
		binormal += Vector3(-d.x * d.y * s, d.y * co, -d.y * d.y * s)
		offset += Vector3(d.x * a * cos(f), a * sin(f), d.y * a * cos(f))
	return [offset, binormal.cross(tangent).normalized()]


## Long waves travel faster than short ones.
func _roll_waves() -> void:
	for i in WAVE_COUNT:
		_phases[i] = fmod(sqrt(GRAVITY * TAU / waves[i].w) * wave_clock, TAU)
	_material.set_shader_parameter("wave_phases", _phases)


func _push_waves() -> void:
	assert(waves.size() == WAVE_COUNT, "ocean shader expects exactly %d waves" % WAVE_COUNT)
	var packed := PackedVector4Array(waves)
	var total := 0.0
	for wave in waves:
		total += wave.z * wave.w / TAU
	_material.set_shader_parameter("waves", packed)
	_material.set_shader_parameter("total_amplitude", total)
