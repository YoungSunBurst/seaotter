class_name Clam
extends Node3D
## A clam with two hinged shells and meat inside, built in code.
##
## Local frame: lies flat in XZ, hinge at -Z, lips at +Z. Units are metres.

const HALF_WIDTH := 0.058
const HALF_LENGTH := 0.047
const HALF_THICKNESS := 0.026
const HINGE := Vector3(0.0, 0.0, -HALF_LENGTH * 0.85)
const OPEN_DEGREES := 125.0
const RINGS := 36
const SPOKES := 40

## 0 = shut, 1 = lying open like a book.
var open: float = 0.0:
	set(value):
		open = value
		_lid.rotation.x = -deg_to_rad(OPEN_DEGREES) * open
## How much is left to eat, 0..1.
var meat: float = 1.0:
	set(value):
		meat = value
		_meat.visible = meat > 0.02
		_meat.scale = Vector3.ONE * maxf(sqrt(meat), 0.02)

var _lid: Node3D
var _meat: Node3D


func _init() -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.45
	var outside := _shell_mesh(1.0, false)
	var inside := _shell_mesh(0.9, true)

	var base := Node3D.new()
	base.position = HINGE
	base.rotation.z = PI
	add_child(base)
	_lid = Node3D.new()
	_lid.position = HINGE
	add_child(_lid)
	for half: Node3D in [base, _lid]:
		for mesh: Mesh in [outside, inside]:
			_add_mesh(half, mesh, material)

	# A pale mantle filling the shell, the plump belly, and the pinkish foot.
	_meat = Node3D.new()
	_meat.position = Vector3(0.0, -0.005, 0.002)
	add_child(_meat)
	_add_flesh(Color(0.86, 0.72, 0.56), Vector3.ZERO, Vector3(0.047, 0.008, 0.037))
	_add_flesh(Color(0.92, 0.80, 0.64), Vector3(-0.008, 0.004, -0.008), Vector3(0.027, 0.012, 0.021))
	_add_flesh(Color(0.90, 0.52, 0.38), Vector3(0.010, 0.006, 0.013), Vector3(0.026, 0.009, 0.011))
	open = 0.0
	meat = 1.0


func _add_flesh(color: Color, at: Vector3, half_size: Vector3) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.25
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 24
	ball.rings = 12
	var part := _add_mesh(_meat, ball, material)
	part.position = at
	part.scale = half_size


func _add_mesh(parent: Node3D, mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	parent.add_child(instance)
	return instance


## One domed shell, relative to the hinge. Like a real one it grows outward
## from the hinge, so ridges and colour bands are scaled copies of the rim.
func _shell_mesh(depth: float, pearly: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in RINGS + 1:
		var s := float(ring) / RINGS
		for spoke in SPOKES + 1:
			var angle := TAU * spoke / SPOKES
			var rim := Vector3(sin(angle) * HALF_WIDTH, 0.0, cos(angle) * HALF_LENGTH) - HINGE
			var ridge := 0.0 if pearly else 0.0009 * sin(s * 70.0) * (1.0 - s * 0.5)
			var p := rim * s * (0.985 if pearly else 1.0)
			p.y = sin(PI * (0.22 + 0.78 * s)) * HALF_THICKNESS * depth + ridge
			st.set_color(_shell_color(s, pearly))
			st.add_vertex(p)
	for ring in RINGS:
		for spoke in SPOKES:
			var a := ring * (SPOKES + 1) + spoke
			var b := a + SPOKES + 1
			for index: int in [a, b, a + 1, a + 1, b, b + 1]:
				st.add_index(index)
	st.generate_normals()
	return st.commit()


func _shell_color(s: float, pearly: bool) -> Color:
	if pearly:
		return Color(0.95, 0.92, 0.88).lerp(Color(0.80, 0.72, 0.80), smoothstep(0.75, 1.0, s))
	var band := 0.5 + 0.5 * sin(s * 24.0 + sin(s * 9.0) * 1.5)
	return Color(0.90, 0.82, 0.68).lerp(Color(0.60, 0.43, 0.29), band * 0.75)
