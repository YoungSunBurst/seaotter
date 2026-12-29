class_name OtterModel
extends Node3D
## Sea otter lying flat on its back, built from primitive meshes and covered in
## shell-texture fur (shaders/fur.gdshader).
##
## Local frame: +Z = head, +Y = belly (up, out of the water), y = 0 = waterline.
## Units are metres. Call [method animate] every frame. Rolling onto the belly
## for fast swimming turns this whole node over inside its parent.

## All otters on screen are in this group.
const GROUP := "otter_models"
## What each fur style changes: lean toward the tail and every which way (in fur
## lengths), how much strands bunch and into how large tufts, how much they
## sag, how wet they look, and how long they are.
const FUR_STYLES: Dictionary[OtterLook.FurStyle, Dictionary] = {
	OtterLook.FurStyle.PLAIN: {"comb": 0.0, "swirl": 0.0, "clump": 1.0, "tufts": 1.0, "droop": 1.0, "wet": 0.6, "length": 1.0},
	OtterLook.FurStyle.COMBED: {"comb": 2.4, "swirl": 0.0, "clump": 0.45, "tufts": 1.0, "droop": 0.0, "wet": 1.0, "length": 1.0},
	OtterLook.FurStyle.FLUFFY: {"comb": 0.0, "swirl": 1.8, "clump": 0.0, "tufts": 1.0, "droop": 0.0, "wet": 0.0, "length": 1.35},
	OtterLook.FurStyle.SPIKY: {"comb": 0.0, "swirl": 0.35, "clump": 1.4, "tufts": 0.4, "droop": 0.0, "wet": 1.0, "length": 1.3},
}
const FUR_SHADER := preload("res://shaders/fur.gdshader")
const EYE_SHADER := preload("res://shaders/eye.gdshader")

## Length of the fur (metres), before the look makes it shorter or longer.
const BODY_FUR := 0.034
const NECK_FUR := 0.028
const FACE_FUR := 0.016
const PAW_FUR := 0.009
const EAR_FUR := 0.004

# Arm joints, written for the right side (+X); the left arm mirrors X.
const SHOULDER := Vector3(0.16, 0.0, 0.24)
const UPPER_ARM_LENGTH := 0.108
const FOREARM_LENGTH := 0.128
## Arms may grow this much to reach something; the fur hides it.
const MOST_STRETCH := 1.3
## Bone directions with the paws folded on the chest / arms spread sideways.
const UPPER_ARM_FOLDED := Vector3(0.02, 0.07, -0.08)
const UPPER_ARM_SPREAD := Vector3(0.90, 0.30, 0.10)
const FOREARM_FOLDED := Vector3(-0.115, 0.055, 0.01)
const FOREARM_SPREAD := Vector3(0.85, 0.40, 0.25)

# Arm-spread timing in seconds. Each period holds exactly one spread, at a
# varying moment and for a varying time, so it never looks like a metronome.
# Latest start + open + longest hold + close must stay below the period.
const SPREAD_PERIOD := 14.0
const SPREAD_OPEN_TIME := 2.0
const SPREAD_CLOSE_TIME := 2.0

# Belly-down pose: how far the body sinks and the head and neck lift (the node
# is upside down then, so "up" is -Y), and the face tilt that looks ahead.
const PRONE_SINK := 0.17
const PRONE_HEAD_Y := -0.24
const PRONE_NECK_Y := -0.12
const PRONE_FACE_DEGREES := 28.0
const NECK_Y := -0.03

## Face tilt when the chin is tucked to watch the paws on the chest.
const CHEST_FACE_DEGREES := 152.0
const CHIN := Vector3(0.0, 0.02, 0.115)
## Between the chin and the nose, relative to the head centre.
const MOUTH := Vector3(0.0, 0.035, 0.16)

# The face's features, relative to the head centre, for the right side.
const NOSE := Vector3(0.0, 0.088, 0.142)
const EYE := Vector3(0.066, 0.122, 0.052)
const EYE_OUT := Vector3(0.31, 0.90, 0.325)
const EAR := Vector3(0.172, 0.07, -0.035)

