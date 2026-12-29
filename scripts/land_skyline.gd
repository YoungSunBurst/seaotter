class_name LandSkyline
extends Node3D
## Draws the real coastline on the horizon, seen from the otter's position on
## Earth. The work happens in shaders/land_skyline.gdshader.

const SKYLINE_SHADER := preload("res://shaders/land_skyline.gdshader")
const COLUMNS := 2048
## Distance bands in km, each drawn as its own layer.
const BANDS: Array[float] = [1.5, 5.0, 12.0, 28.0, 60.0, 110.0, 190.0]

@export var otter: SeaOtter
## Vertical stretch. Real coasts look surprisingly flat from the water.
@export_range(1.0, 5.0) var exaggeration: float = 2.5
## Distance (km) at which haze has hidden about two thirds of the land.
@export_range(10.0, 200.0) var visibility_km: float = 75.0

var _materials: Array[ShaderMaterial] = []


func _ready() -> void:
	var mesh := _make_ring()
	var count := BANDS.size() - 1
	for i in count:
		var mat := ShaderMaterial.new()
		mat.shader = SKYLINE_SHADER
		# Transparent layers: far bands first, near bands on top.
		mat.render_priority = -1 - i
		mat.set_shader_parameter("elevation", Elevation.MAP_TEXTURE)
		mat.set_shader_parameter("band_near", BANDS[i])
		mat.set_shader_parameter("band_far", BANDS[i + 1])
		mat.set_shader_parameter("draw_radius", 2500.0 + 100.0 * i)
		mat.set_shader_parameter("exaggeration", exaggeration)
		mat.set_shader_parameter("visibility_km", visibility_km)
		_materials.append(mat)

		var layer := MeshInstance3D.new()
		layer.mesh = mesh
		layer.material_override = mat
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The shader places the ring around the camera, so never cull it.
		layer.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
		add_child(layer)


func _process(_delta: float) -> void:
	var geo := otter.get_lat_lon()
	for mat in _materials:
		mat.set_shader_parameter("observer", geo)


## How bright it is out there, and what far land fades into.
## `thick` is what rain and snow add to the density of the haze.
func set_light(daylight: Color, haze: Color, thick: float) -> void:
	for mat in _materials:
		mat.set_shader_parameter("daylight", daylight)
		mat.set_shader_parameter("haze_color", haze)
		mat.set_shader_parameter("visibility_km", visibility_km / (1.0 + thick * 250.0))


## Columns around the full circle. UV.x = azimuth / TAU, UV.y = 0 base, 1 top.
func _make_ring() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in COLUMNS + 1:
		var u := float(i) / COLUMNS
		for v: float in [0.0, 1.0]:
			vertices.append(Vector3(sin(u * TAU), v, -cos(u * TAU)))
			uvs.append(Vector2(u, v))
		if i < COLUMNS:
			var a := i * 2
			indices.append_array([a, a + 1, a + 2, a + 2, a + 1, a + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
