class_name SadFace
extends Node3D
## Glistening eyes and running tears, laid over the otter's face.
##
## Lives in the face's own frame: +Y crown, +Z snout, origin at the head centre.

## Head ellipsoid the features sit on (see OtterModel._build_head), and how far
## they float above it so the fur does not swallow them.
const HEAD := Vector3(0.178, 0.143, 0.155)
const ABOVE_FUR := 0.019
const DROPS_PER_EYE := 3
const DROP_TIME := 1.5
const DROP_RADIUS := 0.0115
const STREAK_WIDTH := 0.011
## From the middle of an eye to the glint on it.
const GLINT := Vector3(-0.006, 0.019, 0.009)
## Down the right cheek, as (sideways, height).
const TEAR_PATH: Array[Vector2] = [
	Vector2(0.074, 0.103), Vector2(0.088, 0.074), Vector2(0.099, 0.035),
	Vector2(0.101, -0.010), Vector2(0.094, -0.055),
]

const GLOW := Color(0.20, 0.34, 0.42)

## Tears shine a little by themselves, less so at night. Set by DaySky.
static var daylight: float = 1.0

var _glints: Array[MeshInstance3D] = []
var _streaks: Array[MeshInstance3D] = []
var _paths: Array[Curve3D] = []
var _drops: Array[MeshInstance3D] = []
var _drop_water: StandardMaterial3D
var _streak_water: StandardMaterial3D


func _init() -> void:
	hide()
	var shine := StandardMaterial3D.new()
	shine.albedo_color = Color.WHITE
	shine.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drop_water = _water(0.85)
	_streak_water = _water(0.5)

	for side: float in [-1.0, 1.0]:
		_glints.append(_ball(self, 0.0055, shine))
		_paths.append(Curve3D.new())
		_streaks.append(_add(self, null, _streak_water))
		for i in DROPS_PER_EYE:
			_drops.append(_ball(self, DROP_RADIUS, _drop_water))
	fit(1.0, 0.0)


## Follow the face: larger eyes, and fur that is thicker by lift.
func fit(eye_size: float, lift: float) -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var eye := OtterModel.EYE + OtterModel.EYE_OUT * lift + GLINT * eye_size
		_glints[i].position = eye * Vector3(side, 1.0, 1.0)
		_paths[i].clear_points()
		for at: Vector2 in TEAR_PATH:
			_paths[i].add_point(_on_head(at.x * side, at.y, ABOVE_FUR + lift))
		_streaks[i].mesh = _ribbon(_paths[i])


## t: seconds, for the flow. sadness: the eyes glisten above one half.
## flow: how much water runs. All but t are 0..1.
func show_mood(t: float, sadness: float, flow: float, eyes_shut: float) -> void:
	visible = sadness > 0.01
	if not visible:
		return
	for glint in _glints:
		glint.visible = eyes_shut < 0.4 and sadness > 0.5
	_streak_water.albedo_color.a = 0.5 * flow
	for water: StandardMaterial3D in [_drop_water, _streak_water]:
		water.emission = GLOW * daylight
	for i in _drops.size():
		_run_drop(i, t, flow)


## A drop wells up under the eye, runs down the cheek and falls off the chin.
func _run_drop(i: int, t: float, flow: float) -> void:
	@warning_ignore("integer_division")
	var eye := i / DROPS_PER_EYE
	var offset := float(i % DROPS_PER_EYE) / DROPS_PER_EYE + 0.13 * eye
	var phase := fposmod(t / DROP_TIME + offset, 1.0)
	var path := _paths[eye]
	var run := clampf((phase - 0.25) / 0.6, 0.0, 1.0)
	var fall := clampf((phase - 0.85) / 0.15, 0.0, 1.0)
	var drop := _drops[i]
	drop.position = path.sample_baked(path.get_baked_length() * run * run)
	drop.position += Vector3.DOWN * 0.07 * fall * fall
	var size := smoothstep(0.0, 0.25, phase) * (1.0 - smoothstep(0.6, 1.0, fall)) * flow
	drop.visible = size > 0.05
	# Longer the faster it runs.
	drop.scale = Vector3(1.0, 1.0 + 0.7 * run, 0.8) * maxf(size, 0.05)


## Point just above the fur at a given height and sideways offset.
func _on_head(x: float, y: float, above: float) -> Vector3:
	var z := HEAD.z * sqrt(1.0 - (x / HEAD.x) ** 2 - (y / HEAD.y) ** 2)
	var surface := Vector3(x, y, z)
	return surface + (surface / (HEAD * HEAD)).normalized() * above


func _ribbon(path: Curve3D) -> ImmediateMesh:
	var ribbon := ImmediateMesh.new()
	ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var length := path.get_baked_length()
	for i in 21:
		var s := i / 20.0
		var at := path.sample_baked(length * s)
		var ahead := path.sample_baked(length * minf(s + 0.02, 1.0))
		var behind := path.sample_baked(length * maxf(s - 0.02, 0.0))
		var normal := (at / (HEAD * HEAD)).normalized()
		var across := (ahead - behind).cross(normal).normalized()
		var half := STREAK_WIDTH * 0.5 * sin(PI * (0.12 + 0.8 * s))
		for edge: float in [-1.0, 1.0]:
			ribbon.surface_set_normal(normal)
			ribbon.surface_add_vertex(at - normal * 0.002 + across * half * edge)
	ribbon.surface_end()
	return ribbon


func _water(alpha: float) -> StandardMaterial3D:
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.72, 0.90, 1.0, alpha)
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water.cull_mode = BaseMaterial3D.CULL_DISABLED
	water.roughness = 0.03
	water.metallic_specular = 0.9
	water.emission_enabled = true
	water.emission = GLOW
	return water


func _ball(parent: Node3D, radius: float, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return _add(parent, mesh, material)


func _add(parent: Node3D, mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance
