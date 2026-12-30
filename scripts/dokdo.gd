class_name Dokdo
extends Node3D
## Dokdo, the two rocky islets in the sea east of Korea and the small rocks
## around them, as solid rock to swim around.
##
## The shapes follow the real islets at about a tenth of their size. Where they
## lie is worked out from the otter's position on Earth, so they can be swum to
## from anywhere. Local frame: +X east, -Z north, y = 0 the mean sea level.

## What the waters around it are called.
const NAME := "독도 앞바다"
const LAT_LON := Vector2(37.2409, 131.8673)
## Where to begin for a good look at both islets.
const START := Vector2(36.748, 131.772)
## Waters that go by that name.
const NEARBY_KM := 60.0

const ROCK_SHADER := preload("res://shaders/rock.gdshader")

## Main rocks: centre x, z, half width along x, z, turned by (degrees), height,
## and how much of that height is sheer cliff (0..1); the rest is slope.
const ROCKS: Array[Array] = [
	# Seodo, the western islet: a steep cone with a crag at its northern tip.
	[-21.0, -12.0, 13.5, 16.5, 12.0, 18.5, 0.20],
	[-25.0, -2.0, 9.0, 8.0, 0.0, 8.0, 0.40],
	[-17.5, -27.0, 5.0, 4.6, 0.0, 9.0, 0.55],
	# Dongdo, the eastern one: lower, flat on top, cliffs all round.
	[19.0, 10.0, 15.0, 9.0, -28.0, 9.4, 0.74],
	[28.0, 17.5, 9.0, 8.0, 0.0, 8.2, 0.78],
	[10.5, 3.0, 5.5, 4.5, 0.0, 5.6, 0.7],
	# Between and around them.
	[1.0, -15.0, 3.2, 2.6, 30.0, 4.6, 0.75],
	[5.0, -9.5, 1.5, 1.4, 0.0, 4.2, 0.85],
	[-2.5, -21.0, 1.8, 2.4, 0.0, 2.2, 0.7],
	[37.5, 26.0, 3.0, 2.2, 40.0, 2.7, 0.8],
	[33.0, 5.0, 2.0, 1.6, 0.0, 2.4, 0.7],
	[23.0, 26.5, 1.7, 2.3, 20.0, 1.7, 0.7],
	[-7.0, 3.0, 1.9, 1.5, 0.0, 1.5, 0.7],
	[-35.0, 4.0, 2.2, 1.7, 60.0, 2.0, 0.7],
	[-35.5, -21.0, 1.7, 2.3, 0.0, 2.6, 0.8],
	[6.5, 14.5, 1.5, 1.1, 0.0, 1.1, 0.7],
]
const AREA := Rect2(-42.0, -36.0, 86.0, 70.0)
const CELL := 0.34
## Rock this far under water is neither drawn nor in anyone's way.
const DEEPEST := -2.2
## An otter floats over rock that lies at least this deep.
const CLEARANCE := -0.45
const CAMERA_GAP := 0.35
## An otter that is moved less than this (metres) and still is this much too high
## on the rock does not get off it by itself.
const HELD := 0.05

# The sea is drawn 200 m wide. Seen from further off than this (metres to swim),
# the islets are drawn nearer and smaller instead, which looks the same.
const DRAW_DISTANCE := 150.0
const HAZY_FROM := 70.0
const GONE_DISTANCE := 360.0

@export var player: SeaOtter
@export var pod: OtterPod

## What the islets fade into from afar. Set by DaySky.
var haze_color := Color(0.68, 0.80, 0.90)

var _columns: int = int(AREA.size.x / CELL) + 1
var _lines: int = int(AREA.size.y / CELL) + 1
## Height of the rock at every grid point, line by line from the north-west.
var _heights := PackedFloat32Array()
## For every grid point the nearest one in the open sea, as numbers of points.
var _ways_out := PackedInt32Array()
var _arrays: Array = []
var _task: int = -1
var _body: MeshInstance3D
var _material: ShaderMaterial


static func distance_km(lat: float, lon: float) -> float:
	var east := wrapf(lon - LAT_LON.y, -180.0, 180.0) * cos(deg_to_rad(LAT_LON.x))
	return Vector2(east, lat - LAT_LON.x).length() * Elevation.KM_PER_DEGREE


func _ready() -> void:
	player.rocks = self
	hide()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func _process(_delta: float) -> void:
	var way := player.get_way_to(LAT_LON)
	var distance := way.length()
	visible = _body != null and distance < GONE_DISTANCE
	if distance >= GONE_DISTANCE:
		return
	if _body == null:
		_prepare()
		return
	var nearer := minf(DRAW_DISTANCE / maxf(distance, 0.001), 1.0)
	var at := player.global_position + way * nearer
	global_position = Vector3(at.x, 0.0, at.z)
	scale = Vector3.ONE * nearer
	_material.set_shader_parameter("haze_color", haze_color)
	_material.set_shader_parameter("haze", smoothstep(HAZY_FROM, GONE_DISTANCE, distance))
	if pod:
		for otter in pod.otters:
			otter.global_position += keep_out(otter.global_position)


