class_name OrbitCamera
extends Camera3D
## Orbit camera around a target. Drag with left/right mouse or one finger to
## rotate, scroll or pinch to zoom. Slowly circles on its own when left idle.

## What to look at while the player dresses the otter.
enum Dressing { NO, WHOLE, FACE }

## Where that is along the body (metres toward the head), from how far, and how
## steeply and how far off the body axis.
const DRESSING_AT: Dictionary[Dressing, float] = {Dressing.WHOLE: -0.02, Dressing.FACE: 0.43}
const DRESSING_DISTANCE: Dictionary[Dressing, float] = {Dressing.WHOLE: 1.75, Dressing.FACE: 0.95}
const DRESSING_PITCH: Dictionary[Dressing, float] = {Dressing.WHOLE: 38.0, Dressing.FACE: 42.0}
const DRESSING_SIDE: Dictionary[Dressing, float] = {Dressing.WHOLE: 48.0, Dressing.FACE: 14.0}

@export var target: Node3D
@export var ocean: Ocean
@export var dokdo: Dokdo
@export var distance: float = 2.8
@export var min_distance: float = 1.2
@export var max_distance: float = 30.0
@export var yaw_degrees: float = 40.0
@export var pitch_degrees: float = 16.0
@export var mouse_sensitivity: float = 0.25
@export var auto_orbit_speed: float = 4.0
@export var idle_before_auto: float = 5.0
## Swing round behind the otter while it swims or turns.
@export var follow_behind: bool = true
@export var follow_speed: float = 4.0
## Seconds after looking around by hand before following again.
@export var follow_delay: float = 2.0
@export var min_height_above_water: float = 0.25
## Move in while the otter eats; scrolling then changes this distance instead.
@export var closeup_distance: float = 1.2
@export var closeup_extra_pitch: float = 22.0
## Off the body axis while it eats, so the face, paws and clam are all in view.
@export var closeup_side_degrees: float = 28.0
## Crying is watched from nearer still, as a share of closeup_distance.
@export var crying_closeness: float = 0.68

var dressing: Dressing = Dressing.NO:
	set(value):
		if value != dressing and value != Dressing.NO:
			_dressing_view = value
			_dressing_zoom = 1.0
			_dressing_time = 0.0
		dressing = value
## Share of the screen that a window covers: of its width, from the right, and of
## its height, from the bottom. The otter is shown in the middle of the rest.
var covered := Vector2.ZERO

## The last one that was not NO, and how far the view has changed to it (0..1).
var _dressing_view: Dressing = Dressing.WHOLE
var _dressed: float = 0.0
## 1 = face, 0 = whole body.
var _dressing_face: float = 0.0
var _dressing_zoom: float = 1.0
var _dressing_time: float = 0.0
## Own pitch while dressing, so the usual view is there again afterwards.
var _dressing_pitch: float = 38.0
var _focus: Vector3 = Vector3.ZERO
var _idle: float = 0.0
var _since_drag: float = INF
## Fingers on the screen that are not on a button, and where they are.
var _fingers: Dictionary[int, Vector2] = {}
## 0 = normal view, 1 = close-up of the otter eating.
var _closeup: float = 0.0
var _feeding_time: float = 0.0
## 1 = even closer, on the face of a crying otter.
var _on_face: float = 0.0


func _ready() -> void:
	if target:
		_focus = target.global_position


## Cut to a view from behind the otter, after it appeared somewhere else.
func snap_behind() -> void:
	_focus = target.global_position
	yaw_degrees = -rad_to_deg((target as SeaOtter).get_heading())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_fingers[touch.index] = touch.position
		else:
			_fingers.erase(touch.index)
	elif event is InputEventScreenDrag:
		_on_finger_moved(event as InputEventScreenDrag)
	elif event.device == InputEvent.DEVICE_ID_EMULATION:
		return  # the same touch again, dressed up as a mouse
	elif TouchControls.active and Input.emulate_touch_from_mouse and event is InputEventMouseMotion:
		return  # the mouse is standing in for a finger
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if motion.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
			_look(motion.relative)
	elif event is InputEventMouseButton and event.pressed:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(0.9)
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.1)


## One finger looks around, two pinch to zoom.
func _on_finger_moved(drag: InputEventScreenDrag) -> void:
	if not _fingers.has(drag.index):
		return
	if _fingers.size() == 1:
		_look(drag.relative)
	elif _fingers.size() == 2:
		var before: Array[Vector2] = _fingers.values()
		_fingers[drag.index] = drag.position
		var after: Array[Vector2] = _fingers.values()
		var spread := after[0].distance_to(after[1])
		if spread > 1.0:
			_zoom(before[0].distance_to(before[1]) / spread)
		_idle = 0.0
	_fingers[drag.index] = drag.position


func _look(moved: Vector2) -> void:
	yaw_degrees -= moved.x * mouse_sensitivity
	if dressing:
		_dressing_pitch = clampf(_dressing_pitch + moved.y * mouse_sensitivity, 5.0, 85.0)
	else:
		pitch_degrees = clampf(pitch_degrees + moved.y * mouse_sensitivity, -5.0, 85.0)
	_idle = 0.0
	_since_drag = 0.0