## Fur tips fade toward this.
const FROST := Color(1.0, 0.96, 0.88)

## Seen from further away than this (metres), every other fur layer and then all
## of them are left out; nobody can tell, and crowds stay cheap.
## How far whiskers tilt up or down at either end of their slider (radians).
const WHISKER_TILT := 0.6
## Less down, or they would sink into the cheeks.
const WHISKER_DROOP := 0.35
const FUR_THIN_DISTANCE := 14.0
const FUR_GONE_DISTANCE := 45.0

## Fur layers per mesh. More = denser, smoother fur but more draw calls.
@export_range(0, 32) var fur_shells: int = 16
## How far the face is tilted from "looking ahead" toward "looking at the sky".
@export_range(0.0, 180.0) var face_up_degrees: float = 130.0
## Change it through [method wear].
var look := OtterLook.new()

var _body_fur: ShaderMaterial
var _neck_fur: ShaderMaterial
var _face_fur: ShaderMaterial
var _paw_fur: ShaderMaterial
var _ear_fur: ShaderMaterial
var _nose: StandardMaterial3D
var _eye: ShaderMaterial
var _whisker: StandardMaterial3D

var _body: MeshInstance3D
var _body_scale: Vector3
var _chest: MeshInstance3D
var _head_pivot: Node3D
var _face: Node3D
var _chin: MeshInstance3D
var _nose_tip: MeshInstance3D
var _eyes: Array[MeshInstance3D] = []
var _ears: Array[MeshInstance3D] = []
## Each whisker with its root and the way to its tip (face space).
var _whiskers: Dictionary[MeshInstance3D, Array] = {}
var _sad_face: SadFace
var _neck: MeshInstance3D
## Radians; each half turn is one stroke of a foot.
var _kick_phase: float = 0.0
var _tail_pivot: Node3D
var _upper_arm_l: Node3D
var _upper_arm_r: Node3D
var _forearm_l: Node3D
var _forearm_r: Node3D
var _foot_l: Node3D
var _foot_r: Node3D

# Set by the look.
var _shoulder: Vector3 = SHOULDER
var _arm_size: float = 1.0
var _eye_size: float = 1.0
## How much deeper than a plain otter a stout one floats.
var _stoutness: float = 0.0
var _neck_y: float = NECK_Y
## Everything with fur on it, and the layers of that fur.
var _furry: Array[MeshInstance3D] = []
var _shells: Array[MultiMeshInstance3D] = []


func _ready() -> void:
	add_to_group(GROUP)
	_make_materials()
	_build()
	_apply_look()


## Put on another look, at once.
func wear(new_look: OtterLook) -> void:
	look = new_look
	if is_node_ready():
		_apply_look()


## swim: 0 = floating, 1 = paddling. roll: 0 = on the back, 1 = on the belly.
func get_kick_phase() -> float:
	return _kick_phase


func animate(t: float, delta: float, swim: float, roll: float) -> void:
	var prone := smoothstep(0.0, 1.0, roll)
	_kick_phase += delta * lerpf(1.7, lerpf(5.5, 9.0, prone), swim)
	# Roll over; on the belly the body undulates with the kicks.
	rotation = Vector3(sin(_kick_phase) * 0.06 * prone * swim, 0.0, PI * prone)
	position.y = -(PRONE_SINK + _stoutness) * prone

	var breath := 1.0 + sin(t * 1.6) * 0.03
	_body.scale = Vector3(_body_scale.x * breath, _body_scale.y, _body_scale.z * breath)
	_head_pivot.rotation = (
		Vector3(sin(t * 0.45) * 0.07 - 0.05, sin(t * 0.27) * 0.18, 0.0) * (1.0 - 0.8 * prone)
	)
	_head_pivot.position.y = (PRONE_HEAD_Y - _stoutness) * prone
	_neck.position.y = lerpf(_neck_y, PRONE_NECK_Y - _stoutness, prone)
	_tilt_face(lerpf(face_up_degrees, PRONE_FACE_DEGREES, prone))
	_tail_pivot.rotation.y = sin(t * 1.1) * 0.22 * (1.0 - prone)
	_tail_pivot.rotation.x = sin(_kick_phase - 1.2) * 0.3 * prone * swim
	# One arm trails the other slightly, which reads as more natural.
	# Arms stay folded while swimming; the hind feet do the work.
	var relaxed := 1.0 - maxf(swim, prone)
	_pose_arm(_upper_arm_l, _forearm_l, -1.0, _arm_spread(t) * relaxed, t)
	_pose_arm(_upper_arm_r, _forearm_r, 1.0, _arm_spread(t - 0.18) * relaxed, t + PI * 0.5)
	# Feet drift lazily, kick alternately when swimming, trail behind when prone.
	var kick := lerpf(0.15, 0.42, swim)
	var rest := -0.25 * swim * (1.0 - prone) - 0.87 * prone
	_foot_l.rotation.x = rest + sin(_kick_phase) * kick
	_foot_r.rotation.x = rest + sin(_kick_phase + lerpf(1.3, PI, swim)) * kick


