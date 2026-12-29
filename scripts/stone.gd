class_name Stone
extends MeshInstance3D
## A sea-worn cobble that fits in an otter's paw.

const HALF_SIZE := Vector3(0.044, 0.033, 0.04)


func _init() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 4
	noise.frequency = 0.9
	var speckle := FastNoiseLite.new()
	speckle.seed = 9
	speckle.frequency = 9.0

	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 40
	ball.rings = 20
	var arrays := ball.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	for i in points.size():
		var p := points[i]
		var shade := 0.5 + 0.5 * speckle.get_noise_3dv(p)
		colors.append(Color(0.30, 0.31, 0.33).lerp(Color(0.56, 0.56, 0.55), shade))
		points[i] = p * (1.0 + 0.28 * noise.get_noise_3dv(p)) * HALF_SIZE
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	var rough := ArrayMesh.new()
	rough.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Rebuild the normals for the lumpy shape.
	var st := SurfaceTool.new()
	st.create_from(rough, 0)
	st.generate_normals()
	mesh = st.commit()

	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.5
	material_override = material