func _zoom(factor: float) -> void:
	if dressing:
		_dressing_zoom = clampf(_dressing_zoom * factor, 0.6, 1.8)
	elif _closeup > 0.5:
		closeup_distance = clampf(closeup_distance * factor, 0.8, max_distance)
	else:
		distance = clampf(distance * factor, min_distance, max_distance)


func _process(delta: float) -> void:
	if target == null:
		return
	_idle += delta
	_since_drag += delta
	var otter := target as SeaOtter
	var feeding := otter != null and otter.is_feeding()
	_feeding_time = _feeding_time + delta if feeding else 0.0
	if dressing:
		_idle = 0.0
		_dressing_time += delta
		# To the best side, until the player looks around.
		if _since_drag > _dressing_time:
			var w := 1.0 - exp(-4.0 * delta)
			var side := -otter.get_heading() + deg_to_rad(DRESSING_SIDE[dressing])
			yaw_degrees = rad_to_deg(lerp_angle(deg_to_rad(yaw_degrees), side, w))
			# High up on the screen the face is seen at a lower angle; make up for that.
			var lower := 34.0 if dressing == Dressing.FACE else 8.0
			var steepness := DRESSING_PITCH[dressing] + lower * covered.y
			_dressing_pitch = lerpf(_dressing_pitch, steepness, w)
	elif feeding:
		_idle = 0.0
		# From the feet end, where the face can be seen, unless the player has
		# picked a view since the otter came up.
		if follow_behind and _since_drag > _feeding_time:
			var facing_it := -otter.get_heading() + deg_to_rad(
				lerpf(closeup_side_degrees, 12.0, _on_face)
			)
			yaw_degrees = rad_to_deg(
				lerp_angle(deg_to_rad(yaw_degrees), facing_it, 1.0 - exp(-2.0 * delta))
			)
	elif otter and otter.is_swimming():
		_idle = 0.0
		if follow_behind and _since_drag > follow_delay:
			# Behind the tail, looking the way the head points.
			var behind := -otter.get_heading()
			yaw_degrees = rad_to_deg(
				lerp_angle(deg_to_rad(yaw_degrees), behind, 1.0 - exp(-follow_speed * delta))
			)
	if _idle > idle_before_auto:
		yaw_degrees += auto_orbit_speed * delta

	# Follow the otter but ignore most of the bobbing so the horizon stays calm.
	_closeup = move_toward(_closeup, 1.0 if feeding else 0.0, delta * 0.8)
	var near := smoothstep(0.0, 1.0, _closeup)
	_on_face = move_toward(_on_face, 1.0 if otter and otter.is_crying() else 0.0, delta * 0.8)
	var face := smoothstep(0.0, 1.0, _on_face)
	var goal := target.global_position + Vector3.UP * 0.1
	goal += target.global_basis.z * lerpf(0.2, 0.38, face) * near  # toward the chest
	_dressed = move_toward(_dressed, 1.0 if dressing else 0.0, delta * 1.2)
	var dressed := smoothstep(0.0, 1.0, _dressed)
	_dressing_face = move_toward(
		_dressing_face, 1.0 if _dressing_view == Dressing.FACE else 0.0, delta * 1.6
	)
	var on_face := smoothstep(0.0, 1.0, _dressing_face)
	var along := lerpf(DRESSING_AT[Dressing.WHOLE], DRESSING_AT[Dressing.FACE], on_face)
	goal = goal.lerp(target.global_position + target.global_basis.z * along, dressed)
	var w_xz := 1.0 - exp(-14.0 * delta)
	# Up close the bobbing would carry the otter out of frame, so ride along.
	var w_y := 1.0 - exp(-lerpf(1.2, 7.0, maxf(near, dressed)) * delta)
	_focus = Vector3(
		lerpf(_focus.x, goal.x, w_xz), lerpf(_focus.y, goal.y, w_y), lerpf(_focus.z, goal.z, w_xz)
	)

	var yaw := deg_to_rad(yaw_degrees)
	var pitch := deg_to_rad(minf(pitch_degrees + closeup_extra_pitch * near + 12.0 * face, 85.0))
	pitch = lerpf(pitch, deg_to_rad(_dressing_pitch), dressed)
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var away := lerpf(distance, closeup_distance * lerpf(1.0, crying_closeness, face), near)
	var dressing_away := _dressing_zoom * lerpf(
		DRESSING_DISTANCE[Dressing.WHOLE], DRESSING_DISTANCE[Dressing.FACE], on_face
	)
	# Further back when little height is left, so nothing is cut off at the top.
	away = lerpf(away, dressing_away * (1.0 + 0.6 * covered.y), dressed)
	offset *= away
	var pos := _focus + offset
	if ocean:
		pos.y = maxf(pos.y, ocean.get_height(pos.x, pos.z) + min_height_above_water)
	if dokdo:
		pos = dokdo.clear_view(_focus, pos)
	global_position = pos
	look_at(_focus, Vector3.UP)
	var view := get_viewport().get_visible_rect().size
	var half_height := away * tan(deg_to_rad(fov * 0.5)) * dressed
	h_offset = covered.x * half_height * view.x / view.y
	v_offset = -covered.y * half_height * 0.8  # what is further off is higher up