## 0 = paws folded on the chest, 1 = arms spread out to the sides.
func _arm_spread(t: float) -> float:
	var cycle := floorf(t / SPREAD_PERIOD)
	var local := t - cycle * SPREAD_PERIOD
	var open_start := 2.0 + 4.0 * _hash01(cycle)
	var close_start := open_start + SPREAD_OPEN_TIME + 1.5 + 2.0 * _hash01(cycle + 0.5)
	return (
		smoothstep(open_start, open_start + SPREAD_OPEN_TIME, local)
		- smoothstep(close_start, close_start + SPREAD_CLOSE_TIME, local)
	)


func _hash01(x: float) -> float:
	return fposmod(sin(x * 127.1 + 11.7) * 43758.5453, 1.0)


## Swing the upper arm and forearm between the folded and spread poses. The bones
## run along their node's +Y, and the forearm hangs off the end of the upper arm.
func _pose_arm(upper: Node3D, forearm: Node3D, side: float, spread: float, t: float) -> void:
	var mirror := Vector3(side, 1.0, 1.0)
	upper.position = _shoulder * mirror
	upper.scale = Vector3.ONE * _arm_size
	forearm.scale = Vector3.ONE * _arm_size
	# The forearm opens a little after the upper arm has started moving.
	var unfold := spread * spread * (3.0 - 2.0 * spread)
	var upper_dir := UPPER_ARM_FOLDED.normalized().slerp(UPPER_ARM_SPREAD.normalized(), spread)
	var fore_dir := FOREARM_FOLDED.normalized().slerp(FOREARM_SPREAD.normalized(), unfold)
	# Folded: paws rub the chest. Spread: arms bob lazily on the water.
	fore_dir.z += sin(t * 2.0) * 0.09 * (1.0 - spread)
	upper_dir.y += sin(t * 1.3) * 0.06 * spread
	fore_dir.y += sin(t * 1.3 - 0.6) * 0.10 * spread
	upper_dir = (upper_dir * mirror).normalized()
	fore_dir = (fore_dir * mirror).normalized()
	upper.quaternion = Quaternion(Vector3.UP, upper_dir)
	forearm.position = upper.position + upper_dir * UPPER_ARM_LENGTH * _arm_size
	forearm.quaternion = Quaternion(Vector3.UP, fore_dir)


