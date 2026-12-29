class_name KelpWrap
extends Node3D
## Wrapping up in kelp to rest without drifting off, as real sea otters do (R).
##
## The otter dives, comes back up with a strand of kelp, rolls over once to wind
## it round its belly and then stays where it is: the current no longer takes
## it. Pressing R again, or simply swimming, unwinds it with a roll the other
## way; the otter gets moving while it unwinds, and the kelp it leaves behind
## slowly sinks.
## SeaOtter calls [method advance] before moving and [method pose] after the
## model has taken its everyday pose, like Foraging.

signal started

enum Stage { IDLE, DIVING, BELOW, SURFACING, WRAPPING, WRAPPED, UNWRAPPING }

const BELOW_TIME := 1.6
const SURFACE_TIME := 1.5
const WRAP_TIME := 2.4
const UNWRAP_TIME := 1.5
## Resting this long, the eyes start to close.
const DOZE_AFTER := 4.0
const DOZE_TIME := 4.0
const DOZE_SHUT := 0.8
## Left-over kelp floats a while, then sinks, and is gone after this long.
const SINK_TIME := 7.0
const FLOAT_TIME := 4.0
## Reported to other players in hundredths of a second, which only go so far.
const LONGEST_REPORT := 600.0

## Giant kelp: golden brown blades, darker stipes.
const BLADE_COLOR := Color(0.30, 0.23, 0.05)
const STIPE_COLOR := Color(0.26, 0.20, 0.06)
## Darker and wet where it is wound round the fur.
const BAND_COLOR := Color(0.27, 0.22, 0.07)
## The band round the body, in the model's space (+Z head, +Y belly): one and a
## half turns, from the chest toward the hips.
const BAND_TURNS := 1.5
const BAND_FROM_Z := 0.07
const BAND_TO_Z := -0.17
const BAND_WIDTH := 0.058
## Where the band begins, round the body (radians from the right side, upward).
const BAND_START := -1.1
## Floating blades, streaming along the otter toward its tail: (angle, length
## in metres, how far along the otter it starts, how far out to the side).
const CANOPY: Array[Vector4] = [
	Vector4(0.0, 0.8, 0.0, 0.0), Vector4(0.22, 0.65, 0.12, 0.08), Vector4(-0.18, 0.7, -0.05, -0.06),
	Vector4(0.4, 0.5, 0.25, 0.14), Vector4(-0.35, 0.55, 0.3, -0.1), Vector4(0.1, 0.45, 0.45, 0.04),
]
const BLADE_WIDTH := 0.07

var stage: Stage = Stage.IDLE
var otter: SeaOtter

var _time: float = 0.0
## Since the dive began, until the kelp is let go.
var _elapsed: float = 0.0
## Where the kelp grows: a spot at the surface beside the otter.
var _spot := Vector3.ZERO
var _spot_set: bool = false
## Left-over kelp sinking after letting go, seconds since; -1 when there is none.
var _sinking: float = -1.0
## How far the eyes have closed.
var _doze: float = 0.0
var _splashed: bool = false
var _model: OtterModel
var _effects: ForageEffects
var _band: MeshInstance3D
var _band_mesh := ImmediateMesh.new()
var _plants: MeshInstance3D
var _plants_mesh := ImmediateMesh.new()
var _material: StandardMaterial3D
var _stipe_material: StandardMaterial3D
## Where the model sits when nothing moves it; rolling shifts it for a moment.
var _model_rest := Vector3.ZERO


func _ready() -> void:
	_effects = ForageEffects.new()
	add_child(_effects)


## Give the otter its kelp; called by the otter once it is ready.
func setup(for_otter: SeaOtter, model: OtterModel) -> void:
	otter = for_otter
	_model = model
	_model_rest = model.position
	_effects.ocean = otter.ocean
	_material = _kelp_material(BLADE_COLOR)
	_stipe_material = _kelp_material(STIPE_COLOR)
	_band = MeshInstance3D.new()
	_band.mesh = _band_mesh
	_band.material_override = _kelp_material(BAND_COLOR)
	_band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(_band)
	_plants = MeshInstance3D.new()
	_plants.mesh = _plants_mesh
	_plants.top_level = true
	_plants.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_plants)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_R:
			toggle()
			get_viewport().set_input_as_handled()


## Wrap up, or unwind when wrapped.
func toggle() -> void:
	if stage == Stage.WRAPPED:
		release()
	else:
		start()


## Not while the paws are busy with a clam or another otter.
func can_start() -> bool:
	return (
		stage == Stage.IDLE
		and otter != null
		and not otter.is_foraging()
		and not otter.holding_paws
		and otter.bond == null
	)


