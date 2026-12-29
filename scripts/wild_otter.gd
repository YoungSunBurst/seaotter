class_name WildOtter
extends SeaOtter
## A computer-controlled otter that floats and potters about near the player.
## When called it swims over, turns to lie alongside, and holds paws.

enum State {
	FLOATING,  ## Resting, carried by the current.
	WANDERING,  ## Swimming to a spot near the player.
	COMING,  ## Called: swimming to a spot beside the player.
	SETTLING,  ## Turning parallel and sliding in.
	HOLDING,  ## Paw in paw; keeps its place beside the player.
}

## Distance between the two otters (centre to centre) while holding paws.
const HOLD_DISTANCE := 0.74
## Where to turn parallel before sliding in, so bodies never sweep together.
const SETTLE_DISTANCE := 1.45
## A called otter is a little faster than the player, so it can catch up.
const CATCH_UP_SPEED := 5.0

## The player's otter. Both float in the same water, so it sets the current.
var leader: SeaOtter
var state: State = State.FLOATING
## Side of the leader this otter lies on: 1 = its right (+X), -1 = its left.
var side: float = 1.0

var _rng := RandomNumberGenerator.new()
var _state_left: float = 0.0
## Wander target relative to the leader, so it drifts along with the water.
var _wander_offset: Vector3 = Vector3.ZERO
var _slot_distance: float = SETTLE_DISTANCE
## Which way the leader faced last frame, to swing round together with it.
var _leader_facing: float = 0.0


func _ready() -> void:
	spawn_randomly = false
	super()
	fast_swim_speed = CATCH_UP_SPEED
	turn_speed = 1.8
	_rng.randomize()
	_t = _rng.randf() * 500.0  # so otters do not move in step
	_yaw = _rng.randf_range(-PI, PI)
	basis = Basis(Vector3.UP, _yaw)
	_rest()


## Ask this otter to come and hold paws.
func call_over() -> void:
	var right := leader.global_basis.x
	side = 1.0 if (global_position - leader.global_position).dot(right) >= 0.0 else -1.0
	_slot_distance = SETTLE_DISTANCE
	state = State.COMING
	_state_left = 0.0  # counts down below zero: how long it has been coming


func let_go() -> void:
	_rest()


func is_with_leader() -> bool:
	return state in [State.COMING, State.SETTLING, State.HOLDING]


## How far both arms are stretched toward each other, 0..1.
func get_reach() -> float:
	if state != State.SETTLING and state != State.HOLDING:
		return 0.0
	return smoothstep(SETTLE_DISTANCE - 0.1, HOLD_DISTANCE + 0.05, _slot_distance)


func get_current() -> Vector2:
	return leader.get_current() if leader else Vector2.ZERO


func _process(delta: float) -> void:
	_think(delta)
	super(delta)


func _think(delta: float) -> void:
	_state_left -= delta
	var distance := _flat(leader.global_position - global_position).length()
	match state:
		State.FLOATING:
			if _state_left <= 0.0 or distance > 14.0:
				_wander_offset = Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU)
				_wander_offset *= _rng.randf_range(2.5, 8.0)
				_state_left = 15.0
				state = State.WANDERING
		State.WANDERING:
			if _to_target().length() < 0.7 or (_state_left <= 0.0 and distance < 14.0):
				_rest()
		State.COMING:
			# A player swimming in circles is hard to line up with, so get less
			# picky the longer it takes; settling closes the rest of the gap.
			if _to_target().length() < minf(0.6 - 0.12 * _state_left, 2.0):
				state = State.SETTLING
		State.SETTLING:
			var turned := absf(angle_difference(_yaw, leader._yaw)) < 0.3
			if turned and _to_target().length() < 0.35:
				_slot_distance = move_toward(_slot_distance, HOLD_DISTANCE, delta * 0.4)
			if _slot_distance == HOLD_DISTANCE and _to_target().length() < 0.1:
				state = State.HOLDING


func _rest() -> void:
	state = State.FLOATING
	_state_left = _rng.randf_range(6.0, 16.0)


## Horizontal vector to the spot this otter wants to be in.
func _to_target() -> Vector3:
	var target := leader.global_position
	if state == State.WANDERING:
		target += _wander_offset
	else:
		target += _flat(leader.global_basis.x).normalized() * side * _slot_distance
	return _flat(target - global_position)


## Swim toward the target: turn until it lies ahead, pushing less when it does not.
func _steer(_delta: float) -> Vector2:
	if state != State.WANDERING and state != State.COMING:
		return Vector2.ZERO
	var to_target := _to_target()
	if state == State.COMING:
		# Head for where the player will be by the time this otter gets there.
		to_target += leader._velocity * minf(to_target.length() / CATCH_UP_SPEED, 1.5)
	var off := angle_difference(_yaw, atan2(to_target.x, to_target.z))
	return Vector2(clampf(-off * 6.0, -1.0, 1.0), maxf(cos(off), 0.2))


func _swim_fast() -> bool:
	var distance := _to_target().length()
	if state != State.COMING:
		return distance > 12.0
	# Keep sprinting to catch up with a player who is swimming away.
	return distance > (0.6 if leader.is_swimming() else 3.5)


func _swim(delta: float) -> void:
	super(delta)
	var facing := atan2(leader.global_basis.z.x, leader.global_basis.z.z)
	var leader_turn := angle_difference(_leader_facing, facing)
	_leader_facing = facing
	if state == State.SETTLING or state == State.HOLDING:
		# Scull round to face the same way, and paddle along when towed.
		var off := angle_difference(_yaw, leader._yaw)
		_yaw += clampf(off * (1.0 - exp(-5.0 * delta)), -1.6 * delta, 1.6 * delta)
		# The place beside the leader circles as it turns; go round with it.
		var beside := _flat(global_position - leader.global_position)
		global_position += beside.rotated(Vector3.UP, leader_turn) - beside
		_effort = move_toward(_effort, leader._effort, delta * 2.5)


func _move(delta: float) -> void:
	_drift = leader._drift
	if state == State.SETTLING or state == State.HOLDING:
		# The leader's motion carries this otter; only the remaining gap is closed.
		_velocity = leader._velocity
		global_position += leader.get_ground_velocity() * delta
		global_position += _to_target() * (1.0 - exp(-(6.0 if state == State.HOLDING else 2.0) * delta))
		return
	global_position += (get_ground_velocity() + _keep_clear()) * delta


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