## Stretch one arm so its paw lands on a point (this node's space). Overrides
## the pose from animate() by weight 0..1. lift raises the shoulder (metres) and
## stretch lengthens the arm, for things the short arms cannot quite reach.
func reach(
	side: float, target: Vector3, weight: float, lift: float = 0.0, stretch: float = 1.0
) -> void:
	if weight <= 0.0:
		return
	var upper := _upper_arm_r if side > 0.0 else _upper_arm_l
	var forearm := _forearm_r if side > 0.0 else _forearm_l
	upper.position.y += lift * weight
	var longer := lerpf(upper.scale.y, stretch * _arm_size, weight)
	var upper_length := UPPER_ARM_LENGTH * longer
	var fore_length := FOREARM_LENGTH * longer
	upper.scale.y = longer
	forearm.scale.y = longer
	# Two-bone IK: place the elbow on the circle both bones can reach.
	var to_target := target - upper.position
	var longest := (upper_length + fore_length) * 0.99
	var d := clampf(to_target.length(), fore_length - upper_length + 0.01, longest)
	var along := to_target.normalized()
	var x := (d * d + upper_length ** 2 - fore_length ** 2) / (2.0 * d)
	var h := sqrt(maxf(upper_length ** 2 - x * x, 0.0))
	# The elbow bends toward the tail.
	var bend := (Vector3.FORWARD - along * Vector3.FORWARD.dot(along)).normalized()
	var upper_goal := (along * x + bend * h).normalized()
	var fore_goal := (along * d - upper_goal * upper_length).normalized()

	var upper_dir := (upper.quaternion * Vector3.UP).slerp(upper_goal, weight).normalized()
	var fore_dir := (forearm.quaternion * Vector3.UP).slerp(fore_goal, weight).normalized()
	upper.quaternion = Quaternion(Vector3.UP, upper_dir)
	forearm.position = upper.position + upper_dir * upper_length
	forearm.quaternion = Quaternion(Vector3.UP, fore_dir)


## Tip the face toward one side (-1 left, 1 right).
func look_aside(side: float, weight: float) -> void:
	_head_pivot.rotation.z = -side * 0.4 * weight


## Tuck the chin to watch the paws. nod adds a small extra tilt (radians).
func look_at_chest(weight: float, nod: float = 0.0) -> void:
	_tilt_face(lerpf(face_up_degrees, CHEST_FACE_DEGREES, weight) + rad_to_deg(nod) * weight)
	_head_pivot.rotation *= 1.0 - 0.85 * weight


## Drop the jaw, 0..1. Call every frame while eating, and once with 0 after.
func chew(amount: float) -> void:
	_chin.position = CHIN + Vector3(0.0, -0.016, -0.004) * amount


## Give the face its tears; they move with the head.
func add_sad_face(sad_face: SadFace) -> void:
	_sad_face = sad_face
	_face.add_child(sad_face)
	_apply_look()


## Make the eyes big and wet (size above 1) or squeeze them shut (shut 1).
func squeeze_eyes(size: float, shut: float) -> void:
	for eye in _eyes:
		eye.scale = Vector3(1.0 + 0.2 * shut, 1.0 - 0.75 * shut, 1.0) * size * _eye_size


## Shake the head from side to side (radians).
func turn_head(angle: float) -> void:
	_head_pivot.rotation.y += angle


## An eye in this node's space. side: -1 left, 1 right.
func get_eye(side: float) -> Vector3:
	# The head is rolled upside down, which swaps left and right.
	var eye := _eyes[0] if side > 0.0 else _eyes[1]
	return _head_pivot.transform * (_face.transform * eye.position)


## Paw centre in this node's space. side: -1 left, 1 right.
func get_paw(side: float) -> Vector3:
	var forearm := _forearm_r if side > 0.0 else _forearm_l
	return forearm.position + forearm.quaternion * Vector3.UP * FOREARM_LENGTH * forearm.scale.y


## A shoulder in this node's space. side: -1 left, 1 right.
func get_shoulder(side: float) -> Vector3:
	return _shoulder * Vector3(side, 1.0, 1.0)


## How much longer an arm must get for its paw to land on a point, within reason.
func get_stretch(side: float, target: Vector3) -> float:
	var length := (UPPER_ARM_LENGTH + FOREARM_LENGTH) * _arm_size * 0.98
	return clampf(get_shoulder(side).distance_to(target) / length, 1.0, MOST_STRETCH)


## The mouth in this node's space.
func get_mouth() -> Vector3:
	return _head_pivot.transform * (_face.transform * MOUTH)