func start() -> void:
	if can_start():
		_elapsed = 0.0
		_spot_set = false
		_enter(Stage.DIVING)
		started.emit()


func release() -> void:
	if stage == Stage.WRAPPED:
		_enter(Stage.UNWRAPPING)


func is_busy() -> bool:
	return stage != Stage.IDLE


func is_wrapped() -> bool:
	return stage == Stage.WRAPPED


## The current no longer takes the otter, nor does it swim.
func holds() -> bool:
	return stage == Stage.BELOW or stage == Stage.SURFACING or stage == Stage.WRAPPING or stage == Stage.WRAPPED


func is_under_water() -> bool:
	return stage == Stage.BELOW


func wants_belly_down() -> bool:
	return stage == Stage.DIVING


## What the player's steering comes to: nothing while held, swimming away
## unwinds the kelp, and while unwinding the otter gets going bit by bit.
func steer(input: Vector2) -> Vector2:
	match stage:
		Stage.DIVING:
			return Vector2(0.0, 0.8)  # swim into the dive
		Stage.WRAPPED:
			if input != Vector2.ZERO:
				release()
			return Vector2.ZERO
		Stage.UNWRAPPING:
			return input * smoothstep(0.1, 0.8, _time / UNWRAP_TIME)
	return Vector2.ZERO if holds() else input


## For other players: bits 2-3 of the paws byte and the time in the dive's slot.
func describe(to: OtterState) -> void:
	if stage == Stage.UNWRAPPING:
		to.kelp = 2
		to.kelp_time = _time
	elif stage != Stage.IDLE:
		to.kelp = 1
		to.kelp_time = minf(_elapsed, LONGEST_REPORT)


## Show another player's kelp, which is `elapsed` seconds along by now.
func follow(report: OtterState, elapsed: float) -> void:
	match report.kelp:
		1:
			if stage == Stage.IDLE or stage == Stage.UNWRAPPING:
				_skip_to(elapsed)
			elif stage != Stage.WRAPPED and absf(elapsed - _elapsed) > 0.3:
				_skip_to(elapsed)
		2:
			if stage != Stage.UNWRAPPING and stage != Stage.IDLE:
				_enter(Stage.UNWRAPPING)
				_time = minf(elapsed, UNWRAP_TIME)
		_:
			if stage == Stage.WRAPPED:
				_enter(Stage.UNWRAPPING)
			elif stage != Stage.IDLE and stage != Stage.UNWRAPPING:
				_enter(Stage.IDLE)


func _skip_to(elapsed: float) -> void:
	var at := Stage.DIVING
	var left := elapsed
	while at != Stage.WRAPPED and left >= _stage_length(at):
		left -= _stage_length(at)
		at = (at + 1) as Stage
	if at >= Stage.SURFACING and not _spot_set:
		_set_spot()
	_enter(at)
	_time = maxf(left, 0.0)
	_elapsed = elapsed


func _stage_length(of: Stage) -> float:
	match of:
		Stage.DIVING:
			return Foraging.DIVE_TIME
		Stage.BELOW:
			return BELOW_TIME
		Stage.SURFACING:
			return SURFACE_TIME
		Stage.WRAPPING:
			return WRAP_TIME
		Stage.UNWRAPPING:
			return UNWRAP_TIME
	return INF


func _enter(next: Stage) -> void:
	if next == Stage.IDLE and stage != Stage.IDLE and _spot_set:
		_sinking = 0.0  # what was held stays behind and sinks
	if next == Stage.SURFACING and not _spot_set:
		_set_spot()
	if next == Stage.DIVING:
		_sinking = -1.0
	stage = next
	_time = 0.0
	_splashed = false
	_effects.bubbling = stage == Stage.BELOW
	if stage == Stage.IDLE or stage == Stage.UNWRAPPING:
		_wake_up()


## The kelp grows beside where the otter comes up.
func _set_spot() -> void:
	_spot_set = true
	var side := otter.global_basis.x.normalized()
	_spot = otter.global_position + side * 0.45 - otter.global_basis.z.normalized() * 0.15


func _wake_up() -> void:
	if _doze > 0.0 and _model:
		_doze = 0.0
		_model.squeeze_eyes(1.0, 0.0)


## Move the story along. Call once per frame, before the otter moves.
func advance(delta: float) -> void:
	if _sinking >= 0.0:
		_sinking += delta
		if _sinking > SINK_TIME:
			_sinking = -1.0
			_spot_set = false
	if stage == Stage.IDLE:
		return
	_time += delta
	if stage != Stage.UNWRAPPING:
		_elapsed += delta
	if _time >= _stage_length(stage):
		var left_over := _time - _stage_length(stage)
		_enter(Stage.IDLE if stage == Stage.UNWRAPPING else (stage + 1) as Stage)
		_time = left_over