## Work out the shape in the background, the first time the otter comes near.
func _prepare() -> void:
	if _task < 0:
		_task = WorkerThreadPool.add_task(_shape)
	elif WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_show_rock()


## Metres from a world point to the nearest rock, roughly, as swum.
func rock_distance(at: Vector3) -> float:
	var way := player.get_way_to(LAT_LON)
	var p := Vector2(at.x - player.global_position.x - way.x, at.z - player.global_position.z - way.z)
	var nearest := INF
	for rock in ROCKS:
		var off := p - Vector2(rock[0], rock[1])
		nearest = minf(nearest, off.length() - maxf(rock[2], rock[3]))
	return maxf(nearest, 0.0)


func _is_here() -> bool:
	return _body != null and visible and scale.x == 1.0


## How an otter at this point has to move so as not to be in the rock.
func keep_out(at: Vector3) -> Vector3:
	if not _is_here():
		return Vector3.ZERO
	var start := Vector2(at.x - global_position.x, at.z - global_position.z)
	var p := start
	for i in 4:
		var over := _height_at(p) - CLEARANCE
		if over <= 0.0:
			break
		if over > 1.5:
			p = _way_out(p)  # put right on top of an islet
			break
		var downhill := Vector2(
			_height_at(p - Vector2(CELL, 0.0)) - _height_at(p + Vector2(CELL, 0.0)),
			_height_at(p - Vector2(0.0, CELL)) - _height_at(p + Vector2(0.0, CELL))
		) / (2.0 * CELL)
		p += downhill.normalized() * minf(over / maxf(downhill.length(), 0.2), 0.4)
	# In a hollow all ways lead up, so it would lie there for ever.
	if p.distance_to(start) < HELD and _height_at(p) > CLEARANCE + HELD:
		p = _way_out(p)
	return Vector3(p.x - start.x, 0.0, p.y - start.y)


## The nearest place in the open sea.
func _way_out(p: Vector2) -> Vector2:
	var at := ((p - AREA.position) / CELL).round()
	var i := clampi(int(at.y), 0, _lines - 1) * _columns + clampi(int(at.x), 0, _columns - 1)
	var out := _point(_ways_out[i])
	return Vector2(out.x, out.z)


## The point nearest to `to` from which `from` can still be seen past the rock.
func clear_view(from: Vector3, to: Vector3) -> Vector3:
	if not _is_here():
		return to
	var steps := clampi(ceili(from.distance_to(to) / 0.25), 4, 60)
	var seen := from
	for i in range(1, steps + 1):
		var at := from.lerp(to, float(i) / steps)
		if at.y < _height_at(Vector2(at.x - global_position.x, at.z - global_position.z)) + CAMERA_GAP:
			# Not right on top of the otter, whatever is in the way.
			return seen if i > 2 else from.lerp(to, 2.0 / steps)
		seen = at
	return to


## Height of the rock at a local point.
func _height_at(p: Vector2) -> float:
	var at := (p - AREA.position) / CELL
	if at.x < 0.0 or at.y < 0.0 or at.x >= _columns - 1 or at.y >= _lines - 1:
		return DEEPEST * 2.0
	var column := int(at.x)
	var i := int(at.y) * _columns + column
	var fx := at.x - column
	return lerpf(
		lerpf(_heights[i], _heights[i + 1], fx),
		lerpf(_heights[i + _columns], _heights[i + _columns + 1], fx),
		at.y - floorf(at.y)
	)


## Runs on another thread.
func _shape() -> void:
	var bends := _noise(3, 0.11, FastNoiseLite.FRACTAL_FBM)
	var crags := _noise(8, 0.085, FastNoiseLite.FRACTAL_RIDGED)
	var heights := PackedFloat32Array()
	heights.resize(_columns * _lines)
	for line in _lines:
		for column in _columns:
			var p := AREA.position + Vector2(column, line) * CELL
			heights[line * _columns + column] = _rock_height(p, bends, crags)
	_heights = heights
	_ways_out = _find_ways_out()
	_arrays = _make_surface()