func _make_materials() -> void:
	_body_fur = _fur(220.0, 0.85)
	_neck_fur = _fur(260.0, 0.75)
	_face_fur = _fur(360.0, 0.35, 0.15)
	_paw_fur = _fur(400.0, 0.5)
	# Very short fur, so the small ears stand out from the head.
	_ear_fur = _fur(500.0, 0.2)
	_ear_fur.set_shader_parameter("strand_density", 500.0)
	_ear_fur.set_shader_parameter("clump_strength", 0.2)
	_ear_fur.set_shader_parameter("fur_length", EAR_FUR)

	_nose = StandardMaterial3D.new()
	_nose.roughness = 0.3
	_eye = ShaderMaterial.new()
	_eye.shader = EYE_SHADER
	_whisker = StandardMaterial3D.new()
	_whisker.roughness = 0.4


## Each kind of fur remembers how it is on a plain otter, as the start for
## every style.
func _fur(density: float, clump: float, droop: float = 0.35) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FUR_SHADER
	m.set_meta("plain", {"strand_density": density, "clump_strength": clump, "droop": droop})
	return m


## How the fur lies and how thick it grows.
func _style_fur() -> void:
	var style: Dictionary = FUR_STYLES[look.fur_style]
	var density := look.fur_density()
	for fur in [_body_fur, _neck_fur, _face_fur, _paw_fur]:
		var plain: Dictionary = fur.get_meta("plain")
		fur.set_shader_parameter("strand_density", plain["strand_density"] * density)
		fur.set_shader_parameter("strand_width", density)
		fur.set_shader_parameter("clump_strength", minf(plain["clump_strength"] * style["clump"], 0.97))
		fur.set_shader_parameter("clump_density", 40.0 * style["tufts"])
		fur.set_shader_parameter("droop", plain["droop"] * style["droop"])
		fur.set_shader_parameter("wetness", style["wet"])
		fur.set_shader_parameter("comb_lean", style["comb"])
		fur.set_shader_parameter("swirl", style["swirl"])


## Colour fur that is `color` halfway up: darker at the roots, frosted at the
## tips. tip: how much brighter the tips are.
func _dye(fur: ShaderMaterial, color: Color, root: Color, tip: Color) -> void:
	var tips := color * tip
	var brightest := color.lerp(FROST, 0.8)
	tips = Color(minf(tips.r, brightest.r), minf(tips.g, brightest.g), minf(tips.b, brightest.b))
	fur.set_shader_parameter("root_color", color * root)
	fur.set_shader_parameter("fur_color", color)
	fur.set_shader_parameter("tip_color", tips)


func _apply_colors() -> void:
	var body := look.colors[OtterLook.Part.BODY]
	var face := look.colors[OtterLook.Part.FACE]
	# Wet body fur with grizzled tips; the neck blends it into the head.
	_dye(_body_fur, body, Color(0.24, 0.235, 0.27), Color(2.2, 2.76, 3.45))
	_dye(_neck_fur, body.lerp(face, 0.34), Color(0.40, 0.36, 0.36), Color(1.85, 2.03, 2.28))
	_dye(_face_fur, face, Color(0.51, 0.48, 0.46), Color(1.33, 1.44, 1.60))
	_dye(
		_paw_fur, look.colors[OtterLook.Part.PAWS], Color(0.27, 0.31, 0.33), Color(2.2, 2.4, 2.5)
	)
	_dye(
		_ear_fur, body * Color(1.20, 1.29, 1.36), Color(0.33, 0.32, 0.33), Color(1.67, 1.91, 2.2)
	)
	_nose.albedo_color = look.colors[OtterLook.Part.NOSE]
	_whisker.albedo_color = look.colors[OtterLook.Part.WHISKERS]
	_eye.set_shader_parameter("iris_color", look.colors[OtterLook.Part.EYES])


