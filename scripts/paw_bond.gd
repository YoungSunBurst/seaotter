class_name PawBond
extends RefCounted
## The player's side of holding paws with another player.
##
## The otter that asked swims over by itself and slides in beside the other.
## From then on both players steer the pair. Each game moves its own otter at
## once and shows the partner right beside it; the one that came over also eases
## toward where the other really is, so the two games never drift apart.

enum Phase { COMING, SETTLING, HOLDING }

## Swimming together is faster than one otter pulling the other.
const TOGETHER := 1.4
## Give up when the otter cannot get there in this long (seconds).
const COMING_TIME := 25.0
## The one being visited takes it slowly once the other is this near.
const WAIT_DISTANCE := 7.0
## How firmly (per second) the pair follows the other game's idea of where it is.
const AGREE := 1.5
const LOST_DISTANCE := 4.0

var partner: RemoteOtter
## Which side of the other otter the one who came over lies on: 1 = its right.
var side: float = 1.0
var phase: Phase = Phase.COMING
## True when coming over takes too long.
var hopeless: bool = false

var _me: SeaOtter
## True for the otter that asked.
var _comes: bool
var _slot: float = WildOtter.SETTLE_DISTANCE
var _coming_for: float = 0.0


func _init(me: SeaOtter, with: RemoteOtter, comes: bool) -> void:
	_me = me
	partner = with
	_comes = comes
	if comes:
		var off := _flat(me.global_position) - with.guess_place()
		side = 1.0 if off.dot(_right(with.get_latest().yaw)) >= 0.0 else -1.0


## Point beside an otter. which: 1 = on its right, -1 = on its left.
static func place_beside(
	at: Vector2, yaw: float, which: float, distance: float = WildOtter.HOLD_DISTANCE
) -> Vector2:
	return at + _right(yaw) * which * distance


func describe(to: OtterState) -> void:
	to.beside = _comes and phase == Phase.HOLDING
	to.on_right = side > 0.0


func is_holding() -> bool:
	return phase == Phase.HOLDING


func is_hurrying() -> bool:
	return _comes and phase == Phase.COMING and _to_slot().length() > 3.5


## Turn this player's steering into what the otter does.
func steer(own: Vector2) -> Vector2:
	match phase:
		Phase.HOLDING:
			var both := own + partner.get_latest().steer
			return both.clamp(Vector2(-1.0, -TOGETHER), Vector2(1.0, TOGETHER))
		Phase.SETTLING:
			return Vector2.ZERO
	if not _comes:
		return own
	var to_slot := _to_slot()
	# Head for where the other will be by the time this otter gets there.
	to_slot += partner.get_latest().velocity * minf(to_slot.length() / _me.fast_swim_speed, 1.5)
	var off := angle_difference(_me._yaw, atan2(to_slot.x, to_slot.y))
	return Vector2(clampf(-off * 6.0, -1.0, 1.0), maxf(cos(off), 0.2))


## Called after the otter has moved by itself.
func pull(delta: float) -> void:
	if not _comes:
		var latest := partner.get_latest()
		if latest.beside:
			side = 1.0 if latest.on_right else -1.0
			phase = Phase.HOLDING
		var apart := _flat(partner.global_position - _me.global_position).length()
		_me.holding_paws = phase == Phase.HOLDING or apart < WAIT_DISTANCE
		return
	_me.holding_paws = phase != Phase.COMING
	var gap := _to_slot()
	var turn := angle_difference(_me._yaw, partner.get_latest().yaw)
	match phase:
		Phase.COMING:
			_coming_for += delta
			hopeless = _coming_for > COMING_TIME
			# Less picky the longer it takes; settling closes the rest.
			if gap.length() < minf(0.6 + 0.12 * _coming_for, 2.0):
				phase = Phase.SETTLING
		Phase.SETTLING:
			var velocity := partner.get_latest().velocity
			_me._velocity = Vector3(velocity.x, 0.0, velocity.y) - _me._drift
			_shift(gap * (1.0 - exp(-2.5 * delta)))
			_me._yaw += clampf(turn * (1.0 - exp(-5.0 * delta)), -1.6 * delta, 1.6 * delta)
			if absf(turn) < 0.3 and gap.length() < 0.35:
				_slot = move_toward(_slot, WildOtter.HOLD_DISTANCE, delta * 0.4)
			if _slot == WildOtter.HOLD_DISTANCE and gap.length() < 0.15:
				phase = Phase.HOLDING
		Phase.HOLDING:
			var weight := 1.0 - exp(-AGREE * delta)
			_shift(gap * weight)
			_me._yaw += turn * weight
			if gap.length() > LOST_DISTANCE:
				_slot = WildOtter.SETTLE_DISTANCE
				_coming_for = 0.0
				phase = Phase.COMING


func _to_slot() -> Vector2:
	var slot := place_beside(partner.guess_place(), partner.get_latest().yaw, side, _slot)
	return slot - _flat(_me.global_position)


func _shift(by: Vector2) -> void:
	_me.global_position += Vector3(by.x, 0.0, by.y)


static func _right(yaw: float) -> Vector2:
	return Vector2(cos(yaw), -sin(yaw))


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)
