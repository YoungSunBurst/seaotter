class_name RemoteOtter
extends SeaOtter
## Another player's otter. It is shown a moment in the past, so there is nearly
## always a newer report to move smoothly toward.

## How far in the past (seconds) at first. It then follows how late the reports
## really come: just enough to have the next one in time, changing too slowly to
## be noticed.
const FIRST_DELAY := 0.25
const DELAY_SPARE := 0.03
const DELAY_CHANGE := 0.08
const LONGEST_DELAY := 0.8
## Without news, carry on like this for a while, then stay put.
const GUESS_TIME := 1.0
const KEEP := 24
## Beyond this (metres) an otter is too small to see, and only its place is kept.
const FAR := 300.0
## (body colour, face colour) by number in the sea, until its game has told what
## an otter looks like.
const LOOKS: Array[Array] = [
	[Color(0.25, 0.17, 0.11), Color(0.70, 0.62, 0.50)],
	[Color(0.40, 0.25, 0.14), Color(0.74, 0.65, 0.52)],
	[Color(0.18, 0.12, 0.08), Color(0.57, 0.48, 0.37)],
	[Color(0.38, 0.19, 0.09), Color(0.74, 0.59, 0.43)],
	[Color(0.29, 0.20, 0.13), Color(0.64, 0.58, 0.49)],
	[Color(0.48, 0.30, 0.17), Color(0.77, 0.67, 0.52)],
	[Color(0.30, 0.15, 0.08), Color(0.67, 0.53, 0.38)],
	[Color(0.21, 0.13, 0.07), Color(0.76, 0.66, 0.51)],
]

var online: Online
## While holding paws this otter is shown right beside its partner, however late
## the reports come. Set by PawLinks; weight 0..1 fades it in and out.
var anchor: SeaOtter
var anchor_side: float = 1.0
var anchor_weight: float = 0.0

var _reports: Array[OtterState] = []
var _delay: float = FIRST_DELAY
## How late the slowest recent reports were.
var _lateness: float = 0.1


func _ready() -> void:
	spawn_randomly = false
	yaw_drift = 0.0  # the reports say where it points
	super()
	_t = randf() * 500.0  # so otters do not move in step
	foraging.set_process_unhandled_input(false)  # the keys are for the player's otter
	kelp.set_process_unhandled_input(false)


func report(state: OtterState) -> void:
	if _reports.is_empty():
		appear_at(_place_of(state), state.yaw, Vector2(state.lat, state.lon))
	elif state.time <= _reports[-1].time:
		return
	_reports.append(state)
	var late := online.sea_time() - state.time
	_lateness = maxf(late, lerpf(_lateness, late, 0.02))
	if _reports.size() > KEEP:
		_reports.pop_front()


## Newest report, or null.
func get_latest() -> OtterState:
	return _reports[-1] if _reports else null


## Where it should be at this moment, going by the newest report.
func guess_place() -> Vector2:
	var latest := _reports[-1]
	var ahead := clampf(online.sea_time() - latest.time, 0.0, GUESS_TIME)
	return _place_of(latest) + latest.velocity * ahead


## How far (metres to swim) it is from the player.
func get_distance() -> float:
	return global_position.distance_to(online.player.global_position)


## Where that is in this game: everything is seen from the player's own place.
func _place_of(state: OtterState) -> Vector2:
	return online.player.chart(state.lat, state.lon)


func _process(delta: float) -> void:
	if _reports.is_empty():
		return
	var at := guess_place()
	if at.distance_to(online.player.chart(online.player._lat, online.player._lon)) > FAR:
		visible = false
		global_position = Vector3(at.x, 0.0, at.y)
		return
	if not visible:
		visible = true
		appear_at(at, _yaw, get_lat_lon())
	super(delta)


func get_current() -> Vector2:
	return Vector2.ZERO


## Stands in for steering: take everything from the reports.
func _swim(delta: float) -> void:
	if _reports.is_empty():
		return
	var needed := _lateness + 1.0 / Online.REPORTS_PER_SECOND + DELAY_SPARE
	_delay = move_toward(_delay, minf(needed, LONGEST_DELAY), DELAY_CHANGE * delta)
	var now := online.sea_time() - _delay
	while _reports.size() > 1 and _reports[1].time <= now:
		_reports.pop_front()
	var a := _reports[0]
	var at := _place_of(a)
	var velocity := a.velocity
	if _reports.size() == 1 or now <= a.time:
		var ahead := clampf(now - a.time, 0.0, GUESS_TIME)
		at += velocity * ahead
		if ahead == GUESS_TIME:
			velocity = Vector2.ZERO
		_yaw = a.yaw
		_effort = a.effort
		_roll = a.roll
	else:
		var b := _reports[1]
		var gap := b.time - a.time
		var w := (now - a.time) / gap
		# Through both points, with the right speed at each.
		var to := _place_of(b)
		at = at.bezier_interpolate(
			at + a.velocity * gap / 3.0, to - b.velocity * gap / 3.0, to, w
		)
		velocity = a.velocity.lerp(b.velocity, w)
		_yaw = lerp_angle(a.yaw, b.yaw, w)
		_effort = lerpf(a.effort, b.effort, w)
		_roll = lerpf(a.roll, b.roll, w)
	_swimming = _effort > 0.05
	# Only the share that is paddling leaves a wake; the rest is the current.
	_velocity = Vector3(velocity.x, 0.0, velocity.y) * _effort
	_drift = Vector3(velocity.x, 0.0, velocity.y) - _velocity
	if a.dive != 0 or foraging.is_busy():
		foraging.follow(a, now - a.time + a.dive_time)
	if a.kelp != 0 or kelp.is_busy():
		kelp.follow(a, now - a.time + a.kelp_time)
	if anchor_weight > 0.0 and is_instance_valid(anchor):
		var slot := PawBond.place_beside(
			Vector2(anchor.global_position.x, anchor.global_position.z), anchor._yaw, anchor_side
		)
		at = at.lerp(slot, anchor_weight)
		_yaw = lerp_angle(_yaw, anchor._yaw, anchor_weight)
	global_position = Vector3(at.x, global_position.y, at.y)


func _move(_delta: float) -> void:
	pass
