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