## Colours and proportions. The belly stays at the same height whatever the size,
## because that is where the paws, the clam and the stone meet.
func _apply_look() -> void:
	_apply_colors()
	_style_fur()
	var fur: float = look.factor(OtterLook.Size.FUR) * FUR_STYLES[look.fur_style]["length"]
	var short_fur := lerpf(1.0, fur, 0.5)  # or the face would drown in it
	_body_fur.set_shader_parameter("fur_length", BODY_FUR * fur)
	_neck_fur.set_shader_parameter("fur_length", NECK_FUR * fur)
	_face_fur.set_shader_parameter("fur_length", FACE_FUR * short_fur)
	_paw_fur.set_shader_parameter("fur_length", PAW_FUR * short_fur)

	var girth := look.factor(OtterLook.Size.BODY)
	var more := girth - 1.0
	var length := 1.0 + more * 0.5
	var neck_end := 0.32
	_body_scale = Vector3(1.18 * girth, length, 0.8 * girth)
	_body.scale = _body_scale
	_body.position = Vector3(0.0, -0.08 - 0.176 * more, neck_end - 0.34 * length)
	_chest.scale = Vector3(1.12, 0.82, 1.0) * girth
	_chest.position = Vector3(0.0, -0.04 - 0.156 * more, 0.2 - 0.1 * more)
	_stoutness = 0.2 * more
	_shoulder = SHOULDER * Vector3(1.0 + more * 0.8, 1.0, 1.0)
	_arm_size = maxf(1.0 + more * 0.6, 1.0)
	var hip := Vector3(0.13 * girth, -0.04, neck_end - 0.58 * length)
	_foot_l.position = hip * Vector3(-1.0, 1.0, 1.0)
	_foot_r.position = hip
	var tail := look.factor(OtterLook.Size.TAIL)
	# A short one sits higher, or the water would hide it.
	var tail_y := -0.06 + 0.11 * maxf(1.0 - tail, 0.0)
	_tail_pivot.position = Vector3(0.0, tail_y, neck_end - 0.66 * length)
	_tail_pivot.scale = Vector3.ONE * tail

	var head := look.factor(OtterLook.Size.HEAD)
	var neck := (girth + head) * 0.5
	_neck.scale = Vector3(1.05, 0.85, 0.9) * neck
	_neck_y = NECK_Y - 0.136 * (neck - 1.0)
	_face.scale = Vector3.ONE * head
	_face.position = Vector3(0.0, 0.04, 0.12 + 0.13 * (head - 1.0))
	_apply_features(FACE_FUR * (short_fur / head - 1.0))


## Eyes, ears, nose and whiskers. lift: how much thicker the fur is, seen from
## the face; they are moved out by that much so it never covers them.
func _apply_features(lift: float) -> void:
	_eye_size = look.factor(OtterLook.Size.EYES)
	var ears := look.factor(OtterLook.Size.EARS)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var mirror := Vector3(side, 1.0, 1.0)
		_eyes[i].position = (EYE + EYE_OUT * lift) * mirror
		_eyes[i].scale = Vector3.ONE * _eye_size
		_ears[i].position = (EAR + Vector3.RIGHT * (lift + 0.012 * (ears - 1.0))) * mirror
		_ears[i].scale = Vector3(0.5, 1.0, 0.85) * ears
	_nose_tip.position = NOSE + Vector3(0.0, 0.5, 0.85) * lift
	_nose_tip.scale = Vector3(1.45, 0.7, 0.95) * look.factor(OtterLook.Size.NOSE)
	var whiskers := look.factor(OtterLook.Size.WHISKERS)
	for whisker in _whiskers:
		var root: Vector3 = _whiskers[whisker][0]
		var reach_out: Vector3 = _whiskers[whisker][1]
		# Tilt up or down the face, about the line across the whisker.
		var across := reach_out.cross(Vector3.UP).normalized()
		var tilt := WHISKER_TILT if look.whisker_lift > 0.0 else WHISKER_DROOP
		reach_out = reach_out.rotated(across, look.whisker_lift * tilt)
		_aim(whisker, root, root + reach_out * whiskers)
	if _sad_face:
		_sad_face.fit(_eye_size, lift)