## Spreads from the edge of the area: first over the sea, then on into the rock.
func _find_ways_out() -> PackedInt32Array:
	var ways := PackedInt32Array()
	ways.resize(_heights.size())
	ways.fill(-1)
	ways[0] = 0
	var sea: Array[int] = [0]
	var shore: Array[int] = []
	var next := 0
	while next < sea.size():
		var from := sea[next]
		next += 1
		for to in _beside(from):
			if ways[to] >= 0:
				continue
			if _heights[to] < CLEARANCE:
				ways[to] = to
				sea.append(to)
			else:
				ways[to] = ways[from]
				shore.append(to)
	next = 0
	while next < shore.size():
		var from := shore[next]
		next += 1
		for to in _beside(from):
			if ways[to] < 0:
				ways[to] = ways[from]
				shore.append(to)
	return ways


func _beside(i: int) -> Array[int]:
	var column := i % _columns
	var all: Array[int] = []
	if column > 0:
		all.append(i - 1)
	if column < _columns - 1:
		all.append(i + 1)
	if i >= _columns:
		all.append(i - _columns)
	if i + _columns < _heights.size():
		all.append(i + _columns)
	return all



func _noise(number: int, frequency: float, fractal: FastNoiseLite.FractalType) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = number
	noise.frequency = frequency
	noise.fractal_type = fractal
	noise.fractal_octaves = 4
	return noise


func _rock_height(p: Vector2, bends: FastNoiseLite, crags: FastNoiseLite) -> float:
	var crag := crags.get_noise_2dv(p)
	var bent := p + Vector2(bends.get_noise_2dv(p), bends.get_noise_2d(p.x + 90.0, p.y)) * 3.0
	var highest := DEEPEST * 2.0
	for rock: Array in ROCKS:
		var off := bent - Vector2(rock[0], rock[1])
		var radius := Vector2(rock[2], rock[3])
		if absf(off.x) + absf(off.y) > 3.0 * (radius.x + radius.y):
			continue
		var small := minf(radius.x, radius.y)
		var d := (off.rotated(deg_to_rad(rock[4])) / radius).length()
		d -= crag * minf(0.22, 1.6 / small)
		var top: float = rock[5]
		var cliff: float = rock[6]
		var height := (1.0 - d) * small * 1.4  # the foot, sloping away under water
		if d < 1.0:
			var edge := clampf(2.0 / small, 0.16, 0.45)
			height = top * cliff * smoothstep(0.0, 1.0, (1.0 - d) / edge)
			height += top * (1.0 - cliff) * pow(1.0 - d, 1.15)
			height *= 1.0 + 0.16 * crag * smoothstep(0.0, 0.3, 1.0 - d)
		highest = maxf(highest, height)
	# Ledges: layers of ash and lava that wear down unevenly.
	if highest > 0.5:
		var layer := highest / 1.1
		var ledge := (floorf(layer) + smoothstep(0.25, 0.9, layer - floorf(layer))) * 1.1
		highest = lerpf(highest, ledge, 0.45)
	return highest


func _make_surface() -> Array:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var numbers := PackedInt32Array()
	numbers.resize(_heights.size())
	numbers.fill(-1)
	for line in _lines - 1:
		for column in _columns - 1:
			var i := line * _columns + column
			var corners: Array[int] = [i, i + 1, i + _columns, i + _columns + 1]
			if corners.all(func(c: int) -> bool: return _heights[c] < DEEPEST):
				continue
			for c in corners:
				if numbers[c] < 0:
					numbers[c] = vertices.size()
					vertices.append(_point(c))
					normals.append(_normal(c))
			# Split along the flatter diagonal, so ridges stay sharp.
			var a := absf(_heights[corners[0]] - _heights[corners[3]])
			var b := absf(_heights[corners[1]] - _heights[corners[2]])
			for k: int in [0, 1, 3, 0, 3, 2] if a < b else [0, 1, 2, 1, 3, 2]:
				indices.append(numbers[corners[k]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


func _point(i: int) -> Vector3:
	@warning_ignore("integer_division")
	var line := i / _columns
	var p := AREA.position + Vector2(i % _columns, line) * CELL
	return Vector3(p.x, _heights[i], p.y)


func _normal(i: int) -> Vector3:
	var last := _heights.size() - 1
	var east := _heights[mini(i + 1, last)] - _heights[maxi(i - 1, 0)]
	var south := _heights[mini(i + _columns, last)] - _heights[maxi(i - _columns, 0)]
	return Vector3(-east, 2.0 * CELL, -south).normalized()


func _show_rock() -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays)
	_arrays = []
	var grain := NoiseTexture2D.new()
	grain.width = 512
	grain.height = 512
	grain.seamless = true
	grain.generate_mipmaps = true
	var noise := _noise(5, 0.02, FastNoiseLite.FRACTAL_FBM)
	noise.fractal_octaves = 6
	grain.noise = noise
	_material = ShaderMaterial.new()
	_material.shader = ROCK_SHADER
	_material.set_shader_parameter("grain", grain)
	_body = MeshInstance3D.new()
	_body.mesh = mesh
	_body.material_override = _material
	add_child(_body)