## Pose the model and draw the kelp. Call after Foraging.pose().
func pose(model: OtterModel) -> void:
	var band := 0.0
	match stage:
		Stage.DIVING:
			_pose_dive(model)
		Stage.BELOW:
			model.visible = false
		Stage.SURFACING:
			_pose_surfacing(model)
		Stage.WRAPPING:
			var turn := smoothstep(0.15, WRAP_TIME - 0.2, _time)
			band = turn
			_roll(model, TAU * turn)
			_hold_kelp(model, 1.0 - smoothstep(0.0, 0.5, _time))
			model.look_at_chest(0.6 * (1.0 - turn))
			if turn > 0.45:
				_splash_once(model, 0.5)
		Stage.WRAPPED:
			band = 1.0
			_pose_resting(model)
		Stage.UNWRAPPING:
			var turn := smoothstep(0.0, UNWRAP_TIME - 0.15, _time)
			band = 1.0 - turn
			_roll(model, -TAU * turn)
			if turn > 0.4:
				_splash_once(model, 0.4)
	_draw_band(band)
	_draw_plants(model)


## Roll onto the belly, tip the head down and slide under, tail last.
func _pose_dive(model: OtterModel) -> void:
	var sink := clampf((_time - 0.75) / (Foraging.DIVE_TIME - 0.75), 0.0, 1.0)
	model.rotation.x += Foraging.DIVE_PITCH * smoothstep(0.45, 1.35, _time)
	model.position.y -= Foraging.DIVE_DEPTH * sink * sink
	if _time > 1.15:
		_splash_once(model, 0.8)


## Up head first with the kelp in both paws.
func _pose_surfacing(model: OtterModel) -> void:
	var rise := clampf(_time / 0.75, 0.0, 1.0)
	model.rotation.x += Foraging.SURFACE_PITCH * (1.0 - smoothstep(0.35, 1.25, _time))
	model.position.y -= 1.5 * (1.0 - rise) * (1.0 - rise)
	if _time > 0.3:
		_splash_once(model, 0.9)
	_hold_kelp(model, 1.0)
	model.look_at_chest(0.6 * smoothstep(0.8, SURFACE_TIME, _time))


## Both paws together on the chest, where the strand is held.
func _hold_kelp(model: OtterModel, weight: float) -> void:
	for side: float in [-1.0, 1.0]:
		model.reach(side, _held_at() + Vector3(0.025 * side, 0.0, 0.0), weight)


func _held_at() -> Vector3:
	return Vector3(0.0, 0.2, 0.14)


## Paws folded on the belly, eyes closing after a while.
func _pose_resting(model: OtterModel) -> void:
	for side: float in [-1.0, 1.0]:
		model.reach(side, Vector3(0.06 * side, 0.17, 0.11), 0.85)
	var doze := smoothstep(DOZE_AFTER, DOZE_AFTER + DOZE_TIME, _time) * DOZE_SHUT
	if doze > 0.0 or _doze > 0.0:
		_doze = doze
		model.squeeze_eyes(1.0, doze)


## Turn the whole otter about the long axis of its body.
func _roll(model: OtterModel, angle: float) -> void:
	# Only the height is set anew every frame; the rest is put back here.
	model.position.x = _model_rest.x
	model.position.z = _model_rest.z
	var centre := Vector3(0.0, _waist().z, 0.0)
	var before := model.transform * centre
	model.rotate_object_local(Vector3.BACK, angle)
	model.position += before - model.transform * centre


func _splash_once(model: OtterModel, strength: float) -> void:
	if not _splashed:
		_splashed = true
		_effects.splash(model.global_position, strength)


## Half widths (x, y) of the body round the band and the height of its middle,
## fur included, in the model's space.
func _waist() -> Vector3:
	var girth := _model.look.factor(OtterLook.Size.BODY) if _model else 1.0
	var fur := OtterModel.BODY_FUR * 0.8 + 0.008
	return Vector3(0.26 * girth + fur, 0.176 * girth + fur, -0.08 - 0.176 * (girth - 1.0))


## A point of the band, `along` 0..1 from where it begins.
func _band_point(along: float) -> Vector3:
	var waist := _waist()
	var angle := BAND_START + along * BAND_TURNS * TAU
	return Vector3(
		waist.x * cos(angle), waist.z + waist.y * sin(angle), lerpf(BAND_FROM_Z, BAND_TO_Z, along)
	)