## Sizes and places that depend on the look are set by _apply_look().
func _build() -> void:
	# Torso: a plump capsule lying along Z, belly just above the water.
	_body = _capsule(self, 0.22, 0.68, _body_fur)
	_body.rotation.x = PI / 2.0
	_chest = _sphere(self, 0.19, _body_fur)
	_neck = _sphere(self, 0.16, _neck_fur)
	_neck.position = Vector3(0.0, NECK_Y, 0.32)

	_build_head()

	# Jointed front arms; _pose_arm() folds them on the chest or spreads them.
	_upper_arm_l = _make_upper_arm()
	_upper_arm_r = _make_upper_arm()
	_forearm_l = _make_forearm()
	_forearm_r = _make_forearm()
	_pose_arm(_upper_arm_l, _forearm_l, -1.0, 0.0, 0.0)
	_pose_arm(_upper_arm_r, _forearm_r, 1.0, 0.0, 0.0)

	# Hind flippers poking up near the tail.
	_foot_l = _make_foot(-1.0)
	_foot_r = _make_foot(1.0)

	# Short, flat tail.
	_tail_pivot = Node3D.new()
	add_child(_tail_pivot)
	var tail := _limb(_tail_pivot, Vector3.ZERO, Vector3(0.0, 0.03, -0.32), 0.06, _body_fur)
	tail.scale = Vector3(1.6, 1.0, 0.55)


## Pale round head tipped back so the face looks at the sky: broad black nose,
## puffy whisker pads, small dark eyes, tiny ears. Feature positions are
## relative to the head centre, then the whole face is tilted up.
func _build_head() -> void:
	_head_pivot = Node3D.new()
	_head_pivot.position = Vector3(0.0, 0.0, 0.32)
	add_child(_head_pivot)
	var face := Node3D.new()
	_face = face
	_tilt_face(face_up_degrees)
	_head_pivot.add_child(face)

	var head := _sphere(face, 0.155, _face_fur)
	head.scale = Vector3(1.15, 0.92, 1.0)
	_chin = _sphere(face, 0.045, _face_fur)
	_chin.position = CHIN
	_nose_tip = _sphere(face, 0.027, _nose)
	_nose_tip.rotation.x = -0.5

	for side in [-1.0, 1.0]:
		var pad := _sphere(face, 0.048, _face_fur)
		pad.position = Vector3(0.032 * side, 0.06, 0.115)
		pad.scale = Vector3(1.0, 0.72, 1.05)
		var eye := _sphere(face, 0.017, _eye)
		eye.rotation.x = -0.56  # own +Y points up the face, for squeeze_eyes()
		_eyes.append(eye)
		# Ears sit on the head surface toward the crown and poke out sideways.
		var ear := _sphere(face, 0.028, _ear_fur)
		ear.rotation.z = -0.35 * side
		_ears.append(ear)
		for i in 4:
			var root := Vector3(0.055 * side, 0.07 + 0.008 * i, 0.125 - 0.006 * i)
			var reach_out := Vector3(0.085 * side, 0.012 - 0.012 * i, 0.03 - 0.018 * i)
			var whisker := _limb(face, root, root + reach_out, 0.0012, _whisker)
			_whiskers[whisker] = [root, reach_out]


## Head features are authored for an upright head (snout +Z, crown +Y). The
## otter lies on its back, so first roll the head upside down (crown toward the
## water, chin toward the sky), then tip the snout up: the crown ends up pointing
## away from the body and the chin tucks toward the chest.
func _tilt_face(degrees: float) -> void:
	var facing := Basis(Vector3.RIGHT, -deg_to_rad(degrees)) * Basis(Vector3.BACK, PI)
	_face.basis = facing.scaled(Vector3.ONE * look.factor(OtterLook.Size.HEAD))


func _make_upper_arm() -> Node3D:
	var upper := Node3D.new()
	add_child(upper)
	_limb(upper, Vector3.ZERO, Vector3.UP * UPPER_ARM_LENGTH, 0.042, _body_fur)
	return upper


func _make_forearm() -> Node3D:
	var forearm := Node3D.new()
	add_child(forearm)
	_limb(forearm, Vector3.ZERO, Vector3.UP * (FOREARM_LENGTH - 0.03), 0.036, _body_fur)
	# Flat mitten paw: thin along X, which faces the chest when folded.
	var hand := _sphere(forearm, 0.042, _paw_fur)
	hand.position = Vector3.UP * FOREARM_LENGTH
	hand.scale = Vector3(0.7, 1.25, 1.0)
	return forearm