## The kelp round the body, `amount` 0..1 of it wound on.
func _draw_band(amount: float) -> void:
	_band_mesh.clear_surfaces()
	if amount <= 0.01:
		return
	var steps := maxi(ceili(48.0 * amount), 2)
	_band_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in steps + 1:
		var along := amount * i / steps
		var at := _band_point(along)
		var out := Vector3(at.x, at.y - _waist().z, 0.0).normalized()
		# Kelp blades are ruffled along their edges.
		var width := BAND_WIDTH * (1.0 + 0.25 * sin(along * 61.0) * sin(along * 23.0))
		var across := Vector3(0.0, 0.0, width * 0.5)
		at.z += 0.008 * sin(along * 29.0)
		_band_mesh.surface_set_normal(out)
		_band_mesh.surface_add_vertex(at - across)
		_band_mesh.surface_set_normal(out)
		_band_mesh.surface_add_vertex(at + across + out * 0.004 * sin(along * 47.0))
	_band_mesh.surface_end()


## The stipe from the otter down into the water, and blades floating around it.
func _draw_plants(model: OtterModel) -> void:
	_plants_mesh.clear_surfaces()
	if not _spot_set or otter.ocean == null:
		return
	var grown := 1.0
	var sunk := 0.0
	var attach := Vector3.ZERO
	var attached := true
	match stage:
		Stage.SURFACING:
			grown = smoothstep(0.3, SURFACE_TIME, _time)
			attach = model.to_global(_held_at())
		Stage.WRAPPING:
			attach = model.to_global(_band_point(0.0)) if _time > 0.5 else model.to_global(_held_at())
		Stage.WRAPPED, Stage.UNWRAPPING:
			attach = model.to_global(_band_point(0.0))
			attached = stage == Stage.WRAPPED or _time < UNWRAP_TIME * 0.7
		Stage.IDLE:
			attached = false
			sunk = 0.06 * maxf(_sinking - FLOAT_TIME, 0.0) ** 2
		_:
			return
	if grown <= 0.0:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var sea := otter.ocean.get_height(_spot.x, _spot.z)
	var spot := Vector3(_spot.x, sea - sunk, _spot.z)
	# The stipe: from the otter to the spot, then down to the sea floor.
	var stipe: Array[Vector3] = []
	if attached and model.visible:
		stipe.append(attach)
	for i in 7:
		var down := float(i) * 0.3
		var sway := Vector3(sin(t * 0.7 + i * 0.8), 0.0, cos(t * 0.5 + i)) * 0.04 * i
		stipe.append(spot + Vector3.DOWN * down + sway)
	_ribbon(stipe, 0.035, _stipe_material)
	# Blades lie on the water, trailing away from the otter.
	var back := -otter.global_basis.z
	back.y = 0.0
	back = back.normalized() if back.length() > 0.01 else Vector3.BACK
	var out := back.cross(Vector3.UP)
	for i in CANOPY.size():
		var blade: Vector4 = CANOPY[i]
		var toward := back.rotated(Vector3.UP, blade.x + 0.08 * sin(t * 0.3 + i))
		var sideways := toward.cross(Vector3.UP)
		var base := spot + (back * blade.z + out * blade.w) * grown
		var points: Array[Vector3] = []
		for j in 9:
			var u := j / 8.0
			var at := base + toward * blade.y * grown * u + sideways * 0.05 * sin(u * 5.0 + t * 0.9 + i)
			at.y = otter.ocean.get_height(at.x, at.z) + 0.015 - sunk
			points.append(at)
		_ribbon(points, BLADE_WIDTH, _material, true)


## A flat strip through the points. tapered: narrow at both ends, like a blade.
func _ribbon(points: Array[Vector3], width: float, material: Material, tapered: bool = false) -> void:
	if points.size() < 2:
		return
	_plants_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, material)
	for i in points.size():
		var ahead := points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]
		var across := ahead.cross(Vector3.UP)
		if across.length() < 0.001:
			across = ahead.cross(Vector3.RIGHT)
		across = across.normalized()
		var u := float(i) / (points.size() - 1)
		var w := width * (0.25 + 0.75 * sin(PI * u)) if tapered else width
		var up := across.cross(ahead).normalized()
		# In this order the side facing up is the front, which is lit.
		_plants_mesh.surface_set_normal(up if up.y >= 0.0 else -up)
		_plants_mesh.surface_add_vertex(points[i] + across * w * 0.5)
		_plants_mesh.surface_set_normal(up if up.y >= 0.0 else -up)
		_plants_mesh.surface_add_vertex(points[i] - across * w * 0.5)
	_plants_mesh.surface_end()


static func _kelp_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.55
	material.metallic_specular = 0.3
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