## Hind leg trailing back from the hip, ending in a broad webbed flipper whose
## toes point up out of the water and splay outward, sole toward the tail.
func _make_foot(side: float) -> Node3D:
	var hip := Node3D.new()
	add_child(hip)
	var ankle := Vector3(0.04 * side, 0.05, -0.12)
	_limb(hip, Vector3.ZERO, ankle, 0.048, _body_fur)

	# Flipper frame: +Y = toes, +Z = top of the foot (faces the belly).
	var toes := Vector3(0.38 * side, 0.80, -0.45).normalized()
	var across := toes.cross(Vector3.BACK).normalized()
	var flipper := Node3D.new()
	flipper.transform = Transform3D(Basis(across, toes, across.cross(toes)), ankle)
	hip.add_child(flipper)
	var heel := _sphere(flipper, 0.045, _paw_fur)
	heel.position = Vector3(0.0, 0.035, 0.0)
	heel.scale = Vector3(0.95, 1.5, 0.6)
	var web := _sphere(flipper, 0.065, _paw_fur)
	web.position = Vector3(0.0, 0.105, 0.0)
	web.scale = Vector3(1.0, 1.15, 0.28)
	return hip


func _sphere(parent: Node3D, radius: float, mat: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 32
	mesh.rings = 16
	return _instance(parent, mesh, mat)


func _capsule(parent: Node3D, radius: float, height: float, mat: Material) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 32
	mesh.rings = 10
	return _instance(parent, mesh, mat)


## A capsule spanning two points (in the parent's space).
func _limb(parent: Node3D, from: Vector3, to: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var dir := to - from
	var length := dir.length()
	var limb := _capsule(parent, radius, length + radius * 2.0, mat)
	var y := dir / length
	var ref := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.BACK
	var x := y.cross(ref).normalized()
	var z := x.cross(y)
	limb.transform = Transform3D(Basis(x, y, z), (from + to) * 0.5)
	limb.set_meta("length", length)
	return limb


## Point a limb made by _limb() from `from` to `to`, stretched to fit.
func _aim(limb: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	var made: float = limb.get_meta("length")
	var dir := to - from
	var y := dir.normalized()
	var ref := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.BACK
	var x := y.cross(ref).normalized()
	var z := x.cross(y)
	limb.transform = Transform3D(Basis(x, y * (dir.length() / made), z), (from + to) * 0.5)


func _instance(parent: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	parent.add_child(mi)
	if mat is ShaderMaterial and (mat as ShaderMaterial).shader == FUR_SHADER:
		_add_fur_shells(mi)
	return mi


## Make all fur anew, after Device.fur_share has changed.
func regrow_fur() -> void:
	for shell in _shells:
		shell.get_parent().remove_child(shell)
		shell.queue_free()
	_shells.clear()
	for base in _furry:
		_grow_fur(base)


func _add_fur_shells(base: MeshInstance3D) -> void:
	# The tail is at -Z of the whole otter.
	var to_base := global_transform.affine_inverse() * base.global_transform
	var comb := (to_base.basis.inverse() * Vector3.FORWARD).normalized()
	base.set_meta("comb", comb)
	_furry.append(base)
	_grow_fur(base)


## Extra copies of the mesh, each drawn as one fur layer further out, in two
## batches: every other layer goes when the otter is a little away, the rest
## when it is far.
func _grow_fur(base: MeshInstance3D) -> void:
	var count := Device.fur_shells(fur_shells)
	var comb: Vector3 = base.get_meta("comb")
	for odd in [true, false]:
		var layers: Array[int] = []
		for i in range(1, count + 1):
			if (i % 2 == 1) == odd:
				layers.append(i)
		if layers.is_empty():
			continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		batch.mesh = base.mesh
		batch.instance_count = layers.size()
		for n in layers.size():
			batch.set_instance_transform(n, Transform3D.IDENTITY)
			batch.set_instance_custom_data(n, Color(comb.x, comb.y, comb.z, float(layers[n]) / count))
		var shells := MultiMeshInstance3D.new()
		shells.multimesh = batch
		shells.material_override = base.material_override
		shells.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shells.visibility_range_end = FUR_THIN_DISTANCE if odd else FUR_GONE_DISTANCE
		base.add_child(shells)
		_shells.append(shells)
